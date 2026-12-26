import Foundation
import Observation

enum AutomaticTranslationAudience: Equatable {
    case guest
    case account(LibrarySyncSession)

    var key: String {
        switch self {
        case .guest: "guest"
        case .account(let session): Self.accountKey(session.subject)
        }
    }

    static func accountKey(_ subject: String) -> String { "account." + subject }
}

struct TranslationDisclosure {
    let id = UUID()
    let audience: AutomaticTranslationAudience
    var enabled: Bool
}

/// Persists the F2 reader preference contract and performs the one-time
/// migration from the legacy single-language settings. The stored payload is
/// a versioned JSON blob under "reader.preferences.v1"; the legacy keys
/// ("user.preferredLanguage", "reader.arabicFontSize") stay readable for the
/// migration and keep being written for backend compatibility.
@MainActor
@Observable
final class PreferencesStore {
    private static let automaticKey = "reader.automaticTranslation.v2"
    @ObservationIgnored var translationAudience: () -> AutomaticTranslationAudience? = { nil }
    @ObservationIgnored private var acceptedTranslationDisclosures: Set<UUID> = []
    private var automaticChoices: [String: Bool]
    static let storeKey = "reader.preferences.v1"
    static let publisherExplanationKey = "reader.publisherExplanation.local.v1"
    static let localTypographyKey = "reader.typography.local.v1"
    static let arabicMarginKey = "reader.arabicMargin.local.v1"
    static let translationWordSpacingKey = "reader.translationWordSpacing.local.v1"
    static let translationJustifiedKey = "reader.translationJustified.local.v1"
    static let arabicJustifiedKey = "reader.arabicJustified.local.v1"
    static let arabicWordSpacingKey = "reader.arabicWordSpacing.local.v1"
    static let translationTrackingKey = "reader.translationTracking.local.v1"
    static let translationMarginKey = "reader.translationMargin.local.v1"
    static let appSceneKey = "scenery.app"
    static let localAppearanceKey = "reader.appearance.local.v1"
    static let legacyLanguageKey = "user.preferredLanguage"
    static let legacyArabicFontSizeKey = "reader.arabicFontSize"

    struct MigrationResult: Equatable {
        let preferences: ReaderPreferences
        /// True when the seed came from the legacy language key.
        let seededFromLegacy: Bool
    }

    private(set) var preferences: ReaderPreferences

    /// Fired after every explicit local change (not after server adoption).
    var onPreferencesChanged: ((ReaderPreferences) -> Void)?

    private let userDefaults: UserDefaults

