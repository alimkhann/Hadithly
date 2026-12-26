import CoreMotion
import SwiftUI
import UIKit

/// Device motion adjusts the light; touch tilts or deliberately flips the plate.
struct HadithlyPlusPlateHero: View {
    var ribbonColor: Color = Theme.Paywall.plateDefaultRibbon
    var ribbonReveal: Double = 1
    @StateObject private var motion = HadithlyPlateLight()
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @Environment(\.accessibilityReduceTransparency) private var reducedTransparency
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.scenePhase) private var scenePhase
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    @State private var angle = 0.0
    @State private var dragAngle = 0.0
    @State private var tiltX = 0.0
    @State private var tiltY = 0.0
    @State private var touchReturn: Task<Void, Never>?

    private var still: Bool { Self.heightMap == nil }
    private var ambientMotion: Bool {
        !still && !reducedMotion && !reducedTransparency && !voiceOver && !lowPower && scenePhase == .active
    }

    private static func resource(_ name: String) -> UIImage? {
        Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "paywall-hero")
            .flatMap { UIImage(contentsOfFile: $0.path) }
    }
    private static let heightMap = resource("plate-height")
    private static let staticPlate = resource("plate-static")
    private static let backHeightMap = resource("plate-back-height")
    private static let backStaticPlate = resource("plate-back-static")
    private static let band = resource("plate-band")

    var body: some View {
        GeometryReader { geometry in
            let width = min(324, geometry.size.width * 0.75, geometry.size.height * 1.82)
            let height = width * 0.5
            ZStack {
                if let band = Self.band {
                    Canvas { context, size in
                        let bandHeight = min(42, size.width * 0.093)
                        let tileWidth = bandHeight * band.size.width / band.size.height
                        guard tileWidth > 0 else { return }
                        var canvas = context
                        canvas.translateBy(x: size.width / 2, y: size.height / 2)
                        canvas.rotate(by: .degrees(-15))
                        let span = size.width * 0.85 + bandHeight
                        let start = -ceil(span / tileWidth) * tileWidth
                        let offset = ambientMotion ? motion.bandPhase * tileWidth : 0
                        let strip = CGRect(
                            x: -span - tileWidth, y: -bandHeight / 2,
                            width: (span + tileWidth) * 2, height: bandHeight)
                        canvas.fill(Path(strip), with: .color(ribbonColor))
                        for x in stride(from: start, through: span + tileWidth, by: tileWidth) {
                            canvas.draw(
                                Image(uiImage: band),
                                in: CGRect(x: x - offset, y: -bandHeight / 2, width: tileWidth, height: bandHeight))
                        }
                    }
                    .opacity(ribbonReveal * (ambientMotion ? PlateLightMotion.ramp((motion.reveal - 0.38) / 0.62) : 1))
                    .allowsHitTesting(false)
                }
                PlateInteractiveFace(
                    angle: angle + dragAngle, tiltX: tiltX, tiltY: tiltY,
                    size: CGSize(width: width, height: height),
                    light: motion.light, reveal: motion.reveal,
                    frontHeight: Self.heightMap, backHeight: Self.backHeightMap,
                    frontStill: Self.staticPlate, backStill: Self.backStaticPlate
                )
                .frame(width: width, height: height)
                .contentShape(Rectangle())
                .simultaneousGesture(
                    SpatialTapGesture().onEnded { value in
                        tapPlate(value.location, size: CGSize(width: width, height: height))
                    }
                )
                .simultaneousGesture(
                    DragGesture(minimumDistance: 10)
                        .onChanged { value in
                            guard abs(value.translation.width) > abs(value.translation.height) else { return }
                            touchReturn?.cancel()
                            motion.touch(at: value.location, size: CGSize(width: width, height: height))
                            if !reducedMotion {
                                dragAngle = max(-105, min(105, Double(value.translation.width / width) * 180))
                            }
                        }
                        .onEnded { value in
                            motion.releaseTouch()
                            let horizontal = abs(value.translation.width) > abs(value.translation.height)
                            let flip = horizontal && abs(value.predictedEndTranslation.width) >= width * 0.22
                            let turn = flip ? (value.predictedEndTranslation.width > 0 ? 180.0 : -180.0) : 0
                            withAnimation(
                                reducedMotion ? nil : .timingCurve(0.22, 0.72, 0.24, 1, duration: flip ? 0.46 : 0.24)
                            ) {
                                angle += turn
                                dragAngle = 0
                                tiltX = 0
                                tiltY = 0
                            }
                        })
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipped()
        }
        .accessibilityHidden(true)
        .onAppear { updateMotion() }
        .onChange(of: ambientMotion) { _, _ in updateMotion() }
        .onChange(of: scenePhase) { _, _ in updateMotion() }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)) { _ in
            lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
        .onDisappear {
            touchReturn?.cancel()
            motion.stop()
        }
    }

    private func tapPlate(_ point: CGPoint, size: CGSize) {
        motion.touch(at: point, size: size, pulse: true)
        guard !reducedMotion else { return }
        touchReturn?.cancel()
        let target = PlateLightMotion.touchTarget(at: point, size: size)
        withAnimation(.snappy(duration: 0.15)) {
            tiltX = -Double(target.y) * 8
            tiltY = Double(target.x) * 10
        }
        touchReturn = Task { @MainActor in
            do { try await Task.sleep(for: .milliseconds(180)) } catch { return }
            withAnimation(.spring(response: 0.36, dampingFraction: 0.78)) {
                tiltX = 0
                tiltY = 0
            }
        }
    }

    private func updateMotion() {
        if ambientMotion { motion.start() } else { motion.stop(settled: scenePhase == .active || still) }
    }
}

