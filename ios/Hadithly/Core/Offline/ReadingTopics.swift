import Foundation

struct ReadingTopics: Decodable, Sendable {
    private struct Entry: Decodable, Sendable {
        let canonicalId: String
        let topics: [String]
    }

    private let presentationEnabled: Bool?
    private let manifestSHA256: String
    private let labels: [String: [String: String]]
    private let entries: [Entry]

    private static let bundled: ReadingTopics? = {
        #if DEBUG
        guard let url = Bundle.main.url(forResource: "reading-topics", withExtension: "json"),
            let data = try? Data(contentsOf: url)
        else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
        #else
        return nil
        #endif
    }()

    static func catalog(for digest: String) -> ReadingTopics? {
        catalog(for: digest, candidate: bundled)
    }

    static func catalog(for digest: String, candidate: ReadingTopics?) -> ReadingTopics? {
        guard candidate?.presentationEnabled == true, candidate?.manifestSHA256 == digest else { return nil }
        return candidate
    }

    func matches(_ text: String) -> [String] {
        let query = LayeredSearchIndex.key(text)
        let topics = Set(
            labels.values.flatMap { names in
                names.filter { $0.key != "prefix" && LayeredSearchIndex.key($0.value) == query }.keys
            })
        return entries.filter { !topics.isDisjoint(with: $0.topics) }.map(\.canonicalId)
    }

    func caption(id: String, language: String) -> String? {
        guard let entry = entries.first(where: { $0.canonicalId == id }), !entry.topics.isEmpty,
            let names = labels[language] ?? labels["en"], let prefix = names["prefix"]
        else { return nil }
        let titles = entry.topics.compactMap { names[$0] }
        guard titles.count == entry.topics.count else { return nil }
        return ([prefix] + titles).joined(separator: " · ")
    }
}
