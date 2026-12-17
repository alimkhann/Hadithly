import AVFoundation
import SwiftUI

struct SpeechTrack: Equatable {
    let passage: String
    let locale: String
    let edition: String
    let label: String
    let text: String
    var expires: Double = .infinity

    var spokenText: String {
        locale == "ar" ? text.replacingOccurrences(of: "ﷺ", with: "ﷺ".decomposedStringWithCompatibilityMapping) : text
    }

    func matches(_ language: String) -> Bool {
        let tag = locale.lowercased()
        let candidate = language.lowercased()
        return candidate == tag || (!tag.contains("-") && candidate.hasPrefix(tag + "-"))
    }

    var voices: [AVSpeechSynthesisVoice] {
        AVSpeechSynthesisVoice.speechVoices().filter {
            $0.identifier.hasPrefix("com.apple.") && matches($0.language)
                && !$0.voiceTraits.contains(.isPersonalVoice)
        }.sorted { $0.identifier < $1.identifier }
    }
}

@MainActor
private final class ReaderSpeaker: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    enum State { case idle, playing, paused, unavailable }
    @Published private(set) var state = State.idle
    @Published private(set) var progress = 0.0
    private let synth = AVSpeechSynthesizer()
    private var current: AVSpeechUtterance?
    private let session = AVAudioSession.sharedInstance()

    func play(_ track: SpeechTrack, voiceID: String, rate: Float) {
        guard track.expires > Date.now.timeIntervalSince1970 * 1000,
            let voice = track.voices.first(where: { $0.identifier == voiceID })
        else {
            stop(.unavailable)
            return
        }
        do {
            try session.setCategory(.playback, mode: .spokenAudio)
            try session.setActive(true)
        } catch {
            stop(.unavailable)
            return
        }
        let utterance = AVSpeechUtterance(string: track.spokenText)
        utterance.voice = voice
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * rate
        current = utterance
        synth.delegate = self
        state = .playing
        synth.speak(utterance)
    }

    func toggle() {
        if state == .playing, synth.pauseSpeaking(at: .immediate) {
            state = .paused
        } else if state == .paused, synth.continueSpeaking() {
            state = .playing
        } else {
            stop(.unavailable)
        }
    }

    func stop(_ next: State = .idle) {
        if current != nil {
            current = nil
            synth.stopSpeaking(at: .immediate)
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
        }
        progress = 0
        state = next
    }

    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer, willSpeakRangeOfSpeechString range: NSRange,
        utterance: AVSpeechUtterance
    ) {
        let id = ObjectIdentifier(utterance)
        let length = utterance.speechString.utf16.count
        Task { @MainActor in
            guard let current, ObjectIdentifier(current) == id, range.location < length else { return }
            progress = Double(range.location) / Double(length)
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in
            if let current, ObjectIdentifier(current) == id { stop() }
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in
            if let current, ObjectIdentifier(current) == id { stop(.unavailable) }
        }
    }
}

struct ReaderSpeechSheet: View {
    let reference: String
    let tracks: [SpeechTrack]
    @Environment(\.readerPalette) private var palette
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @StateObject private var speaker = ReaderSpeaker()
    @State private var selection = ""
    @State private var voiceID = ""
    @State private var expanded = false
    @State private var rate: Float = 1

