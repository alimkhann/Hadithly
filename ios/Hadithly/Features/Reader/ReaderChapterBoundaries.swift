import Foundation

enum ReaderChapterBoundaries {
    static func openingIndices(in hadiths: [ReaderHadith]) -> Set<Int> {
        var openings = Set<Int>()
        var previousName: String?
        for (index, hadith) in hadiths.enumerated() {
            let name = hadith.chapterName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !name.isEmpty && name != previousName {
                openings.insert(index)
            }
            previousName = name.isEmpty ? previousName : name
        }
        return openings
    }
}
