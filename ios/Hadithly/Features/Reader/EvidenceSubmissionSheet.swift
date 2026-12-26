import ClerkKit
import ConvexMobile
import CryptoKit
import SwiftUI
import UniformTypeIdentifiers

enum EvidenceItemCopy {
    static func progressLabel(_ progress: Double, locale: Locale) -> String {
        ((progress * 100).rounded(.towardZero) / 100).formatted(.percent.precision(.fractionLength(0)).locale(locale))
    }
    static func statusKey(_ state: String) -> String {
        switch state {
        case "reserved": "Waiting for upload"
        case "validating": "Checking upload"
        case "quarantined_unscanned": "Waiting for safety checks"
        case "pending_safe_fetch": "Waiting for source checks"
        case "processing": "Processing evidence"
        case "ready": "Evidence checks complete"
        case "failed": "Evidence processing failed"
        case "infected", "invalid": "Evidence cannot be used"
        case "expired": "Evidence expired"
        default: "Evidence status unavailable"
        }
    }
}

struct EvidenceItemStatusLine: View {
    let name: String?
    let state: String
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name ?? AppLocalization.string("Evidence", locale: locale))
            Text(LocalizedStringKey(EvidenceItemCopy.statusKey(state)))
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("submission.itemStatus.\(state)")
    }
    @Environment(\.locale) private var locale
}

struct EvidenceUploadProgressView: View {
    let progress: Double
    @Environment(\.locale) private var locale
    var body: some View {
        ProgressView(value: progress)
            .accessibilityLabel("Evidence upload progress")
            .accessibilityValue(Text(EvidenceItemCopy.progressLabel(progress, locale: locale)))
            .accessibilityIdentifier("submission.uploadProgress")
    }
}

#if DEBUG
struct EvidenceIntakeCopyAuditFixture: View {
    @State private var status = "awaiting_processing"
    @State private var retries = 0
    @State private var withdrawals = 0
    var body: some View {
        VStack {
            Text("Sign in from Settings to suggest a translation with evidence.")
                .accessibilityIdentifier("intakeAudit.signIn")
            Text("The private files were removed before processing. You can start a new suggestion.")
                .accessibilityIdentifier("intakeAudit.filesRemoved")
            HStack {
                ForEach(["awaiting_processing", "processing_failed", "evidence_ready"], id: \.self) { value in
                    Button(value) { status = value }.accessibilityIdentifier("intakeAudit.state." + value)
                }
            }
            Text(String(retries)).accessibilityIdentifier("intakeAudit.retries")
            Text(String(withdrawals)).accessibilityIdentifier("intakeAudit.withdrawals")
            EvidenceProcessingStatusView(status: status, retryItems: ["prepared-item"], errorMessage: nil,
                onRetry: { _ in retries += 1; status = "awaiting_processing" },
                onWithdraw: { withdrawals += 1 },
                citations: [EvidenceCitation(url: "https://example.org/prepared", title: "Original source %lld %@", location: "p. 1")])
        }.padding(Theme.Spacing.lg)
    }
}
#endif

#if DEBUG
struct EvidenceItemCopyAuditFixture: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                ForEach(["reserved", "validating", "quarantined_unscanned", "pending_safe_fetch", "processing", "ready", "failed", "infected", "invalid", "expired", "future_state"], id: \.self) { state in
                    EvidenceItemStatusLine(name: "Original source %lld %@.pdf", state: state)
                }
                EvidenceItemStatusLine(name: nil, state: "future_state").accessibilityIdentifier("submission.itemStatus.noName")
                EvidenceUploadProgressView(progress: 0.42)
                EvidenceProcessingStatusView(status: "infected", retryItems: [], errorMessage: nil, onRetry: { _ in }, onWithdraw: {})
            }.padding(20)
        }
    }
}
#endif

