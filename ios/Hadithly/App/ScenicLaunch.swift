import SwiftUI

struct ScenicLaunch: ViewModifier {
    let scene: ReaderPreset
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var visible = enabled
    @State private var returned = false
    @State private var started: Date?

    private static let enabled = !AutomationContext.isActive || AutomationContext.allows("-WadiLaunchSplash")
    private static let testScene = argument("-WadiSplashScene").flatMap(ReaderPreset.init(rawValue:))
    private static let still = argument("-WadiSplashFrame").flatMap(Double.init).map { min(1, max(0, $0)) }

    private static func argument(_ option: String) -> String? {
        guard AutomationContext.allows(option) else { return nil }
        let args = ProcessInfo.processInfo.arguments
        guard let index = args.firstIndex(of: option), index + 1 < args.count else { return nil }
        return args[index + 1]
    }

    private var duration: TimeInterval { reduceMotion ? 0.22 : (returned ? 0.69 : 0.97) }

    func body(content: Content) -> some View {
        content
            .overlay {
                if visible {
                    TimelineView(
                        .animation(minimumInterval: 1 / 60, paused: started == nil || reduceMotion || Self.still != nil)
                    ) { clock in
                        let elapsed = started.map { clock.date.timeIntervalSince($0) } ?? 0
                        let progress = Self.still ?? min(1, max(0, elapsed / duration))
                        LaunchArtwork(scene: Self.testScene ?? scene, progress: reduceMotion ? 1 : progress)
                    }
                    .environment(\.layoutDirection, .leftToRight)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture { dismiss() }
                    .accessibilityHidden(true)
                    .transition(.opacity)
                }
            }
            .onChange(of: phase) { _, next in
                guard Self.enabled, next == .background else { return }
                returned = true
                started = nil
                visible = true
            }
            .task(id: visible && phase == .active) {
                guard visible, phase == .active, Self.still == nil else { return }
                let start = started ?? Date.now
                started = start
                let remaining = max(0, duration + start.timeIntervalSinceNow)
                do { try await Task.sleep(for: .seconds(remaining)) } catch { return }
                dismiss()
            }
    }

    private func dismiss() {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) { visible = false }
    }
}

private struct LaunchArtwork: View {
    let scene: ReaderPreset
    let progress: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @AppStorage("scenery.app.image") private var useImage = true

    private var darkInk: Bool { scene == .paper || scene == .serene }
    private var ink: Color { ReaderPalette.resolved(scene, dark: !darkInk).textPrimary }
    private var travel: Double { 1 - pow(1 - progress, 2) }

    var body: some View {
        GeometryReader { frame in
            let size = frame.size
            ZStack {
                ReaderPalette.resolved(scene, dark: !darkInk).background
                if useImage && !reduceTransparency {
                    Image(scene == .original ? "RedEarthLaunch" : scene.sceneAsset)
                        .resizable()
                        .scaledToFill()
                        .frame(width: size.width, height: size.height)
                        .scaleEffect(1 + (1 - travel) * 0.052, anchor: scene == .serene ? .bottom : .center)
                        .clipped()
                    if scene != .original {
                        let shade = darkInk ? Color.white : .black
                        LinearGradient(
                            colors: [shade.opacity(0.06), shade.opacity(darkInk ? 0.35 : 0.48), shade.opacity(0.10)],
                            startPoint: .top, endPoint: .bottom)
                    }
                    if !reduceMotion { atmosphere(size) }
                }
                wordmark
                    .frame(width: min(min(size.width * 0.58, size.height * 0.68), 320))
                    .position(
                        x: size.width / 2, y: size.height * (useImage && !reduceTransparency && darkInk ? 0.43 : 0.50))
            }
            .frame(width: size.width, height: size.height)
            .clipped()
        }
    }

    private var wordmark: some View {
        let front = (1 - pow(1 - max(0, min(1, (progress - 0.04) / 0.70)), 1.45)) * 1.39 - 0.20
        return Image("HadithlyWordmark")
            .resizable()
            .scaledToFit()
            .foregroundStyle(ink)
            .overlay {
                LinearGradient(
                    colors: [.clear, .white.opacity(darkInk ? 0.30 : 0.84), .clear],
                    startPoint: .init(x: front - 0.26, y: 0.44), endPoint: .init(x: front, y: 0.56)
                )
                .mask { Image("HadithlyWordmark").resizable().scaledToFit() }
            }
            .mask {
                LinearGradient(
                    colors: [.white, .white.opacity(0.87), .clear],
                    startPoint: .init(x: front - 0.17, y: 0.47), endPoint: .init(x: front + 0.015, y: 0.53))
            }
    }

