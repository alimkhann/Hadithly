import SwiftUI

struct ContinueReadingProgress: Equatable {
    let ordinal: Int
    let total: Int

    init?(ordinal: String?, total: Double?) {
        guard let ordinal, ordinal.utf8.allSatisfy({ (48...57).contains($0) }),
            let ordinal = Int(ordinal), ordinal > 0,
            let total, let total = Int(exactly: total), ordinal <= total
        else { return nil }
        self.ordinal = ordinal
        self.total = total
    }

    var fraction: Double { Double(ordinal) / Double(total) }

    func label(locale: Locale) -> String {
        String(
            format: AppLocalization.string("Hadith %1$@ of %2$@", locale: locale), locale: locale,
            ordinal.formatted(.number.locale(locale)), total.formatted(.number.locale(locale)))
    }
}