struct EvidenceProcessingStatusView: View {
    @Environment(\.readerPalette) private var palette
    let status: String
    let retryItems: [String]
    let errorMessage: String?
    let onRetry: (String) -> Void
    let onWithdraw: () -> Void
    var citations: [EvidenceCitation] = []
    var appeal: EvidenceAppealState? = nil
    var onAppeal: (String) -> Void = { _ in }
    var canWithdrawApproved = false

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.md) {
            if status == "awaiting_processing" {
                ProgressView().accessibilityLabel("Processing evidence").accessibilityIdentifier("submission.processing")
                    Text("Evidence received; awaiting checks.").appFont(.headline).accessibilityIdentifier(
                        "submission.confirmation")
                Text("Processing evidence. Your suggestion stays private and has not been reviewed or published.")
                        .appFont(.subheadline).foregroundStyle(palette.textSecondary)
            } else if ["under_review", "approved", "held", "rejected", "review_unavailable", "revoked"].contains(status) {
                    Text(reviewTitle).appFont(.headline).accessibilityIdentifier("submission.\(status)")
                    Text(reviewMessage).appFont(.subheadline).foregroundStyle(palette.textSecondary)
                if status == "under_review" { ProgressView().accessibilityLabel("e3.reviewing") }
            } else if status == "evidence_ready" {
                Image(systemName: "checkmark.circle").font(.largeTitle)
                    Text("Evidence checks complete").appFont(.headline).accessibilityIdentifier("submission.ready")
                Text("e3.waiting")
                        .appFont(.subheadline).foregroundStyle(palette.textSecondary)
            } else {
                Image(systemName: "exclamationmark.circle").font(.largeTitle)
                Text(LocalizedStringKey(status == "infected" ? "Evidence cannot be used" : "Evidence processing failed"))
                    .appFont(.headline).accessibilityIdentifier(
                        status == "infected" ? "submission.infected" : "submission.failed")
                Text("Your suggestion remains private. Withdraw it and submit different evidence if needed.")
                        .appFont(.subheadline).foregroundStyle(palette.textSecondary)
            }
            if ["awaiting_processing", "processing_failed"].contains(status) {
                ForEach(retryItems, id: \.self) { itemId in
                    Button { onRetry(itemId) } label: {
                        Text("Retry evidence").frame(minHeight: 44).contentShape(Rectangle())
                    }.accessibilityIdentifier("submission.retryProcessing")
                }
            }
                if let errorMessage {
                    RuntimeStatusNotice(source: errorMessage).appFont(.caption).foregroundStyle(palette.textSecondary)
                        .accessibilityIdentifier("submission.error")
                }
            EvidenceAppealContent(appeal: appeal, onAppeal: onAppeal)
            if !citations.isEmpty {
                    Text("e3.sources").appFont(.headline)
                ForEach(Array(citations.enumerated()), id: \.offset) { index, citation in
                    if let url = EvidenceClientPolicy.httpsURL(citation.url) {
                        Link(destination: url) {
                                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                                Text(citation.title).multilineTextAlignment(.leading)
                                    Text(citation.location).appFont(.caption).foregroundStyle(palette.textSecondary)
                            }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                        }.accessibilityIdentifier("submission.citation.\(index)")
                    }
                }
            }
                if status != "approved" || canWithdrawApproved {
                    Button(role: .destructive, action: onWithdraw) {
                        Text("Withdraw suggestion").frame(minHeight: 44).contentShape(Rectangle())
                    }.accessibilityIdentifier("submission.deleteDraft")
                }
        }
        .foregroundStyle(palette.textPrimary).frame(maxWidth: .infinity).padding(30)
        }
    }

    private var reviewTitle: LocalizedStringKey {
        switch status {
        case "under_review": "e3.reviewing"
        case "approved": "e3.published"
        case "held": "e3.exception"
        case "rejected": "e3.rejected"
        case "revoked": "e4.revoked"
        default: "e3.unavailable"
        }
    }
    private var reviewMessage: LocalizedStringKey {
        switch status {
        case "under_review": "e3.reviewing_message"
        case "approved": "e3.published_message"
        case "held": "e3.exception_message"
        case "rejected": "e3.rejected_message"
        case "revoked": "e4.revoked_message"
        default: "e3.unavailable_message"
        }
    }
}

struct EvidenceAppealState: Decodable {
    let available: Bool
    let deadline: Double?
    let status: String
    var canRequest: Bool { available && status == "not_requested" && (deadline ?? 0) > Date().timeIntervalSince1970 * 1000 }
}

struct EvidenceAppealContent: View {
    let appeal: EvidenceAppealState?
    let onAppeal: (String) -> Void
    @State private var reason = ""
    var body: some View {
        if let appeal {
            if appeal.canRequest {
                Text("e4.appeal_window").appFont(.caption)
                TextField("e4.appeal_reason", text: $reason, axis: .vertical)
                    .lineLimit(3...8).textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("submission.appealReason")
                Button { onAppeal(reason) } label: { Text("e4.appeal").frame(minHeight: 44) }
                    .disabled(reason.trimmingCharacters(in: .whitespacesAndNewlines).count < 8 || reason.count > 2000)
                    .accessibilityIdentifier("submission.appeal")
            } else if appeal.status != "not_requested" {
                Text(LocalizedStringKey(appeal.status == "processing" ? "e4.appeal_processing" : "e4.appeal_resolved"))
                    .appFont(.subheadline).accessibilityIdentifier("submission.appealStatus")
            }
        }
    }
}

struct EvidenceCitation: Decodable {
    let url: String
    let title: String
    let location: String
}

#if DEBUG
struct EvidenceProcessingFixture: View {
    @State private var status = "awaiting_processing"
    @State private var showCommunitySources = false
    private var communityTranslation: ReaderTranslation {
        ReaderTranslation(translationId: "fixture", translation: "This is a test text.", confidence: nil, riskFlags: [], glossaryNotes: [], source: "community", sourceLabel: "Community", aiModel: nil, groundingUsed: false, citations: [ReaderCitation(url: "https://example.org/fixture", title: "Licensed source", domain: "example.org")], sourceReferenceUrl: "https://example.org/fixture", cached: true)
    }

    var body: some View {
        VStack {
            ForEach(["awaiting_processing", "processing_failed", "infected", "evidence_ready", "under_review", "approved", "held", "rejected", "review_unavailable", "revoked"], id: \.self) { state in
                Button(state) { status = state }.accessibilityIdentifier("e2.fixture.\(state)")
            }
            EvidenceProcessingStatusView(status: status, retryItems: ["test-item"], errorMessage: nil,
                onRetry: { _ in status = "awaiting_processing" }, onWithdraw: {},
                citations: [EvidenceCitation(url: "https://example.org/fixture", title: "Licensed source", location: "p. 1")],
                appeal: ["held", "rejected", "review_unavailable"].contains(status) ? EvidenceAppealState(available: true, deadline: Date().timeIntervalSince1970 * 1000 + 600_000, status: "not_requested") : nil,
                onAppeal: { _ in status = "under_review" })
            ReaderStoredTranslationView(text: "This is a test text.", translation: communityTranslation, palette: .dark)
            Button("Translation sources") { showCommunitySources = true }.frame(minHeight: 44).accessibilityIdentifier("reader.communityBadge")
        }.background(ReaderPalette.dark.background).environment(\.readerPalette, .dark)
        .sheet(isPresented: $showCommunitySources) {
            TranslationCitationsSheet(translation: communityTranslation)
        }
    }
}