    var body: some View {
        VStack {
            if !typeSize.isAccessibilitySize && !expanded && active {
                HStack {
                    Button {
                        expanded = true
                    } label: {
                        HStack {
                            Text(verbatim: reference).font(.headline)
                            Spacer()
                            Image(systemName: "chevron.up").accessibilityHidden(true)
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .accessibilityLabel(Text(verbatim: reference) + Text(verbatim: ", ") + Text("Show reader controls"))
                    .accessibilityIdentifier("reader.speech.expand")
                    Button {
                        speaker.toggle()
                    } label: {
                        if speaker.state == .playing {
                            Label("Pause", systemImage: "pause.fill").frame(width: 44, height: 44)
                        } else {
                            Label("Resume", systemImage: "play.fill").frame(width: 44, height: 44)
                        }
                    }
                    Button {
                        speaker.stop()
                    } label: {
                        Label("Stop", systemImage: "stop.fill").frame(width: 44, height: 44)
                    }
                }
                .padding(.horizontal)
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .padding(.vertical, Theme.Spacing.xs)
                .readerControlSurface(in: Capsule())
                .padding(.horizontal, Theme.Spacing.sm)
                .presentationBackground(.clear)
                .presentationDetents([.height(72)])
                .presentationDragIndicator(.hidden)
            } else {
                setup
                    .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.height(336), .large])
                    .presentationDragIndicator(.visible)
            }
        }
        .task(id: selection) {
            guard let track = tracks.first(where: { $0.locale == selection }) ?? tracks.first, track.expires.isFinite
            else { return }
            while track.expires > Date.now.timeIntervalSince1970 * 1000 {
                do {
                    try await Task.sleep(
                        for: .seconds(min(3600, track.expires / 1000 - Date.now.timeIntervalSince1970)))
                } catch { return }
            }
            speaker.stop()
            dismiss()
        }
        .onChange(of: active) { if !active { expanded = false } }
        .onDisappear { speaker.stop() }
        .onChange(of: tracks) {
            speaker.stop()
            dismiss()
        }
        .onReceive(NotificationCenter.default.publisher(for: AVSpeechSynthesizer.availableVoicesDidChangeNotification))
        { _ in
            guard !voiceID.isEmpty else { return }
            speaker.stop(.unavailable)
            voiceID = ""
        }
        .onChange(of: phase) { if phase != .active { speaker.stop() } }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { _ in
            speaker.stop()
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)) { note in
            if note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
                == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue
            {
                speaker.stop()
            }
        }
    }

    private var active: Bool { speaker.state == .playing || speaker.state == .paused }

    private var setup: some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.md) {
                HStack {
                    if active && !typeSize.isAccessibilitySize {
                        Button {
                            expanded = false
                        } label: {
                            HStack {
                                Text(verbatim: reference)
                                Image(systemName: "chevron.down").font(.caption)
                            }
                            .frame(minHeight: 44)
                        }
                        .accessibilityLabel(
                            Text(verbatim: reference) + Text(verbatim: ", ") + Text("Hide reader controls")
                        )
                        .accessibilityIdentifier("reader.speech.collapse")
                    } else {
                        Text(verbatim: reference)
                    }
                    Spacer()
                    Button {
                        speaker.stop()
                        dismiss()
                    } label: {
                        Label("Done", systemImage: "xmark")
                            .labelStyle(.iconOnly)
                            .frame(width: 44, height: 44)
                            .readerControlSurface(in: Circle())
                    }
                }
                .font(.headline)
                ProgressView(value: speaker.progress)
                    .tint(palette.textPrimary)
                    .accessibilityLabel("Read aloud")
                if let track = tracks.first(where: { $0.locale == selection }) ?? tracks.first {
                    controls(track)
                }
                Text("Synthetic speech. Pronunciation may be inaccurate.")
                    .font(.footnote)
                    .foregroundStyle(palette.textSecondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, Theme.Spacing.lg)
            .padding(.vertical, Theme.Spacing.md)
        }
        .buttonStyle(.plain)
        .foregroundStyle(palette.textPrimary)
    }

    @ViewBuilder private func controls(_ track: SpeechTrack) -> some View {
        let voices = track.voices
        let selected = voices.first { $0.identifier == voiceID }
        HStack(spacing: Theme.Spacing.xl) {
            if active {
                Button {
                    speaker.toggle()
                } label: {
                    if speaker.state == .paused {
                        Label("Resume", systemImage: "play.fill")
                    } else {
                        Label("Pause", systemImage: "pause.fill")
                    }
                }
                .frame(minWidth: 52, minHeight: 52)
                Button {
                    speaker.stop()
                } label: {
                    Label("Stop", systemImage: "stop.fill")
                }
                .frame(minWidth: 52, minHeight: 52)
            } else {
                Button {
                    speaker.play(track, voiceID: voiceID, rate: rate)
                } label: {
                    Label("Play", systemImage: "play.fill")
                        .frame(width: 56, height: 56)
                        .readerControlSurface(in: Circle())
                }
                .disabled(selected == nil || phase != .active)
            }
        }
        .font(.title)
        .labelStyle(.iconOnly)
        if voices.isEmpty {
            Text("No offline voice for this language. Check speech settings.")
        } else {
            Menu {
                Picker("Voice", selection: $voiceID) {
                    ForEach(voices, id: \.identifier) { voice in
                        Text(verbatim: voice.name + " · " + voice.language).tag(voice.identifier)
                    }
                }
            } label: {
                HStack {
                    Image(systemName: "waveform")
                    if let selected {
                        Text(verbatim: selected.name + " · " + selected.language)
                    } else {
                        Text("Choose a voice")
                    }
                    Spacer()
                    if !active { Image(systemName: "chevron.forward").font(.caption) }
                }
                .padding(.horizontal, Theme.Spacing.lg)
                .frame(minHeight: 52)
                .readerControlSurface(in: Theme.Shape.control)
            }
            .accessibilityIdentifier("reader.voice")
            .disabled(active)
        }
        ViewThatFits(in: .horizontal) {
            HStack { choices(track) }
            VStack { choices(track) }
        }
        .disabled(active)
        if speaker.state == .unavailable { Text("Playback unavailable. Check the voice and audio output.") }
    }

    @ViewBuilder private func choices(_ track: SpeechTrack) -> some View {
        Menu {
            ForEach(tracks, id: \.locale) { item in
                Button {
                    if selection != item.locale {
                        selection = item.locale
                        voiceID = ""
                        speaker.stop()
                    }
                } label: {
                    Text(verbatim: SupportedLanguages.language(for: item.locale).name + " · " + item.label)
                }
            }
        } label: {
            VStack(spacing: Theme.Spacing.xs) {
                Label(SupportedLanguages.language(for: track.locale).name, systemImage: "globe")
                Text(verbatim: track.label).font(.caption)
            }
            .padding(.horizontal, Theme.Spacing.sm)
            .frame(maxWidth: .infinity, minHeight: 52)
            .readerControlSurface(in: Theme.Shape.control)
        }
        Menu {
            Picker("Speed", selection: $rate) {
                ForEach([Float(0.75), 1, 1.25, 1.5], id: \.self) { value in
                    Text(verbatim: value.formatted() + "×").tag(value)
                }
            }
        } label: {
            HStack {
                Text("Speed")
                Text(verbatim: rate.formatted() + "×")
            }
            .frame(maxWidth: .infinity, minHeight: 52)
            .readerControlSurface(in: Theme.Shape.control)
        }
    }
}