    @ViewBuilder
    private func atmosphere(_ size: CGSize) -> some View {
        switch scene {
        case .original, .paper:
            let elevation = scene == .original ? 0.51 : 0.64
            drift(size, y: elevation, height: 0.42, degrees: -13, distance: 0.37, alpha: 0.56)
            drift(size, y: elevation + 0.13, height: 0.26, degrees: -9, distance: 0.64, alpha: 0.68)
            drift(size, y: elevation - 0.16, height: 0.12, degrees: -16, distance: 0.90, alpha: 0.44)
        case .quiet:
            drift(size, y: 0.47, height: 0.59, degrees: -43, distance: 0.09, alpha: 0.32)
            light(size, from: 0.05, to: 0.57, y: 0.29, radius: 0.73)
        case .classic:
            light(size, from: 0.07, to: 0.96, y: 0.34, radius: 0.56)
            drift(size, y: 0.48, height: 0.32, degrees: -32, distance: 0.21, alpha: 0.24)
        case .bold:
            light(size, from: 0.37, to: 0.70, y: 0.40, radius: 0.70)
            drift(size, y: 0.43, height: 0.16, degrees: -2, distance: 0.19, alpha: 0.44)
        case .serene:
            ForEach(0..<4, id: \.self) { index in
                drift(
                    size, y: 0.59 + 0.054 * Double(index), height: 0.08, degrees: 0,
                    distance: index.isMultiple(of: 2) ? 0.21 : -0.17, alpha: 0.74)
            }
        }
    }

    private func drift(
        _ size: CGSize, y: Double, height: Double, degrees: Double,
        distance: Double, alpha: Double
    ) -> some View {
        let aspect = min(size.height, size.width * 1.7)
        let movement = (progress - 0.5) * distance
        let wind = scene == .serene ? Color.white : ReaderPalette.resolved(.paper, dark: true).textPrimary
        return Image("ScenicDrift")
            .resizable()
            .foregroundStyle(wind)
            .frame(width: size.width * (1.48 + abs(distance)), height: aspect * height)
            .offset(x: size.width * movement)
            .rotationEffect(.degrees(degrees))
            .position(x: size.width / 2, y: size.height * y)
            .opacity(alpha * (0.46 + 0.54 * sin(progress * .pi)))
    }

    private func light(_ size: CGSize, from: Double, to: Double, y: Double, radius: Double) -> some View {
        let center = UnitPoint(x: from + (to - from) * travel, y: y)
        return RadialGradient(
            colors: [ReaderPalette.resolved(.paper, dark: true).textPrimary.opacity(0.36), .clear],
            center: center, startRadius: 0, endRadius: size.width * radius
        )
        .blendMode(.screen)
    }
}

extension ReaderPreset {
    fileprivate var alternateIcon: String? { self == .original ? nil : "Hadithly" + sceneAsset }
    fileprivate var iconPreview: String { (alternateIcon ?? "HadithlyIcon") + "Preview" }
}

struct ScenicIconPicker: View {
    @State private var current: String? = UIApplication.shared.alternateIconName
    @State private var changing = false
    @State private var failed = false

    var body: some View {
        if UIApplication.shared.supportsAlternateIcons {
            VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                HStack {
                    Text("App icon")
                    Spacer()
                    Text(ReaderPreset.allCases.first { $0.alternateIcon == current }?.sceneName ?? "")
                        .foregroundStyle(.secondary)
                }
                ScrollView(.horizontal) {
                    HStack(spacing: Theme.Spacing.sm) {
                        ForEach(ReaderPreset.allCases, id: \.self) { scene in
                            iconButton(scene)
                        }
                    }
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            }
            .padding(Theme.Spacing.lg)
            .background { DashboardGlass() }
            .padding(.horizontal, Theme.Spacing.xl)
            .alert("Couldn’t change the app icon", isPresented: $failed) {
                Button("OK", role: .cancel) {}
            }
        }
    }

    private func iconButton(_ scene: ReaderPreset) -> some View {
        let selected = current == scene.alternateIcon
        return Button {
            guard !selected, !changing else { return }
            changing = true
            Task { @MainActor in
                defer { changing = false }
                do {
                    try await UIApplication.shared.setAlternateIconName(scene.alternateIcon)
                    current = UIApplication.shared.alternateIconName
                } catch { failed = true }
            }
        } label: {
            Image(scene.iconPreview)
                .resizable()
                .frame(width: 50, height: 50)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .padding(4)
                .overlay {
                    if selected { RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(lineWidth: 2) }
                }
        }
        .buttonStyle(.plain)
        .disabled(changing)
        .accessibilityLabel(scene.sceneName)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("settings.appearance.icon." + scene.rawValue)
    }
}