struct EvidenceSubmissionFixture: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var model: ReaderModel?

    private let hadith = ReaderHadith(
        _id: "fixture", provider: "fixture", canonicalId: "fixture:1", providerHadithId: "1",
        collectionSlug: "fixture", volumeId: nil, chapterId: nil, arabicText: "", englishText: nil,
        narrator: nil, referenceDisplay: "Bukhari 1", collectionName: "Bukhari", chapterName: nil,
        authenticity: ReaderAuthenticity(kind: "unknown", normalizedGrade: nil, claimScope: "unknown", sourceLabel: "Fixture", sourceName: "Fixture", sourceUrl: "", verificationMethod: "fixture")
    )

    var body: some View {
        Group {
            if let model {
                TranslationSubmissionSheet(model: model, hadith: hadith, existingTranslation: nil, initialContent: "")
            } else {
                ProgressView()
            }
        }
        .dynamicTypeSize(ProcessInfo.processInfo.environment["EVIDENCE_LARGE_TEXT"] == "1" ? .accessibility5 : .large)
        .task {
            model = ReaderModel(convex: environment.convex, collectionSlug: "fixture", collectionName: "Bukhari", language: "en", isSignedIn: { true })
        }
    }
}
#endif

struct EvidenceDraftView: Decodable {
    struct Item: Decodable, Identifiable {
        let itemId: String
        let clientItemKey: String
        let kind: String
        let state: String
        let retryable: Bool?
        let url: String?
        let displayName: String?
        let declaredMime: String?
        var id: String { itemId }
    }
    let submissionId: String
    let status: String
    let proposedContent: String
    let items: [Item]
    let citations: [EvidenceCitation]?
    let appeal: EvidenceAppealState?
}

struct EvidenceSubmitResult: Decodable { let status: String }
private struct LegacyEvidenceProposal: Decodable { let submissionId: String; let proposedContent: String }

private struct EvidenceChoice: Identifiable, Codable, Equatable {
    let id: String
    let kind: String
    let label: String
    let url: URL?
    let fileURL: URL?
    let mime: String?
    let size: Int?
    let sha256: String?
}

private struct LocalEvidenceDraft: Codable {
    let submissionId: String?
    let draftKey: String
    let proposedContent: String
    let urlInput: String
    let choices: [EvidenceChoice]
    let legacySubmissionId: String?
    let createdAt: Double
}

enum EvidenceLocalDrafts {
    static func clear(
        for accountId: String,
        defaults: UserDefaults = .standard,
        directory: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: "EvidenceDrafts", directoryHint: .isDirectory),
        removeFile: (URL) throws -> Void = FileManager.default.removeItem(at:)
    ) throws {
        let prefix = "evidence.draft.\(accountId)."
        let drafts = defaults.dictionaryRepresentation().filter { $0.key.hasPrefix(prefix) }
        guard !drafts.isEmpty else { return }

        func resolvedAncestors(of path: URL) -> URL {
            path.deletingLastPathComponent().resolvingSymlinksInPath()
                .appending(path: path.lastPathComponent)
        }
        let staging = resolvedAncestors(of: directory.standardizedFileURL)
        let files = FileManager.default
        let redirectedStaging = (try? files.destinationOfSymbolicLink(atPath: staging.path)) != nil
        for value in drafts.values {
            if let data = value as? Data, let draft = try? JSONDecoder().decode(LocalEvidenceDraft.self, from: data) {
                for choice in draft.choices {
                    guard let file = choice.fileURL?.standardizedFileURL, file.isFileURL,
                        resolvedAncestors(of: file.deletingLastPathComponent()).path == staging.path
                    else { continue }
                    let attachment = staging.appending(path: file.lastPathComponent)
                    guard !redirectedStaging, (try? files.destinationOfSymbolicLink(atPath: attachment.path)) == nil
                    else {
                        throw CocoaError(.fileWriteUnknown)
                    }
                    do {
                        try removeFile(attachment)
                    } catch CocoaError.fileNoSuchFile {
                        continue
                    } catch {
                        throw CocoaError(.fileWriteUnknown)
                    }
                }
            }
        }
        for key in drafts.keys { defaults.removeObject(forKey: key) }
    }
}

struct EvidencePickerScope: Equatable {
    let session: LibrarySyncSession?
    let draft: String
    let draftKey: String
    let generation: UUID

    static func current(
        session: LibrarySyncSession?, draftOwner: String?, draft: String,
        draftKey: String, generation: UUID, permitsGuestFixture: Bool
    ) -> Self? {
        guard session?.subject == draftOwner, session != nil || permitsGuestFixture else { return nil }
        return Self(session: session, draft: draft, draftKey: draftKey, generation: generation)
    }
}

struct EvidencePicker {
    struct Request {
        let scope: EvidencePickerScope
        let replacement: String?
    }

    private var pending: Request?

    mutating func begin(_ scope: EvidencePickerScope, replacing: String?) -> Bool {
        guard pending == nil else { return false }
        pending = Request(scope: scope, replacement: replacing)
        return true
    }

    mutating func finish(current: EvidencePickerScope?, hasSelection: Bool) -> Request? {
        defer { pending = nil }
        guard hasSelection, let pending, pending.scope == current else { return nil }
        return pending
    }
}

enum EvidenceClientPolicy {
    static let maxFileBytes = 10_000_000

    static func acceptsFileSize(_ size: Int) -> Bool { (1...maxFileBytes).contains(size) }

    static func httpsURL(_ raw: String) -> URL? {
        guard let url = URL(string: raw.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme == "https", url.host?.isEmpty == false,
              url.user == nil, url.password == nil else { return nil }
        return url
    }
}

enum EvidenceDraftRequest {
    static func target(
        hadithID: String, language: String, correction: CuratedCorrectionTarget?
    ) -> [String: ConvexEncodable?] {
        if let correction {
            return ["language": language, "v2Target": correction.arguments as ConvexEncodable?]
        }
        return ["language": language, "hadithInternalId": hadithID]
    }

    static func create(
        target: [String: ConvexEncodable?], proposedContent: String, draftKey: String, items: [ConvexEncodable?],
        expectedSubject: String?, replacesTranslationId: String? = nil, legacySubmissionId: String? = nil
    ) -> [String: ConvexEncodable?] {
        var args = target
        args["proposedContent"] = proposedContent.trimmingCharacters(in: .whitespacesAndNewlines)
        args["draftKey"] = draftKey
        args["items"] = items
        if let expectedSubject { args["expectedSubject"] = expectedSubject }
        if let replacesTranslationId { args["replacesTranslationId"] = replacesTranslationId }
        if let legacySubmissionId { args["legacySubmissionId"] = legacySubmissionId }
        return args
    }

