import ClerkKit
import SwiftUI

struct ReviewedReferenceLanding: Equatable {
    let manifestDigest: String
    let sourceAddress: [String: String]
    let canonicalID: String
}

struct ReaderOpenTarget: Identifiable, Equatable {
    let id = UUID()
    let slug: String
    let name: String
    var volumeId: String?
    var hadithNumber: String?
    var source: ReaderTargetSource = .collection
    var position: ReadingPosition?
    var entrySource: ReaderEntrySource?
    var reviewedLanding: ReviewedReferenceLanding?
    var installedTopicLanding: InstalledPublisherTopics.Landing?
    var guestPosition: GuestLayeredReadingPosition?
    var dailyTarget: DailyReaderTarget?
    var savedHadithId: String?
    var firstReadingAnchor: ReadingPositionAnchor?
    var savedReferenceProvider: String?
    var openingCoverGeometry: ReaderOpeningCoverGeometry?

    static func firstReading(_ reading: FirstReadingDocument) -> Self? {
        guard reading.provider == "sunnah_now",
            reading.canonicalId == "\(reading.provider):\(reading.collectionSlug):\(reading.providerHadithId)"
        else { return nil }
        return Self(
            slug: reading.collectionSlug, name: reading.collectionName,
            volumeId: reading.volumeId, hadithNumber: reading.providerHadithId,
            source: .canonicalLink, entrySource: .onboarding,
            firstReadingAnchor: .init(
                provider: reading.provider, collectionSlug: reading.collectionSlug,
                providerHadithId: reading.providerHadithId))
    }

    static func hasExactLibraryProgress(_ entry: ProgressEntry) -> Bool {
        guard let hadith = entry.hadith, let position = entry.position,
            hadith.collectionSlug == entry.collectionSlug, position.anchor.collectionSlug == entry.collectionSlug
        else { return false }
        return hadith.provider.map { $0 == position.anchor.provider } ?? true
    }

    static func collection(
        slug: String, name: String, progress: ProgressEntry?, origin: ReaderEntrySource,
        guestPosition: GuestLayeredReadingPosition? = nil
    ) -> Self {
        let exact = progress.flatMap {
            $0.collectionSlug == slug && hasExactLibraryProgress($0) ? $0 : nil
        }
        if let guestPosition, guestPosition.collection == slug,
            exact == nil || guestPosition.updatedAt > (exact?.updatedAt.millisecondsSinceEpoch ?? 0)
        {
            return resumeGuest(guestPosition, entrySource: origin)
        }
        guard let exact, let hadith = exact.hadith else {
            return Self(slug: slug, name: name, entrySource: origin)
        }
        return resume(exact, hadith: hadith, name: name, entrySource: origin)
    }

    static func resume(
        _ progress: ProgressEntry, hadith: HadithRef, name: String? = nil, entrySource: ReaderEntrySource? = nil
    ) -> Self {
        Self(
            slug: progress.collectionSlug,
            name: name ?? hadith.collectionName,
            volumeId: progress.position?.volumeId ?? hadith.volumeId,
            hadithNumber: progress.position?.anchor.providerHadithId ?? hadith.hadithNumber,
            source: .continueReading,
            position: progress.position,
            entrySource: entrySource
        )
    }

    static func resumeGuest(
        _ position: GuestLayeredReadingPosition, entrySource: ReaderEntrySource? = nil
    ) -> Self {
        Self(
            slug: position.collection, name: position.collectionName, volumeId: position.volumeID,
            source: .continueReading, entrySource: entrySource, guestPosition: position)
    }

    static func saved(_ hadith: HadithRef, origin: ReaderEntrySource?) -> Self {
        Self(
            slug: hadith.collectionSlug, name: hadith.collectionName, volumeId: hadith.volumeId,
            hadithNumber: hadith.hadithNumber, source: .saved, entrySource: origin,
            savedHadithId: hadith.hadithId, savedReferenceProvider: hadith.provider
        )
    }

