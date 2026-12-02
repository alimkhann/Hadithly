import SwiftUI
import UIKit

struct ReaderArabicText: View {
    let text: String
    let size: Double
    let font: ArabicFont
    let color: Color
    var spacing = 0
    var margin = 0
    var justified = false
    var wordSpacing = 0
    @ScaledMetric(relativeTo: .body) private var textScale = 1.0

    var body: some View {
        Group {
            if justified {
                ReaderJustifiedText(
                    text: text, font: .arabic(font), size: size * textScale, bold: false,
                    lineSpacing: size * 0.75 * (1 + Double(spacing) / 100), tracking: 0, wordSpacing: wordSpacing,
                    color: color, rightToLeft: true)
            } else {
                readerWordSpacedText(text, tracking: 0, wordSpacing: wordSpacing)
            }
        }
        .font(Theme.arabic(size, font))
        .lineSpacing(size * 0.75 * (1 + Double(spacing) / 100))
        .multilineTextAlignment(.leading)
        .foregroundStyle(color)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, CGFloat(margin))
        .environment(\.layoutDirection, .rightToLeft)
        .accessibilityIdentifier("reader.arabic")
    }
}

func readerWordSpacedText(_ text: String, tracking: Int, wordSpacing: Int) -> Text {
    guard wordSpacing > 0 else { return Text(verbatim: text) }
    var result = AttributedString()
    var run = ""
    for character in text {
        if character == " " || character == "\u{00a0}" || character == "\u{202f}" {
            result.append(AttributedString(run))
            run = ""
            var space = AttributedString(String(character))
            space.kern = Double(tracking + wordSpacing) / 10
            result.append(space)
        } else {
            run.append(character)
        }
    }
    result.append(AttributedString(run))
    return Text(result)
}

enum ReaderJustifiedFont {
    case arabic(ArabicFont)
    case translation(TranslationFont)
}

private final class ReaderJustifiedLabel: UILabel {
    var alignsFinalLineRight = false

    override func drawText(in rect: CGRect) {
        guard alignsFinalLineRight, let attributedText else {
            super.drawText(in: rect)
            return
        }
        // UILabel leaves the last line of a justified RTL paragraph at the left edge.
        let storage = NSTextStorage(attributedString: attributedText)
        let layout = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(width: rect.width, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        container.maximumNumberOfLines = numberOfLines
        container.lineBreakMode = lineBreakMode
        storage.addLayoutManager(layout)
        layout.addTextContainer(container)
        let glyphs = layout.glyphRange(for: container)
        let source = attributedText.string as NSString
        layout.enumerateLineFragments(forGlyphRange: glyphs) { line, used, _, range, _ in
            let characters = layout.characterRange(forGlyphRange: range, actualGlyphRange: nil)
            let end = NSMaxRange(characters)
            let paragraphEnd =
                end == source.length
                || (end > 0
                    && Unicode.Scalar(source.character(at: end - 1)).map { CharacterSet.newlines.contains($0) } == true)
            let finalVisibleLine = NSMaxRange(range) == NSMaxRange(glyphs)
            let shift = paragraphEnd || finalVisibleLine ? max(0, line.maxX - used.maxX) : 0
            layout.drawGlyphs(forGlyphRange: range, at: CGPoint(x: rect.minX + shift, y: rect.minY))
        }
    }
}

struct ReaderJustifiedText: UIViewRepresentable {
    let text: String
    let font: ReaderJustifiedFont
    let size: CGFloat
    let bold: Bool
    let lineSpacing: CGFloat
    let tracking: Int
    let wordSpacing: Int
    let color: Color
    let rightToLeft: Bool
    var maxLines = 0

    func makeUIView(context: Context) -> UILabel {
        let label = ReaderJustifiedLabel()
        label.numberOfLines = 0
        return label
    }

    func updateUIView(_ label: UILabel, context: Context) {
        label.numberOfLines = maxLines
        label.semanticContentAttribute = rightToLeft ? .forceRightToLeft : .forceLeftToRight
        (label as? ReaderJustifiedLabel)?.alignsFinalLineRight = rightToLeft
        let face: UIFont
        switch font {
        case .translation(.system): face = .systemFont(ofSize: size)
        case .translation(.literata): face = UIFont(name: "Literata-Regular", size: size) ?? .systemFont(ofSize: size)
        case .translation(.notoSans): face = UIFont(name: "NotoSans-Regular", size: size) ?? .systemFont(ofSize: size)
        case .translation(.systemSerif):
            let system = UIFont.systemFont(ofSize: size)
            face = UIFont(descriptor: system.fontDescriptor.withDesign(.serif) ?? system.fontDescriptor, size: size)
        case .translation(.monospace): face = .monospacedSystemFont(ofSize: size, weight: .regular)
        case .arabic(.system): face = .systemFont(ofSize: size, weight: .medium)
        case .arabic(.amiri):
            face = UIFont(name: "Amiri-Regular", size: size) ?? .systemFont(ofSize: size, weight: .medium)
        case .arabic(.scheherazadeNew):
            face = UIFont(name: "ScheherazadeNew-Regular", size: size) ?? .systemFont(ofSize: size, weight: .medium)
        case .arabic(.notoNaskhArabic):
            face = UIFont(name: "NotoNaskhArabic-Regular", size: size) ?? .systemFont(ofSize: size, weight: .medium)
        }
        let selectedFont =
            bold
            ? UIFont(descriptor: face.fontDescriptor.withSymbolicTraits(.traitBold) ?? face.fontDescriptor, size: size)
            : face
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .justified
        paragraph.baseWritingDirection = rightToLeft ? .rightToLeft : .leftToRight
        paragraph.lineSpacing = lineSpacing
        let attributed = NSMutableAttributedString(
            string: text,
            attributes: [
                .font: selectedFont, .foregroundColor: UIColor(color), .paragraphStyle: paragraph,
            ])
        if tracking != 0 {
            attributed.addAttribute(
                .kern, value: CGFloat(tracking) / 10, range: NSRange(location: 0, length: attributed.length))
        }
        if wordSpacing > 0 {
            let source = text as NSString
            for index in 0..<source.length where [0x20, 0xa0, 0x202f].contains(Int(source.character(at: index))) {
                attributed.addAttribute(
                    .kern, value: CGFloat(tracking + wordSpacing) / 10, range: NSRange(location: index, length: 1))
            }
        }
        label.attributedText = attributed
        label.accessibilityLabel = text
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UILabel, context: Context) -> CGSize? {
        guard let width = proposal.width else { return nil }
        return uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
    }
}
