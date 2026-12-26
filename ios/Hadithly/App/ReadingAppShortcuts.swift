import AppIntents
import Observation
import SwiftUI

enum ReadingShortcut: Equatable {
    case daily, resume, library, saved, goal

    var tab: Int {
        switch self {
        case .library: return 1
        case .saved: return 2
        default: return 0
        }
    }

    static func spokenAppName(in bundle: Bundle = .main) -> String {
        for key in ["CFBundleDisplayName", "CFBundleName"] {
            if let value = bundle.object(forInfoDictionaryKey: key) as? String, !value.isEmpty { return value }
        }
        return "Hadithly"
    }
}

/// Only a navigation request crosses the intent boundary. No reading state,
/// account identity, credentials or content is exposed to Shortcuts.
@MainActor
@Observable
final class ReadingShortcutInbox {
    static let shared = ReadingShortcutInbox()

    private(set) var pending: ReadingShortcut?
    func enqueue(_ shortcut: ReadingShortcut) { pending = shortcut }

    func take(active: Bool, verified: Bool) -> ReadingShortcut? {
        guard active, verified, let pending else { return nil }
        self.pending = nil
        return pending
    }
}

#if !FAWAZ_PREVIEW
struct ShowDailyHadithIntent: AppIntent {
    static let title: LocalizedStringResource = "Show daily hadith"
    static let description = IntentDescription("Open Hadithly and show today's daily hadith.")
    static let openAppWhenRun = true
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication

    @MainActor func perform() async throws -> some IntentResult {
        ReadingShortcutInbox.shared.enqueue(.daily)
        return .result()
    }
}

struct ContinueHadithReadingIntent: AppIntent {
    static let title: LocalizedStringResource = "Continue reading"
    static let description = IntentDescription("Return to your last available reading position in Hadithly.")
    static let openAppWhenRun = true
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication

    @MainActor func perform() async throws -> some IntentResult {
        ReadingShortcutInbox.shared.enqueue(.resume)
        return .result()
    }
}

struct OpenHadithLibraryIntent: AppIntent {
    static let title: LocalizedStringResource = "Library"
    static let description = IntentDescription("Open the Hadithly collections library.")
    static let openAppWhenRun = true
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication

    @MainActor func perform() async throws -> some IntentResult {
        ReadingShortcutInbox.shared.enqueue(.library)
        return .result()
    }
}

struct OpenSavedHadithsIntent: AppIntent {
    static let title: LocalizedStringResource = "Saved"
    static let description = IntentDescription("Open the Saved tab in Hadithly.")
    static let openAppWhenRun = true
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication

    @MainActor func perform() async throws -> some IntentResult {
        ReadingShortcutInbox.shared.enqueue(.saved)
        return .result()
    }
}

struct ShowReadingGoalIntent: AppIntent {
    static let title: LocalizedStringResource = "Reading goal"
    static let description = IntentDescription("Open Hadithly and show your reading goal.")
    static let openAppWhenRun = true
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication

    @MainActor func perform() async throws -> some IntentResult {
        ReadingShortcutInbox.shared.enqueue(.goal)
        return .result()
    }
}

struct HadithlyReadingShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ShowDailyHadithIntent(),
            phrases: ["Show daily hadith in \(.applicationName)"],
            shortTitle: "Daily hadith", systemImageName: "book")
        AppShortcut(
            intent: ContinueHadithReadingIntent(),
            phrases: ["Continue reading in \(.applicationName)"],
            shortTitle: "Continue reading", systemImageName: "book.pages")
        AppShortcut(
            intent: OpenHadithLibraryIntent(),
            phrases: ["Open library in \(.applicationName)"],
            shortTitle: "Library", systemImageName: "books.vertical")
        AppShortcut(
            intent: OpenSavedHadithsIntent(),
            phrases: ["Show saved hadiths in \(.applicationName)"],
            shortTitle: "Saved", systemImageName: "bookmark")
        AppShortcut(
            intent: ShowReadingGoalIntent(),
            phrases: ["Show reading goal in \(.applicationName)"],
            shortTitle: "Reading goal", systemImageName: "target")
    }
}

#endif

/// Launches the system Shortcuts app. Registered intents remain discoverable
/// there independently of this settings screen.
struct ReadingShortcutsSettingsView: View {
    @Environment(\.locale) private var locale
    @Environment(\.readerPalette) private var palette

    var body: some View {
        SettingsList("Siri & Shortcuts") {
            Section {
                phrase("Daily hadith", key: "Show daily hadith in ${applicationName}", symbol: "book")
                phrase("Continue reading", key: "Continue reading in ${applicationName}", symbol: "book.pages")
                phrase("Library", key: "Open library in ${applicationName}", symbol: "books.vertical")
                phrase("Saved", key: "Show saved hadiths in ${applicationName}", symbol: "bookmark")
                phrase("Reading goal", key: "Show reading goal in ${applicationName}", symbol: "target")
            }
            Section {
                Link(destination: URL(string: "shortcuts://")!) {
                    HStack {
                        Label("Open Shortcuts", systemImage: "square.on.square")
                            .appFont(.body)
                            .foregroundStyle(palette.textPrimary)
                        Spacer()
                        Image(systemName: "arrow.up.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(palette.textSecondary)
                    }
                    .frame(minHeight: 44)
                }
                .accessibilityIdentifier("settings.shortcuts.open")
            }
        }
    }

    private func phrase(_ title: LocalizedStringKey, key: String, symbol: String) -> some View {
        // Reuse the actual registered AppShortcut phrase and locale, not
        // a separate approximation that Siri cannot recognize.
        let format = String(localized: String.LocalizationValue(key), table: "AppShortcuts", locale: locale)
        let spoken = format.replacingOccurrences(of: "${applicationName}", with: ReadingShortcut.spokenAppName())
        return Label {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).appFont(.body)
                Text(spoken).appFont(.caption).foregroundStyle(palette.textSecondary)
            }
        } icon: {
            Image(systemName: symbol).frame(width: 24)
        }
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }
}
