import Foundation
import WidgetKit

struct DailyReaderTarget: Codable, Equatable, Sendable {
    struct Reference: Codable, Equatable, Sendable {
        var kind = "provider"
        let provider: String
        let collectionSlug: String
        let providerHadithId: String
    }

    let canonicalId: String
    let reference: Reference

    static func legacy(collectionSlug: String, providerHadithId: String) -> Self {
        .init(
            canonicalId: "sunnah_now:\(collectionSlug):\(providerHadithId)",
            reference: .init(
                provider: "sunnah_now", collectionSlug: collectionSlug, providerHadithId: providerHadithId))
    }

    var widgetURL: URL? {
        var parts = URLComponents()
        parts.scheme = "com.hadithly.app"
        parts.host = "daily"
        parts.path = "/\(reference.collectionSlug)/\(reference.providerHadithId)"
        parts.queryItems = [
            .init(name: "provider", value: reference.provider),
            .init(name: "canonicalId", value: canonicalId),
        ]
        return parts.url
    }
}

/// The only data a widget may read. It is intentionally separate from Saved
/// data: no account identifiers, notes, folders, or raw profile fields cross
/// this boundary.
struct WidgetDailySnapshot: Codable, Equatable {
    let collectionSlug: String
    let providerHadithId: String
    let reference: String
    let text: String
    let arabicText: String
    let locale: String
    let arabicVisible: Bool
    let translationVisible: Bool
    let isAI: Bool
    let sourceScope: String
    let localDate: String
    let timezone: String
    let isOffline: Bool
    let updatedAt: Date
    var readerTarget: DailyReaderTarget? = nil
    var authenticityMark: String? = nil
}

