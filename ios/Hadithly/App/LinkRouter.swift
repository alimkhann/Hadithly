import Foundation
import Observation

struct CanonicalHadithLink: Equatable, Identifiable {
    static let host = "hadithly.app"
    static let pathPrefix = "/hadith/"

    let collectionSlug: String
    let providerHadithId: String
    var readerSource: ReaderTargetSource = .canonicalLink
    var dailyTarget: DailyReaderTarget? = nil

    var id: String { dailyTarget?.canonicalId ?? "\(collectionSlug)/\(providerHadithId)" }

    /// Display name from the seven-collection catalog; falls back to the
    /// slug when the backend adds a collection the catalog does not know.
    var collectionName: String {
        ReaderModels.collections.first { $0.slug == collectionSlug }?.name
            ?? collectionSlug
    }

    static func parse(_ url: URL) -> CanonicalHadithLink? {
        guard url.scheme == "https", url.host == host,
            let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
            !parts.percentEncodedPath.contains("%")
        else { return nil }
        var path = parts.percentEncodedPath
        if path.hasSuffix("/") { path.removeLast() }
        guard !path.hasSuffix("/") else { return nil }
        let components = path.split(separator: "/", omittingEmptySubsequences: false)
        guard components.count == 4 || components.count == 5,
            components[0].isEmpty, components[1] == "hadith"
        else { return nil }
        let slug = String(components[components.count - 2])
        let number = String(components[components.count - 1])
        guard var link = parse(collectionSlug: slug, providerHadithId: number) else { return nil }
        let providers = (parts.queryItems ?? []).filter { $0.name == "provider" }
        let provider: String
        if components.count == 5 {
            guard providers.isEmpty else { return nil }
            provider = String(components[2])
        } else {
            if providers.isEmpty { return link }
            guard providers.count == 1, let value = providers.first?.value else { return nil }
            provider = value
        }
        guard SyncPositionRowReaderTargetReferenceProvider(rawValue: provider) != nil else { return nil }
        link.dailyTarget = DailyReaderTarget(
            canonicalId: "\(provider):\(slug):\(number)",
            reference: .init(provider: provider, collectionSlug: slug, providerHadithId: number))
        return link
    }

    static func parse(collectionSlug: String, providerHadithId: String) -> CanonicalHadithLink? {
        guard (try? COLLECTION_SLUG_PATTERN.wholeMatch(in: collectionSlug)) != nil,
            (collectionSlug == "muslim" && providerHadithId == "0")
                || (try? PROVIDER_HADITH_ID_PATTERN.wholeMatch(in: providerHadithId)) != nil
        else { return nil }
        return CanonicalHadithLink(
            collectionSlug: collectionSlug,
            providerHadithId: providerHadithId
        )
    }

    private static let COLLECTION_SLUG_PATTERN = /^[a-z][a-z0-9-]{1,31}$/
    private static let PROVIDER_HADITH_ID_PATTERN = /^[1-9][0-9]{0,11}(\.[0-9]{1,12})*$/
}

/// Routes inbound Universal Links into the reader. Malformed or foreign
/// links are ignored silently — a bad link never displaces what the user
/// was doing. A well-formed link waits here until the tab view appears,
/// so a link opened before onboarding completes still lands in the reader.
@MainActor
@Observable
final class LinkRouter {
    private(set) var pendingLink: CanonicalHadithLink?
    private(set) var pendingContinueRequest: UUID?
    private(set) var pendingActivityWidget: ReadingWidgetDestination?
    private(set) var pendingPlusWidget: UUID?

    /// Handles an inbound URL. Returns whether it was a canonical link so
    /// debug surfaces can distinguish "ignored" from "queued".
    @discardableResult
    func handle(_ url: URL) -> Bool {
        if let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
            parts.scheme == "com.hadithly.app", parts.host == "plus", parts.path.isEmpty,
            parts.query == nil, parts.fragment == nil, parts.user == nil, parts.password == nil, parts.port == nil
        {
            pendingPlusWidget = UUID()
            return true
        }
        if let activity = ReadingWidgetDestination.parse(url) {
            pendingActivityWidget = activity
            return true
        }
        if url.scheme == "com.hadithly.app", url.host == "continue" {
            requestContinue()
            return true
        }
        if url.scheme == "com.hadithly.app", url.host == "daily" {
            guard let link = Self.widgetLink(url) else { return false }
            pendingLink = link
            return true
        }
        guard let link = CanonicalHadithLink.parse(url) else {
            return false
        }
        pendingLink = link
        return true
    }

    func consumePending() -> CanonicalHadithLink? {
        let link = pendingLink
        pendingLink = nil
        return link
    }

    func consumeActivityWidget() -> ReadingWidgetDestination? {
        defer { pendingActivityWidget = nil }
        return pendingActivityWidget
    }

    func consumePlusWidget() { pendingPlusWidget = nil }

    func requestContinue() { pendingContinueRequest = UUID() }

    func consumeContinueRequest() -> Bool {
        guard pendingContinueRequest != nil else { return false }
        pendingContinueRequest = nil
        return true
    }

    @discardableResult
    func handleNotification(_ userInfo: [AnyHashable: Any]) -> Bool {
        guard let slug = userInfo["collectionSlug"] as? String,
            let number = userInfo["providerHadithId"] as? String
        else { return false }
        let legacy = DailyReaderTarget.legacy(collectionSlug: slug, providerHadithId: number)
        let provider = userInfo["provider"] as? String
        let canonical = userInfo["canonicalId"] as? String
        guard (provider == nil) == (canonical == nil),
            let link = Self.dailyLink(
                slug: slug, number: number,
                provider: provider ?? legacy.reference.provider,
                canonical: canonical ?? legacy.canonicalId, source: .notification)
        else { return false }
        pendingLink = link
        return true
    }

    private static func widgetLink(_ url: URL) -> CanonicalHadithLink? {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        let path = parts.percentEncodedPath.split(separator: "/", omittingEmptySubsequences: false)
        let query = parts.queryItems ?? []
        guard path.count == 3, path[0].isEmpty, query.count == 2,
            let provider = query.first(where: { $0.name == "provider" })?.value,
            let canonical = query.first(where: { $0.name == "canonicalId" })?.value
        else { return nil }
        return dailyLink(
            slug: String(path[1]), number: String(path[2]), provider: provider, canonical: canonical, source: .widget)
    }

    private static func dailyLink(
        slug: String, number: String, provider: String, canonical: String, source: ReaderTargetSource
    ) -> CanonicalHadithLink? {
        guard var link = CanonicalHadithLink.parse(collectionSlug: slug, providerHadithId: number),
            !provider.isEmpty, provider.utf8.count <= 64, !provider.contains(":"),
            canonical == "\(provider):\(slug):\(number)"
        else { return nil }
        link.readerSource = source
        link.dailyTarget = DailyReaderTarget(
            canonicalId: canonical, reference: .init(provider: provider, collectionSlug: slug, providerHadithId: number)
        )
        return link
    }

}