    static func link(_ link: CanonicalHadithLink) -> Self {
        Self(
            slug: link.collectionSlug, name: link.collectionName,
            hadithNumber: link.providerHadithId, source: link.readerSource, dailyTarget: link.dailyTarget
        )
    }
}

extension DailyReaderTarget {
    var verifiedSourceAnchor: ReadingPositionAnchor? {
        guard reference.kind == "provider",
            canonicalId == "\(reference.provider):\(reference.collectionSlug):\(reference.providerHadithId)"
        else { return nil }
        return .init(
            provider: reference.provider, collectionSlug: reference.collectionSlug,
            providerHadithId: reference.providerHadithId)
    }

    func matches(_ hadith: ReaderHadith) -> Bool {
        reference.kind == "provider" && reference.provider == hadith.provider
            && reference.collectionSlug == hadith.collectionSlug
            && reference.providerHadithId == hadith.providerHadithId
            && canonicalId == hadith.canonicalId
    }
}

@MainActor
enum GuestReaderEntry {
    static func positions(in environment: AppEnvironment) -> [GuestLayeredReadingPosition] {
        let store = environment.offline
        let preferences = environment.preferences.preferences
        guard store.permitsLocalLayeredDiscovery, Clerk.shared.session == nil, currentLibrarySession() == nil
        else { return [] }
        return store.readableGuestLayeredPositions.filter { receipt in
            guard receipt.language == preferences.translationLocale,
                receipt.showsArabic == (preferences.arabicVisible || receipt.language == "ar"),
                (receipt.translation != nil) == (preferences.translationVisible && receipt.language != "ar")
            else { return false }
            let key = PublishedReadingProfile.key(
                reference: LibraryEditionGroup.workID(for: receipt.collection), subject: nil)
            let profile = PublishedReadingProfile.restored(key: key, referenceEdition: receipt.collection)
            return profile.acceptsGuestPosition(receipt)
        }
    }

    static func position(in environment: AppEnvironment, collection: String? = nil) -> GuestLayeredReadingPosition? {
        positions(in: environment).first { collection == nil || $0.collection == collection }
    }
}

private struct OpenSavedReader: EnvironmentKey {
    static let defaultValue: ((HadithRef) -> Void)? = nil
}

private struct ChangeReferenceEdition: EnvironmentKey {
    static let defaultValue: ((LibraryEditionGroup.Edition, ReviewedReferenceLanding?) -> Void)? = nil
}
extension EnvironmentValues {
    var openSavedReader: ((HadithRef) -> Void)? {
        get { self[OpenSavedReader.self] }
        set { self[OpenSavedReader.self] = newValue }
    }

    var changeReaderReference: ((LibraryEditionGroup.Edition, ReviewedReferenceLanding?) -> Void)? {
        get { self[ChangeReferenceEdition.self] }
        set { self[ChangeReferenceEdition.self] = newValue }
    }
}

enum ReaderEntrySource: Hashable {
    case todayCollection(String)
    case homeRecommendation(String, slot: Int)
    case libraryCollection(String)
    case daily
    case continueReading(String)
    case saved(String)
    case onboarding
}

struct ReaderOpeningCoverGeometry: Equatable {
    let size: CGSize
    let boardOnly: Bool

    init?(source: ReaderEntrySource, size: CGSize, boardOnly measuredBoard: Bool? = nil) {
        let defaultBoard: Bool
        switch source {
        case .libraryCollection: defaultBoard = true
        case .todayCollection, .homeRecommendation, .continueReading: defaultBoard = false
        case .daily, .saved, .onboarding: return nil
        }
        guard size.width.isFinite, size.height.isFinite, size.width > 0, size.height > 0,
            measuredBoard != nil || (0.5...0.85).contains(size.width / size.height)
        else { return nil }
        self.boardOnly = measuredBoard ?? defaultBoard
        self.size = size
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.size.width == rhs.size.width && lhs.size.height == rhs.size.height && lhs.boardOnly == rhs.boardOnly
    }