// BEGIN GENERATED WIDGET COPY
// Generated interface drafts; native review pending.
enum WidgetCopy {
    enum Key: String {
        case dailyTitle, dailyEmpty, dailyLocked, dailyAI, dailyOffline, dailyStale, continueTitle, continueResume,
            continueProgressPartial, continueProgressTotal, continueEmpty, continueLocked, continueStale,
            dailyGalleryDescription, continueGalleryDescription, notificationChannelTitle,
            notificationChannelDescription
    }
    private static let values: [String: [Key: String]] = [
        "en": [
            .dailyTitle: "Daily Hadith", .dailyEmpty: "Open Hadithly to prepare today’s hadith.",
            .dailyLocked: "Unlock Hadithly to view today’s hadith.", .dailyAI: "AI translation",
            .dailyOffline: "Saved offline copy", .dailyStale: "Update when opened", .continueTitle: "Continue Reading",
            .continueResume: "Resume reading", .continueProgressPartial: "Progress: Hadith %1$@",
            .continueProgressTotal: "Hadith %1$@ of %2$@", .continueEmpty: "Read a hadith to continue here.",
            .continueLocked: "Unlock your device to resume reading.",
            .continueStale: "Position will be checked when opened", .dailyGalleryDescription: "Read today’s hadith.",
            .continueGalleryDescription: "Pick up where you left off.", .notificationChannelTitle: "Daily Hadith",
            .notificationChannelDescription: "The daily hadith reminder",
        ],
        "ar": [
            .dailyTitle: "الحديث اليومي", .dailyEmpty: "افتح حديثلي لتحضير حديث اليوم.",
            .dailyLocked: "افتح قفل الجهاز لعرض حديث اليوم.", .dailyAI: "ترجمة بالذكاء الاصطناعي",
            .dailyOffline: "نسخة محفوظة دون اتصال", .dailyStale: "حدّث عند الفتح", .continueTitle: "متابعة القراءة",
            .continueResume: "استئناف القراءة", .continueProgressPartial: "التقدم: الحديث %1$@",
            .continueProgressTotal: "الحديث %1$@ من %2$@", .continueEmpty: "اقرأ حديثًا للمتابعة هنا.",
            .continueLocked: "افتح قفل الجهاز لمتابعة القراءة.", .continueStale: "سيُتحقق من الموضع عند الفتح",
            .dailyGalleryDescription: "اقرأ حديث اليوم.", .continueGalleryDescription: "تابع القراءة من حيث توقفت.",
            .notificationChannelTitle: "الحديث اليومي", .notificationChannelDescription: "تذكير الحديث اليومي",
        ],
        "ru": [
            .dailyTitle: "Хадис дня", .dailyEmpty: "Откройте Hadithly, чтобы подготовить хадис дня.",
            .dailyLocked: "Разблокируйте Hadithly, чтобы увидеть хадис дня.", .dailyAI: "Перевод ИИ",
            .dailyOffline: "Сохранённая офлайн-копия", .dailyStale: "Обновится при открытии",
            .continueTitle: "Продолжить чтение", .continueResume: "Продолжить чтение",
            .continueProgressPartial: "Прогресс: хадис %1$@", .continueProgressTotal: "Хадис %1$@ из %2$@",
            .continueEmpty: "Прочитайте хадис, чтобы продолжить здесь.",
            .continueLocked: "Разблокируйте устройство, чтобы продолжить чтение.",
            .continueStale: "Позиция будет проверена при открытии", .dailyGalleryDescription: "Читайте хадис дня.",
            .continueGalleryDescription: "Продолжайте с того места, где остановились.",
            .notificationChannelTitle: "Хадис дня", .notificationChannelDescription: "Напоминание о хадисе дня",
        ],
        "kk": [
            .dailyTitle: "Бүгінгі хадис", .dailyEmpty: "Бүгінгі хадисті дайындау үшін Hadithly ашыңыз.",
            .dailyLocked: "Бүгінгі хадисті көру үшін Hadithly құлпын ашыңыз.", .dailyAI: "AI аудармасы",
            .dailyOffline: "Желіден тыс сақталған көшірме", .dailyStale: "Ашқанда жаңартылады",
            .continueTitle: "Оқуды жалғастыру", .continueResume: "Оқуды жалғастыру",
            .continueProgressPartial: "Оқу барысы: %1$@-хадис", .continueProgressTotal: "%2$@ хадистің %1$@-і",
            .continueEmpty: "Оқуды осы жерден жалғастыру үшін хадис оқыңыз.",
            .continueLocked: "Оқуды жалғастыру үшін құрылғының құлпын ашыңыз.",
            .continueStale: "Ашылғанда оқу орны тексеріледі", .dailyGalleryDescription: "Бүгінгі хадисті оқыңыз.",
            .continueGalleryDescription: "Тоқтаған жерден оқуды жалғастырыңыз.",
            .notificationChannelTitle: "Бүгінгі хадис",
            .notificationChannelDescription: "Күнделікті хадис еске салғышы",
        ],
        "ky": [
            .dailyTitle: "Бүгүнкү хадис", .dailyEmpty: "Бүгүнкү хадисти даярдоо үчүн Hadithly'ди ачыңыз.",
            .dailyLocked: "Бүгүнкү хадисти көрүү үчүн Hadithly кулпусун ачыңыз.", .dailyAI: "AI котормосу",
            .dailyOffline: "Офлайн сакталган көчүрмө", .dailyStale: "Ачканда жаңыланат",
            .continueTitle: "Окууну улантуу", .continueResume: "Окууну улантуу",
            .continueProgressPartial: "Окуу жүрүшү: %1$@-хадис", .continueProgressTotal: "%2$@ хадистин %1$@-и",
            .continueEmpty: "Окууну бул жерден улантуу үчүн хадис окуңуз.",
            .continueLocked: "Окууну улантуу үчүн түзмөктүн кулпусун ачыңыз.",
            .continueStale: "Ачылганда окуу орду текшерилет", .dailyGalleryDescription: "Бүгүнкү хадисти окуңуз.",
            .continueGalleryDescription: "Токтогон жериңизден окууну улантыңыз.",
            .notificationChannelTitle: "Бүгүнкү хадис", .notificationChannelDescription: "Күнүмдүк хадис эскертмеси",
        ],
        "uz": [
            .dailyTitle: "Bugungi hadis", .dailyEmpty: "Bugungi hadisni tayyorlash uchun Hadithly’ni oching.",
            .dailyLocked: "Bugungi hadisni ko‘rish uchun Hadithly qulfini oching.", .dailyAI: "SI tarjimasi",
            .dailyOffline: "Oflayn saqlangan nusxa", .dailyStale: "Ochilganda yangilanadi",
            .continueTitle: "O‘qishni davom ettirish", .continueResume: "O‘qishni davom ettirish",
            .continueProgressPartial: "Oʻqish jarayoni: %1$@-hadis", .continueProgressTotal: "%2$@ tadan %1$@-hadis",
            .continueEmpty: "Bu yerdan davom ettirish uchun hadis oʻqing.",
            .continueLocked: "Oʻqishni davom ettirish uchun qurilma qulfini oching.",
            .continueStale: "Ochilganda oʻqish joyi tekshiriladi", .dailyGalleryDescription: "Bugungi hadisni o‘qing.",
            .continueGalleryDescription: "To‘xtagan joyingizdan o‘qishni davom ettiring.",
            .notificationChannelTitle: "Bugungi hadis", .notificationChannelDescription: "Kundalik hadis eslatmasi",
        ],
        "tr": [
            .dailyTitle: "Günün hadisi", .dailyEmpty: "Bugünün hadisini hazırlamak için Hadithly’yi açın.",
            .dailyLocked: "Bugünün hadisini görmek için Hadithly’nin kilidini açın.", .dailyAI: "Yapay zekâ çevirisi",
            .dailyOffline: "Çevrimdışı kaydedilen kopya", .dailyStale: "Açıldığında güncellenir",
            .continueTitle: "Okumaya devam et", .continueResume: "Okumaya devam et",
            .continueProgressPartial: "İlerleme: %1$@. hadis", .continueProgressTotal: "%2$@ hadisten %1$@. hadis",
            .continueEmpty: "Buradan devam etmek için bir hadis okuyun.",
            .continueLocked: "Okumaya devam etmek için cihazın kilidini açın.",
            .continueStale: "Açıldığında okuma konumu kontrol edilir",
            .dailyGalleryDescription: "Günün hadisini okuyun.",
            .continueGalleryDescription: "Kaldığınız yerden devam edin.", .notificationChannelTitle: "Günün hadisi",
            .notificationChannelDescription: "Günlük hadis hatırlatıcısı",
        ],
        "id": [
            .dailyTitle: "Hadis hari ini", .dailyEmpty: "Buka Hadithly untuk menyiapkan hadis hari ini.",
            .dailyLocked: "Buka kunci Hadithly untuk melihat hadis hari ini.", .dailyAI: "Terjemahan AI",
            .dailyOffline: "Salinan tersimpan offline", .dailyStale: "Diperbarui saat dibuka",
            .continueTitle: "Lanjutkan membaca", .continueResume: "Lanjutkan membaca",
            .continueProgressPartial: "Progres: Hadis %1$@", .continueProgressTotal: "Hadis %1$@ dari %2$@",
            .continueEmpty: "Baca hadis untuk melanjutkan di sini.",
            .continueLocked: "Buka kunci perangkat untuk melanjutkan membaca.",
            .continueStale: "Posisi akan diperiksa saat dibuka", .dailyGalleryDescription: "Baca hadis hari ini.",
            .continueGalleryDescription: "Lanjutkan dari bagian terakhir.", .notificationChannelTitle: "Hadis hari ini",
            .notificationChannelDescription: "Pengingat hadis harian",
        ],
        "ur": [
            .dailyTitle: "آج کی حدیث", .dailyEmpty: "آج کی حدیث تیار کرنے کے لیے حدیثلی کھولیں۔",
            .dailyLocked: "آج کی حدیث دیکھنے کے لیے آلہ کھولیں۔", .dailyAI: "AI ترجمہ",
            .dailyOffline: "آف لائن محفوظ نقل", .dailyStale: "کھولنے پر اپ ڈیٹ ہوگا",
            .continueTitle: "مطالعہ جاری رکھیں", .continueResume: "مطالعہ جاری رکھیں",
            .continueProgressPartial: "پیش رفت: حدیث %1$@", .continueProgressTotal: "%2$@ میں سے حدیث %1$@",
            .continueEmpty: "یہاں سے جاری رکھنے کے لیے حدیث پڑھیں۔",
            .continueLocked: "مطالعہ جاری رکھنے کے لیے آلہ کھولیں۔", .continueStale: "کھولنے پر مقام کی جانچ ہوگی",
            .dailyGalleryDescription: "آج کی حدیث پڑھیں۔", .continueGalleryDescription: "جہاں رکے تھے وہاں سے پڑھیں۔",
            .notificationChannelTitle: "آج کی حدیث", .notificationChannelDescription: "روزانہ حدیث کی یاد دہانی",
        ],
        "fr": [
            .dailyTitle: "Hadith du jour", .dailyEmpty: "Ouvrez Hadithly pour préparer le hadith du jour.",
            .dailyLocked: "Déverrouillez Hadithly pour voir le hadith du jour.", .dailyAI: "Traduction par IA",
            .dailyOffline: "Copie enregistrée hors ligne", .dailyStale: "Mise à jour à l’ouverture",
            .continueTitle: "Continuer la lecture", .continueResume: "Reprendre la lecture",
            .continueProgressPartial: "Progression : hadith %1$@", .continueProgressTotal: "Hadith %1$@ sur %2$@",
            .continueEmpty: "Lisez un hadith pour continuer ici.",
            .continueLocked: "Déverrouillez l’appareil pour reprendre la lecture.",
            .continueStale: "La position sera vérifiée à l’ouverture",
            .dailyGalleryDescription: "Lisez le hadith du jour.",
            .continueGalleryDescription: "Reprenez là où vous en étiez.", .notificationChannelTitle: "Hadith du jour",
            .notificationChannelDescription: "Le rappel du hadith du jour",
        ],
        "es": [
            .dailyTitle: "Hadiz del día", .dailyEmpty: "Abre Hadithly para preparar el hadiz del día.",
            .dailyLocked: "Desbloquea Hadithly para ver el hadiz del día.", .dailyAI: "Traducción con IA",
            .dailyOffline: "Copia guardada sin conexión", .dailyStale: "Se actualizará al abrir",
            .continueTitle: "Continuar leyendo", .continueResume: "Reanudar la lectura",
            .continueProgressPartial: "Progreso: hadiz %1$@", .continueProgressTotal: "Hadiz %1$@ de %2$@",
            .continueEmpty: "Lee un hadiz para continuar aquí.",
            .continueLocked: "Desbloquea el dispositivo para continuar leyendo.",
            .continueStale: "La posición se comprobará al abrir", .dailyGalleryDescription: "Lee el hadiz del día.",
            .continueGalleryDescription: "Continúa donde lo dejaste.", .notificationChannelTitle: "Hadiz del día",
            .notificationChannelDescription: "El recordatorio del hadiz del día",
        ],
        "pt": [
            .dailyTitle: "Hadith do dia", .dailyEmpty: "Abra o Hadithly para preparar o hadith do dia.",
            .dailyLocked: "Desbloqueie o Hadithly para ver o hadith do dia.", .dailyAI: "Tradução por IA",
            .dailyOffline: "Cópia salva off-line", .dailyStale: "Atualiza ao abrir", .continueTitle: "Continuar lendo",
            .continueResume: "Retomar a leitura", .continueProgressPartial: "Progresso: hadith %1$@",
            .continueProgressTotal: "Hadith %1$@ de %2$@", .continueEmpty: "Leia um hadith para continuar aqui.",
            .continueLocked: "Desbloqueie o dispositivo para continuar lendo.",
            .continueStale: "A posição será verificada ao abrir", .dailyGalleryDescription: "Leia o hadith do dia.",
            .continueGalleryDescription: "Continue de onde parou.", .notificationChannelTitle: "Hadith do dia",
            .notificationChannelDescription: "O lembrete do hadith do dia",
        ],
        "sw": [
            .dailyTitle: "Hadithi ya leo", .dailyEmpty: "Fungua Hadithly ili kuandaa hadithi ya leo.",
            .dailyLocked: "Fungua Hadithly ili kuona hadithi ya leo.", .dailyAI: "Tafsiri ya AI",
            .dailyOffline: "Nakala iliyohifadhiwa nje ya mtandao", .dailyStale: "Itasasishwa ikifunguliwa",
            .continueTitle: "Endelea kusoma", .continueResume: "Endelea kusoma",
            .continueProgressPartial: "Maendeleo: Hadithi %1$@", .continueProgressTotal: "Hadithi ya %1$@ kati ya %2$@",
            .continueEmpty: "Soma hadithi ili kuendelea hapa.", .continueLocked: "Fungua kifaa ili kuendelea kusoma.",
            .continueStale: "Mahali pa kusoma patakaguliwa ukifungua", .dailyGalleryDescription: "Soma hadithi ya leo.",
            .continueGalleryDescription: "Endelea pale ulipoishia.", .notificationChannelTitle: "Hadithi ya leo",
            .notificationChannelDescription: "Kikumbusho cha hadithi ya kila siku",
        ],
        "hi": [
            .dailyTitle: "आज की हदीस", .dailyEmpty: "आज की हदीस तैयार करने के लिए Hadithly खोलें।",
            .dailyLocked: "आज की हदीस देखने के लिए Hadithly अनलॉक करें।", .dailyAI: "AI अनुवाद", .dailyOffline: "ऑफ़लाइन सहेजी गई प्रति",
            .dailyStale: "खोलने पर अपडेट होगा", .continueTitle: "पढ़ना जारी रखें", .continueResume: "पढ़ना जारी रखें",
            .continueProgressPartial: "प्रगति: हदीस %1$@", .continueProgressTotal: "%2$@ में से हदीस %1$@",
            .continueEmpty: "यहाँ जारी रखने के लिए हदीस पढ़ें।", .continueLocked: "पढ़ना जारी रखने के लिए डिवाइस अनलॉक करें।",
            .continueStale: "खोलने पर पढ़ने की स्थिति जाँची जाएगी", .dailyGalleryDescription: "आज की हदीस पढ़ें।",
            .continueGalleryDescription: "जहाँ रुके थे, वहीं से पढ़ें।", .notificationChannelTitle: "आज की हदीस",
            .notificationChannelDescription: "दैनिक हदीस का रिमाइंडर",
        ],
        "bn": [
            .dailyTitle: "আজকের হাদিস", .dailyEmpty: "আজকের হাদিস প্রস্তুত করতে Hadithly খুলুন।",
            .dailyLocked: "আজকের হাদিস দেখতে Hadithly আনলক করুন।", .dailyAI: "AI অনুবাদ", .dailyOffline: "অফলাইনে সংরক্ষিত কপি",
            .dailyStale: "খুললে আপডেট হবে", .continueTitle: "পড়া চালিয়ে যান", .continueResume: "পড়া চালিয়ে যান",
            .continueProgressPartial: "অগ্রগতি: হাদিস %1$@", .continueProgressTotal: "%2$@টির মধ্যে হাদিস %1$@",
            .continueEmpty: "এখান থেকে চালিয়ে যেতে একটি হাদিস পড়ুন।", .continueLocked: "পড়া চালিয়ে যেতে ডিভাইস আনলক করুন।",
            .continueStale: "খুললে পড়ার অবস্থান যাচাই করা হবে", .dailyGalleryDescription: "আজকের হাদিস পড়ুন।",
            .continueGalleryDescription: "যেখানে থেমেছিলেন সেখান থেকে পড়ুন।", .notificationChannelTitle: "আজকের হাদিস",
            .notificationChannelDescription: "দৈনিক হাদিসের স্মরণিকা",
        ],
    ]
    static func text(_ key: Key, locale: String) -> String {
        let language = Locale(identifier: locale).language.languageCode?.identifier ?? "en"
        return values[language]?[key] ?? values["en"]![key]!
    }
    static func format(_ key: Key, locale: String, numbers: Int...) -> String {
        let localeValue = Locale(identifier: locale)
        let arguments = numbers.map { $0.formatted(.number.locale(localeValue)) as CVarArg }
        return String(format: text(key, locale: locale), locale: localeValue, arguments: arguments)
    }
}
// END GENERATED WIDGET COPY

