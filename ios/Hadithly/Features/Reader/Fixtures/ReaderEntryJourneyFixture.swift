#if DEBUG
import ClerkConvex
import ConvexMobile
import SwiftUI

@MainActor
struct ReaderEntryJourneyFixture: View {
    @Namespace private var origin
    @State private var target: ReaderOpenTarget?
    @State private var openedLaunchShare = false
    @State private var collectionHasProgress = false

    private let hadith = HadithRef(
        hadithId: "fixture-57", collectionSlug: "bukhari", collectionName: "Bukhari", volumeId: "1", hadithNumber: "57",
        arabicText: "", englishText: "", referenceDisplay: "Bukhari 57", provider: "sunnah_now"
    )

    private var progress: ProgressEntry {
        ProgressEntry(
            collectionSlug: hadith.collectionSlug, hadith: hadith,
            position: .legacy(
                collectionSlug: hadith.collectionSlug, providerHadithId: "57", volumeId: "1", updatedAt: 1),
            updatedAt: Date(timeIntervalSince1970: 1)
        )
    }

    private func openShare(_ url: URL?) {
        let router = LinkRouter()
        guard let url, router.handle(url), let link = router.consumePending() else { return }
        target = .link(link)
    }

    var body: some View {
        Group {
            if ProcessInfo.processInfo.arguments.contains("-OpenFirstReading") {
                FirstReadingContent(
                    phase: FirstReadingFixtureView.load("starter-ru"), onRetry: {},
                    onChooseLanguage: {}, onOpen: { target = .firstReading($0) })
            } else {
                routes
            }
        }
        .readerEntryCover(item: $target, in: origin) { target in
            EntryDestination(target: target)
        }
    }

    private var routes: some View {
        VStack(spacing: 20) {
            source("Collection", "collection", .libraryCollection("bukhari")) {
                .collection(
                    slug: "bukhari", name: "Bukhari", progress: collectionHasProgress ? progress : nil,
                    origin: .libraryCollection("bukhari"))
            }
            Button("Set collection progress") { collectionHasProgress = true }
                .accessibilityIdentifier("reader.entry.seed")
            source("Continue reading", "continue", .continueReading("bukhari")) {
                .resume(progress, hadith: hadith, entrySource: .continueReading("bukhari"))
            }
            source("Saved hadith", "saved", .saved("fixture-57")) {
                var reference = hadith
                if ProcessInfo.processInfo.arguments.contains("-RejectSavedProviderOnce") {
                    reference.provider = "sunnah_com"
                }
                return .saved(reference, origin: .saved("fixture-57"))
            }
            Button("Shared passage") {
                let row = HadithRef(
                    hadithId: "saved", collectionSlug: "bukhari", collectionName: "Bukhari", volumeId: "3",
                    hadithNumber: "713", arabicText: "", englishText: nil, referenceDisplay: "713",
                    provider: "local_dump")
                openShare(ReaderShare.canonicalURL(for: row))
            }
            .accessibilityIdentifier("reader.entry.shared")
            Button("Canonical link") {
                guard let url = URL(string: "https://hadithly.app/hadith/bukhari/19955"),
                    let link = CanonicalHadithLink.parse(url)
                else { return }
                target = .link(link)
            }
            .accessibilityIdentifier("reader.entry.link")
            source("Daily card", "daily", .daily) {
                let exact = DailyReaderTarget.legacy(collectionSlug: "bukhari", providerHadithId: "57")
                return ReaderOpenTarget(
                    slug: "bukhari", name: "Bukhari", volumeId: "1", hadithNumber: "57",
                    source: .today, entrySource: .daily, dailyTarget: exact)
            }
            Button("Daily widget") {
                let exact = DailyReaderTarget.legacy(collectionSlug: "bukhari", providerHadithId: "57")
                let router = LinkRouter()
                guard let url = exact.widgetURL, router.handle(url), let link = router.consumePending() else { return }
                target = .link(link)
            }
            .accessibilityIdentifier("reader.entry.dailyWidget")
            Button("Daily push, mismatched row") {
                let router = LinkRouter()
                guard
                    router.handleNotification([
                        "collectionSlug": "bukhari", "providerHadithId": "57", "provider": "sunnah_now",
                        "canonicalId": "sunnah_now:bukhari:57", "locale": "kk",
                    ]), let link = router.consumePending()
                else { return }
                target = .link(link)
            }
            .accessibilityIdentifier("reader.entry.dailyPushWrongProvider")
        }
        .task {
            if !openedLaunchShare, ProcessInfo.processInfo.arguments.contains("-OpenSharedPassage") {
                openedLaunchShare = true
                let page = ReaderFixturePage.contents("713", volume: "3", provider: "sunnah_com")
                openShare(page.items.first.flatMap { ReaderShare.canonicalURL(for: $0) })
            }
        }
    }

