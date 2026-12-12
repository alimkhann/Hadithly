#if DEBUG
import ClerkConvex
import ConvexMobile
import SwiftUI

struct ReaderContentsSheetFixture: View {
    @Environment(\.readerPalette) private var palette
    @Environment(\.locale) private var locale
    @Environment(\.layoutDirection) private var layoutDirection
    @State private var model: ReaderModel
    @State private var showSheet = true

    init() {
        let provider = ClerkConvexAuthProvider()
        let convex = ConvexClientWithAuth(
            deploymentUrl: "https://example.invalid",
            authProvider: provider
        )
        let seeded = ReaderModel(
            convex: convex,
            collectionSlug: "bukhari",
            collectionName: "Sahih al-Bukhari",
            language: "en",
            isSignedIn: { false }
        )
        seeded.seedForUITest(volumes: Self.volumes, selectedVolumeId: "1")
        _model = State(initialValue: seeded)
    }

    static var volumes: [OutlineVolume] {
        let sparse = ProcessInfo.processInfo.environment["R5_SPARSE_VOLUMES"] == "1"
        let mixed = ProcessInfo.processInfo.environment["R5_MIXED_LABELS"] == "1"
        return [
            OutlineVolume(
                volumeId: "1",
                title: "Volume 1",
                firstChapterTitle: mixed
                    ? "Revelation الوحي (57) and the beginning of the message in a long volume title"
                    : "Revelation",
                hadithCount: 7,
                chapters: [
                    OutlineChapter(
                        chapterId: "1",
                        title: mixed
                            ? "The first revelation (57) بدء الوحي and the opening chapter of the collection"
                            : "Revelation",
                        arabicTitle: mixed ? "كتاب بدء الوحي (Bukhari 57) وكيف بدأ نزول الوحي" : "كتاب بدء الوحي",
                        hadithCount: 5,
                        firstProviderHadithId: "1"
                    ),
                    OutlineChapter(
                        chapterId: "2",
                        title: "Belief",
                        hadithCount: 2,
                        firstProviderHadithId: "6"
                    ),
                ]
            ),
            OutlineVolume(
                volumeId: sparse ? "3" : "2",
                title: sparse ? "Volume 3" : "Volume 2",
                firstChapterTitle: sparse ? "Prayer" : nil,
                hadithCount: 51
            ),
        ] + (sparse ? [OutlineVolume(volumeId: "7", title: "Volume 7", hadithCount: 12)] : [])
    }

    var body: some View {
        ZStack {
            palette.background.ignoresSafeArea()
            if showSheet {
                Text("Sheet open")
                    .foregroundStyle(palette.textSecondary)
                    .accessibilityIdentifier("r5.sheetOpen")
            } else {
                Text("Sheet dismissed")
                    .foregroundStyle(palette.textSecondary)
                    .accessibilityIdentifier("r5.dismissed")
            }
        }
        .environment(\.readerPalette, palette)
        .environment(\.readerTheme, ReaderTheme.dark)
        .sheet(isPresented: $showSheet) {
            let arabicOnly = ProcessInfo.processInfo.environment["R5_ARABIC_ONLY"] == "1"
            let testLocale = ProcessInfo.processInfo.environment["R5_LOCALE"].map { Locale(identifier: $0) }
            CollectionOutlineSheet(model: model, arabicVisible: true, translationVisible: !arabicOnly)
                .presentationBackground { ReaderSheetMaterial().environment(\.readerPalette, palette) }
                .environment(\.locale, testLocale ?? (arabicOnly ? Locale(identifier: "ar") : locale))
                .environment(
                    \.layoutDirection,
                    testLocale.map { LocaleFallback.isRTL($0.identifier) ? LayoutDirection.rightToLeft : .leftToRight }
                        ?? (arabicOnly ? .rightToLeft : layoutDirection))
        }
    }
}
#endif
