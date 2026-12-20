import Foundation

struct BetaFeedbackDraft {
    static let maximumCharacters = 1_000

    static func isEnabled(in info: [String: Any]?) -> Bool {
        info?["HadithlyReleaseChannel"] as? String == "external-beta"
    }

    let text: String
    let build: String

    init(text: String, info: [String: Any]?) {
        self.text = String(text.prefix(Self.maximumCharacters)).trimmingCharacters(in: .whitespacesAndNewlines)
        let version = info?["CFBundleShortVersionString"] as? String ?? "–"
        let number = info?["CFBundleVersion"] as? String ?? "–"
        build = "Hadithly \(version) (\(number))"
    }

    var canOpen: Bool { !text.isEmpty }
    var body: String { "\(text)\r\n\r\n\(build)" }
}