    func fittedSize(in viewport: CGSize) -> CGSize {
        let width = max(0, viewport.width - 2 * Theme.Spacing.xl)
        let height = max(0, viewport.height - 2 * Theme.Spacing.xl)
        let scale = min(1, width / size.width, height / size.height)
        return CGSize(width: size.width * scale, height: size.height * scale)
    }

    func width(in viewport: CGSize) -> CGFloat { fittedSize(in: viewport).width }
}

private struct ReaderEntryCoverSizes: PreferenceKey {
    static let defaultValue: [ReaderEntrySource: ReaderOpeningCoverGeometry] = [:]
    static func reduce(
        value: inout [ReaderEntrySource: ReaderOpeningCoverGeometry],
        nextValue: () -> [ReaderEntrySource: ReaderOpeningCoverGeometry]
    ) {
        value.merge(nextValue(), uniquingKeysWith: { _, updated in updated })
    }
}

private struct ReaderOpeningCoverGeometryKey: EnvironmentKey {
    static let defaultValue: ReaderOpeningCoverGeometry? = nil
}

extension EnvironmentValues {
    var readerOpeningCoverGeometry: ReaderOpeningCoverGeometry? {
        get { self[ReaderOpeningCoverGeometryKey.self] }
        set { self[ReaderOpeningCoverGeometryKey.self] = newValue }
    }
}

struct ReaderEntryPresentation {
    struct LibraryTopics {
        let epoch: UUID
        let open: (ReaderOpenTarget, UUID) -> Void
    }

    let namespace: Namespace.ID
    let open: (ReaderOpenTarget) -> Void
    var libraryTopics: LibraryTopics? = nil
}

extension View {
    @ViewBuilder
    func readerEntrySource(
        _ source: ReaderEntrySource, in namespace: Namespace.ID?,
        measureCover: Bool = true, renderedScale: ((GeometryProxy) -> CGFloat)? = nil
    ) -> some View {
        let measured = background {
            GeometryReader { geometry in
                let scale = renderedScale?(geometry) ?? 1
                let size = CGSize(width: geometry.size.width * scale, height: geometry.size.height * scale)
                Color.clear.preference(
                    key: ReaderEntryCoverSizes.self,
                    value: measureCover
                        ? (ReaderOpeningCoverGeometry(source: source, size: size).map { [source: $0] } ?? [:])
                        : [:])
            }
        }
        if #available(iOS 18, *), let namespace {
            measured.matchedTransitionSource(id: source, in: namespace)
        } else {
            measured
        }
    }

    func readerEntryCover(item: Binding<ReaderOpenTarget?>, in namespace: Namespace.ID? = nil) -> some View {
        readerEntryCover(item: item, in: namespace) { target in
            ReaderView(
                collectionSlug: target.slug, collectionName: target.name,
                openVolumeId: target.volumeId, openHadithNumber: target.hadithNumber,
                openPosition: target.position, targetSource: target.source, reviewedLanding: target.reviewedLanding,
                installedTopicLanding: target.installedTopicLanding,
                guestPosition: target.guestPosition, dailyTarget: target.dailyTarget,
                savedHadithId: target.savedHadithId, firstReadingAnchor: target.firstReadingAnchor,
                savedReferenceProvider: target.savedReferenceProvider
            )
        }
    }

    func readerEntryCover<Destination: View>(
        item: Binding<ReaderOpenTarget?>,
        in namespace: Namespace.ID? = nil,
        @ViewBuilder destination: @escaping (ReaderOpenTarget) -> Destination
    ) -> some View {
        modifier(ReaderEntryCover(item: item, namespace: namespace, reader: destination))
    }
}

#if DEBUG
struct ReaderEntryPreview<Content: View>: View {
    @Namespace private var namespace
    @State private var target: ReaderOpenTarget?
    @ViewBuilder let content: (ReaderEntryPresentation) -> Content

