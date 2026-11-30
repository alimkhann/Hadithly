#if DEBUG
import ClerkConvex
import ConvexMobile
import SwiftUI

@MainActor
struct ReaderEntryJourneyFixture: View {
    @Namespace private var origin
    @State private var target: ReaderOpenTarget?
    @State private var collectionHasProgress = false

    private let hadith = HadithRef(
        hadithId: "fixture-57", collectionSlug: "bukhari", collectionName: "Bukhari", volumeId: "1", hadithNumber: "57",
        arabicText: "", englishText: "", referenceDisplay: "Bukhari 57"
    )

    private var progress: ProgressEntry {
        ProgressEntry(
            collectionSlug: hadith.collectionSlug, hadith: hadith,
            position: .legacy(
                collectionSlug: hadith.collectionSlug, providerHadithId: "57", volumeId: "1", updatedAt: 1),
            updatedAt: Date(timeIntervalSince1970: 1)
        )
    }

    var body: some View {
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
                .saved(hadith, origin: .saved("fixture-57"))
            }
            Button("Canonical link") {
                guard let url = URL(string: "https://hadithly.app/hadith/bukhari/19955"),
                    let link = CanonicalHadithLink.parse(url)
                else { return }
                target = .link(link)
            }
            .accessibilityIdentifier("reader.entry.link")
        }
        .readerEntryCover(item: $target, in: origin) { target in
            EntryDestination(target: target)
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
            let reader = ReaderModel(
                convex: ConvexClientWithAuth(
                    deploymentUrl: "https://example.invalid", authProvider: ClerkConvexAuthProvider()
                ),
                collectionSlug: target.slug, collectionName: target.name, language: "en", isSignedIn: { false },
                openVolumeId: target.volumeId, openHadithNumber: target.hadithNumber, openPosition: target.position,
                targetSource: target.source
            )
            reader.outlineFetchForUITest = {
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
            reader.pageFetchForUITest = { _, volume, number in
                if target.source == .canonicalLink {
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
