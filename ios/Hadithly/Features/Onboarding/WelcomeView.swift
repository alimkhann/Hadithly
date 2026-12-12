import SwiftUI

struct WelcomeView: View {
    var showsBackground = true
    @Environment(\.readerPalette) private var palette
    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: Theme.Spacing.xl) {
                    Text("Hadithly").font(.title3.weight(.medium)).padding(.top, 36)
                    Text("la2.welcome").font(.largeTitle.bold()).multilineTextAlignment(.center).padding(
                        .horizontal, Theme.Spacing.xl)
                }
            }
        }
        .foregroundStyle(palette.textPrimary)
        .background { if showsBackground { EntryArtworkBackdrop() } }
    }
}
