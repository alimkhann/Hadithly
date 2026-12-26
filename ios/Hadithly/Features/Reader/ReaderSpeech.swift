import AVFoundation
import SwiftUI

private struct ReaderSpeechVoiceTagsKey: EnvironmentKey {
    static let defaultValue: Set<String> = []
}

extension EnvironmentValues {
    var readerSpeechVoiceTags: Set<String> {
        get { self[ReaderSpeechVoiceTagsKey.self] }
        set { self[ReaderSpeechVoiceTagsKey.self] = newValue }
    }
}

extension Array where Element == SpeechTrack {
    func playable(with voiceTags: Set<String>) -> [SpeechTrack] {
        filter { track in voiceTags.contains(where: track.matches) }
    }
}

struct SpeechTrack: Hashable {
    let passage: String
    let locale: String
    let edition: String
    let label: String
    let text: String
    var expires: Double = .infinity

    func utterance(rate: Float) -> AVSpeechUtterance {
        let utterance = AVSpeechUtterance(string: text)
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * rate
        return utterance
    }

    func matches(_ language: String) -> Bool {
        let tag = locale.lowercased()
        let candidate = language.lowercased()
        return candidate == tag || (!tag.contains("-") && candidate.hasPrefix(tag + "-"))
            || isSpanishVoiceFallback(candidate)
    }

    func matchingVoices<T>(
        _ voices: [T], language: (T) -> String, orderedBy: (T, T) -> Bool = { _, _ in false }
    ) -> [T] {
        voices.filter { matches(language($0)) }.sorted {
            let left = isSpanishVoiceFallback(language($0))
            let right = isSpanishVoiceFallback(language($1))
            return left == right ? orderedBy($0, $1) : !left
        }
    }

    private func isSpanishVoiceFallback(_ language: String) -> Bool {
        locale.lowercased() == "es-419" && language.lowercased() == "es-mx"
    }

    private static var nativeVoices: [AVSpeechSynthesisVoice] {
        AVSpeechSynthesisVoice.speechVoices().filter {
            $0.identifier.hasPrefix("com.apple.") && !$0.voiceTraits.contains(.isPersonalVoice)
        }
    }

    static var nativeVoiceTags: Set<String> { Set(nativeVoices.map(\.language)) }

    var voices: [AVSpeechSynthesisVoice] {
        matchingVoices(Self.nativeVoices, language: \.language) { lhs, rhs in
            Self.voicePrecedes(
                (lhs.voiceTraits.contains(.isNoveltyVoice), lhs.quality.rawValue, lhs.identifier),
                (rhs.voiceTraits.contains(.isNoveltyVoice), rhs.quality.rawValue, rhs.identifier))
        }
    }

    static func voicePrecedes(
        _ lhs: (isNovelty: Bool, quality: Int, id: String), _ rhs: (isNovelty: Bool, quality: Int, id: String)
    ) -> Bool {
        if lhs.isNovelty != rhs.isNovelty { return !lhs.isNovelty }
        return lhs.quality == rhs.quality ? lhs.id < rhs.id : lhs.quality > rhs.quality
    }
}

private struct SpeechUtteranceIdentity: @unchecked Sendable {
    private let utterance: AVSpeechUtterance

    init(_ utterance: AVSpeechUtterance) {
        self.utterance = utterance
    }

    func matches(_ current: AVSpeechUtterance?) -> Bool {
        utterance === current
    }
}