/// Mirrors the public W1 payload and intentionally cannot represent a Saved
/// item, account field, Arabic fallback, or private reading position.
struct DailyWidgetPayload: Codable, Equatable {
    let collectionSlug: String
    let providerHadithId: String
    let reference: String
    let text: String
    let arabicText: String
    let locale: String
    let arabicVisible: Bool
    let translationVisible: Bool
    let isAI: Bool
    let sourceScope: String
    let localDate: String
    let timezone: String
    let updatedAt: Double
    var readerTarget: DailyReaderTarget? = nil
    var authenticityMark: String? = nil

    func snapshot(isOffline: Bool = false, displayReference: String? = nil) -> WidgetDailySnapshot {
        WidgetDailySnapshot(
            collectionSlug: collectionSlug,
            providerHadithId: providerHadithId,
            reference: displayReference ?? reference,
            text: text,
            arabicText: arabicText,
            locale: locale,
            arabicVisible: arabicVisible,
            translationVisible: translationVisible,
            isAI: isAI,
            sourceScope: sourceScope,
            localDate: localDate,
            timezone: timezone,
            isOffline: isOffline,
            updatedAt: Date(timeIntervalSince1970: updatedAt / 1_000), readerTarget: readerTarget,
            authenticityMark: authenticityMark
        )
    }
}

