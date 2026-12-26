#if DEBUG
import SwiftUI

struct ReaderChromeAccessibilityFixture: View {
    @Environment(\.readerPalette) private var palette
    @State private var callbacks = 0
    @State private var open = false
    @State private var bookmarked = false
    var body: some View {
        VStack {
            ReaderMenuStack(
                bookmarked: bookmarked, positionedReference: "Original %lld %@ اسم", palette: palette,
                readingLanguage: SupportedLanguages.language(for: "en").name,
                onContents: { callbacks += 1 }, onSaved: { callbacks += 1 }, onSettings: { callbacks += 1 },
                onBookmark: {
                    bookmarked.toggle()
                    callbacks += 1
                }, onSearch: { callbacks += 1 })
            ReaderBottomCircles(
                menuOpen: open, palette: palette, onClose: { callbacks += 1 },
                onMenu: {
                    open.toggle()
                    callbacks += 1
                })
        }.padding(24)
            .overlay(alignment: .topTrailing) {
                Text(String(callbacks)).font(.caption2).accessibilityIdentifier("chromeAudit.callbacks")
                    .allowsHitTesting(false)
            }
    }
}
#endif
