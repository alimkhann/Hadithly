#if DEBUG
import ClerkConvex
import ConvexMobile
import SwiftUI

@MainActor
struct ReaderOpeningFixture: View {
    @Environment(AppEnvironment.self) private var environment
    @State private var reader: ReaderModel?
    @State private var connected = false
    @State private var requests: [String] = []
    let failure: String

    var body: some View {
        Button("Open saved position") {
            connected = failure == "none"
            if connected {
                environment.preferences.setSeparateReaderTheme(true)
                environment.preferences.setReaderTheme(.dark)
            }
            requests = []
            let page = ReaderFixturePage.contents("57")
            let position = ReadingPosition(
                anchor: .init(provider: "sunnah_now", collectionSlug: "bukhari", providerHadithId: "57"),
                contentVersion: page.contentVersion!, volumeId: "1", pageKey: page.pageKey!, displayPageIndex: 3,
                rawPageOffset: 60, normalizedOffset: 0.4, layoutSignature: "ls1:fixture", updatedAt: 1)
            let model = ReaderModel(
                convex: ConvexClientWithAuth(
                    deploymentUrl: "https://example.invalid", authProvider: ClerkConvexAuthProvider()),
                collectionSlug: "bukhari", collectionName: "Bukhari", language: "en", isSignedIn: { false },
                openPosition: position, targetSource: .continueReading)
            model.outlineFetchForUITest = {
                requests.append("outline")
                if failure == "stall" {
                    try await Task.sleep(for: .seconds(6))
                    throw URLError(.timedOut)
                }
                if !connected && failure == "outline" { throw URLError(.notConnectedToInternet) }
                return CollectionOutlineResult(volumes: [.init(volumeId: "1", title: "Volume 1", hadithCount: 100)])
            }
            model.pageFetchForUITest = { index, volume, target in
                if let target { requests.append("\(volume):\(index):\(target)") }
                if !connected { throw URLError(.badServerResponse) }
                return ReaderFixturePage.contents(target ?? "1")
            }
            model.searchForUITest = { _ in
                [
                    EnglishSearchResult(
                        hadithId: "fixture-58", canonicalId: "sunnah_now:bukhari:58", collectionSlug: "bukhari",
                        providerHadithId: "58", referenceDisplay: "Bukhari 58",
                        snippet: "Show Mercy today. SHOW MERCY tomorrow.")
                ]
            }
            reader = model
            model.start()
        }
        .accessibilityIdentifier("opening.source")
        .fullScreenCover(isPresented: Binding(get: { reader != nil }, set: { if !$0 { reader = nil } })) {
            if let reader {
                ReaderView.fixture(model: reader)
                    .interactiveDismissDisabled()
                    .overlay(alignment: .bottomTrailing) {
                        VStack {
                            Text(requests.joined(separator: "|")).accessibilityIdentifier("opening.requests")
                            if let position = reader.restoredPosition {
                                Text(
                                    verbatim:
                                        "\(reader.pageIndex):\(position.anchor.providerHadithId):\(position.normalizedOffset)"
                                )
                                .accessibilityIdentifier("opening.position")
                            }
                            if !connected {
                                Button("Restore connection") { connected = true }
                                    .accessibilityIdentifier("opening.reconnect")
                            }
                        }.font(.caption2).padding(.bottom, 80)
                    }
            }
        }
    }
}
#endif