struct WidgetContinueExcerpt: Codable, Equatable {
    let text: String
    let language: String
    let isAI: Bool
    let authenticityMark: String?
    let expiresAt: Date

    init?(text: String, language: String, isAI: Bool, authenticityMark: String?, expiresAt: Date) {
        let content = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !content.isEmpty, !language.isEmpty, expiresAt.timeIntervalSince1970.isFinite else { return nil }
        // Bounded presentation only: never put the entire reading page or account data in the widget group.
        self.text = String(content.prefix(800)) + (content.count > 800 ? "…" : "")
        self.language = language
        self.isAI = isAI
        self.authenticityMark = ["sahih", "hasan", "daif"].contains(authenticityMark ?? "") ? authenticityMark : nil
        self.expiresAt = expiresAt
    }

    func visible(at date: Date) -> Bool { expiresAt.timeIntervalSince1970.isFinite && date < expiresAt }
}

struct WidgetContinueSnapshot: Codable, Equatable {
    let reference: String
    let progressFraction: Double?
    let progressOrdinal: Int?
    let progressTotal: Int?
    let locale: String
    let updatedAt: Date
    var isUnavailable: Bool? = nil
    var excerpt: WidgetContinueExcerpt? = nil

    func visibleExcerpt(at date: Date) -> WidgetContinueExcerpt? {
        guard isUnavailable != true, let excerpt, excerpt.visible(at: date) else { return nil }
        return excerpt
    }
}

/// The widget stores presentation only. The authoritative private position
/// stays in the app’s library or authorized guest state and resolves on open.
enum ContinueWidgetProgress: String, Codable, Equatable {
    case inProgress = "in_progress"

    var label: String { "Reading in progress" }
}

