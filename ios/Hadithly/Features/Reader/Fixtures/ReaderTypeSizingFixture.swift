#if DEBUG
import ClerkConvex
import ConvexMobile
import SwiftUI

@MainActor
struct ReaderTypeSizingFixture: View {
    @State private var preferences = ReaderPreferences()
    @State private var model: ReaderModel
    init() {
        let convex = ConvexClientWithAuth(
            deploymentUrl: "https://example.invalid", authProvider: ClerkConvexAuthProvider())
        let model = ReaderModel(
            convex: convex, collectionSlug: "bukhari", collectionName: "Controlled", language: "en",
            isSignedIn: { false })
        _model = State(initialValue: model)
    }
    var body: some View {
        VStack {
            ReaderVolumeHeaderView(
                volume: OutlineVolume(volumeId: "1", title: "Fixture volume", hadithCount: 1),
                palette: .dark, volumeNumber: 1, typeScale: preferences.headingTypeScale)
            ReaderVolumeCornerLabel(text: "Fixture volume", palette: .dark, typeScale: preferences.headingTypeScale)
            ReaderChapterHeader(
                title: "Fixture chapter", arabicTitle: nil, arabicVisible: false, palette: .dark,
                typeScale: preferences.headingTypeScale)
            HadithBlock(
                model: model, hadith: ReaderFixturePage.contents("57", narrator: "Narrated by the fixture").items[0],
                translationState: nil, language: "en", arabicFontSize: 26, preferences: preferences,
                palette: .dark, onRetry: {}, onShowPaywall: {})
            HStack {
                Button("14") { preferences.translationFontSize = 14 }.accessibilityIdentifier("a5.type.small")
                Button("22") { preferences.translationFontSize = 22 }.accessibilityIdentifier("a5.type.large")
                Text(String(preferences.translationFontSize)).accessibilityIdentifier("a5.type.value")
            }
        }.padding(22).background(Color.black)
            .onAppear {
                preferences.arabicVisible = false
                preferences.translationFontSize = 14
            }
    }
}
#endif
