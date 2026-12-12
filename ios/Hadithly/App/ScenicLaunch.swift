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

    private static let opening: TimeInterval = 2.65
    private var duration: TimeInterval { reduceMotion ? 0.22 : (returned ? 0.8 : Self.opening) }

    func body(content: Content) -> some View {
        content
            .overlay {
                if visible {
                    TimelineView(
                        .animation(minimumInterval: 1 / 60, paused: started == nil || reduceMotion || Self.still != nil)
                    ) { clock in
                        let elapsed = started.map { clock.date.timeIntervalSince($0) } ?? 0
                        let remaining = max(0, duration - max(0, elapsed))
                        let progress = Self.still ?? (1 - remaining / Self.opening)
                        LaunchArtwork(scene: Self.testScene ?? scene, progress: reduceMotion ? 0.66 : progress)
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
                visible = false
            }
    }

    private func dismiss() {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.14)) { visible = false }
    }
}

private struct LaunchArtwork: View {
    let scene: ReaderPreset
    let progress: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @AppStorage("scenery.app.image") private var useImage = true

    private var palette: ReaderPalette { .resolved(scene, dark: true) }
    private var artwork: String {
        switch scene {
        case .original: "RedEarthLaunch"
        case .paper: "SplashErgChebbi"
        case .quiet: "SplashAlAhsa"
        case .classic: "SplashPetra"
        case .bold: "SplashSinai"
        case .serene: "SplashMusandam"
        }
    }

    private var breeze: Double { progress + 0.055 * sin(progress * 2 * .pi) }
    private var sway: Double { sin(progress * 4.1 - 0.4) }

    private func ramp(_ start: Double, _ end: Double) -> Double {
        let t = max(0, min(1, (progress - start) / (end - start)))
        return t * t * (3 - 2 * t)
    }

    var body: some View {
        GeometryReader { frame in
            let size = frame.size
            ZStack {
                palette.background
                if useImage && !reduceTransparency {
                    Image(artwork)
                        .resizable()
                        .scaledToFill()
                        .frame(width: size.width, height: size.height)
                        .scaleEffect(1.04 + 0.022 * (1 - progress))
                        .offset(x: size.width * (breeze - 0.5) * 0.025, y: size.height * (0.5 - progress) * 0.016)
                    if !reduceMotion { atmosphere(size) }
                    LinearGradient(
                        colors: [.black.opacity(0.06), .black.opacity(0.31), .black.opacity(0.10)],
                        startPoint: .top, endPoint: .bottom)
                }
                Image("HadithlyWordmark")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(palette.textPrimary)
                    .frame(width: min(min(size.width * 0.54, size.height * 0.68), 320))
                    .shadow(color: .black.opacity(0.25), radius: 8, y: 2)
                    .mask {
                        let edge = 2.2 * ramp(0.095, 0.455)
                        LinearGradient(
                            colors: [.white, .clear],
                            startPoint: .init(x: edge - 1.2, y: 0.5),
                            endPoint: .init(x: edge, y: 0.5)
                        )
                    }
            }
            .frame(width: size.width, height: size.height)
            .clipped()
            .compositingGroup()
            .opacity(1 - ramp(0.85, 1))
        }
    }

    @ViewBuilder
    private func atmosphere(_ size: CGSize) -> some View {
        switch scene {
        case .original, .paper:
            let earth = scene == .original
            let slope = earth ? 19.0 : -12.0
            drift(size, y: earth ? 0.09 : 0.33, height: 0.14, degrees: slope, distance: 0.29, alpha: 0.49)
            drift(size, y: earth ? 0.17 : 0.40, height: 0.29, degrees: slope - 5, distance: 0.16, alpha: 0.29)
            drift(size, y: 0.73, height: 0.17, degrees: -13, distance: 0.23, alpha: 0.24)
        case .quiet:
            shade(at: 0.25 + 0.06 * sway, spread: 0.13, angle: 0.34, alpha: 0.22)
            shade(at: 0.62 + 0.08 * sway, spread: 0.21, angle: 0.42, alpha: 0.30)
        case .classic, .bold:
            shade(at: 0.17 + 0.34 * breeze, spread: 0.45, angle: scene == .classic ? 0.38 : -0.24, alpha: 0.25)
            drift(size, y: 0.28, height: 0.36, degrees: -23, distance: 0.11, alpha: 0.19)
        case .serene:
            ForEach(0..<4, id: \.self) { index in
                let wave = sin(progress * 5 + Double(index) * 1.9)
                drift(
                    size, y: 0.20 + 0.19 * Double(index) + 0.012 * wave, height: 0.13,
                    degrees: 3 + wave * 2, distance: index.isMultiple(of: 2) ? 0.14 : -0.09, alpha: 0.44)
            }
        }
    }