struct ContinueWidgetPresentation: Equatable {
    let reference: String
    let progressFraction: Double?
    let progressOrdinal: Int?
    let progressTotal: Int?
    let locale: String
    init(reference: String, progressFraction: Double?, progressOrdinal: Int?, progressTotal: Int?, locale: String) {
        self.reference = reference
        self.progressFraction = progressFraction.map { min(1, max(0, $0)) }
        self.progressOrdinal = progressOrdinal
        self.progressTotal = progressTotal
        self.locale = locale
    }
    var title: String { WidgetCopy.text(.continueTitle, locale: locale) }
    var resumeText: String { WidgetCopy.text(.continueResume, locale: locale) }
    var progressLabel: String { recordedProgressLabel ?? resumeText }
    func progressLabel(for family: WidgetFamily) -> String? {
        switch family {
        case .systemMedium, .systemLarge, .systemExtraLarge: recordedProgressLabel
        default: progressLabel
        }
    }
    private var recordedProgressLabel: String? {
        guard let progressOrdinal else { return nil }
        guard let progressTotal, progressTotal > 0 else {
            return WidgetCopy.format(.continueProgressPartial, locale: locale, numbers: progressOrdinal)
        }
        return WidgetCopy.format(.continueProgressTotal, locale: locale, numbers: progressOrdinal, progressTotal)
    }
    var compactLines: [String] { [reference, progressLabel] }
    var accessoryInlineText: String { resumeText }
    var isRightToLeft: Bool { Locale.Language(identifier: locale).characterDirection == .rightToLeft }
    var localizedEmptyMessage: String { WidgetCopy.text(.continueEmpty, locale: locale) }
    var localizedLockMessage: String { WidgetCopy.text(.continueLocked, locale: locale) }
    var staleMessage: String { WidgetCopy.text(.continueStale, locale: locale) }
}

struct WidgetProgressGaugeValue: Equatable {
    let value: Double?

    init(fraction: Double?) {
        value = fraction.map { (min(1, max(0, $0)) * 100).rounded() / 100 }
    }

    var percent: Int? { value.map { Int(($0 * 100).rounded()) } }
}

extension WidgetContinueSnapshot {
    var presentation: ContinueWidgetPresentation {
        ContinueWidgetPresentation(reference: reference, progressFraction: progressFraction, progressOrdinal: progressOrdinal, progressTotal: progressTotal, locale: locale)
    }
}

enum WidgetSnapshotStore {
    static let suiteName = "group.com.hadithly.app"
    private static let dailyKey = "widget.daily.v3"
    private static let continueKey = "widget.continue.v3"
    private static let legacyContinueKey = "widget.continue.v2"
    private static let uiLocaleKey = "widget.uiLocale.v1"

    private static var defaults: UserDefaults { UserDefaults(suiteName: suiteName) ?? .standard }

    static func saveDaily(_ snapshot: WidgetDailySnapshot?) {
        write(snapshot, key: dailyKey)
        WidgetCenter.shared.reloadTimelines(ofKind: "DailyHadithWidget")
    }

    static func saveContinue(_ snapshot: WidgetContinueSnapshot?) {
        defaults.removeObject(forKey: legacyContinueKey)
        write(snapshot, key: continueKey)
        WidgetCenter.shared.reloadTimelines(ofKind: "ContinueReadingWidget")
    }

    static func saveUILocale(_ locale: String) {
        guard defaults.string(forKey: uiLocaleKey) != locale else { return }
        defaults.set(locale, forKey: uiLocaleKey)
        WidgetCenter.shared.reloadTimelines(ofKind: "ContinueReadingWidget")
        WidgetCenter.shared.reloadTimelines(ofKind: "DailyReadingGoalWidget")
        WidgetCenter.shared.reloadTimelines(ofKind: "ReadingConsistencyWidget")
        WidgetCenter.shared.reloadTimelines(ofKind: "WeeklyReadingGoalWidget")
    }

    static func uiLocale() -> String { defaults.string(forKey: uiLocaleKey) ?? Locale.current.identifier }

    static func daily() -> WidgetDailySnapshot? { read(WidgetDailySnapshot.self, key: dailyKey) }
    static func `continue`() -> WidgetContinueSnapshot? {
        defaults.removeObject(forKey: legacyContinueKey)
        return read(WidgetContinueSnapshot.self, key: continueKey)
    }

    private static func write<T: Encodable>(_ value: T?, key: String) {
        guard let value else { defaults.removeObject(forKey: key); return }
        defaults.set(try? JSONEncoder().encode(value), forKey: key)
    }

    private static func read<T: Decodable>(_ type: T.Type, key: String) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}

enum WidgetRefreshPolicy {
    static let maximumAge: TimeInterval = 36 * 60 * 60
    static func isStale(_ date: Date, now: Date = .now) -> Bool {
        now.timeIntervalSince(date) > maximumAge
    }

    static func isStale(_ snapshot: WidgetDailySnapshot, now: Date = .now) -> Bool {
        guard let timezone = TimeZone(identifier: snapshot.timezone) else { return true }
        let formatter = DateFormatter()
        formatter.timeZone = timezone
        formatter.dateFormat = "yyyy-MM-dd"
        return snapshot.isOffline || formatter.string(from: now) != snapshot.localDate ||
            now.timeIntervalSince(snapshot.updatedAt) > maximumAge
    }

    static func nextRefresh(after snapshot: WidgetDailySnapshot?, now: Date = .now) -> Date {
        guard let snapshot, let timezone = TimeZone(identifier: snapshot.timezone) else {
            return now.addingTimeInterval(maximumAge)
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timezone
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) ?? now.addingTimeInterval(maximumAge)
        let nextLocalDay = calendar.startOfDay(for: tomorrow)
        return min(nextLocalDay, snapshot.updatedAt.addingTimeInterval(maximumAge))
    }
}

extension WidgetContinueSnapshot {
    static func unavailableMessage(locale: String) -> String {
        switch Locale(identifier: locale).language.languageCode?.identifier {
        case "ar": "الحديث المحفوظ غير متاح الآن."
        case "ru": "Последний прочитанный хадис пока недоступен."
        case "kk": "Соңғы оқыған хадис қазір қолжетімсіз."
        default: "Your last reading is unavailable right now."
        }
    }
}

struct DailyWidgetProjection: Equatable {
    let locale: String
    let timezone: String
    let arabicVisible: Bool
    let translationVisible: Bool