    var body: some View {
        content(ReaderEntryPresentation(namespace: namespace, open: { target = $0 }))
            .readerEntryCover(item: $target, in: namespace)
    }
}
#endif

private struct ReaderEntryCover<Destination: View>: ViewModifier {
    @Binding var item: ReaderOpenTarget?
    let namespace: Namespace.ID?
    let reader: (ReaderOpenTarget) -> Destination
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var retainedTarget: ReaderOpenTarget?
    @State private var sourceSizes: [ReaderEntrySource: ReaderOpeningCoverGeometry] = [:]
    @State private var retainedCoverGeometry: ReaderOpeningCoverGeometry?

    private var transitionTarget: Binding<ReaderOpenTarget?> {
        Binding(get: { item ?? retainedTarget }, set: { item = $0 })
    }

    private var isPresented: Binding<Bool> {
        Binding(
            get: { item != nil },
            set: { if !$0 { item = nil } })
    }

    func body(content: Content) -> some View {
        content.fullScreenCover(
            isPresented: isPresented,
            onDismiss: {
                if item == nil {
                    retainedTarget = nil
                    retainedCoverGeometry = nil
                }
            }
        ) {
            PresentedReader(item: transitionTarget, namespace: namespace, reduceMotion: reduceMotion, reader: reader)
                .environment(
                    \.readerOpeningCoverGeometry,
                    retainedCoverGeometry ?? item?.openingCoverGeometry
                        ?? (item?.entrySource.flatMap { sourceSizes[$0] })
                )
                .modifier(BetaFeedbackHost())
                .interactiveDismissDisabled()
        }
        .onPreferenceChange(ReaderEntryCoverSizes.self) { sourceSizes = $0 }
        .onChange(of: item, initial: true) { previous, target in
            if let target {
                if previous?.entrySource != target.entrySource || retainedCoverGeometry == nil {
                    retainedCoverGeometry =
                        target.openingCoverGeometry
                        ?? target.entrySource.flatMap { sourceSizes[$0] }
                }
                retainedTarget = target
            }
        }
        .transaction(value: item?.id) { transaction in
            if reduceMotion {
                transaction.disablesAnimations = true
            } else if #unavailable(iOS 27) {
                if #unavailable(iOS 18) {
                    transaction.disablesAnimations = true
                } else if (item ?? retainedTarget)?.entrySource == nil || namespace == nil {
                    transaction.disablesAnimations = true
                }
            }
        }
    }
}

private struct PresentedReader<Destination: View>: View {
    @Binding var item: ReaderOpenTarget?
    let namespace: Namespace.ID?
    let reduceMotion: Bool
    let reader: (ReaderOpenTarget) -> Destination

    var body: some View {
        if let target = item {
            destination(target).id(target.id)
                .environment(\.openSavedReader, { ref in item = .saved(ref, origin: nil) })
                .environment(
                    \.changeReaderReference,
                    { edition, landing in
                        item = .init(
                            slug: edition.slug, name: edition.name, entrySource: target.entrySource,
                            reviewedLanding: landing)
                    })
        }
    }

    @ViewBuilder
    private func destination(_ target: ReaderOpenTarget) -> some View {
        let reader = reader(target)
        if reduceMotion {
            reader
        } else if #available(iOS 18, *), let source = target.entrySource, let namespace {
            reader.navigationTransition(.zoom(sourceID: source, in: namespace))
        } else if #available(iOS 27, *) {
            reader.navigationTransition(.crossFade)
        } else {
            ReaderEntryFade(content: reader)
        }
    }
}

private struct ReaderEntryFade<Content: View>: View {
    let content: Content
    @State private var appeared = false

    var body: some View {
        content
            .opacity(appeared ? 1 : 0)
            .onAppear {
                withAnimation(.easeOut(duration: 0.15)) { appeared = true }
            }
    }
}