    private func shade(at center: Double, spread: Double, angle: Double, alpha: Double) -> some View {
        LinearGradient(
            colors: [.clear, .black.opacity(alpha), .clear],
            startPoint: .init(x: center - spread, y: 0.5 - spread * angle),
            endPoint: .init(x: center + spread, y: 0.5 + spread * angle)
        )
    }

    private func drift(
        _ size: CGSize, y: Double, height: Double, degrees: Double,
        distance: Double, alpha: Double
    ) -> some View {
        let aspect = min(size.height, size.width * 1.7)
        return Image("ScenicDrift")
            .resizable()
            .foregroundStyle(palette.textPrimary)
            .frame(width: size.width * (1.48 + abs(distance)), height: aspect * height)
            .offset(x: size.width * (breeze - 0.5) * distance)
            .rotationEffect(.degrees(degrees))
            .position(x: size.width / 2, y: size.height * y)
            .opacity(alpha * (0.79 + 0.21 * sway))
    }
}

extension ReaderPreset {
    fileprivate var alternateIcon: String? { self == .original ? nil : "Hadithly" + sceneAsset }
    fileprivate var iconPreview: String { (alternateIcon ?? "HadithlyIcon") + "Preview" }
}

struct ScenicIconPicker: View {
    @Environment(\.scenePhase) private var phase
    @State private var current = ReaderPreset.installedIcon
    @State private var presented = false

    var body: some View {
        if UIApplication.shared.supportsAlternateIcons {
            Button {
                current = .installedIcon
                presented = true
            } label: {
                HStack(spacing: Theme.Spacing.md) {
                    iconImage(current, width: 44)
                    Text("App icon")
                    Spacer()
                    Text(current.sceneName).foregroundStyle(.secondary)
                    Image(systemName: "chevron.forward")
                        .font(.caption.bold()).foregroundStyle(.tertiary)
                }
                .padding(Theme.Spacing.lg)
                .contentShape(Rectangle())
                .background { DashboardGlass() }
            }
            .buttonStyle(.plain)
            .padding(.horizontal, Theme.Spacing.xl)
            .accessibilityIdentifier("settings.appearance.icon")
            .onChange(of: phase) { _, next in
                if next == .active { current = .installedIcon }
            }
            .sheet(isPresented: $presented) {
                IconStudio(current: $current)
                    .presentationDetents([.height(456), .large])
                    .presentationDragIndicator(.visible)
                    .presentationBackground(.regularMaterial)
            }
        }
    }
}

extension ReaderPreset {
    @MainActor fileprivate static var installedIcon: Self {
        let name = UIApplication.shared.alternateIconName
        return allCases.first { $0.alternateIcon == name } ?? .original
    }
}

private func iconImage(_ scene: ReaderPreset, width: CGFloat) -> some View {
    let shape = RoundedRectangle(cornerRadius: width * 0.225, style: .continuous)
    return Image(scene.iconPreview)
        .resizable()
        .frame(width: width, height: width)
        .clipShape(shape)
        .overlay { shape.strokeBorder(.white.opacity(0.16), lineWidth: 0.75) }
        .accessibilityHidden(true)
}

private struct IconStudio: View {
    @Binding var current: ReaderPreset
    @State private var centered: ReaderPreset?
    @State private var changing = false
    @State private var failed = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @Environment(\.accessibilityReduceTransparency) private var opaque

