import SwiftUI

struct QuietEmptyState: View {
    let title: String
    let message: String
    let symbol: String
    var artwork: EntryObject.Subject?
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.readerPalette) private var palette
    var body: some View {
        VStack(spacing: Theme.Spacing.md) {
            if let artwork, !size.isAccessibilitySize {
                EntryObject(subject: artwork, height: 108)
            } else {
                Image(systemName: symbol).font(.title)
                    .foregroundStyle(palette.textSecondary)
                    .padding(.bottom, Theme.Spacing.xs)
                    .accessibilityHidden(true)
            }
            Text(LocalizedStringKey(title)).appFont(.title3, weight: .semibold).multilineTextAlignment(.center)
                .foregroundStyle(palette.textPrimary)
            Text(LocalizedStringKey(message)).appFont(.subheadline).foregroundStyle(palette.textSecondary)
                .multilineTextAlignment(.center).lineSpacing(3)
        }
        .frame(maxWidth: 300).padding(Theme.Spacing.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