/// Select the physical face from the animated angle itself, not the
/// destination state; the reverse never shows mirrored front lettering.
private struct PlateInteractiveFace: View, Animatable {
    var angle: Double
    var tiltX: Double
    var tiltY: Double
    let size: CGSize
    let light: CGPoint
    let reveal: Double
    let frontHeight: UIImage?
    let backHeight: UIImage?
    let frontStill: UIImage?
    let backStill: UIImage?

    var animatableData: AnimatablePair<Double, AnimatablePair<Double, Double>> {
        get { .init(angle, .init(tiltX, tiltY)) }
        set {
            angle = newValue.first
            tiltX = newValue.second.first
            tiltY = newValue.second.second
        }
    }

    var body: some View {
        let rotation = angle + tiltY
        let rear = cos(rotation * .pi / 180) < 0
        let edge = abs(cos(rotation * .pi / 180))
        let faceAngle = rotation - (rear ? 180 : 0)
        ZStack {
            if edge < 0.075 {
                Capsule().fill(
                    LinearGradient(
                        colors: Theme.Paywall.plateMetalGradient,
                        startPoint: .leading, endPoint: .trailing)
                )
                .frame(width: max(1.5, size.width * 0.013), height: size.height * 0.96)
                .opacity(1 - edge / 0.075)
            }
            Group {
                if let map = rear ? (backHeight ?? frontHeight) : frontHeight {
                    Rectangle().fill(.white)
                        .colorEffect(
                            ShaderLibrary.hadithlyPlusMetal(
                                .image(Image(uiImage: map)), .float2(size.width, size.height),
                                .float2(light.x, light.y), .float(reveal)))
                } else if let still = rear ? (backStill ?? frontStill) : frontStill {
                    Image(uiImage: still).resizable().scaledToFit()
                } else {
                    Text(verbatim: rear ? "H" : "Hadithly+").appFont(.title, weight: .bold)
                }
            }
            .frame(width: size.width, height: size.height)
            .rotation3DEffect(.degrees(faceAngle), axis: (x: 0, y: 1, z: 0), perspective: 0.55)
        }
        .rotation3DEffect(.degrees(tiltX), axis: (x: 1, y: 0, z: 0), perspective: 0.5)
    }
}

/// The cross-platform response is deliberately bounded, critically damped
/// without an overshoot, and independent of screen size or frame rate.
enum PlateLightMotion {
    static let neutral = CGPoint(x: 0.18, y: -0.40)
    static let sweepOrigin = CGPoint(x: -0.76, y: -0.46)
    static let duration = 0.72

    static func ramp(_ value: Double) -> Double {
        let t = min(1, max(0, value))
        return t * t * (3 - 2 * t)
    }
    static func target(gravity: CGPoint, baseline: CGPoint) -> CGPoint {
        CGPoint(
            x: min(0.88, max(-0.88, neutral.x + (gravity.x - baseline.x) * 2.1)),
            y: min(0.78, max(-0.82, neutral.y + (gravity.y - baseline.y) * 1.8))
        )
    }
    static func touchTarget(at point: CGPoint, size: CGSize) -> CGPoint {
        guard size.width > 0, size.height > 0 else { return neutral }
        return CGPoint(
            x: min(0.98, max(-0.98, (point.x / size.width * 2 - 1) * 1.35)),
            y: min(0.88, max(-0.88, (point.y / size.height * 2 - 1) * 1.1)))
    }
    static func approach(_ current: CGPoint, target: CGPoint, delta: Double) -> CGPoint {
        let amount = 1 - exp(-8 * min(0.1, max(0, delta)))
        return CGPoint(
            x: current.x + (target.x - current.x) * amount,
            y: current.y + (target.y - current.y) * amount)
    }
    static func sweep(_ progress: Double) -> CGPoint {
        let ease = ramp(progress)
        return CGPoint(
            x: sweepOrigin.x + (neutral.x - sweepOrigin.x) * ease,
            y: sweepOrigin.y + (neutral.y - sweepOrigin.y) * ease)
    }
}