    init(current: Binding<ReaderPreset>) {
        _current = current
        _centered = State(initialValue: current.wrappedValue)
    }

    private var candidate: ReaderPreset { centered ?? current }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Theme.Spacing.md) {
                    carousel
                    Text(candidate.sceneName)
                        .font(.title2.weight(.semibold))
                        .contentTransition(.opacity)
                        .animation(reducedMotion ? nil : .easeOut(duration: 0.16), value: candidate)
                    HStack(spacing: Theme.Spacing.sm) {
                        ForEach(ReaderPreset.allCases, id: \.self) { scene in
                            Capsule()
                                .frame(width: candidate == scene ? 15 : 6, height: 6)
                                .opacity(candidate == scene ? 1 : 0.30)
                        }
                    }
                    .animation(reducedMotion ? nil : .snappy(duration: 0.24), value: candidate)
                    .accessibilityHidden(true)
                }
                .padding(.vertical, Theme.Spacing.lg)
            }
            .scrollBounceBehavior(.basedOnSize)
            .safeAreaInset(edge: .bottom) {
                OnboardingPrimaryButton(candidate == current ? "Current icon" : "Apply", action: apply)
                    .disabled(candidate == current || centered == nil || changing)
                    .accessibilityIdentifier("settings.appearance.icon.apply")
                    .padding(.horizontal, Theme.Spacing.xl)
                    .padding(.vertical, Theme.Spacing.md)
            }
            .background { if opaque { Theme.background.ignoresSafeArea() } }
            .navigationTitle("App icon")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { dismiss() }.disabled(changing)
                }
            }
            .alert("Couldn’t change the app icon", isPresented: $failed) {
                Button("OK", role: .cancel) {}
            }
        }
        .interactiveDismissDisabled(changing)
    }

    private var carousel: some View {
        GeometryReader { viewport in
            let width = min(150, viewport.size.width * 0.40)
            ScrollView(.horizontal) {
                HStack(spacing: Theme.Spacing.xl) {
                    ForEach(ReaderPreset.allCases, id: \.self) { scene in
                        Button {
                            withAnimation(reducedMotion ? nil : .snappy(duration: 0.3)) { centered = scene }
                        } label: {
                            iconImage(scene, width: width)
                                .shadow(color: .black.opacity(0.24), radius: 9, y: 6)
                        }
                        .id(scene)
                        .buttonStyle(.plain)
                        .accessibilityLabel(scene.sceneName)
                        .accessibilityAddTraits(candidate == scene ? .isSelected : [])
                        .accessibilityIdentifier("settings.appearance.icon." + scene.rawValue)
                        .scrollTransition(.interactive, axis: .horizontal) { [reducedMotion] view, phase in
                            view.scaleEffect(reducedMotion || phase.isIdentity ? 1 : 0.74)
                                .opacity(phase.isIdentity ? 1 : 0.56)
                        }
                    }
                }
                .scrollTargetLayout()
                .frame(height: viewport.size.height)
            }
            .contentMargins(.horizontal, (viewport.size.width - width) / 2, for: .scrollContent)
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.viewAligned(limitBehavior: .always))
            .scrollPosition(id: $centered, anchor: .center)
            .disabled(changing)
            .background {
                RoundedRectangle(cornerRadius: width * 0.225 + 7, style: .continuous)
                    .strokeBorder(.white.opacity(0.24), lineWidth: 1)
                    .frame(width: width + 14, height: width + 14)
                    .accessibilityHidden(true)
            }
        }
        .frame(height: 184)
    }

    private func apply() {
        guard let centered, centered != current, !changing else { return }
        changing = true
        Task { @MainActor in
            defer { changing = false }
            do {
                try await UIApplication.shared.setAlternateIconName(centered.alternateIcon)
                current = .installedIcon
                if current == centered { dismiss() } else { failed = true }
            } catch {
                current = .installedIcon
                failed = true
            }
        }
    }
}
