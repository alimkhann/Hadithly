#if DEBUG
enum ReaderFixturePage {
    static func contents(
        _ number: String, more: Bool = false, narrator: String? = nil, volume: String = "1",
        provider: String = "sunnah_now"
    ) -> ReaderPageResult {
        let hadith = ReaderHadith(
            _id: "fixture-" + number, provider: provider, canonicalId: "\(provider):bukhari:\(number)",
            providerHadithId: number, collectionSlug: "bukhari", volumeId: volume, chapterId: nil,
            arabicText: "نص تجريبي %@",
            englishText: provider == "sunnah_com"
                ? "Shared source text " + number : "Controlled original %@ text " + number,
            narrator: narrator,
            referenceDisplay: "Original %@ " + number, collectionName: "Original %@ مصدر", chapterName: nil,
            authenticity: ReaderAuthenticity(
                kind: "unknown", normalizedGrade: "unknown", claimScope: "hadith", sourceLabel: "Original %@",
                sourceName: "Fixture", sourceUrl: "", verificationMethod: "fixture"))
        return ReaderPageResult(
            items: [hadith], page: number == "57" ? 3 : number == "2" ? 2 : 1, pageSize: 1, totalPages: 3,
            hasMore: more, contentVersion: "cv1:contents-\(number)", paginationVersion: 1,
            pageKey: "pg1:contents-\(number)")
    }
}
#endif