    static func finalize(_ submissionId: String) -> [String: ConvexEncodable?] {
        ["submissionId": submissionId, "contributionConsentVersion": "e3-contribution-v1"]
    }
}

enum EvidenceUpload {
    static func send(
        file: URL, to endpoint: URL, token: String, mime: String?,
        submissionId: String, itemId: String, progress: @escaping @Sendable (Double) -> Void
    ) async throws {
        try Task.checkCancellation()
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue(mime, forHTTPHeaderField: "Content-Type")
        request.setValue(submissionId, forHTTPHeaderField: "X-Evidence-Submission-Id")
        request.setValue(itemId, forHTTPHeaderField: "X-Evidence-Item-Id")
        let delegate = EvidenceUploadProgress(report: progress)
        do {
            let (data, response) = try await URLSession.shared.upload(for: request, fromFile: file, delegate: delegate)
            try Task.checkCancellation()
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                let body = String(data: data, encoding: .utf8) ?? "Upload failed"
                throw NSError(domain: "Evidence", code: 7, userInfo: [NSLocalizedDescriptionKey: body])
            }
        } catch {
            try Task.checkCancellation()
            throw error
        }
    }
}

private final class EvidenceUploadProgress: NSObject, URLSessionTaskDelegate {
    let report: @Sendable (Double) -> Void
    init(report: @escaping @Sendable (Double) -> Void) { self.report = report }
    func urlSession(_ session: URLSession, task: URLSessionTask, didSendBodyData bytesSent: Int64, totalBytesSent: Int64, totalBytesExpectedToSend: Int64) {
        guard totalBytesExpectedToSend > 0 else { return }
        report(Double(totalBytesSent) / Double(totalBytesExpectedToSend))
    }
}

/// Private evidence intake and coarse E2 processing status.
struct TranslationSubmissionSheet: View {
    @Environment(\.locale) private var locale
    @Environment(\.readerPalette) private var palette
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss

    let model: ReaderModel
    let hadith: ReaderHadith
    let existingTranslation: ReaderTranslation?
    let initialContent: String
    let correction: CuratedCorrectionTarget?

    @State private var content: String
    @State private var urlText = ""
    @State private var evidence: [EvidenceChoice] = []
    @State private var draft: EvidenceDraftView?
    @State private var draftKey = UUID().uuidString
    @State private var localCreatedAt = Date().timeIntervalSince1970 * 1_000
    @State private var legacySubmissionId: String?
    @State private var isPickingFile = false
    @State private var picker = EvidencePicker()
    @State private var pickerGeneration = UUID()
    @State private var loadedDraftKey: String?
    @State private var isSubmitting = false
    @State private var progress = 0.0
    @State private var errorMessage: String?
    @State private var activeUpload: Task<Void, Never>?
    @State private var localReady = false

    private var isSubmissionFixture: Bool {
#if DEBUG
        AutomationContext.allows("-EvidenceSubmissionFixture")
#else
        false
#endif
    }