    init(userDefaults: UserDefaults = .standard, preferredLanguages: [String] = Locale.preferredLanguages) {
        self.userDefaults = userDefaults
        let legacyLanguage = userDefaults.string(forKey: Self.legacyLanguageKey)
        let legacySize = userDefaults.object(forKey: Self.legacyArabicFontSizeKey) as? Double
        let result = Self.migrate(
            storedJSON: userDefaults.string(forKey: Self.storeKey),
            legacyLanguage: legacyLanguage,
            legacyArabicFontSize: legacySize
        )
        self.preferences = result.preferences
        self.automaticChoices = userDefaults.dictionary(forKey: Self.automaticKey) as? [String: Bool] ?? [:]
        self.preferences.showsPublisherExplanation =
            userDefaults.object(forKey: Self.publisherExplanationKey) as? Bool ?? true
        self.preferences.appScene = userDefaults.string(forKey: Self.appSceneKey).flatMap(ReaderPreset.init(rawValue:))
        if let data = userDefaults.data(forKey: Self.localTypographyKey),
           let typography = try? JSONDecoder().decode(ReaderLocalTypography.self, from: data) {
            self.preferences.localTypography = typography.normalized
        }
        self.preferences.localTypography.arabicMargin = ReaderLocalTypography.normalizedMargin(userDefaults.integer(forKey: Self.arabicMarginKey))
        self.preferences.localTypography.translationWordSpacing = min(40, max(0, userDefaults.integer(forKey: Self.translationWordSpacingKey)))
        self.preferences.localTypography.translationJustified = userDefaults.bool(forKey: Self.translationJustifiedKey)
        self.preferences.localTypography.arabicJustified = userDefaults.bool(forKey: Self.arabicJustifiedKey)
        self.preferences.localTypography.arabicWordSpacing = min(40, max(0, userDefaults.integer(forKey: Self.arabicWordSpacingKey)))
        self.preferences.localTypography.translationTracking = min(10, max(0, userDefaults.integer(forKey: Self.translationTrackingKey)))
        self.preferences.localTypography.translationMargin = ReaderLocalTypography.normalizedMargin(userDefaults.integer(forKey: Self.translationMarginKey))
        if let data = userDefaults.data(forKey: Self.localAppearanceKey),
           let appearance = try? JSONDecoder().decode(ReaderLocalAppearance.self, from: data),
           appearance.projectedTheme == self.preferences.theme {
            self.preferences.localAppearance = appearance
        }
        if userDefaults.string(forKey: Self.storeKey) == nil, legacyLanguage == nil {
            let suggested = Self.suggestedLanguage(preferredLanguages)
            self.preferences.uiLocale = suggested
            self.preferences.translationLocale = suggested
        }
        userDefaults.set(
            (try? JSONEncoder().encode(self.preferences)).map { String(data: $0, encoding: .utf8) } ?? "",
            forKey: Self.storeKey
        )
    }

    /// One-time migration: an existing v1 payload wins (a later explicit
    /// choice is never reset); otherwise both locales seed from the legacy
    /// translation-language setting. With neither source, defaults to en/en.
    nonisolated static func migrate(
        storedJSON: String?,
        legacyLanguage: String?,
        legacyArabicFontSize: Double? = nil
    ) -> MigrationResult {
        if let storedJSON,
           let data = storedJSON.data(using: .utf8),
           let stored = try? JSONDecoder().decode(ReaderPreferences.self, from: data) {
            return MigrationResult(preferences: stored, seededFromLegacy: false)
        }
        if let legacyLanguage,
           let canonical = LocaleFallback.canonicalizeLocaleTag(legacyLanguage) {
            var preferences = ReaderPreferences()
            preferences.uiLocale = canonical
            preferences.translationLocale = canonical
            if let legacyArabicFontSize {
                preferences.arabicFontSize = min(
                    ReaderPreferences.maxArabicFontSize,
                    max(ReaderPreferences.minArabicFontSize, legacyArabicFontSize)
                )
            }
            return MigrationResult(preferences: preferences, seededFromLegacy: true)
        }
        return MigrationResult(preferences: ReaderPreferences(), seededFromLegacy: false)
    }

    // MARK: - Mutations
    nonisolated static func suggestedLanguage(_ preferred: [String]) -> String {
        SupportedLanguages.preferredCode(preferred) ?? "en"
    }

    func setUILocale(_ code: String) {
        guard let canonical = LocaleFallback.canonicalizeLocaleTag(code) else { return }
        update { $0.uiLocale = canonical }
    }

    var readerSnapshot: ReaderPreferences {
        var snapshot = preferences
        snapshot.automaticTranslationChoice = translationAudience().map { automaticChoices[$0.key] ?? true }
        return snapshot
    }

    func translationDisclosure() -> TranslationDisclosure? {
        guard let audience = translationAudience() else { return nil }
        return TranslationDisclosure(audience: audience, enabled: automaticChoices[audience.key] ?? true)
    }

    func acceptTranslationDisclosure(_ draft: TranslationDisclosure, for audience: AutomaticTranslationAudience) {
        guard translationAudience() == audience, !acceptedTranslationDisclosures.contains(draft.id) else { return }
        if draft.audience != audience {
            guard draft.audience == .guest, case .account = audience,
                automaticChoices[draft.audience.key] == nil,
                !draft.enabled || automaticChoices[audience.key] == nil
            else { return }
        }
        acceptedTranslationDisclosures.insert(draft.id)
        setAutomaticTranslation(draft.enabled, for: audience)
    }

