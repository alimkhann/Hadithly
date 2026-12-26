import CoreText
import SwiftUI
import UIKit

private func onboardingGoalDuration(_ minutes: Int, locale: Locale) -> String {
    Duration.seconds(Int64(min(1440, max(1, minutes))) * 60)
        .formatted(
            .units(allowed: [.hours, .minutes], width: .narrow, zeroValueUnits: .hide)
                .locale(locale))
}

struct OnboardingMinuteGoalInput: View {
    @Binding var minutes: Int
    @Binding var keyboardActive: Bool
    @Environment(\.locale) private var locale
    @Environment(\.readerPalette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var editing: Bool
    @State private var draft = ""

    init(minutes: Binding<Int>, keyboardActive: Binding<Bool> = .constant(false)) {
        _minutes = minutes
        _keyboardActive = keyboardActive
    }

    private var value: Int { min(1440, max(1, minutes)) }

    var body: some View {
        VStack(spacing: Theme.Spacing.lg) {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text("Minutes per day")
                    .appFont(.headline)
                    .foregroundStyle(palette.textSecondary)
                HStack(spacing: Theme.Spacing.sm) {
                    ZStack(alignment: .leading) {
                        TextField("Minutes per day", text: $draft)
                            .keyboardType(.numberPad)
                            .focused($editing)
                            .appFont(.largeTitle, scaledSize: 48, weight: .semibold)
                            .monospacedDigit()
                            .foregroundStyle(palette.textPrimary)
                            .opacity(editing ? 1 : 0)
                            .accessibilityHidden(!editing)
                            .accessibilityIdentifier("onboarding.dailyMinutes.field")
                        if !editing {
                            Button {
                                beginEditing()
                            } label: {
                                Text(onboardingGoalDuration(value, locale: locale))
                                    .appFont(.largeTitle, scaledSize: 48, weight: .semibold)
                                    .monospacedDigit()
                                    .foregroundStyle(palette.textPrimary)
                                    .minimumScaleFactor(0.55)
                                    .lineLimit(1)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Minutes per day")
                            .accessibilityValue(onboardingGoalDuration(value, locale: locale))
                            .accessibilityIdentifier("onboarding.dailyMinutes")
                        }
                    }
                    Button {
                        if editing { editing = false } else { beginEditing() }
                    } label: {
                        Image(systemName: editing ? "checkmark" : "pencil")
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(palette.textPrimary)
                            .frame(width: 44, height: 44)
                            .readerControlSurface(in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(editing ? Text("Done") : Text("Minutes per day"))
                    .accessibilityHidden(!editing)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            LazyVGrid(
                columns: Array(
                    repeating: GridItem(.flexible(), spacing: Theme.Spacing.sm),
                    count: typeSize.isAccessibilitySize ? 2 : 4), spacing: Theme.Spacing.sm
            ) {
                ForEach([5, 10, 15, 20], id: \.self) { candidate in
                    Button {
                        editing = false
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                            minutes = candidate
                        }
                    } label: {
                        Text(candidate, format: .number)
                            .appFont(.headline)
                            .foregroundStyle(value == candidate ? .black : palette.textPrimary)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .modifier(OnboardingGoalGlass(shape: Capsule(), selected: value == candidate))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(candidate == value ? [.isSelected] : [])
                    .accessibilityIdentifier("onboarding.dailyGoal.\(candidate)")
                }
            }
            .appSelectionFeedback(trigger: value) { _, _ in !editing }
        }
        .padding(Theme.Spacing.xl)
        .background { DashboardGlass() }
        .onChange(of: draft) { _, raw in
            guard editing else { return }
            // Whole numbers only; accept digits from decimal keyboards in other scripts.
            let digits = raw.compactMap { $0.wholeNumberValue }.filter { (0...9).contains($0) }
            let clean = digits.map(String.init).joined()
            // Avoid overflowing Int on pasted values; make the supported range explicit.
            let bounded = clean.count > 4 ? "1440" : clean
            if let proposed = Int(bounded), proposed > 0 {
                let clamped = min(proposed, 1440)
                if minutes != clamped { minutes = clamped }
                if proposed != clamped || raw != bounded { draft = String(clamped) }
            } else if raw != bounded {
                draft = bounded
            }
        }
        .onChange(of: editing) { _, nowEditing in
            keyboardActive = nowEditing
            if !nowEditing {
                if minutes != value { minutes = value }
                draft = String(value)
            }
        }
        .onChange(of: keyboardActive) { _, active in
            if !active, editing { editing = false }
        }
        .onDisappear {
            if keyboardActive { keyboardActive = false }
        }
    }

    private func beginEditing() {
        draft = String(value)
        keyboardActive = true
        editing = true
    }
}

private struct OnboardingIllustrationHeightKey: EnvironmentKey {
    static let defaultValue: CGFloat = 550
}

extension EnvironmentValues {
    var onboardingIllustrationHeight: CGFloat {
        get { self[OnboardingIllustrationHeightKey.self] }
        set { self[OnboardingIllustrationHeightKey.self] = newValue }
    }
}

enum PreviewHandsetMetrics {
    static let bodyWidth: CGFloat = 435
    static let bodyHeight: CGFloat = 908
    static let screenWidth: CGFloat = 402
    static let screenHeight: CGFloat = 874
}

struct NativePreviewHandset<Screen: View>: View {
    @ViewBuilder let screen: () -> Screen

    var body: some View {
        let bodyShape = RoundedRectangle(cornerRadius: 86, style: .continuous)
        let screenShape = RoundedRectangle(cornerRadius: 75, style: .continuous)
        return ZStack {
            hardwareButton(height: 32).position(x: 0, y: 175)
            hardwareButton(height: 61).position(x: 0, y: 250)
            hardwareButton(height: 61).position(x: 0, y: 329)
            hardwareButton(height: 99).position(x: PreviewHandsetMetrics.bodyWidth, y: 311)
            bodyShape
                .fill(
                    LinearGradient(
                        colors: [Color(white: 0.43), Color(white: 0.16), Color(white: 0.31), Color(white: 0.10)],
                        startPoint: .topLeading, endPoint: .bottomTrailing))
            bodyShape.strokeBorder(Color.white.opacity(0.37), lineWidth: 1.3)
            RoundedRectangle(cornerRadius: 81, style: .continuous)
                .fill(.black)
                .padding(5)
            screen()
                .frame(width: PreviewHandsetMetrics.screenWidth, height: PreviewHandsetMetrics.screenHeight)
                .clipShape(screenShape)
        }
        .frame(width: PreviewHandsetMetrics.bodyWidth, height: PreviewHandsetMetrics.bodyHeight)
        .shadow(color: .black.opacity(0.28), radius: 9, x: 0, y: 6)
        .allowsHitTesting(false)
    }

    private func hardwareButton(height: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 2)
            .fill(
                LinearGradient(
                    colors: [Color(white: 0.46), Color(white: 0.18), Color(white: 0.32)], startPoint: .leading,
                    endPoint: .trailing)
            )
            .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(.white.opacity(0.20), lineWidth: 0.75))
            .frame(width: 5, height: height)
    }
}

struct OnboardingNotificationPreview: View {
    let hadith: String?
    let minutes: Int
    var source: String? = nil
    var scene: ReaderPreset = .original
    @Environment(\.locale) private var locale
    @Environment(\.readerPalette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.onboardingIllustrationHeight) private var illustrationHeight
    #if DEBUG && (targetEnvironment(simulator) || HADITHLY_DEVICE_LIVE_PREVIEW)
    @Environment(\.welcomeLaunchCovered) private var launchCovered
    #else
    private let launchCovered = false
    #endif
    @State private var goalArrival: Date?
    @State private var dailyArrival: Date?
    private var goalArrived: Bool { goalArrival != nil }
    private var dailyArrived: Bool { dailyArrival != nil }

    private static let bodyWidth = PreviewHandsetMetrics.bodyWidth
    private static let bodyHeight = PreviewHandsetMetrics.bodyHeight
    private static let screenWidth = PreviewHandsetMetrics.screenWidth
    private static let screenHeight = PreviewHandsetMetrics.screenHeight

    private var scale: CGFloat {
        min(276 / Self.bodyWidth, max(185, illustrationHeight * Self.bodyWidth / Self.bodyHeight) / Self.bodyWidth)
    }

    private var passage: String? {
        guard let hadith, !hadith.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return hadith
    }

    private var duration: String { onboardingGoalDuration(minutes, locale: locale) }

    @ViewBuilder private func notificationAge(_ arrival: Date?) -> some View {
        if let arrival {
            TimelineView(.periodic(from: arrival, by: 60)) { context in
                Text(
                    verbatim: SavedRelativeTime.string(
                        since: arrival, now: context.date, locale: locale, unitsStyle: .abbreviated))
            }
        } else {
            Text(verbatim: SavedRelativeTime.string(since: .now, locale: locale, unitsStyle: .abbreviated))
        }
    }

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                    Text("Reading goal").appFont(.headline)
                    Text("Time to read").appFont(.body)
                    Text(duration).appFont(.body)
                    if let passage {
                        Divider()
                        Text("Daily hadith").appFont(.headline)
                        Text(verbatim: passage).appFont(.body)
                        if let source { Text(verbatim: source).appFont(.caption) }
                    }
                }
                .padding(Theme.Spacing.lg)
                .background { DashboardGlass() }
            } else {
                device
                    .scaleEffect(scale)
                    .frame(width: Self.bodyWidth * scale, height: Self.bodyHeight * scale)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Notification preview")
                    .accessibilityValue(
                        Text(
                            verbatim: [
                                String(localized: "Reading goal", locale: locale), duration,
                                passage ?? "", source ?? "",
                            ].filter { !$0.isEmpty }.joined(separator: ". ")))
            }
        }
        .frame(maxWidth: .infinity)
        .task(id: launchCovered) {
            guard !launchCovered else { return }
            if reduceMotion {
                if goalArrival == nil { goalArrival = .now }
                if passage != nil && dailyArrival == nil { dailyArrival = .now }
                return
            }
            if !goalArrived {
                do { try await Task.sleep(for: .milliseconds(1850)) } catch { return }
                goalArrival = .now
                notificationHaptic()
            }
            if passage != nil && !dailyArrived {
                do { try await Task.sleep(for: .milliseconds(3600)) } catch { return }
                withAnimation(.spring(response: 0.44, dampingFraction: 0.82)) { dailyArrival = .now }
                notificationHaptic()
            }
        }
    }

    private func notificationHaptic() {
        guard scenePhase == .active else { return }
        AppHaptics.notification(.success)
    }

    private var device: some View {
        NativePreviewHandset { lockScreen }
    }

    private var lockScreen: some View {
        ZStack(alignment: .top) {
            wallpaper
            LinearGradient(
                colors: [.black.opacity(0.13), .clear, .black.opacity(0.17)], startPoint: .top, endPoint: .bottom)
            Color.black
                .opacity(dailyArrived ? 0.23 : goalArrived ? 0.16 : 0)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.36), value: goalArrived)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.36), value: dailyArrived)
            HStack(spacing: 5) {
                Image(systemName: "cellularbars").font(.system(size: 14, weight: .semibold))
                Image(systemName: "wifi").font(.system(size: 15, weight: .semibold))
                Image(systemName: "battery.100percent").font(.system(size: 20, weight: .medium))
            }
            .foregroundStyle(.white)
            .position(x: 333, y: 31)
            Capsule()
                .fill(.black)
                .frame(width: 95, height: 36)
                .position(x: 201, y: 32)
            TimelineView(.everyMinute) { context in
                VStack(spacing: 0) {
                    Text(context.date, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(locale))
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.white)
                    glassClock(deviceClock(context.date))
                        .frame(width: 350, height: 103)
                }
            }
            .padding(.top, 82)
            notificationStack
                .position(x: Self.screenWidth / 2, y: 682)
            HStack {
                lockAction("flashlight.off.fill")
                Spacer()
                lockAction("camera.fill")
            }
            .padding(.horizontal, 47)
            .position(x: Self.screenWidth / 2, y: 798)
            Capsule().fill(.white)
                .frame(width: 143, height: 5)
                .position(x: Self.screenWidth / 2, y: 856)
        }
        .frame(width: Self.screenWidth, height: Self.screenHeight)
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder private func glassClock(_ value: String) -> some View {
        let glyphs = LockClockGlyphs(value: value)
        if #available(iOS 26.0, *) {
            glyphs.fill(.white.opacity(0.13))
                .glassEffect(.clear.tint(.white.opacity(0.12)), in: glyphs)
        } else {
            glyphs.fill(.white.opacity(0.74))
        }
    }

    private func deviceClock(_ date: Date) -> String {
        let systemLocale = Locale.autoupdatingCurrent
        let hourFormat = DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: systemLocale) ?? "H"
        let uses24Hour = hourFormat.contains("H") || hourFormat.contains("k")
        let formatter = DateFormatter()
        formatter.locale = systemLocale
        formatter.calendar = .autoupdatingCurrent
        formatter.timeZone = .autoupdatingCurrent
        formatter.dateFormat = uses24Hour ? "HH:mm" : "h:mm"
        return formatter.string(from: date)
    }

    private var wallpaper: some View {
        Image(scene.sceneAsset)
            .resizable()
            .scaledToFill()
            .frame(width: Self.screenWidth, height: Self.screenHeight)
            .scaleEffect(1.18, anchor: .center)
            .frame(width: Self.screenWidth, height: Self.screenHeight)
            .clipped()
    }

    private struct GoalArrival {
        var width = 0.15
        var height = 0.40
        var rise = 170.0
        var opacity = 0.0
    }

    @ViewBuilder
    private var arrivingGoal: some View {
        let card = notification(
            title: "Reading goal", body: String(localized: "Time to read", locale: locale) + "\n" + duration,
            stacked: false, arrival: goalArrival)
        if reduceMotion {
            card
        } else {
            card.keyframeAnimator(initialValue: GoalArrival(), trigger: goalArrived) { content, motion in
                content
                    .scaleEffect(x: motion.width, y: motion.height, anchor: .bottom)
                    .offset(y: motion.rise)
                    .opacity(motion.opacity)
            } keyframes: { _ in
                KeyframeTrack(\.width) {
                    CubicKeyframe(0.61, duration: 0.10)
                    CubicKeyframe(0.88, duration: 0.10)
                    CubicKeyframe(1.04, duration: 0.10)
                    CubicKeyframe(1.16, duration: 0.075)
                    CubicKeyframe(1.03, duration: 0.11)
                    CubicKeyframe(1.00, duration: 0.18)
                }
                KeyframeTrack(\.height) {
                    CubicKeyframe(0.97, duration: 0.10)
                    CubicKeyframe(1.08, duration: 0.10)
                    CubicKeyframe(1.00, duration: 0.27)
                    LinearKeyframe(1.00, duration: 0.195)
                }
                KeyframeTrack(\.rise) {
                    CubicKeyframe(99, duration: 0.10)
                    CubicKeyframe(52, duration: 0.10)
                    CubicKeyframe(20, duration: 0.10)
                    CubicKeyframe(9, duration: 0.10)
                    CubicKeyframe(0, duration: 0.265)
                }
                KeyframeTrack(\.opacity) {
                    LinearKeyframe(1, duration: 0.09)
                    LinearKeyframe(1, duration: 0.575)
                }
            }
        }
    }

    private var notificationStack: some View {
        ZStack(alignment: .bottom) {
            arrivingGoal
                .scaleEffect(dailyArrived ? 0.95 : 1, anchor: .bottom)
                .offset(y: dailyArrived ? 9 : 0)
                .opacity(dailyArrived ? 0 : 1)
            if let passage {
                Capsule()
                    .fill(.clear)
                    .frame(width: 350, height: 15)
                    .modifier(LockScreenGlass(shape: Capsule()))
                    .offset(y: 9)
                    .opacity(dailyArrived ? 1 : 0)
                let body = [passage, source].compactMap { $0 }.joined(separator: "\n")
                notification(title: "Daily hadith", body: body, stacked: true, arrival: dailyArrival)
                    .scaleEffect(dailyArrived ? 1 : 0.97, anchor: .top)
                    .offset(y: dailyArrived ? 0 : 38)
                    .opacity(dailyArrived ? 1 : 0)
            }
        }
        .frame(width: 372, height: 118, alignment: .bottom)
    }

    private func notification(title: LocalizedStringKey, body: String, stacked: Bool, arrival: Date?) -> some View {
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        return HStack(alignment: .center, spacing: 12) {
            Image("HadithlyIconPreview")
                .resizable()
                .scaledToFill()
                .frame(width: 39, height: 39)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(alignment: .topTrailing) {
                    if stacked {
                        Text(verbatim: "2")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.white)
                            .frame(width: 18, height: 18)
                            .background(.black, in: Circle())
                            .offset(x: 4, y: -4)
                    }
                }
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(.system(size: 15, weight: .semibold))
                    Spacer(minLength: 4)
                    notificationAge(arrival)
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.59))
                }
                Text(verbatim: body)
                    .font(.system(size: 15))
                    .lineSpacing(1)
                    .lineLimit(stacked ? 4 : 2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.55), radius: 1, x: 0, y: 1)
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, minHeight: 79, alignment: .leading)
        .modifier(LockScreenGlass(shape: shape))
    }

    private func lockAction(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 29, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 57, height: 57)
            .modifier(LockScreenGlass(shape: Circle()))
    }
}