    init(
        model: ReaderModel, hadith: ReaderHadith, existingTranslation: ReaderTranslation?,
        initialContent: String, correction: CuratedCorrectionTarget? = nil
    ) {
        self.model = model
        self.hadith = hadith
        self.existingTranslation = existingTranslation
        self.initialContent = initialContent
        self.correction = correction
        _content = State(initialValue: initialContent)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                if !isSubmissionFixture && (!model.canContribute || Clerk.shared.user == nil) {
                    Text("Sign in from Settings to suggest a translation with evidence.")
                        .foregroundStyle(palette.textSecondary)
                        .padding(Theme.Spacing.xl)
                        .accessibilityIdentifier("submission.signInRequired")
                } else if draft?.status == "expired" {
                    VStack(spacing: Theme.Spacing.md) {
                        Text("Evidence expired").appFont(.headline)
                            .accessibilityIdentifier("submission.expired")
                        Text("The private files were removed before processing. You can start a new suggestion.")
                            .appFont(.subheadline).foregroundStyle(palette.textSecondary)
                        Button("Start a new suggestion") { Task { await deleteDraft() } }
                            .frame(minHeight: 44)
                    }
                    .padding(30)
                } else if let draft, ["awaiting_processing", "evidence_ready", "processing_failed", "infected", "under_review", "approved", "held", "rejected", "review_unavailable", "revoked"].contains(draft.status) {
                    processingStatus(draft)
                } else {
                    form
                }
            }
            .sheetTopEdgeBlur()
            .navigationTitle("Suggest a translation")
            .appBarTypography()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Done") { activeUpload?.cancel(); dismiss() }
                }
            }
            .fileImporter(
                isPresented: $isPickingFile, allowedContentTypes: [.jpeg, .png, .webP, .pdf],
                allowsMultipleSelection: true, onCompletion: receiveFiles,
                onCancellation: { _ = picker.finish(current: pickerScope, hasSelection: false) }
            )
            .task(id: localKey) {
                pickerGeneration = UUID()
                let requestedDraft = localKey
                loadedDraftKey = nil
                if isSubmissionFixture {
                    loadedDraftKey = requestedDraft
                    localReady = true
                    return
                }
                activeUpload?.cancel()
                activeUpload = nil
                isSubmitting = false
                progress = 0
                errorMessage = nil
                localReady = false
                draft = nil
                evidence = []
                content = initialContent
                urlText = ""
                legacySubmissionId = nil
                draftKey = UUID().uuidString
                localCreatedAt = Date().timeIntervalSince1970 * 1_000
                let restored = await restoreDraft()
                guard !Task.isCancelled else { return }
                if !restored { await loadLegacyProposal() }
                guard !Task.isCancelled, localKey == requestedDraft else { return }
                loadedDraftKey = requestedDraft
                localReady = true
                persistLocal()
            }
            .onChange(of: content) { _, _ in persistLocal() }
            .onChange(of: urlText) { _, _ in persistLocal() }
            .onChange(of: evidence) { _, _ in persistLocal() }
            .onChange(of: ownerLanguageKey) { _, _ in activeUpload?.cancel() }
            .onDisappear { activeUpload?.cancel() }
            .task(id: draft?.submissionId) {
                guard !isSubmissionFixture else { return }
                guard let submissionId = draft?.submissionId else { return }
                await observeProcessing(submissionId, owner: ownerLanguageKey)
            }
        }
        .presentationBackground { ReaderSheetMaterial() }
        .preferredColorScheme(palette.isDark ? .dark : .light)
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xl) {
            HStack(spacing: Theme.Spacing.md) {
                Image(systemName: "text.book.closed")
                    .font(.title3)
                    .foregroundStyle(palette.interactive)
                    .frame(width: 44, height: 44)
                    .background(palette.interactiveSoft, in: Theme.Shape.control)
                VStack(alignment: .leading, spacing: 3) {
                    Text(hadith.referenceDisplay).appFont(.headline)
                    let name = SupportedLanguages.all.first(where: { $0.code == submissionLanguage })?.name
                    Text(name ?? submissionLanguage)
                        .appFont(.subheadline).foregroundStyle(palette.textSecondary)
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)

            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                Text("Proposed translation").appFont(.headline)
                TextEditor(text: $content)
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 170)
                    .padding(Theme.Spacing.sm)
                    .background(palette.surface, in: Theme.Shape.control)
                    .disabled(!localReady)
                    .accessibilityLabel("Proposed translation")
                    .accessibilityIdentifier("submission.editor")
            }

            VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                Text("Evidence").appFont(.headline)
                Text("Add one to three public source links or files. Evidence stays private while checked.")
                    .appFont(.subheadline).foregroundStyle(palette.textSecondary)

                HStack(spacing: Theme.Spacing.sm) {
                    Image(systemName: "link").foregroundStyle(palette.textSecondary)
                    TextField("https://source.example/page", text: $urlText)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .frame(minHeight: 44)
                        .disabled(!localReady)
                        .accessibilityIdentifier("submission.evidence.url")
                    Button("Add link") { addURL() }
                        .appFont(.body, weight: .semibold)
                        .frame(minHeight: 44)
                        .disabled(!localReady || evidence.count >= 3)
                }
                .padding(.horizontal, Theme.Spacing.md)
                .background(palette.surface, in: Theme.Shape.control)

                Button {
                    pickFiles()
                } label: {
                    Label("Add image or PDF", systemImage: "paperclip")
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .disabled(!localReady || evidence.count >= 3 || draft != nil)
                .accessibilityIdentifier("submission.evidence.file")

                ForEach(evidence) { item in
                    HStack(spacing: Theme.Spacing.md) {
                        Image(systemName: item.kind == "url" ? "link" : "doc")
                            .foregroundStyle(palette.interactive)
                            .frame(width: 36, height: 36)
                            .background(palette.interactiveSoft, in: Theme.Shape.control)
                        Text(item.label).appFont(.subheadline).lineLimit(2)
                        Spacer(minLength: 0)
                        if draft == nil {
                            Button("Remove") { remove(item) }
                                .frame(minHeight: 44)
                                .accessibilityLabel(Text(verbatim: AppLocalization.format("Remove %1$@", locale: locale, item.label)))
                        }
                    }
                    .padding(.horizontal, Theme.Spacing.md)
                    .padding(.vertical, Theme.Spacing.xs)
                    .background(palette.surface, in: Theme.Shape.control)
                }
                if let draft {
                    ForEach(draft.items) { item in
                        HStack {
                            EvidenceItemStatusLine(name: item.displayName ?? item.url, state: item.state)
                                .appFont(.caption).foregroundStyle(palette.textSecondary)
                            if item.kind == "file" && item.state != "quarantined_unscanned" && evidence.first(where: { $0.id == item.clientItemKey })?.fileURL.map({ !FileManager.default.fileExists(atPath: $0.path) }) != false {
                                Button("Select again") {
                                    pickFiles(replacing: item.clientItemKey)
                                }
                                .frame(minHeight: 44)
                            }
                        }
                    }
                }
            }
            if isSubmitting {
                EvidenceUploadProgressView(progress: progress)
            }
            if let errorMessage {
                RuntimeStatusNotice(source: errorMessage).appFont(.caption).foregroundStyle(palette.textSecondary)
                    .accessibilityIdentifier("submission.error")
            }
            if isSubmitting {
                Button("Cancel upload") { activeUpload?.cancel() }
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("submission.cancelUpload")
            }
            VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                Button(LocalizedStringKey(draft == nil ? "Submit with evidence" : "Retry evidence upload")) {
                    activeUpload = Task { await submit() }
                }
                .appFont(.body, weight: .semibold)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(palette.interactive, in: Theme.Shape.control)
                .foregroundStyle(palette.onInteractive)
                .disabled(!localReady || isSubmitting || content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || (draft == nil && evidence.isEmpty))
                .opacity(!localReady || isSubmitting || content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || (draft == nil && evidence.isEmpty) ? 0.45 : 1)
                .accessibilityIdentifier("submission.submit")
                Text("e3.consent").appFont(.caption).foregroundStyle(palette.textSecondary)
                if draft != nil && !isSubmitting {
                    Button("Delete draft") { Task { await deleteDraft() } }
                        .frame(minHeight: 44)
                        .foregroundStyle(palette.textSecondary)
                        .accessibilityIdentifier("submission.deleteDraft")
                }
            }
        }
        .foregroundStyle(palette.textPrimary)
        .tint(palette.interactive)
        .padding(Theme.Spacing.lg)
    }

    private func processingStatus(_ draft: EvidenceDraftView) -> some View {
        EvidenceProcessingStatusView(status: draft.status,
            retryItems: draft.items.filter { $0.state == "failed" && $0.retryable == true }.map(\.itemId),
            errorMessage: errorMessage,
            onRetry: { itemId in Task { await retryProcessing(itemId, submissionId: draft.submissionId) } },
            onWithdraw: { Task { await deleteDraft() } }, citations: draft.citations ?? [],
            appeal: draft.appeal,
            onAppeal: { reason in Task { await requestAppeal(reason, submissionId: draft.submissionId) } },
            canWithdrawApproved: correction != nil
        )
    }

    private func requestAppeal(_ reason: String, submissionId: String) async {
        do {
            let _: EvidenceSubmitResult = try await environment.convex.mutation("evidenceCases:requestAppeal", with: ["submissionId": submissionId as ConvexEncodable?, "reason": reason as ConvexEncodable?])
            draft = try await fetchDraft(submissionId)
            errorMessage = nil
        } catch { errorMessage = "e4.appeal_error" }
    }

    private func observeProcessing(_ submissionId: String, owner: String) async {
        let stream = environment.convex.subscribe(
            to: "evidence:getOwnEvidenceDraft",
            with: ["submissionId": submissionId as ConvexEncodable?],
            yielding: EvidenceDraftView.self
        )
        do {
            for try await remote in stream.values {
                guard !Task.isCancelled, ownerLanguageKey == owner else { return }
                draft = remote
                if remote.status != "draft" {
                    for choice in evidence { if let file = choice.fileURL { try? FileManager.default.removeItem(at: file) } }
                    evidence = []
                    content = remote.proposedContent
                    urlText = ""
                    persistLocal()
                }
            }
        } catch {
            if !Task.isCancelled && ownerLanguageKey == owner { errorMessage = "Evidence status is unavailable. Try again when connected." }
        }
    }

    private func retryProcessing(_ itemId: String, submissionId: String) async {
        do {
            let _: Bool = try await environment.convex.mutation("evidenceProcessing:retryOwnEvidenceProcessing", with: [
                "submissionId": submissionId as ConvexEncodable?, "itemId": itemId as ConvexEncodable?
            ])
            errorMessage = nil
        } catch {
            errorMessage = "Evidence could not be retried right now."
        }
    }

    private var submissionLanguage: String { correction?.passage.locale ?? model.language }
    private var ownerLanguageKey: String { "\(Clerk.shared.user?.id ?? "guest").\(submissionLanguage)" }
    private var localKey: String {
        let prefix = "evidence.draft.\(ownerLanguageKey).\(hadith.internalId)"
        guard let correction else { return prefix }
        return "\(prefix).\(correction.passage.contentVersion).\(correction.revisionId)"
    }

    private var targetArguments: [String: ConvexEncodable?] {
        EvidenceDraftRequest.target(hadithID: hadith.internalId, language: submissionLanguage, correction: correction)
    }

    private func addURL() {
        let raw = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard evidence.count < 3, let url = EvidenceClientPolicy.httpsURL(raw) else {
            errorMessage = "Enter an HTTPS source link without a username or password."
            return
        }
        evidence.append(EvidenceChoice(id: UUID().uuidString, kind: "url", label: url.host ?? raw, url: url, fileURL: nil, mime: nil, size: nil, sha256: nil))
        urlText = ""
        errorMessage = nil
    }

    private var pickerScope: EvidencePickerScope? {
        let key = localKey
        guard localReady, loadedDraftKey == key else { return nil }
        return EvidencePickerScope.current(
            session: currentLibrarySession(), draftOwner: Clerk.shared.user?.id, draft: key,
            draftKey: draftKey, generation: pickerGeneration, permitsGuestFixture: isSubmissionFixture
        )
    }

    private func pickFiles(replacing item: String? = nil) {
        guard let scope = pickerScope, picker.begin(scope, replacing: item) else { return }
        isPickingFile = true
    }

    private func receiveFiles(_ result: Result<[URL], Error>) {
        guard let request = picker.finish(current: pickerScope, hasSelection: true) else { return }
        let origin = request.scope
        let replacingItemKey = request.replacement
        do {
            let urls = try result.get()
            guard (replacingItemKey != nil && urls.count == 1) || (replacingItemKey == nil && evidence.count + urls.count <= 3) else { throw NSError(domain: "Evidence", code: 1, userInfo: [NSLocalizedDescriptionKey: "Choose no more than three evidence items."]) }
            let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appending(path: "EvidenceDrafts", directoryHint: .isDirectory)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            for url in urls {
                guard origin == pickerScope else { return }
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                let bytes = (try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.intValue ?? 0
                guard EvidenceClientPolicy.acceptsFileSize(bytes) else { throw NSError(domain: "Evidence", code: 2, userInfo: [NSLocalizedDescriptionKey: "Each file must be 10 MB or smaller."]) }
                let mime: String
                switch url.pathExtension.lowercased() {
                case "jpg", "jpeg": mime = "image/jpeg"
                case "png": mime = "image/png"
                case "webp": mime = "image/webp"
                case "pdf": mime = "application/pdf"
                default: throw NSError(domain: "Evidence", code: 3, userInfo: [NSLocalizedDescriptionKey: "Choose a JPEG, PNG, WebP, or PDF."])
                }
                let id = replacingItemKey ?? UUID().uuidString
                let oldCopy = evidence.first(where: { $0.id == id })?.fileURL
                let copy = directory.appending(path: "\(UUID().uuidString).\(url.pathExtension.lowercased())")
                let hash: String
                do {
                    try FileManager.default.copyItem(at: url, to: copy)
                    try FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUnlessOpen], ofItemAtPath: copy.path)
                    hash = SHA256.hash(data: try Data(contentsOf: copy)).map { String(format: "%02x", $0) }.joined()
                } catch {
                    try? FileManager.default.removeItem(at: copy)
                    throw error
                }
                guard origin == pickerScope else {
                    try? FileManager.default.removeItem(at: copy)
                    return
                }
                if let oldCopy { try? FileManager.default.removeItem(at: oldCopy) }
                evidence.removeAll { $0.id == id }
                evidence.append(EvidenceChoice(id: id, kind: "file", label: url.lastPathComponent, url: nil, fileURL: copy, mime: mime, size: bytes, sha256: hash))
            }
            errorMessage = nil
        } catch { if origin == pickerScope { errorMessage = error.localizedDescription } }
    }

    private func remove(_ item: EvidenceChoice) {
        if let file = item.fileURL { try? FileManager.default.removeItem(at: file) }
        evidence.removeAll { $0.id == item.id }
    }

    private func persistLocal() {
        guard !isSubmissionFixture else { return }
        guard model.canContribute, Clerk.shared.user != nil, localReady else { return }
        if draft == nil && content.isEmpty && evidence.isEmpty && urlText.isEmpty {
            UserDefaults.standard.removeObject(forKey: localKey)
            return
        }
        let local = LocalEvidenceDraft(
            submissionId: draft?.submissionId, draftKey: draftKey,
            proposedContent: content, urlInput: urlText, choices: evidence,
            legacySubmissionId: legacySubmissionId, createdAt: localCreatedAt
        )
        if let data = try? JSONEncoder().encode(local) {
            UserDefaults.standard.set(data, forKey: localKey)
        }
    }

    private func restoreDraft() async -> Bool {
        guard model.canContribute, Clerk.shared.user != nil else { return false }
        let restoredKey = localKey
        guard let data = UserDefaults.standard.data(forKey: restoredKey),
              let local = try? JSONDecoder().decode(LocalEvidenceDraft.self, from: data) else { return false }
        if local.submissionId == nil && Date().timeIntervalSince1970 * 1_000 - local.createdAt > 7 * 24 * 60 * 60 * 1_000 {
            for choice in local.choices { if let file = choice.fileURL { try? FileManager.default.removeItem(at: file) } }
            UserDefaults.standard.removeObject(forKey: restoredKey)
            return false
        }
        draftKey = local.draftKey
        localCreatedAt = local.createdAt
        content = local.proposedContent
        urlText = local.urlInput
        evidence = local.choices
        legacySubmissionId = local.legacySubmissionId
        guard let submissionId = local.submissionId else { return true }
        do {
            let stream = environment.convex.subscribe(to: "evidence:getOwnEvidenceDraft", with: ["submissionId": submissionId as ConvexEncodable?], yielding: EvidenceDraftView.self)
            guard let remote = try await stream.values.first(where: { _ in true }) else { return true }
            guard !Task.isCancelled, localKey == restoredKey else { return true }
            draft = remote
            content = remote.proposedContent
        } catch {
            guard !Task.isCancelled, localKey == restoredKey else { return true }
            errorMessage = "This draft could not be loaded. Retry after the connection returns."
        }
        return true
    }

    private func loadLegacyProposal() async {
        guard model.canContribute, Clerk.shared.user != nil else { return }
        let requestedKey = localKey
        let owned = environment.convex.subscribe(
            to: "evidence:getOwnEvidenceForTarget", with: targetArguments, yielding: EvidenceDraftView?.self
        )
        if let latest = try? await owned.values.first(where: { _ in true }), let latest {
            guard !Task.isCancelled, localKey == requestedKey else { return }
            draft = latest
            content = latest.proposedContent
            return
        }
        guard correction == nil else { return }
        let stream = environment.convex.subscribe(
            to: "evidence:getOwnLegacyProposal",
            with: ["hadithInternalId": hadith.internalId as ConvexEncodable?, "language": model.language as ConvexEncodable?],
            yielding: LegacyEvidenceProposal?.self
        )
        if let proposal = try? await stream.values.first(where: { _ in true }), let proposal {
            guard !Task.isCancelled, localKey == requestedKey else { return }
            legacySubmissionId = proposal.submissionId
            content = proposal.proposedContent
            persistLocal()
        }
    }

    private func fetchDraft(_ submissionId: String) async throws -> EvidenceDraftView {
        let stream = environment.convex.subscribe(
            to: "evidence:getOwnEvidenceDraft",
            with: ["submissionId": submissionId as ConvexEncodable?],
            yielding: EvidenceDraftView.self
        )
        guard let result = try await stream.values.first(where: { _ in true }) else {
            throw NSError(domain: "Evidence", code: 8, userInfo: [NSLocalizedDescriptionKey: "Draft status is unavailable. Retry when connected."])
        }
        return result
    }

    private func submit() async {
#if DEBUG
        if isSubmissionFixture {
            isSubmitting = true
            progress = 0.42
            errorMessage = nil
            do { try await Task.sleep(for: .seconds(2)) }
            catch { isSubmitting = false; return }
            isSubmitting = false
            if ProcessInfo.processInfo.environment["EVIDENCE_FIXTURE_RESULT"] == "failure" {
                errorMessage = "Evidence could not be retried right now."
            } else {
                draft = EvidenceDraftView(submissionId: "fixture", status: "awaiting_processing", proposedContent: content, items: [], citations: nil, appeal: nil)
            }
            return
        }
#endif
        let submissionOwner = ownerLanguageKey
        let submissionSubject = Clerk.shared.user?.id
        isSubmitting = true
        errorMessage = nil
        defer {
            if ownerLanguageKey == submissionOwner {
                isSubmitting = false
                activeUpload = nil
            }
        }
        do {
            let retrying = draft != nil
            let current: EvidenceDraftView
            if let draft {
                current = try await fetchDraft(draft.submissionId)
                try ensureCurrentOwner(submissionOwner)
                self.draft = current
                if ["awaiting_processing", "evidence_ready", "processing_failed", "infected", "under_review", "approved", "held", "rejected", "review_unavailable", "revoked"].contains(current.status) {
                    for choice in evidence { if let file = choice.fileURL { try? FileManager.default.removeItem(at: file) } }
                    evidence = []
                    persistLocal()
                    return
                }
                if current.status == "expired" { persistLocal(); return }
            }
            else {
                persistLocal()
                let descriptors: [ConvexEncodable?] = evidence.map { choice in
                    if choice.kind == "url" {
                        return ["kind": "url", "clientItemKey": choice.id, "url": choice.url?.absoluteString] as [String: ConvexEncodable?]
                    }
                    return ["kind": "file", "clientItemKey": choice.id, "declaredMime": choice.mime, "declaredSize": Double(choice.size ?? 0), "declaredSha256": choice.sha256, "displayName": choice.label] as [String: ConvexEncodable?]
                }
                let args = EvidenceDraftRequest.create(
                    target: targetArguments, proposedContent: content, draftKey: draftKey, items: descriptors,
                    expectedSubject: correction == nil ? nil : submissionSubject,
                    replacesTranslationId: existingTranslation?.translationId, legacySubmissionId: legacySubmissionId
                )
                current = try await environment.convex.mutation("evidence:createEvidenceDraft", with: args)
                try ensureCurrentOwner(submissionOwner)
                draft = current
                persistLocal()
            }
            for item in current.items where item.kind == "file" && item.state != "quarantined_unscanned" {
                try Task.checkCancellation()
                guard let choice = evidence.first(where: { $0.id == item.clientItemKey }), let file = choice.fileURL, FileManager.default.fileExists(atPath: file.path) else {
                    throw NSError(domain: "Evidence", code: 4, userInfo: [NSLocalizedDescriptionKey: "Select this file again to retry the upload."])
                }
                if retrying {
                    let bytes = (try FileManager.default.attributesOfItem(atPath: file.path)[.size] as? NSNumber)?.doubleValue ?? 0
                    let descriptor: [String: ConvexEncodable?] = ["kind": "file", "clientItemKey": item.clientItemKey, "declaredMime": choice.mime, "declaredSize": bytes, "declaredSha256": choice.sha256, "displayName": choice.label]
                    let _: Bool = try await environment.convex.mutation("evidence:replaceEvidenceSlot", with: ["submissionId": current.submissionId as ConvexEncodable?, "itemId": item.itemId as ConvexEncodable?, "descriptor": descriptor as ConvexEncodable?])
                    try ensureCurrentOwner(submissionOwner)
                }
                progress = 0
                try await upload(file: file, item: item, mime: choice.mime ?? item.declaredMime, submissionId: current.submissionId)
                try ensureCurrentOwner(submissionOwner)
            }
            let _: EvidenceSubmitResult = try await environment.convex.mutation(
                "evidence:finalizeEvidenceDraft", with: EvidenceDraftRequest.finalize(current.submissionId))
            try ensureCurrentOwner(submissionOwner)
            draft = try await fetchDraft(current.submissionId)
            try ensureCurrentOwner(submissionOwner)
            for choice in evidence { if let file = choice.fileURL { try? FileManager.default.removeItem(at: file) } }
            evidence = []
            persistLocal()
        } catch is CancellationError {
            if ownerLanguageKey == submissionOwner { errorMessage = "Upload paused. Retry when you are ready." }
        } catch {
            if ownerLanguageKey == submissionOwner { errorMessage = ReaderModels.errorMessage(of: error) }
        }
    }

    private func ensureCurrentOwner(_ owner: String) throws {
        try Task.checkCancellation()
        guard ownerLanguageKey == owner else { throw CancellationError() }
    }

    private func deleteDraft() async {
#if DEBUG
        if isSubmissionFixture {
            draft = nil
            evidence = []
            content = ""
            urlText = ""
            return
        }
#endif
        let deletingOwner = ownerLanguageKey
        guard let draft else {
            discardLocalDraft()
            return
        }
        do {
            let _: Bool = try await environment.convex.mutation("evidence:deleteEvidenceDraft", with: ["submissionId": draft.submissionId as ConvexEncodable?])
            try ensureCurrentOwner(deletingOwner)
            self.draft = nil
            discardLocalDraft()
            errorMessage = nil
        } catch is CancellationError {
            return
        } catch {
            if ownerLanguageKey == deletingOwner { errorMessage = ReaderModels.errorMessage(of: error) }
        }
    }

    private func discardLocalDraft() {
        for choice in evidence { if let file = choice.fileURL { try? FileManager.default.removeItem(at: file) } }
        evidence = []
        content = ""
        urlText = ""
        draftKey = UUID().uuidString
        localCreatedAt = Date().timeIntervalSince1970 * 1_000
        UserDefaults.standard.removeObject(forKey: localKey)
    }

    private func upload(file: URL, item: EvidenceDraftView.Item, mime: String?, submissionId: String) async throws {
        guard let token = try await Clerk.shared.auth.getToken() else { throw NSError(domain: "Evidence", code: 5, userInfo: [NSLocalizedDescriptionKey: "Sign in again to upload evidence."]) }
        guard var components = URLComponents(string: environment.config.convexURL), let host = components.host, host.hasSuffix(".convex.cloud") else { throw NSError(domain: "Evidence", code: 6, userInfo: [NSLocalizedDescriptionKey: "Upload endpoint is unavailable."]) }
        components.host = String(host.dropLast(".convex.cloud".count)) + ".convex.site"
        components.path = "/evidence/upload"
        guard let url = components.url else { throw NSError(domain: "Evidence", code: 6) }
        try await EvidenceUpload.send(
            file: file, to: url, token: token, mime: mime, submissionId: submissionId, itemId: item.itemId
        ) { value in
            Task { @MainActor in progress = value }
        }
    }
}