    func setAutomaticTranslation(_ enabled: Bool, for audience: AutomaticTranslationAudience) {
        guard translationAudience() == audience, automaticChoices[audience.key] != enabled else { return }
        automaticChoices[audience.key] = enabled
        userDefaults.set(automaticChoices, forKey: Self.automaticKey)
    }

    func clearAutomaticTranslation(subject: String) {
        guard automaticChoices.removeValue(forKey: AutomaticTranslationAudience.accountKey(subject)) != nil else {
            return
        }
        userDefaults.set(automaticChoices, forKey: Self.automaticKey)
    }

    func setTranslationLocale(_ code: String) {
        guard let canonical = LocaleFallback.canonicalizeLocaleTag(code) else { return }
        update { $0.translationLocale = canonical }
        userDefaults.set(canonical, forKey: Self.legacyLanguageKey)
    }

    func setReadingDirection(_ direction: ReadingDirection) {
        update { $0.readingDirection = direction }
    }

    func setAppScene(_ scene: ReaderPreset, dark: Bool) {
        let theme = scene.sceneTheme(dark: dark)
        if preferences.appTheme == theme {
            preferences.appScene = scene
            if !preferences.usesSeparateReaderTheme { preferences.localAppearance = nil }
            persist()
            return
        }
        update {
            $0.appScene = scene
            $0.appTheme = theme
            if !$0.usesSeparateReaderTheme {
                $0.readerTheme = theme
                $0.localAppearance = nil
            }
        }
    }

    func setReaderScene(_ scene: ReaderPreset, dark: Bool) {
        let theme = scene.sceneTheme(dark: dark)
        let appearance = ReaderLocalAppearance(
            preset: scene, appearance: dark ? .dark : .light, projectedTheme: theme, presetSelected: false
        )
        if preferences.usesSeparateReaderTheme, preferences.readerTheme == theme {
            preferences.localAppearance = appearance
            persist()
            return
        }
        update {
            $0.usesSeparateReaderTheme = true
            $0.readerTheme = theme
            $0.localAppearance = appearance
        }
    }

    func useAppSceneForReader() {
        update {
            $0.usesSeparateReaderTheme = false
            $0.localAppearance = nil
            $0.readerTheme = $0.appTheme
        }
    }

    func setTheme(_ theme: ReaderTheme) {
        update {
            $0.appScene = nil
            $0.appTheme = theme
            if !$0.usesSeparateReaderTheme { $0.readerTheme = theme }
        }
    }

    func setSeparateReaderTheme(_ enabled: Bool) { update { $0.usesSeparateReaderTheme = enabled } }
    func setReaderTheme(_ theme: ReaderTheme) { update { $0.readerTheme = theme } }
    func setReaderAppearance(_ appearance: ReaderAppearance) {
        var next = preferences
        let preset = next.localAppearance?.preset ?? (next.theme == .paper ? .paper : .original)
        next.localAppearance = ReaderLocalAppearance(preset: preset, appearance: appearance, projectedTheme: next.theme, presetSelected: next.localAppearance == nil ? false : next.localAppearance?.presetSelected)
        guard next != preferences else { return }
        preferences = next
        persist()
    }

#if DEBUG
    func resetLocalReaderAppearanceForUITest() {
        preferences.localAppearance = nil
        persist()
    }
#endif