@MainActor
final class ReaderSpeaker: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    enum State { case idle, playing, paused, finished, unavailable }
    @Published private(set) var state = State.idle
    @Published private(set) var progress = 0.0
    private let synth = AVSpeechSynthesizer()
    private var current: AVSpeechUtterance?
    private var expires = Double.infinity
    private let session = AVAudioSession.sharedInstance()

    func play(_ track: SpeechTrack, voiceID: String, rate: Float) {
        stop()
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
        let utterance = track.utterance(rate: rate)
        utterance.voice = voice
        expires = track.expires
        current = utterance
        synth.delegate = self
        state = .playing
        synth.speak(utterance)
    }

    func toggle() {
        if state == .playing, synth.pauseSpeaking(at: .immediate) {
            state = .paused
        } else if state == .paused, expires > Date.now.timeIntervalSince1970 * 1000, synth.continueSpeaking() {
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
        let length = utterance.speechString.utf16.count
        guard range.location < length else { return }
        let fraction = Double(range.location) / Double(length)
        applyToCurrentUtterance(utterance) { speaker in
            if speaker.state == .playing { speaker.progress = fraction }
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        applyToCurrentUtterance(utterance) { $0.stop(.finished) }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        applyToCurrentUtterance(utterance) { $0.stop(.unavailable) }
    }

    nonisolated private func applyToCurrentUtterance(
        _ utterance: AVSpeechUtterance,
        update: @escaping @MainActor @Sendable (ReaderSpeaker) -> Void
    ) {
        let identity = SpeechUtteranceIdentity(utterance)
        Task { @MainActor in
            guard identity.matches(current) else { return }
            update(self)
        }
    }
}

func readerSpeechSegmentFill(_ position: Int, current: Int, progress: Double) -> Double {
    position < current ? 1 : position == current ? progress : 0
}

extension ReaderModel {
    func showsArabicText(
        for hadith: ReaderHadith,
        language: String,
        preferences: ReaderPreferences,
        outcome: PublishedReadingOutcome?
    ) -> Bool {
        if language == "ar" || preferences.arabicVisible || arabicSearchPassage == hadith.canonicalId {
            return true
        }
        guard hadith.provider == "layered", preferences.translationVisible, !hadith.arabicText.isEmpty,
            case .unavailable(let reason) = outcome
        else { return false }
        if case .result = openedTranslation(for: hadith) { return false }
        return reason == .missingText || reason == .unavailable
    }

    func speechTracks(for hadith: ReaderHadith, preferences: ReaderPreferences) -> [SpeechTrack] {
        let activeTranslation: ReaderTranslation?
        if case .loaded(let value) = translations[hadith.internalId] {
            activeTranslation = value
        } else {
            activeTranslation = nil
        }
        let showsOriginal = showsArabicText(
            for: hadith, language: language, preferences: preferences, outcome: mainOutcomes[hadith.internalId])
        let showsSelectedText =
            language != "ar" && (preferences.translationVisible || showsSearchTranslation(hadith.canonicalId))
        var tracks = [SpeechTrack]()
        if showsOriginal {
            tracks.append(
                SpeechTrack(
                    passage: hadith.internalId, locale: "ar",
                    edition: hadith.layeredArabicIndexSHA256 ?? hadith.provider,
                    label: hadith.layeredArabicEdition?.publisher ?? hadith.collectionName, text: hadith.arabicText))
        }
        if showsSelectedText {
            if let block = displayedTranslation(for: hadith),
                block.text.translationId == activeTranslation?.translationId,
                block.text.translation.utf8.elementsEqual((activeTranslation?.translation ?? "").utf8)
            {
                tracks.append(
                    SpeechTrack(
                        passage: hadith.internalId, locale: block.locale,
                        edition: block.digest, label: block.text.sourceLabel, text: block.text.translation,
                        expires: block.expiresAt))
            } else if hadith.provider != "layered", !isLocalPreview,
                let edition = hadith.sourceEditions?[language]?.first, edition.rights.display,
                edition.rights.offline, let text = edition.text
            {
                tracks.append(
                    SpeechTrack(
                        passage: hadith.internalId, locale: language,
                        edition: edition.source.snapshotSHA256, label: edition.source.label, text: text))
            } else if hadith.provider != "layered", !isLocalPreview, language == "en",
                activeTranslation?.source != "official",
                hadith.sourceEditions == nil, let english = hadith.englishText
            {
                tracks.append(
                    SpeechTrack(
                        passage: hadith.internalId, locale: language,
                        edition: hadith.provider, label: hadith.collectionName, text: english))
            } else if hadith.provider != "layered", hadith.sourceEditions == nil,
                let activeTranslation, activeTranslation.source == "official"
            {
                tracks.append(
                    SpeechTrack(
                        passage: hadith.internalId, locale: language,
                        edition: activeTranslation.translationId, label: activeTranslation.sourceLabel,
                        text: activeTranslation.translation))
            }
        }
        return tracks.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

}

struct ReaderSpeechDock: View {
    let model: ReaderModel
    let preferences: ReaderPreferences
    @Environment(\.readerPalette) private var palette
    @Environment(\.readerSpeechVoiceTags) private var voiceTags
    @Environment(\.scenePhase) private var phase
    @Environment(\.dynamicTypeSize) private var size
    @StateObject private var speaker = ReaderSpeaker()
    @State private var expanded = true
    @State private var rate: Float = 1
    @State private var choices: [String: String] = [:]
    @State private var index = 0
    @State private var queue: [SpeechTrack] = []
    @State private var advancing = false

    private var row: ReaderHadith? {
        model.currentPageHadiths.first { $0.internalId == model.speechPassage }
    }

    private var sourceTracks: [SpeechTrack] {
        row.map { model.speechTracks(for: $0, preferences: preferences) } ?? []
    }

    private var tracks: [SpeechTrack] { sourceTracks.playable(with: voiceTags) }

    private var reference: String { row.map(ReaderSourceLabel.headerText(for:)) ?? "" }
    private var active: Bool { speaker.state == .playing || speaker.state == .paused }
    private var bilingual: Bool { queue.count == 2 }

    var body: some View {
        ZStack {
            if !expanded { compact }
        }
        .sheet(isPresented: $expanded, onDismiss: { if !active { close() } }) {
            panel
                .presentationDetents(
                    size.isAccessibilitySize ? [.large] : [.height(sourceTracks.count == 2 ? 420 : 352), .large]
                )
                .presentationDragIndicator(.visible)
        }
        .onAppear { load() }
        .onChange(of: sourceTracks) { previous, updated in
            if let passage = updated.first?.passage, passage != previous.first?.passage {
                load()
            } else {
                close()
            }
        }
        .onChange(of: speaker.state) { _, state in
            if state == .finished {
                if index + 1 < queue.count { start(index + 1) } else { close() }
            } else if state == .unavailable {
                model.speechHighlight = nil
                expanded = true
            } else if state == .idle && !expanded && !advancing {
                close()
            }
        }
        .onChange(of: model.readingBindingGeneration) { close() }
        .onChange(of: model.publishedProfile) { close() }
        .onChange(of: model.language) { close() }
        .onChange(of: phase) { if phase != .active { close() } }
        .onDisappear {
            speaker.stop()
            model.speechHighlight = nil
        }
        .onReceive(
            NotificationCenter.default.publisher(for: AVSpeechSynthesizer.availableVoicesDidChangeNotification)
        ) { _ in close() }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { _ in
            close()
        }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)) { note in
            if note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
                == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue
            {
                close()
            }
        }
        .task(id: sourceTracks) {
            guard let expiry = sourceTracks.map(\.expires).min(), expiry.isFinite else { return }
            while expiry > Date.now.timeIntervalSince1970 * 1000 {
                do {
                    try await Task.sleep(for: .seconds(min(3600, expiry / 1000 - Date.now.timeIntervalSince1970)))
                } catch { return }
            }
            close()
        }
    }

    private func load() {
        speaker.stop()
        model.speechHighlight = nil
        queue = tracks
        guard !sourceTracks.isEmpty else {
            close()
            return
        }
        index = 0
        for track in queue where choices[track.locale] == nil {
            choices[track.locale] = track.voices.first?.identifier
        }
        if advancing && !queue.isEmpty && queue.allSatisfy({ voice($0) != nil }) {
            start(0)
        } else {
            expanded = true
        }
        advancing = false
    }

    private func voice(_ track: SpeechTrack) -> AVSpeechSynthesisVoice? {
        track.voices.first { $0.identifier == choices[track.locale] }
    }

    private func start(_ position: Int) {
        guard queue.indices.contains(position), queue == tracks, phase == .active else {
            close()
            return
        }
        index = position
        let track = queue[position]
        guard let id = choices[track.locale], voice(track) != nil else {
            speaker.stop()
            model.speechHighlight = nil
            expanded = true
            return
        }
        speaker.play(track, voiceID: id, rate: rate)
        model.speechHighlight = active ? track.passage : nil
        if active { expanded = false }
    }

    private func close() {
        advancing = false
        speaker.stop()
        model.speechHighlight = nil
        model.speechPassage = nil
    }

    private func neighbor(_ delta: Int) -> ReaderHadith? {
        let rows = model.currentPageHadiths
        guard let current = rows.firstIndex(where: { $0.internalId == model.speechPassage }) else { return nil }
        if rows.indices.contains(current + delta) { return rows[current + delta] }
        let page = model.renderedNeighbor(delta < 0 ? .previous : .next)?.payload
        return delta < 0 ? page?.items.last : page?.items.first
    }

    private func move(_ delta: Int) {
        guard let target = neighbor(delta) else { return }
        advancing = speaker.state == .playing
        speaker.stop()
        if !model.currentPageHadiths.contains(target) {
            guard let page = model.renderedNeighbor(delta < 0 ? .previous : .next),
                model.commitRenderedPage(page), model.currentPageHadiths.contains(target)
            else {
                close()
                return
            }
        }
        model.speechPassage = target.internalId
    }

    private var compact: some View {
        HStack(spacing: 0) {
            Button {
                expanded = true
            } label: {
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    Text(verbatim: reference)
                        .appFont(.caption, weight: .semibold)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    rail(0)
                }
                .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                .contentShape(Rectangle())
            }
            .accessibilityLabel(Text(verbatim: reference) + Text(verbatim: ", ") + Text("Show reader controls"))
            .accessibilityValue(segmentPercent(0))
            .accessibilityIdentifier("reader.speech.expand")
            if bilingual { translationSegment(compact: true).frame(width: 44).padding(.leading, Theme.Spacing.xs) }
            if active { toggle }
            closeButton
        }
        .padding(.leading, Theme.Spacing.lg)
        .padding(.trailing, Theme.Spacing.xs)
        .overlay(alignment: .top) {
            Capsule().fill(palette.textSecondary).frame(width: 32, height: 4).padding(.top, 5).allowsHitTesting(false)
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
        .foregroundStyle(palette.textPrimary)
        .readerControlSurface(in: Capsule())
        .simultaneousGesture(
            DragGesture(minimumDistance: 12).onEnded { gesture in
                if gesture.translation.height < -12 { expanded = true }
            }
        )
        .accessibilityHidden(expanded)
    }

    private var closeButton: some View {
        Button(action: close) {
            Label("Close player", systemImage: "xmark").frame(width: 44, height: 44).contentShape(Rectangle())
        }.labelStyle(.iconOnly)
    }

    private var toggle: some View {
        Button {
            speaker.toggle()
        } label: {
            Group {
                if speaker.state == .paused {
                    Label("Resume", systemImage: "play.fill")
                } else {
                    Label("Pause", systemImage: "pause.fill")
                }
            }.frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .labelStyle(.iconOnly)
    }

    private func segmentFill(_ position: Int) -> Double {
        readerSpeechSegmentFill(position, current: index, progress: speaker.progress)
    }

    private func segmentPercent(_ position: Int) -> String {
        segmentFill(position).formatted(.percent.precision(.fractionLength(0)))
    }

    private func rail(_ position: Int) -> some View {
        let fill = segmentFill(position)
        return GeometryReader { proxy in
            Capsule().fill(palette.textSecondary.opacity(0.32))
                .overlay(alignment: .leading) {
                    Capsule().fill(palette.textPrimary)
                        .frame(width: max(position == index ? 4 : 0, proxy.size.width * fill))
                }
        }
        .frame(height: 3)
        .accessibilityHidden(true)
    }

    private func translationSegment(compact: Bool) -> some View {
        let item = queue[1]
        let language = SupportedLanguages.language(for: item.locale).name
        let title = compact ? String(item.locale.prefix(2)).uppercased() : language
        return Button {
            if index == 0 { start(1) } else if compact { expanded = true }
        } label: {
            VStack(spacing: Theme.Spacing.xs) {
                HStack(spacing: Theme.Spacing.xs) {
                    Text(verbatim: title).lineLimit(1).minimumScaleFactor(0.75)
                    if index == 0 {
                        Image(systemName: "forward.end.fill").font(.caption2)
                    }
                }
                .appFont(.caption, weight: .semibold)
                .foregroundStyle(index == 1 ? palette.textPrimary : palette.interactive)
                .frame(maxWidth: .infinity, alignment: .trailing)
                rail(1)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(Text(verbatim: language))
        .accessibilityHint(index == 0 ? Text("Skip to translation") : Text(""))
        .accessibilityValue(segmentPercent(1))
        .accessibilityIdentifier(index == 0 ? "reader.speech.translation" : "reader.speech.translated")
        .disabled(index == 1 && !compact)
    }

    private var timeline: some View {
        HStack(spacing: Theme.Spacing.sm) {
            if let first = queue.first {
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    Text(verbatim: SupportedLanguages.language(for: first.locale).name)
                        .appFont(.caption, weight: .semibold)
                    rail(0)
                }
                .accessibilityElement(children: .combine)
                .accessibilityValue(segmentPercent(0))
            }
            if bilingual { translationSegment(compact: false) }
        }
    }

    private var panel: some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.md) {
                HStack {
                    if active {
                        Button {
                            expanded = false
                        } label: {
                            Text(verbatim: reference).frame(minHeight: 44)
                        }.accessibilityHint("Hide reader controls")
                    } else {
                        Text(verbatim: reference)
                    }
                    Spacer()
                    closeButton.readerControlSurface(in: Circle())
                }
                .appFont(.headline)
                timeline
                HStack(spacing: Theme.Spacing.xl) {
                    Button {
                        move(-1)
                    } label: {
                        Label("Previous hadith", systemImage: "backward.end.fill").frame(width: 48, height: 48)
                    }.disabled(neighbor(-1) == nil)
                    if active {
                        toggle
                    } else {
                        Button {
                            start(index)
                        } label: {
                            Label("Play", systemImage: "play.fill").frame(width: 56, height: 56).readerControlSurface(
                                in: Circle())
                        }.disabled(!queue.indices.contains(index) || voice(queue[index]) == nil)
                    }
                    Button {
                        move(1)
                    } label: {
                        Label("Next hadith", systemImage: "forward.end.fill").frame(width: 48, height: 48)
                    }.disabled(neighbor(1) == nil)
                }.font(.title).labelStyle(.iconOnly)
                if preferences.translationVisible && model.language != "ar"
                    && sourceTracks.allSatisfy({ $0.locale == "ar" })
                {
                    Text("Translation unavailable for this passage")
                }
                ForEach(sourceTracks, id: \.locale) { track in voiceRow(track) }
                HStack {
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
                        .frame(maxWidth: .infinity, minHeight: 48).readerControlSurface(in: Theme.Shape.control)
                    }.disabled(active)
                }
                if speaker.state == .unavailable { Text("Playback unavailable. Check the voice and audio output.") }
                Text("Synthetic speech. Pronunciation may be inaccurate.").appFont(.footnote).foregroundStyle(
                    palette.textSecondary)
            }
            .padding(.horizontal, Theme.Spacing.lg)
            .padding(.vertical, Theme.Spacing.md)
        }
        .sheetTopEdgeBlur()
        .buttonStyle(.plain)
        .foregroundStyle(palette.textPrimary)
    }

    private func voiceRow(_ track: SpeechTrack) -> some View {
        let voices = track.voices.filter { voiceTags.contains($0.language) }
        let language = SupportedLanguages.language(for: track.locale).name
        return Menu {
            ForEach(voices, id: \.identifier) { option in
                Button {
                    choices[track.locale] = option.identifier
                } label: {
                    Text(verbatim: option.name + " · " + option.language)
                }
            }
        } label: {
            HStack {
                Image(systemName: queue.indices.contains(index) && track == queue[index] ? "waveform" : "globe")
                VStack(alignment: .leading) {
                    Text(verbatim: language + " · " + track.label).appFont(.caption)
                    if let current = voices.first(where: { $0.identifier == choices[track.locale] }) {
                        Text(verbatim: current.name + " · " + current.language)
                    } else {
                        Text("No offline voice for this language. Check speech settings.")
                    }
                }
                Spacer()
                if !active && !voices.isEmpty { Image(systemName: "chevron.forward").font(.caption) }
            }
            .padding(.horizontal, Theme.Spacing.lg)
            .frame(minHeight: 52)
            .readerControlSurface(in: Theme.Shape.control)
        }
        .disabled(active || voices.isEmpty)
        .accessibilityIdentifier("reader.voice." + track.locale)
    }
}