    private func source(
        _ title: String, _ identifier: String, _ source: ReaderEntrySource,
        target makeTarget: @escaping () -> ReaderOpenTarget
    ) -> some View {
        Button(title) { target = makeTarget() }
            .readerEntrySource(source, in: origin)
            .accessibilityIdentifier("reader.entry." + identifier)
    }
}

@MainActor
private struct EntryDestination: View {
    let target: ReaderOpenTarget
    @State private var model: ReaderModel?

    var body: some View {
        Group {
            if let model {
                ReaderView.fixture(model: model)
            } else {
                Color.clear
            }
        }
        .task {
            guard model == nil else { return }
            let numericSections = ProcessInfo.processInfo.arguments.contains("-OpenNumericSection")
            let reader = ReaderModel(
                convex: ConvexClientWithAuth(
                    deploymentUrl: "https://example.invalid", authProvider: ClerkConvexAuthProvider()
                ),
                collectionSlug: target.slug, collectionName: target.name, language: "en", isSignedIn: { false },
                openVolumeId: numericSections ? "volume-4" : target.volumeId,
                openHadithNumber: target.hadithNumber, openPosition: target.position,
                targetSource: target.source
            )
            reader.numericSectionsForUITest = numericSections
            reader.outlineFetchForUITest = {
                if numericSections {
                    return CollectionOutlineResult(volumes: [
                        .init(volumeId: "volume-0", title: "Introduction", hadithCount: 1),
                        .init(
                            volumeId: "volume-4", title: "كتاب التجربة", hadithCount: 1,
                            chapters: [.init(title: "Fixture chapter", hadithCount: 1, firstProviderHadithId: "4")]),
                    ])
                }
                if target.firstReadingAnchor != nil {
                    return CollectionOutlineResult(
                        volumes: [.init(volumeId: "1", title: "Volume 1", hadithCount: 1)],
                        canonicalVolumeId: "1")
                }
                if target.source == .canonicalLink {
                    return CollectionOutlineResult(
                        volumes: [
                            .init(volumeId: "1", title: "Volume 1", hadithCount: 1),
                            .init(volumeId: "3", title: "Volume 3", hadithCount: 1),
                        ], canonicalVolumeId: "3")
                }
                return CollectionOutlineResult(
                    volumes: [.init(volumeId: "1", title: "Volume 1", hadithCount: 100)])
            }
            reader.dailyTarget = target.dailyTarget
            reader.firstReadingAnchor = target.firstReadingAnchor
            reader.savedHadithId = target.savedHadithId
            reader.savedReferenceProvider = target.savedReferenceProvider
            var firstReadingAttempts = 0
            var savedAttempts = 0
            reader.pageFetchForUITest = { _, volume, number in
                if numericSections {
                    return ReaderFixturePage.contents(volume == "volume-4" ? "4" : "1", volume: volume)
                }
                if target.firstReadingAnchor != nil {
                    firstReadingAttempts += 1
                    return ReaderFixturePage.contents(
                        number ?? "1", volume: volume,
                        provider: firstReadingAttempts == 1 ? "sunnah_com" : "sunnah_now")
                }
                if target.source == .saved, target.savedReferenceProvider == "sunnah_com",
                    ProcessInfo.processInfo.arguments.contains("-RejectSavedProviderOnce")
                {
                    savedAttempts += 1
                    return ReaderFixturePage.contents(
                        number ?? "57", volume: volume,
                        provider: savedAttempts == 1 ? "sunnah_now" : "sunnah_com")
                }
                if target.source == .notification {
                    return ReaderFixturePage.contents(number ?? "1", volume: volume, provider: "other_provider")
                }
                if target.source == .canonicalLink {
                    if number == "713" {
                        let provider =
                            target.dailyTarget?.reference.provider == "sunnah_com" ? "sunnah_com" : "sunnah_now"
                        return ReaderFixturePage.contents("713", volume: volume, provider: provider)
                    }
                    let label = volume == "3" && number == "19955" ? "19955" : "15"
                    return ReaderFixturePage.contents(label, volume: volume)
                }
                return ReaderFixturePage.contents(number ?? "1")
            }
            model = reader
            reader.start()
        }
    }
}
#endif