    func matches(_ snapshot: WidgetDailySnapshot) -> Bool {
        snapshot.locale == locale && snapshot.timezone == timezone
            && snapshot.arabicVisible == arabicVisible && snapshot.translationVisible == translationVisible
    }
}

@MainActor
final class DailyWidgetWriteFence {
    struct Request {
        let projection: DailyWidgetProjection
        fileprivate let generation: UInt64
    }

    private var generation: UInt64 = 0
    private var active: Request?

    func begin(_ projection: DailyWidgetProjection) -> Request {
        generation &+= 1
        let request = observe(projection)
        active = request
        return request
    }

    func observe(_ projection: DailyWidgetProjection) -> Request {
        Request(projection: projection, generation: generation)
    }

    func finish(_ request: Request) {
        guard active?.generation == request.generation else { return }
        active = nil
        generation &+= 1
    }

    func applyOfflineIfIdle(_ observation: Request, projection: DailyWidgetProjection, _ apply: () -> Void) {
        guard isCurrent(observation, projection: projection), active?.projection != projection else { return }
        active = nil
        generation &+= 1
        apply()
    }

    func isCurrent(_ request: Request, projection: DailyWidgetProjection) -> Bool {
        !Task.isCancelled && request.generation == generation && request.projection == projection
    }

    func applyIfCurrent(_ request: Request, projection: DailyWidgetProjection, _ apply: () -> Void) {
        guard isCurrent(request, projection: projection) else { return }
        apply()
    }
}

extension WidgetSnapshotStore {
    @discardableResult
    static func markDailyOffline(_ projection: DailyWidgetProjection) -> Bool {
        guard var snapshot = daily(), projection.matches(snapshot) else {
            saveDaily(nil)
            return false
        }
        snapshot = WidgetDailySnapshot(
            collectionSlug: snapshot.collectionSlug, providerHadithId: snapshot.providerHadithId,
            reference: snapshot.reference, text: snapshot.text, arabicText: snapshot.arabicText,
            locale: snapshot.locale,
            arabicVisible: snapshot.arabicVisible, translationVisible: snapshot.translationVisible,
            isAI: snapshot.isAI, sourceScope: snapshot.sourceScope, localDate: snapshot.localDate,
            timezone: snapshot.timezone, isOffline: true, updatedAt: snapshot.updatedAt,
            readerTarget: snapshot.readerTarget, authenticityMark: snapshot.authenticityMark
        )
        saveDaily(snapshot)
        return true
    }
}

enum ReadingWidgetDestination: String, Codable, Equatable {
    case goal = "reading-goal"
    case consistency

    var url: URL { URL(string: "com.hadithly.app://\(rawValue)")! }

    static func parse(_ url: URL) -> Self? {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
            parts.scheme == "com.hadithly.app", let host = parts.host,
            parts.path.isEmpty, parts.query == nil, parts.fragment == nil,
            parts.port == nil, parts.user == nil, parts.password == nil
        else { return nil }
        return Self(rawValue: host)
    }
}

struct WidgetReadingDay: Codable, Equatable, Identifiable {
    let epochDay: Int
    let minutes: Int
    let didRead: Bool
    let targetMinutes: Int
    let completed: Bool
    var id: Int { epochDay }

    var weekdaySymbolIndex: Int { ((epochDay % 7 + 4) % 7 + 7) % 7 }

    var goalFraction: Double? {
        guard targetMinutes > 0 else { return nil }
        return min(1, Double(max(0, minutes)) / Double(targetMinutes))
    }
}

/// Bounded aggregate only. Never contains account identifiers, raw intervals,
/// reading position, hadith text, or private notes.
enum ReadingWidgetAppearance: String, Codable, CaseIterable {
    case neutral, gold, teal  // Legacy stored styles remain decodable.
    case wadiRum, ergChebbi, alAhsa, petra, sinai, musandam

    static let allCases: [Self] = [.neutral, .wadiRum, .ergChebbi, .alAhsa, .petra, .sinai, .musandam]

    var canonical: Self {
        switch self {
        case .gold: .ergChebbi
        case .teal: .musandam
        default: self
        }
    }

    var displayName: String {
        switch canonical {
        case .neutral: "System"
        case .wadiRum: "Wadi Rum"
        case .ergChebbi, .gold: "Erg Chebbi"
        case .alAhsa: "Al-Ahsa"
        case .petra: "Petra"
        case .sinai: "Sinai"
        case .musandam, .teal: "Musandam"
        }
    }

    static func effective(_ selection: Self, verifiedEntitlement: Bool) -> Self {
        verifiedEntitlement ? selection : .neutral
    }
}

/// Device-local app appearance, not an entitlement. The free daily
/// widget also follows this selection.
struct WidgetStylePreference: Codable, Equatable {
    let appearance: ReadingWidgetAppearance
    let showsScenery: Bool
    static let system = Self(appearance: .neutral, showsScenery: false)
}

/// Access and styling are intentionally independent. Only a verified finite
/// deadline crosses the shared widget group, with no account ID or receipt.
struct WidgetPremiumGrant: Codable, Equatable {
    let expiresAt: Date
    func isActive(at date: Date) -> Bool {
        expiresAt.timeIntervalSince1970.isFinite && date < expiresAt
    }
}

struct WidgetReadingSnapshot: Codable, Equatable {
    let locale: String
    let today: Int
    let month: Int
    let goalMinutes: Int
    let weekdays: Int
    let days: [WidgetReadingDay]
    var appearance: ReadingWidgetAppearance? = nil

    static func localDay(_ date: Date, timezone: TimeZone = .current) -> Int {
        Int(floor((date.timeIntervalSince1970 + Double(timezone.secondsFromGMT(for: date))) / 86_400))
    }

