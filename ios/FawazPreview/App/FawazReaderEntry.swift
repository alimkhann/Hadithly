import SwiftUI

struct FawazReaderEntry: View {
    let target: ReaderOpenTarget
    @Environment(AppEnvironment.self) private var environment
    @Environment(FawazPreviewSession.self) private var preview
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.scenePhase) private var phase
    @State private var model: ReaderModel?
    @State private var failed = false

    var body: some View {
        Group {
            if let model {
                ReaderView.localPreview(model: model)
            } else if failed {
                ContentUnavailableView {
                    Label("Could not open the local collection", systemImage: "book.closed")
                } actions: {
                    Button("Close") { dismiss() }
                }
            } else {
                ProgressView("Opening the Fawaz collection…")
            }
        }
        .overlay {
            if phase != .active { Rectangle().fill(.background).ignoresSafeArea().accessibilityHidden(true) }
        }
        .task {
            guard let collection = preview.collection(for: target.slug),
                let arabic = collection.editions.first(where: { $0.id == preview.arabicSelections[collection.id] })
                    ?? collection.editions.first(where: \.isArabic)
            else {
                failed = true
                return
            }
            let preferences = environment.preferences
            let language = preferences.preferences.translationLocale
            do {
                let headings = collection.editions.first { $0.locale == language && !$0.isArabic }
                let outline = try await preview.store.outline(
                    collection: collection.id, arabic: arabic.id, headingEdition: headings?.id)
                let edition = FawazReaderEdition(
                    store: preview.store, collection: collection, arabic: arabic,
                    outline: outline, slug: target.slug)
                model = ReaderModel(
                    convex: environment.convex, collectionSlug: target.slug, collectionName: target.name,
                    language: language, isSignedIn: { false },
                    openVolumeId: target.volumeId, openHadithNumber: target.hadithNumber,
                    targetSource: target.source, currentPreferences: { preferences.preferences },
                    widthClass: width == .regular ? .regular : .compact, localContent: edition.content()
                )
            } catch {
                failed = true
            }
        }
    }
}

private struct FawazReaderEdition {
    let store: FawazStore
    let collection: FawazCollection
    let arabic: FawazEdition
    let outline: FawazOutline
    let slug: String
    private static let pageSize = 10

    @MainActor
    func content() -> LocalReaderContent {
        let books = outline.books.map { book in
            OutlineVolume(volumeId: String(book.id), title: bookTitle(book), hadithCount: book.passages.count)
        }
        let bookNumbers = Dictionary(uniqueKeysWithValues: outline.passages.map { ($0.id, String($0.book)) })
        return LocalReaderContent(
            outline: .init(volumes: books), pages: ReaderPageContentStore { try await page($0) },
            translationLocales: collection.editions.filter { !$0.isArabic }.map(\.locale),
            bookForReference: { bookNumbers[$0] },
            translations: translations, search: search
        )
    }

    private func bookTitle(_ book: FawazBook) -> String {
        if !book.heading.isEmpty { return book.heading }
        if !book.arabicHeading.isEmpty { return book.arabicHeading }
        return book.id == 0 ? "Introduction" : "Book \(book.id)"
    }

    private func page(_ request: ReaderPageContentStore.Request) async throws -> ReaderPageResult {
        guard let book = outline.books.first(where: { String($0.id) == request.volume }) else {
            throw FawazFileError.invalidFile
        }
        let pageIndex: Int
        if let target = request.target {
            guard let row = book.passages.firstIndex(where: { $0.id == target }) else {
                throw FawazFileError.invalidFile
            }
            pageIndex = row / Self.pageSize
        } else {
            pageIndex = request.index
        }
        let total = (book.passages.count + Self.pageSize - 1) / Self.pageSize
        guard (0..<total).contains(pageIndex) else { throw FawazFileError.invalidFile }
        let references = book.passages.dropFirst(pageIndex * Self.pageSize).prefix(Self.pageSize)
        let entries = try await store.entries(edition: arabic.id, references: references.map(\.id))
        let items = references.map { reference in
            let text = entries[reference.id]
            let provenance = [arabic.id, arabic.credit, text?.arabicNumber.map { "Arabic source number \($0)" }]
                .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
            let referenceLabel =
                "\(collection.title) · Fawaz #\(reference.id) · Book \(reference.book), passage \(reference.numberInBook)"
            return ReaderHadith(
                _id: passageID(reference.id), provider: "fawaz_private", canonicalId: passageID(reference.id),
                providerHadithId: reference.id, collectionSlug: slug, volumeId: request.volume, chapterId: nil,
                arabicText: populated(text?.text) ?? "", englishText: nil, narrator: nil,
                referenceDisplay: referenceLabel, collectionName: collection.title, chapterName: nil,
                authenticity: .init(
                    kind: "unverified", normalizedGrade: nil, claimScope: "unverified", sourceLabel: provenance,
                    sourceName: "Fawaz", sourceUrl: "", verificationMethod: "Private preview")
            )
        }
        return ReaderPageResult(
            items: items, page: pageIndex + 1, pageSize: Self.pageSize, totalPages: total,
            hasMore: pageIndex + 1 < total, contentVersion: "fawaz-private-v1", paginationVersion: 1,
            pageKey: "\(arabic.id):\(request.volume):\(pageIndex)"
        )
    }

    private func translations(_ hadiths: [ReaderHadith], _ locale: String) async -> [String: ReaderTranslation] {
        guard let edition = collection.editions.first(where: { $0.locale == locale && !$0.isArabic }),
            let entries = try? await store.entries(edition: edition.id, references: hadiths.map(\.providerHadithId))
        else { return [:] }
        var results: [String: ReaderTranslation] = [:]
        for hadith in hadiths {
            let entry = entries[hadith.providerHadithId]
            guard let text = populated(entry?.text) else { continue }
            let alternative = entry?.arabicNumber.flatMap {
                $0 == hadith.providerHadithId ? nil : "Arabic source number \($0)"
            }
            let credit = [edition.language, edition.credit, alternative].compactMap { $0 }
                .filter { !$0.isEmpty }.joined(separator: " · ")
            results[hadith.internalId] = ReaderTranslation(
                translationId: "\(edition.id):\(hadith.providerHadithId)", translation: text, confidence: nil,
                riskFlags: [], glossaryNotes: [], source: "fawaz_private", sourceLabel: credit,
                aiModel: nil, groundingUsed: false, citations: [], sourceReferenceUrl: nil, cached: true
            )
        }
        return results
    }

    private func search(_ query: String, _ limit: Int) -> [EnglishSearchResult] {
        let number = String(query.drop(while: { $0 == "#" }))
        guard !number.isEmpty else { return [] }
        return outline.passages.lazy.filter { $0.id.hasPrefix(number) }.prefix(limit).map { reference in
            EnglishSearchResult(
                hadithId: passageID(reference.id), canonicalId: passageID(reference.id), collectionSlug: slug,
                providerHadithId: reference.id, referenceDisplay: "Fawaz #\(reference.id)",
                snippet: "Book \(reference.book), passage \(reference.numberInBook)"
            )
        }
    }

    private func passageID(_ number: String) -> String { "local-fawaz:\(arabic.id):\(number)" }

    private func populated(_ text: String?) -> String? {
        guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return text
    }
}
