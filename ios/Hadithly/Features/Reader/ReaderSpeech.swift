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
                .presentationDetents([.height(96)])
                .presentationDragIndicator(.visible)
            } else {
                setup.presentationDetents([.fraction(0.72), .large])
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
        NavigationStack {
            Form {
                Section {
                    if active {
                        Button {
                            expanded = false
                        } label: {
                            HStack {
                                Text(verbatim: reference)
                                Spacer()
                                Image(systemName: "chevron.down")
                            }
                        }
                        .accessibilityIdentifier("reader.speech.collapse")
                        .disabled(typeSize.isAccessibilitySize)
                        ProgressView(value: speaker.progress).accessibilityLabel("Read aloud")
                    } else {
                        Text(verbatim: reference)
                    }
                    Text("Synthetic speech. Pronunciation may be inaccurate.").font(.footnote)
                }
                if let track = tracks.first(where: { $0.locale == selection }) ?? tracks.first {
                    controls(track)
                }
            }
            .navigationTitle("Read aloud")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Button("Done") {
                    speaker.stop()
                    dismiss()
                }
            }
        }
    }

    @ViewBuilder private func controls(_ track: SpeechTrack) -> some View {
        let voices = track.voices
        Section {
            Picker(
                "Language",
                selection: Binding(
                    get: { track.locale },
                    set: {
                        selection = $0
                        voiceID = ""
                        speaker.stop()
                    })
            ) {
                ForEach(tracks, id: \.locale) { item in
                    Text(verbatim: SupportedLanguages.language(for: item.locale).name + " · " + item.label).tag(
                        item.locale)
                }
            }
            if voices.isEmpty {
                Text("No offline voice for this language. Check speech settings.")
            } else {
                Picker("Voice", selection: $voiceID) {
                    Text("Choose a voice").tag("")
                    ForEach(voices, id: \.identifier) { voice in
                        Text(verbatim: voice.name + " · " + voice.language).tag(voice.identifier)
                    }
                }
                .accessibilityIdentifier("reader.voice")
                Picker("Speed", selection: $rate) {
                    ForEach([Float(0.75), 1, 1.25, 1.5], id: \.self) { value in
                        Text(verbatim: value.formatted() + "×").tag(value)
                    }
                }
            }
        }.disabled(active)
        Section {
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
                Button {
                    speaker.stop()
                } label: {
                    Label("Stop", systemImage: "stop.fill")
                }
            } else {
                Button {
                    speaker.play(track, voiceID: voiceID, rate: rate)
                } label: {
                    Label("Play", systemImage: "play.fill")
                }.disabled(voiceID.isEmpty || phase != .active)
                if speaker.state == .unavailable { Text("Playback unavailable. Check the voice and audio output.") }
            }
        }
    }
}