private struct LockScreenGlass<S: InsettableShape>: ViewModifier {
    let shape: S
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @ViewBuilder
    func body(content: Content) -> some View {
        if reduceTransparency {
            content.background(.regularMaterial, in: shape)
        } else if #available(iOS 26.0, *) {
            content.glassEffect(.clear.tint(.black.opacity(0.17)), in: shape)
        } else {
            content.background(.ultraThinMaterial, in: shape)
        }
    }
}

private struct LockClockGlyphs: Shape {
    let value: String

    func path(in rect: CGRect) -> Path {
        guard let coreFont = CTFontCreateUIFontForLanguage(.emphasizedSystem, 118, nil) else { return Path() }
        let styled = NSAttributedString(
            string: value, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): coreFont, .kern: -5])
        let line = CTLineCreateWithAttributedString(styled)
        let outline = CGMutablePath()
        for run in CTLineGetGlyphRuns(line) as? [CTRun] ?? [] {
            let count = CTRunGetGlyphCount(run)
            guard count > 0 else { continue }
            var glyphs = Array(repeating: CGGlyph(), count: count)
            var positions = Array(repeating: CGPoint.zero, count: count)
            CTRunGetGlyphs(run, CFRange(location: 0, length: count), &glyphs)
            CTRunGetPositions(run, CFRange(location: 0, length: count), &positions)
            let runFont = (CTRunGetAttributes(run) as NSDictionary)[kCTFontAttributeName] as! CTFont
            for index in 0..<count {
                guard let glyph = CTFontCreatePathForGlyph(runFont, glyphs[index], nil) else { continue }
                outline.addPath(
                    glyph, transform: CGAffineTransform(translationX: positions[index].x, y: positions[index].y))
            }
        }
        let bounds = outline.boundingBoxOfPath
        guard !bounds.isEmpty, !bounds.isNull else { return Path() }
        let scale = min(rect.width / bounds.width, rect.height / bounds.height, 1)
        var transform = CGAffineTransform(
            a: scale, b: 0, c: 0, d: -scale,
            tx: rect.midX - scale * bounds.midX, ty: rect.midY + scale * bounds.midY)
        guard let aligned = outline.copy(using: &transform) else { return Path() }
        return Path(aligned)
    }
}