    static func monthIndex(_ day: Int) -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let parts = calendar.dateComponents([.year, .month], from: Date(timeIntervalSince1970: Double(day) * 86_400))
        return (parts.year ?? 1970) * 12 + (parts.month ?? 1) - 1
    }

    func target(on day: Int) -> Int {
        guard (1...1440).contains(goalMinutes), (1...127).contains(weekdays) else { return 0 }
        let weekday = ((day + 3) % 7 + 7) % 7
        return weekdays & (1 << weekday) != 0 ? goalMinutes : 0
    }

    func current(at date: Date, timezone: TimeZone = .current) -> WidgetReadingDay? {
        let day = Self.localDay(date, timezone: timezone)
        // A backwards timezone/day change cannot claim old-day totals.
        guard day >= today else { return nil }
        if day == today { return days.first { $0.epochDay == day } }
        return .init(epochDay: day, minutes: 0, didRead: false, targetMinutes: target(on: day), completed: false)
    }

    func monthDays(at date: Date, timezone: TimeZone = .current) -> [WidgetReadingDay] {
        let day = Self.localDay(date, timezone: timezone)
        guard day >= today else { return [] }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let current = Date(timeIntervalSince1970: Double(day) * 86_400)
        guard let monthStart = calendar.dateInterval(of: .month, for: current),
            let range = calendar.range(of: .day, in: .month, for: current)
        else { return [] }
        let start = Int(monthStart.start.timeIntervalSince1970 / 86_400)
        return range.map { number in
            let date = start + number - 1
            if date <= day, let value = days.first(where: { $0.epochDay == date }) { return value }
            return .init(
                epochDay: date, minutes: 0, didRead: false, targetMinutes: date <= day ? target(on: date) : 0,
                completed: false)
        }
    }

    static func weekStart(_ day: Int) -> Int {
        day - ((day + 3) % 7 + 7) % 7
    }

    func weekDays(at date: Date, timezone: TimeZone = .current) -> [WidgetReadingDay] {
        let day = Self.localDay(date, timezone: timezone)
        guard day >= today else { return [] }
        let start = Self.weekStart(day)
        return (start..<(start + 7)).map { epochDay in
            if epochDay <= today, let stored = days.first(where: { $0.epochDay == epochDay }) { return stored }
            return .init(
                epochDay: epochDay, minutes: 0, didRead: false,
                targetMinutes: epochDay < today ? 0 : target(on: epochDay), completed: false)
        }
    }

    static func nextMidnight(after date: Date, timezone: TimeZone = .current) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timezone
        return calendar.dateInterval(of: .day, for: date)?.end ?? date.addingTimeInterval(3600)
    }
}

extension WidgetSnapshotStore {
    private static let readingKey = "widget.reading-activity.v1"
    private static let styleKey = "widget.style.v2"
    private static let premiumKey = "widget.premium.grant.v2"
    private static let legacyAppearanceKey = "widget.appearance.grant.v1"

    static func widgetStyle(at date: Date = .now) -> WidgetStylePreference {
        read(WidgetStylePreference.self, key: styleKey) ?? .system
    }

    static func hasPremiumWidgets(at date: Date = .now) -> Bool {
        read(WidgetPremiumGrant.self, key: premiumKey)?.isActive(at: date) ?? false
    }

    static func premiumExpiration(after date: Date = .now) -> Date? {
        guard let grant = read(WidgetPremiumGrant.self, key: premiumKey), grant.isActive(at: date) else { return nil }
        return grant.expiresAt
    }

    static func saveWidgetStyle(_ style: WidgetStylePreference) {
        defaults.removeObject(forKey: legacyAppearanceKey)
        guard read(WidgetStylePreference.self, key: styleKey) != style else { return }
        write(style, key: styleKey)
        reloadStyledWidgets()
    }

    static func savePremiumWidgetAccess(_ grant: WidgetPremiumGrant?) {
        let valid = grant.flatMap { $0.isActive(at: .now) ? $0 : nil }
        guard read(WidgetPremiumGrant.self, key: premiumKey) != valid else { return }
        write(valid, key: premiumKey)
        reloadStyledWidgets()
    }

    private static func reloadStyledWidgets() {
        for kind in [
            "DailyHadithWidget", "ContinueReadingWidget", "DailyReadingGoalWidget", "WeeklyReadingGoalWidget",
            "ReadingConsistencyWidget",
        ] {
            WidgetCenter.shared.reloadTimelines(ofKind: kind)
        }
    }

    static func readingActivity() -> WidgetReadingSnapshot? {
        read(WidgetReadingSnapshot.self, key: readingKey)
    }

    static func saveReadingActivity(_ snapshot: WidgetReadingSnapshot?) {
        guard snapshot != readingActivity() else { return }
        write(snapshot, key: readingKey)
        WidgetCenter.shared.reloadTimelines(ofKind: "DailyReadingGoalWidget")
        WidgetCenter.shared.reloadTimelines(ofKind: "ReadingConsistencyWidget")
        WidgetCenter.shared.reloadTimelines(ofKind: "WeeklyReadingGoalWidget")
    }
}

