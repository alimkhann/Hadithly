import Foundation
import Observation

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

@Observable
final class FeedbackAttachment<Image>: Identifiable {
    enum Entry { case settings, shake }
    let entry: Entry
    private(set) var image: Image?
    private(set) var pending: UUID?
    private(set) var failed = false

    init(_ entry: Entry, capture: () -> Image?) {
        self.entry = entry
        image = entry == .shake ? capture() : nil
    }

    func begin() -> UUID {
        let token = UUID()
        pending = token
        failed = false
        return token
    }

    func finish(_ token: UUID, image: Image?) {
        guard pending == token else { return }
        pending = nil
        self.image = image
        failed = image == nil
    }

    func clear() {
        pending = nil
        image = nil
        failed = false
    }
}