    func selectReaderPreset(_ preset: ReaderPreset) {
        if preferences.localAppearance?.preset == preset, preferences.localAppearance?.presetSelected != false {
            if !preferences.usesSeparateReaderTheme {
                update { $0.readerTheme = $0.appTheme; $0.usesSeparateReaderTheme = true }
            }
            return
        }
        update {
            let appearance = $0.localAppearance?.appearance ?? .legacy($0.theme)
            $0.usesSeparateReaderTheme = true
            $0.readerTheme = preset.legacyTheme
            $0.arabicFont = preset.fonts.arabic
            $0.translationFont = preset.fonts.translation
            $0.localAppearance = ReaderLocalAppearance(preset: preset, appearance: appearance, projectedTheme: preset.legacyTheme, presetSelected: true)
        }
    }
    func setTranslationFontSize(_ size: Double) { update { $0.translationFontSize = min(22, max(14, size)) } }
    func setTranslationFont(_ font: TranslationFont) { update { $0.translationFont = font } }

    func setArabicType(font: ArabicFont, size: Double, bold: Bool? = nil, spacing: Int? = nil, margin: Int? = nil, justified: Bool? = nil, wordSpacing: Int? = nil) {
        updateType {
            $0.arabicFont = font
            $0.arabicFontSize = min(ReaderPreferences.maxArabicFontSize, max(ReaderPreferences.minArabicFontSize, size))
            if let bold { $0.localTypography.arabicBold = bold }
            if let spacing { $0.localTypography.arabicSpacing = ReaderLocalTypography.normalizedSpacing(spacing) }
            if let margin { $0.localTypography.arabicMargin = ReaderLocalTypography.normalizedMargin(margin) }
            if let justified { $0.localTypography.arabicJustified = justified }
            if let wordSpacing { $0.localTypography.arabicWordSpacing = min(40, max(0, wordSpacing)) }
        }
    }

    func setTranslationType(font: TranslationFont, size: Double, bold: Bool? = nil, spacing: Int? = nil, margin: Int? = nil, tracking: Int? = nil, wordSpacing: Int? = nil, justified: Bool? = nil) {
        updateType {
            $0.translationFont = font
            $0.translationFontSize = min(22, max(14, size))
            if let bold { $0.localTypography.translationBold = bold }
            if let spacing { $0.localTypography.translationSpacing = ReaderLocalTypography.normalizedSpacing(spacing) }
            if let margin { $0.localTypography.translationMargin = ReaderLocalTypography.normalizedMargin(margin) }
            if let tracking { $0.localTypography.translationTracking = min(10, max(0, tracking)) }
            if let wordSpacing { $0.localTypography.translationWordSpacing = min(40, max(0, wordSpacing)) }
            if let justified { $0.localTypography.translationJustified = justified }
        }
    }

    func stepVisibleTextSize(larger: Bool) {
        update {
            if $0.arabicVisible {
                $0.arabicFontSize = larger ? ArabicTypeSize.stepUp(from: $0.arabicFontSize) : ArabicTypeSize.stepDown(from: $0.arabicFontSize)
            }
            if $0.translationVisible {
                $0.translationFontSize = min(22, max(14, $0.translationFontSize + (larger ? 2 : -2)))
            }
        }
    }

    func setArabicFont(_ font: ArabicFont) {
        update { $0.arabicFont = font }
    }

    func setArabicFontSize(_ size: Double) {
        update {
            $0.arabicFontSize = min(
                ReaderPreferences.maxArabicFontSize,
                max(ReaderPreferences.minArabicFontSize, size)
            )
        }
    }

    func setReadingTextMode(_ mode: ReadingTextMode) {
        setVisibility(arabic: mode != .translation, translation: mode != .arabic)
    }

    /// Rejects the all-hidden state: the caller receives false instead of a
    /// preference update when both layers would be hidden.
    @discardableResult
    func setVisibility(arabic: Bool? = nil, translation: Bool? = nil) -> Bool {
        let nextArabic = arabic ?? preferences.arabicVisible
        let nextTranslation = translation ?? preferences.translationVisible
        guard nextArabic || nextTranslation else { return false }
        update {
            $0.arabicVisible = nextArabic
            $0.translationVisible = nextTranslation
        }
        return true
    }