enum ReadingWidgetCopy {
    private static let values: [String: [String]] = [
        "en": [
            "Reading goal", "Consistency", "Open Hadithly to set up reading goals.", "No goal today", "min",
            "Days read", "Your daily reading progress.", "Your reading activity this month.", "Weekly goal",
            "Completed reading goals this week.", "Goal", "Week", "Open Hadithly",
        ],
        "ar": [
            "هدف القراءة", "المواظبة", "افتح Hadithly لإعداد أهداف القراءة.", "لا هدف اليوم", "د", "أيام القراءة",
            "تقدمك في القراءة اليوم.", "نشاط القراءة هذا الشهر.", "الهدف الأسبوعي",
            "أهداف القراءة المكتملة هذا الأسبوع.", "هدف", "أسبوع", "افتح Hadithly",
        ],
        "ru": [
            "Цель чтения", "Регулярность", "Откройте Hadithly и настройте цели чтения.", "Сегодня без цели", "мин",
            "Дней чтения", "Ваш прогресс чтения за день.", "Ваше чтение за этот месяц.", "Цель недели",
            "Выполненные цели чтения за неделю.", "Цель", "Неделя", "Открыть Hadithly",
        ],
        "kk": [
            "Оқу мақсаты", "Тұрақтылық", "Оқу мақсатын орнату үшін Hadithly ашыңыз.", "Бүгін мақсат жоқ", "мин",
            "Оқыған күндер", "Бүгінгі оқу барысы.", "Осы айдағы оқу белсенділігі.", "Апталық мақсат",
            "Осы аптада орындалған оқу мақсаттары.", "Мақсат", "Апта", "Hadithly ашу",
        ],
        "ky": [
            "Окуу максаты", "Туруктуулук", "Окуу максатын коюу үчүн Hadithly ачыңыз.", "Бүгүн максат жок", "мүн",
            "Окуган күндөр", "Бүгүнкү окуу жыйынтыгы.", "Бул айдагы окуу.", "Апталык максат",
            "Бул аптада аткарылган окуу максаттары.", "Максат", "Апта", "Hadithly ачуу",
        ],
        "uz": [
            "O‘qish maqsadi", "Muntazamlik", "O‘qish maqsadini sozlash uchun Hadithly’ni oching.", "Bugun maqsad yo‘q",
            "daq", "O‘qilgan kunlar", "Bugungi o‘qish natijasi.", "Bu oydagi o‘qish faolligi.", "Haftalik maqsad",
            "Bu hafta bajarilgan o‘qish maqsadlari.", "Maqsad", "Hafta", "Hadithly’ni oching",
        ],
        "tr": [
            "Okuma hedefi", "Düzenlilik", "Okuma hedeflerini ayarlamak için Hadithly’yi aç.", "Bugün hedef yok", "dk",
            "Okunan gün", "Günlük okuma ilerlemen.", "Bu ayki okuma etkinliğin.", "Haftalık hedef",
            "Bu hafta tamamlanan okuma hedefleri.", "Hedef", "Hafta", "Hadithly’yi aç",
        ],
        "id": [
            "Target membaca", "Konsistensi", "Buka Hadithly untuk mengatur target membaca.",
            "Tidak ada target hari ini", "mnt", "Hari membaca", "Progres membaca harian.",
            "Aktivitas membaca bulan ini.", "Target mingguan", "Target membaca yang tercapai minggu ini.", "Target",
            "Minggu", "Buka Hadithly",
        ],
        "ur": [
            "مطالعے کا ہدف", "باقاعدگی", "مطالعے کا ہدف مقرر کرنے کے لیے Hadithly کھولیں۔", "آج کوئی ہدف نہیں", "منٹ",
            "مطالعے کے دن", "آج کے مطالعے کی پیش رفت۔", "اس مہینے کے مطالعے کا ریکارڈ۔", "ہفتہ وار ہدف",
            "اس ہفتے مکمل ہونے والے مطالعے کے اہداف۔", "ہدف", "ہفتہ", "Hadithly کھولیں",
        ],
        "fr": [
            "Objectif de lecture", "Régularité", "Ouvrez Hadithly pour définir vos objectifs.",
            "Pas d’objectif aujourd’hui", "min", "Jours de lecture", "Votre progression du jour.",
            "Votre activité de lecture ce mois-ci.", "Objectif hebdomadaire",
            "Objectifs de lecture atteints cette semaine.", "Objectif", "Semaine", "Ouvrir Hadithly",
        ],
        "es": [
            "Meta de lectura", "Constancia", "Abre Hadithly para configurar tus metas.", "Sin meta hoy", "min",
            "Días de lectura", "Tu progreso diario de lectura.", "Tu actividad de lectura este mes.", "Meta semanal",
            "Metas de lectura completadas esta semana.", "Meta", "Semana", "Abrir Hadithly",
        ],
        "pt": [
            "Meta de leitura", "Regularidade", "Abra o Hadithly para definir suas metas.", "Sem meta hoje", "min",
            "Dias de leitura", "Seu progresso diário de leitura.", "Sua atividade de leitura neste mês.",
            "Meta semanal", "Metas de leitura cumpridas nesta semana.", "Meta", "Semana", "Abrir Hadithly",
        ],
        "sw": [
            "Lengo la kusoma", "Uthabiti", "Fungua Hadithly kuweka malengo ya kusoma.", "Hakuna lengo leo", "dak",
            "Siku za kusoma", "Maendeleo yako ya kusoma leo.", "Shughuli yako ya kusoma mwezi huu.", "Lengo la wiki",
            "Malengo ya kusoma yaliyotimizwa wiki hii.", "Lengo", "Wiki", "Fungua Hadithly",
        ],
        "hi": [
            "पढ़ने का लक्ष्य", "नियमितता", "पढ़ने का लक्ष्य तय करने के लिए Hadithly खोलें।", "आज कोई लक्ष्य नहीं", "मिनट", "पढ़ने के दिन",
            "आज की पढ़ाई की प्रगति।", "इस महीने की पढ़ाई।", "साप्ताहिक लक्ष्य", "इस सप्ताह पूरे किए गए पढ़ने के लक्ष्य।", "लक्ष्य", "सप्ताह", "Hadithly खोलें",
        ],
        "bn": [
            "পড়ার লক্ষ্য", "নিয়মিততা", "পড়ার লক্ষ্য নির্ধারণে Hadithly খুলুন।", "আজ কোনো লক্ষ্য নেই", "মিনিট", "পড়ার দিন", "আজকের পড়ার অগ্রগতি।",
            "এই মাসের পড়ার রেকর্ড।", "সাপ্তাহিক লক্ষ্য", "এই সপ্তাহে পূরণ করা পড়ার লক্ষ্য।", "লক্ষ্য", "সপ্তাহ", "Hadithly খুলুন",
        ],
    ]
    enum Key: Int {
        case goal, consistency, empty, noGoal, minute, days, goalDescription, consistencyDescription, weeklyGoal,
            weeklyGoalDescription, shortGoal, shortWeek, openHadithly
    }
    static func text(_ key: Key, locale: String) -> String {
        let code = Locale(identifier: locale).language.languageCode?.identifier ?? "en"
        return (values[code] ?? values["en"]!)[key.rawValue]
    }
}