@MainActor
private final class HadithlyPlateLight: ObservableObject {
    @Published private(set) var light = PlateLightMotion.sweepOrigin
    @Published private(set) var reveal = 0.0
    @Published private(set) var bandPhase = 0.0
    private let manager = CMMotionManager()
    private var driver: Task<Void, Never>?
    private var baseline: CGPoint?
    private var target = PlateLightMotion.neutral
    private var entered = false
    private var touchTarget: CGPoint?
    private var touchReleaseAt: Date?
    private var manualReturn: Task<Void, Never>?

    func touch(at point: CGPoint, size: CGSize, pulse: Bool = false) {
        manualReturn?.cancel()
        let next = PlateLightMotion.touchTarget(at: point, size: size)
        touchTarget = next
        touchReleaseAt = pulse ? Date().addingTimeInterval(0.28) : nil
        // Low power and accessibility preferences stop autonomous motion,
        // not the direct visual response. No repeating frame timer is needed.
        if driver == nil {
            light = next
            reveal = 1
            if pulse { scheduleManualReturn(after: 280) }
        }
    }

    func releaseTouch() {
        guard touchTarget != nil else { return }
        if driver == nil { scheduleManualReturn(after: 120) } else { touchReleaseAt = Date().addingTimeInterval(0.12) }
    }

    private func scheduleManualReturn(after milliseconds: Int) {
        manualReturn?.cancel()
        manualReturn = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .milliseconds(milliseconds)) } catch { return }
            guard let self, self.driver == nil else { return }
            self.touchTarget = nil
            self.touchReleaseAt = nil
            self.light = PlateLightMotion.neutral
        }
    }

    private func sample(_ gravity: CGPoint) {
        guard driver != nil else { return }
        if baseline == nil { baseline = gravity }
        if let baseline { target = PlateLightMotion.target(gravity: gravity, baseline: baseline) }
    }

    func start() {
        guard driver == nil else { return }
        manualReturn?.cancel()
        touchTarget = nil
        touchReleaseAt = nil
        baseline = nil
        target = PlateLightMotion.neutral
        if manager.isDeviceMotionAvailable {
            manager.deviceMotionUpdateInterval = 1.0 / 30
            manager.startDeviceMotionUpdates(to: .main) { [weak self] data, _ in
                guard let gravity = data?.gravity else { return }
                Task { @MainActor [weak self] in
                    self?.sample(CGPoint(x: gravity.x, y: gravity.z))
                }
            }
        } else if manager.isAccelerometerAvailable {
            manager.accelerometerUpdateInterval = 1.0 / 30
            manager.startAccelerometerUpdates(to: .main) { [weak self] data, _ in
                guard let acceleration = data?.acceleration else { return }
                Task { @MainActor [weak self] in
                    self?.sample(CGPoint(x: acceleration.x, y: acceleration.z))
                }
            }
        }
        let initial = !entered
        entered = true
        driver = Task { @MainActor [weak self] in
            let start = Date()
            var previous = start
            while !Task.isCancelled {
                guard let self else { return }
                let now = Date()
                let progress = min(1, now.timeIntervalSince(start) / PlateLightMotion.duration)
                let delta = now.timeIntervalSince(previous)
                if self.touchReleaseAt.map({ now >= $0 }) == true {
                    self.touchTarget = nil
                    self.touchReleaseAt = nil
                }
                self.bandPhase = (self.bandPhase + min(0.1, max(0, delta)) * 0.46).truncatingRemainder(dividingBy: 1)
                if initial && progress < 1 && self.touchTarget == nil {
                    self.light = PlateLightMotion.sweep(progress)
                    self.reveal = PlateLightMotion.ramp(progress)
                } else {
                    if self.reveal != 1 { self.reveal = 1 }
                    let next = PlateLightMotion.approach(
                        self.light, target: self.touchTarget ?? self.target,
                        delta: delta)
                    if hypot(next.x - self.light.x, next.y - self.light.y) > 0.0006 {
                        self.light = next
                    }
                }
                previous = now
                do { try await Task.sleep(for: .milliseconds(33)) } catch { return }
            }
        }
    }

    func stop(settled: Bool = false) {
        driver?.cancel()
        driver = nil
        manualReturn?.cancel()
        manualReturn = nil
        manager.stopDeviceMotionUpdates()
        manager.stopAccelerometerUpdates()
        baseline = nil
        touchTarget = nil
        touchReleaseAt = nil
        if settled {
            entered = true
            light = PlateLightMotion.neutral
            reveal = 1
        }
    }

    deinit {
        manager.stopDeviceMotionUpdates()
        manager.stopAccelerometerUpdates()
        driver?.cancel()
        manualReturn?.cancel()
    }
}