    /// Adopts server-side preferences only when they are newer than the
    /// local state (last-write-wins by updatedAt). Does not re-emit
    /// onPreferencesChanged (no sync loop).
    func adoptServer(_ incoming: ReaderPreferences, preserveTranslationFont: Bool = false) {
        var incoming = incoming
        if preserveTranslationFont || preferences.translationFont.isDeviceOnly {
            incoming.translationFont = preferences.translationFont
        }
        incoming.automaticTranslationChoice = nil
        incoming.showsPublisherExplanation = preferences.showsPublisherExplanation
        incoming.localTypography = preferences.localTypography
        incoming.appScene = preferences.appScene
        incoming.localAppearance = incoming.theme == preferences.localAppearance?.projectedTheme
            ? preferences.localAppearance : nil
        guard let validated = try? ReaderPreferencesValidator.validated(incoming) else { return }
        guard validated.updatedAt > preferences.updatedAt else { return }
        preferences = validated
        persist()
        userDefaults.set(validated.translationLocale, forKey: Self.legacyLanguageKey)
    }

    // MARK: - Internals

    func setShowsPublisherExplanation(_ visible: Bool) {
        guard preferences.showsPublisherExplanation != visible else { return }
        userDefaults.set(visible, forKey: Self.publisherExplanationKey)
        preferences.showsPublisherExplanation = visible
    }

    private func updateType(_ mutate: (inout ReaderPreferences) -> Void) {
        var next = preferences
        mutate(&next)
        let syncedChanged = next.arabicFont != preferences.arabicFont || next.arabicFontSize != preferences.arabicFontSize
            || next.translationFont != preferences.translationFont || next.translationFontSize != preferences.translationFontSize
        guard next != preferences else { return }
        if syncedChanged { next.updatedAt = Date().timeIntervalSince1970 * 1000 }
        guard let validated = try? ReaderPreferencesValidator.validated(next) else { return }
        preferences = validated
        persist()
        if syncedChanged { onPreferencesChanged?(validated) }
    }

    private func update(_ mutate: (inout ReaderPreferences) -> Void) {
        var next = preferences
        mutate(&next)
        if let appearance = next.localAppearance, next.theme != appearance.projectedTheme {
            next.localAppearance = nil
        }
        next.updatedAt = Date().timeIntervalSince1970 * 1000
        guard let validated = try? ReaderPreferencesValidator.validated(next) else { return }
        preferences = validated
        persist()
        onPreferencesChanged?(validated)
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(preferences) else { return }
        userDefaults.set(String(data: data, encoding: .utf8) ?? "", forKey: Self.storeKey)
        userDefaults.set(preferences.appScene?.rawValue, forKey: Self.appSceneKey)
        if let typography = try? JSONEncoder().encode(preferences.localTypography) {
            userDefaults.set(typography, forKey: Self.localTypographyKey)
        }
        userDefaults.set(preferences.localTypography.translationWordSpacing, forKey: Self.translationWordSpacingKey)
        userDefaults.set(preferences.localTypography.translationJustified, forKey: Self.translationJustifiedKey)
        userDefaults.set(preferences.localTypography.arabicJustified, forKey: Self.arabicJustifiedKey)
        userDefaults.set(preferences.localTypography.arabicWordSpacing, forKey: Self.arabicWordSpacingKey)
        userDefaults.set(preferences.localTypography.translationTracking, forKey: Self.translationTrackingKey)
        userDefaults.set(preferences.localTypography.translationMargin, forKey: Self.translationMarginKey)
        userDefaults.set(preferences.localTypography.arabicMargin, forKey: Self.arabicMarginKey)
        if let appearance = preferences.localAppearance, let data = try? JSONEncoder().encode(appearance) {
            userDefaults.set(data, forKey: Self.localAppearanceKey)
        } else {
            userDefaults.removeObject(forKey: Self.localAppearanceKey)
        }
    }
}
