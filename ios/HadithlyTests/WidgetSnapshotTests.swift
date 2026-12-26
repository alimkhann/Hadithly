import WidgetKit
import XCTest

@testable import Hadithly

final class WidgetSnapshotTests: XCTestCase {
    func testWidgetGallerySurfaceSwitchCannotKeepAnOutOfRangePage() {
        var selection = WidgetGallerySelection(lockScreen: false, page: 9)
        selection.setLockScreen(true)
        XCTAssertTrue(selection.lockScreen)
        XCTAssertEqual(selection.page, 0)
        selection.page = 5
        selection.setLockScreen(true)
        XCTAssertEqual(selection.page, 5)
        selection.setLockScreen(false)
        XCTAssertFalse(selection.lockScreen)
        XCTAssertEqual(selection.page, 0)
    }

    func testContinueGalleryUsesFreshDailyExampleWithoutInventingReadingProgress() throws {
        let now = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-07-01T12:00:00Z"))
        let daily = WidgetDailySnapshot(
            collectionSlug: "fixture", providerHadithId: "1", reference: "Fixture · 1",
            text: "Synthetic translation", arabicText: "Fixture Arabic", locale: "en",
            arabicVisible: true, translationVisible: true, isAI: true, sourceScope: "Synthetic source",
            localDate: "2026-07-01", timezone: "GMT", isOffline: false, updatedAt: now,
            readerTarget: .legacy(collectionSlug: "fixture", providerHadithId: "1"), authenticityMark: "hasan")
        let projection = DailyWidgetProjection(
            locale: "en", timezone: "GMT", arabicVisible: true, translationVisible: true)
        let example = try XCTUnwrap(
            WidgetGalleryResumeExample.snapshot(daily: daily, resume: nil, projection: projection, now: now))
        XCTAssertEqual(example.reference, daily.reference)
        XCTAssertEqual(example.excerpt?.text, daily.text)
        XCTAssertEqual(example.excerpt?.authenticityMark, "hasan")
        XCTAssertEqual(example.excerpt?.isAI, true)
        XCTAssertNil(example.progressFraction)
        XCTAssertNil(example.progressOrdinal)
        XCTAssertNil(example.progressTotal)
        XCTAssertNil(
            WidgetGalleryResumeExample.snapshot(daily: daily, resume: example, projection: projection, now: now))
        XCTAssertNil(WidgetGalleryResumeExample.snapshot(daily: nil, resume: nil, projection: projection, now: now))
        XCTAssertNil(
            WidgetGalleryResumeExample.snapshot(
                daily: daily, resume: nil,
                projection: .init(locale: "ru", timezone: "GMT", arabicVisible: true, translationVisible: true),
                now: now))
        XCTAssertNil(
            WidgetGalleryResumeExample.snapshot(
                daily: daily, resume: nil, projection: projection, now: now.addingTimeInterval(86_400)))
        var unknown = daily
        unknown.readerTarget = nil
        XCTAssertNil(WidgetGalleryResumeExample.snapshot(daily: unknown, resume: nil, projection: projection, now: now))
    }

    func testWidgetGalleryStageFitsTallestFamilyAndVisibleExampleLabel() {
        let phone = HadithlyWidgetKind.galleryPages(lockScreen: false, tablet: false)
        let lock = HadithlyWidgetKind.galleryPages(lockScreen: true, tablet: false)
        let homeHeight = WidgetGalleryLayout.stageHeight(for: phone, width: 340, lockScreen: false, exampleHeight: 0)
        XCTAssertEqual(homeHeight, ceil(386 * 340.0 / 368) + 8)
        XCTAssertEqual(
            WidgetGalleryLayout.stageHeight(for: phone, width: 340, lockScreen: false, exampleHeight: 24),
            homeHeight + 24)
        XCTAssertEqual(WidgetGalleryLayout.stageHeight(for: lock, width: 340, lockScreen: true, exampleHeight: 0), 80)
        XCTAssertEqual(WidgetGalleryLayout.stageHeight(for: lock, width: 340, lockScreen: true, exampleHeight: 24), 104)
        XCTAssertEqual(
            WidgetGalleryLayout.stageHeight(for: phone, width: 700, lockScreen: false, exampleHeight: 0), 394)
    }

    func testWidgetGalleryCentersEntireLockScreenFaceAndExampleGroup() {
        XCTAssertEqual(WidgetGalleryLayout.faceCenterY(stageHeight: 80, faceHeight: 72, labelHeight: 0), 40)
        XCTAssertEqual(WidgetGalleryLayout.faceCenterY(stageHeight: 80, faceHeight: 27, labelHeight: 0), 40)
        let center = WidgetGalleryLayout.faceCenterY(stageHeight: 104, faceHeight: 72, labelHeight: 24)
        XCTAssertEqual(center - 36 - 24, 4)
        XCTAssertEqual(104 - (center + 36), 4)
    }

    func testOnlyDailyHadithWidgetIsFreeInGallery() {
        for kind in HadithlyWidgetKind.allCases {
            XCTAssertEqual(WidgetGallerySelection.showsUpgrade(kind, entitled: false), kind != .daily)
            XCTAssertFalse(WidgetGallerySelection.showsUpgrade(kind, entitled: true))
        }
    }

    func testGalleryUsesExactlyTheSupportedNativeWidgetFamilies() {
        let phoneHome = HadithlyWidgetKind.galleryPages(lockScreen: false, tablet: false)
        let tabletHome = HadithlyWidgetKind.galleryPages(lockScreen: false, tablet: true)
        let lock = HadithlyWidgetKind.galleryPages(lockScreen: true, tablet: false)
        XCTAssertEqual(phoneHome.count, 12)
        XCTAssertEqual(tabletHome.count, 12)
        XCTAssertEqual(lock.count, 12)
        XCTAssertTrue(lock.contains(.init(kind: .consistency, family: .accessoryCircular)))
        XCTAssertEqual(Set(phoneHome).count, phoneHome.count)
        XCTAssertEqual(Set(lock).count, lock.count)
        for kind in HadithlyWidgetKind.allCases {
            XCTAssertEqual(
                Set((tabletHome + lock).filter { $0.kind == kind }.map(\.family)),
                Set(kind.supportedFamilies))
        }
        XCTAssertFalse(phoneHome.contains { $0.family == .systemExtraLarge })
    }

    func testPremiumWidgetAppearanceDefaultsNeutralWithoutVerifiedEntitlement() throws {
        XCTAssertEqual(ReadingWidgetAppearance.effective(.gold, verifiedEntitlement: false), .neutral)
        XCTAssertEqual(ReadingWidgetAppearance.effective(.teal, verifiedEntitlement: false), .neutral)
        XCTAssertEqual(ReadingWidgetAppearance.effective(.teal, verifiedEntitlement: true), .teal)
        XCTAssertEqual(ReadingWidgetAppearance.effective(.neutral, verifiedEntitlement: false), .neutral)
        // Snapshots written before this feature remain valid and neutral.
        let data = Data(#"{"locale":"en","today":1,"month":23640,"goalMinutes":5,"weekdays":127,"days":[]}"#.utf8)
        let old = try JSONDecoder().decode(WidgetReadingSnapshot.self, from: data)
        XCTAssertNil(old.appearance)
        XCTAssertEqual(old.appearance ?? .neutral, .neutral)
    }

    func testPremiumWidgetAccessExpiresIndependentlyFromAppearance() throws {
        let deadline = Date(timeIntervalSince1970: 1_800_000_000)
        let grant = WidgetPremiumGrant(expiresAt: deadline)
        XCTAssertTrue(grant.isActive(at: deadline.addingTimeInterval(-1)))
        XCTAssertFalse(grant.isActive(at: deadline))
        XCTAssertFalse(grant.isActive(at: deadline.addingTimeInterval(1)))
        for theme in ReadingWidgetAppearance.allCases {
            let style = WidgetStylePreference(appearance: theme, showsScenery: true)
            let restored = try JSONDecoder().decode(WidgetStylePreference.self, from: JSONEncoder().encode(style))
            XCTAssertEqual(restored, style)
            XCTAssertFalse(grant.isActive(at: deadline), "A theme cannot grant premium access")
        }
        XCTAssertEqual(ReadingWidgetAppearance.gold.canonical, .ergChebbi)
        XCTAssertEqual(ReadingWidgetAppearance.teal.canonical, .musandam)
    }

    func testReadingWidgetRollsAtLocalMidnightWithoutCarryingYesterday() throws {
        let date = Date(timeIntervalSince1970: 1_709_251_200)
        let zone = try XCTUnwrap(TimeZone(identifier: "Asia/Almaty"))
        let day = WidgetReadingSnapshot.localDay(date, timezone: zone)
        let snapshot = WidgetReadingSnapshot(
            locale: "kk", today: day, month: WidgetReadingSnapshot.monthIndex(day),
            goalMinutes: 5, weekdays: 127,
            days: [.init(epochDay: day, minutes: 6, didRead: true, targetMinutes: 5, completed: true)])
        XCTAssertEqual(snapshot.current(at: date, timezone: zone)?.minutes, 6)
        let midnight = WidgetReadingSnapshot.nextMidnight(after: date, timezone: zone)
        XCTAssertEqual(snapshot.current(at: midnight, timezone: zone)?.minutes, 0)
        XCTAssertEqual(snapshot.current(at: midnight, timezone: zone)?.targetMinutes, 5)
        XCTAssertEqual(snapshot.current(at: midnight, timezone: zone)?.completed, false)
        XCTAssertNotEqual(ReadingWidgetCopy.text(.goal, locale: "kk"), ReadingWidgetCopy.text(.goal, locale: "en"))
        XCTAssertNil(snapshot.current(at: date.addingTimeInterval(-86_400), timezone: zone))
    }

    func testWeeklyGoalRetainsPreviousMonthAndRespectsPlannedDays() throws {
        let date = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-07-01T12:00:00Z"))
        let zone = TimeZone.gmt
        let today = WidgetReadingSnapshot.localDay(date, timezone: zone)
        let snapshot = WidgetReadingSnapshot(
            locale: "en", today: today, month: WidgetReadingSnapshot.monthIndex(today),
            goalMinutes: 10, weekdays: 21,
            days: [
                .init(epochDay: today - 2, minutes: 6, didRead: true, targetMinutes: 5, completed: true),
                .init(epochDay: today - 1, minutes: 20, didRead: true, targetMinutes: 0, completed: false),
                .init(epochDay: today, minutes: 8, didRead: true, targetMinutes: 10, completed: false),
                .init(epochDay: today + 2, minutes: 0, didRead: false, targetMinutes: 0, completed: false),
            ])
        let week = snapshot.weekDays(at: date, timezone: zone)
        XCTAssertEqual(week.count, 7)
        XCTAssertEqual(week.first?.epochDay, today - 2)
        XCTAssertEqual(week.filter { $0.targetMinutes > 0 }.count, 3)
        XCTAssertEqual(week.filter { $0.targetMinutes > 0 && $0.completed }.count, 1)
        XCTAssertEqual(week.map(\.weekdaySymbolIndex), [1, 2, 3, 4, 5, 6, 0])
        XCTAssertEqual(week[0].goalFraction, 1)
        XCTAssertNil(week[1].goalFraction, "Reading on a rest day does not fill a goal bar")
        XCTAssertEqual(try XCTUnwrap(week[2].goalFraction), 0.8, accuracy: 0.001)
        XCTAssertEqual(week[4].goalFraction, 0)
        XCTAssertEqual(snapshot.weekDays(at: date.addingTimeInterval(2 * 86_400), timezone: zone)[4].targetMinutes, 10)
        XCTAssertTrue(snapshot.weekDays(at: date.addingTimeInterval(-86_400), timezone: zone).isEmpty)
        XCTAssertEqual(HadithlyWidgetKind.weeklyGoal.activityDestination, .goal)
        XCTAssertTrue(HadithlyWidgetKind.resume.supportedFamilies.contains(.systemLarge))
        XCTAssertFalse(HadithlyWidgetKind.resume.supportedFamilies.contains(.systemExtraLarge))
    }

    @MainActor func testPremiumWidgetRoutesOnlyExactPaywallLink() {
        let router = LinkRouter()
        XCTAssertTrue(router.handle(URL(string: "com.hadithly.app://plus")!))
        XCTAssertNotNil(router.pendingPlusWidget)
        router.consumePlusWidget()
        XCTAssertNil(router.pendingPlusWidget)
        for link in [
            "com.hadithly.app://plus/something", "com.hadithly.app://plus?owner=other", "https://hadithly.app/plus",
            "com.hadithly.app://plus#account",
        ] {
            XCTAssertFalse(router.handle(URL(string: link)!))
            XCTAssertNil(router.pendingPlusWidget)
        }
    }

    @MainActor func testReadingWidgetsRouteOnlyExactLocalDestinations() {
        let router = LinkRouter()
        for destination in [ReadingWidgetDestination.goal, .consistency] {
            XCTAssertTrue(router.handle(destination.url))
            XCTAssertEqual(router.consumeActivityWidget(), destination)
            XCTAssertNil(router.consumeActivityWidget())
            XCTAssertNil(router.pendingLink)
        }
        for url in [
            "com.hadithly.app://consistency?account=other", "https://hadithly.app/reading-goal",
            "com.hadithly.app://reading-goal/path",
        ] {
            XCTAssertFalse(router.handle(URL(string: url)!))
        }
    }

    func testAllWidgetLocalesHaveNativeCopyAndPreserveReferences() {
        for (locale, title, empty, continueEmpty, locked, offline) in [
            (
                "en", "Daily Hadith", "Open Hadithly to prepare today’s hadith.", "Read a hadith to continue here.",
                "Unlock your device to resume reading.", "Saved offline copy"
            ),
            (
                "ar", "الحديث اليومي", "افتح حديثلي لتحضير حديث اليوم.", "اقرأ حديثًا للمتابعة هنا.",
                "افتح قفل الجهاز لمتابعة القراءة.", "نسخة محفوظة دون اتصال"
            ),
            (
                "ru", "Хадис дня", "Откройте Hadithly, чтобы подготовить хадис дня.",
                "Прочитайте хадис, чтобы продолжить здесь.", "Разблокируйте устройство, чтобы продолжить чтение.",
                "Сохранённая офлайн-копия"
            ),
            (
                "kk", "Бүгінгі хадис", "Бүгінгі хадисті дайындау үшін Hadithly ашыңыз.",
                "Оқуды осы жерден жалғастыру үшін хадис оқыңыз.", "Оқуды жалғастыру үшін құрылғының құлпын ашыңыз.",
                "Желіден тыс сақталған көшірме"
            ),
            (
                "ky", "Бүгүнкү хадис", "Бүгүнкү хадисти даярдоо үчүн Hadithly'ди ачыңыз.",
                "Окууну бул жерден улантуу үчүн хадис окуңуз.", "Окууну улантуу үчүн түзмөктүн кулпусун ачыңыз.",
                "Офлайн сакталган көчүрмө"
            ),
            (
                "uz", "Bugungi hadis", "Bugungi hadisni tayyorlash uchun Hadithly’ni oching.",
                "Bu yerdan davom ettirish uchun hadis oʻqing.", "Oʻqishni davom ettirish uchun qurilma qulfini oching.",
                "Oflayn saqlangan nusxa"
            ),
            (
                "tr", "Günün hadisi", "Bugünün hadisini hazırlamak için Hadithly’yi açın.",
                "Buradan devam etmek için bir hadis okuyun.", "Okumaya devam etmek için cihazın kilidini açın.",
                "Çevrimdışı kaydedilen kopya"
            ),
            (
                "id", "Hadis hari ini", "Buka Hadithly untuk menyiapkan hadis hari ini.",
                "Baca hadis untuk melanjutkan di sini.", "Buka kunci perangkat untuk melanjutkan membaca.",
                "Salinan tersimpan offline"
            ),
            (
                "ur", "آج کی حدیث", "آج کی حدیث تیار کرنے کے لیے حدیثلی کھولیں۔",
                "یہاں سے جاری رکھنے کے لیے حدیث پڑھیں۔", "مطالعہ جاری رکھنے کے لیے آلہ کھولیں۔", "آف لائن محفوظ نقل"
            ),
            (
                "fr", "Hadith du jour", "Ouvrez Hadithly pour préparer le hadith du jour.",
                "Lisez un hadith pour continuer ici.", "Déverrouillez l’appareil pour reprendre la lecture.",
                "Copie enregistrée hors ligne"
            ),
            (
                "es-419", "Hadiz del día", "Abre Hadithly para preparar el hadiz del día.",
                "Lee un hadiz para continuar aquí.", "Desbloquea el dispositivo para continuar leyendo.",
                "Copia guardada sin conexión"
            ),
            (
                "pt-BR", "Hadith do dia", "Abra o Hadithly para preparar o hadith do dia.",
                "Leia um hadith para continuar aqui.", "Desbloqueie o dispositivo para continuar lendo.",
                "Cópia salva off-line"
            ),
            (
                "sw", "Hadithi ya leo", "Fungua Hadithly ili kuandaa hadithi ya leo.",
                "Soma hadithi ili kuendelea hapa.", "Fungua kifaa ili kuendelea kusoma.",
                "Nakala iliyohifadhiwa nje ya mtandao"
            ),
            (
                "hi", "आज की हदीस", "आज की हदीस तैयार करने के लिए Hadithly खोलें।", "यहाँ जारी रखने के लिए हदीस पढ़ें।",
                "पढ़ना जारी रखने के लिए डिवाइस अनलॉक करें।", "ऑफ़लाइन सहेजी गई प्रति"
            ),
            (
                "bn", "আজকের হাদিস", "আজকের হাদিস প্রস্তুত করতে Hadithly খুলুন।", "এখান থেকে চালিয়ে যেতে একটি হাদিস পড়ুন।",
                "পড়া চালিয়ে যেতে ডিভাইস আনলক করুন।", "অফলাইনে সংরক্ষিত কপি"
            ),
        ] {
            XCTAssertEqual(WidgetCopy.text(.dailyTitle, locale: locale), title)
            XCTAssertEqual(WidgetCopy.text(.dailyEmpty, locale: locale), empty)
            XCTAssertEqual(WidgetCopy.text(.dailyOffline, locale: locale), offline)
            let reference = "Original source · Hadith 57"
            let full = ContinueWidgetPresentation(
                reference: reference, progressFraction: 0.57, progressOrdinal: 57, progressTotal: 100, locale: locale)
            XCTAssertEqual(full.reference, reference)
            XCTAssertEqual(full.localizedEmptyMessage, continueEmpty)
            XCTAssertEqual(full.localizedLockMessage, locked)
            XCTAssertFalse(full.title.isEmpty)
            XCTAssertFalse(full.progressLabel.isEmpty)
            let absent = ContinueWidgetPresentation(
                reference: reference, progressFraction: nil, progressOrdinal: nil, progressTotal: nil, locale: locale)
            XCTAssertEqual(absent.progressLabel, absent.resumeText)
            for key in [
                WidgetCopy.Key.dailyLocked, .dailyAI, .dailyStale, .continueStale, .dailyGalleryDescription,
                .continueGalleryDescription,
            ] {
                XCTAssertFalse(WidgetCopy.text(key, locale: locale).isEmpty)
            }
        }
        XCTAssertEqual(WidgetCopy.text(.dailyTitle, locale: "fr-CA"), WidgetCopy.text(.dailyTitle, locale: "fr"))
        XCTAssertEqual(WidgetCopy.text(.dailyTitle, locale: "id-ID"), WidgetCopy.text(.dailyTitle, locale: "id"))
        XCTAssertEqual(WidgetCopy.text(.dailyTitle, locale: "zz-ZZ"), WidgetCopy.text(.dailyTitle, locale: "en"))
    }

    func testSnapshotAtRefreshBudgetIsFresh() {
        let now = Date(timeIntervalSince1970: 1_000)
        XCTAssertFalse(WidgetRefreshPolicy.isStale(now.addingTimeInterval(-WidgetRefreshPolicy.maximumAge), now: now))
    }

    func testSnapshotBeyondRefreshBudgetIsStale() {
        let now = Date(timeIntervalSince1970: 1_000)
        XCTAssertTrue(
            WidgetRefreshPolicy.isStale(now.addingTimeInterval(-WidgetRefreshPolicy.maximumAge - 1), now: now))
    }

    func testDailySnapshotIsStaleAfterItsLocalDayChanges() {
        let snapshot = WidgetDailySnapshot(
            collectionSlug: "bukhari", providerHadithId: "1", reference: "Bukhari · 1",
            text: "Text", arabicText: "متن", locale: "ur", arabicVisible: true, translationVisible: true, isAI: true,
            sourceScope: "Sahih collection scope · Sunnah.now",
            localDate: "2026-09-19", timezone: "Asia/Almaty", isOffline: false,
            updatedAt: Date(timeIntervalSince1970: 1_758_312_000)
        )
        XCTAssertTrue(WidgetRefreshPolicy.isStale(snapshot, now: Date(timeIntervalSince1970: 1_758_384_000)))
    }

    func testDailyPayloadDoesNotContainPrivateReadingFields() throws {
        let payload = DailyWidgetPayload(
            collectionSlug: "bukhari", providerHadithId: "57", reference: "Bukhari · 57",
            text: "translation", arabicText: "متن", locale: "ur", arabicVisible: true, translationVisible: true,
            isAI: true, sourceScope: "Sahih collection scope · Sunnah.now",
            localDate: "2026-09-19", timezone: "Asia/Almaty", updatedAt: 1_000
        )
        let encoded = String(decoding: try JSONEncoder().encode(payload), as: UTF8.self)
        XCTAssertFalse(encoded.contains("note"))
        XCTAssertFalse(encoded.contains("position"))
        XCTAssertFalse(encoded.contains("account"))
    }

    func testContinueSnapshotContainsPresentationOnly() throws {
        let snapshot = WidgetContinueSnapshot(
            reference: "Bukhari · Hadith 57", progressFraction: 0.57,
            progressOrdinal: 57, progressTotal: 100, locale: "ur", updatedAt: Date(timeIntervalSince1970: 1_000)
        )
        let encoded = String(decoding: try JSONEncoder().encode(snapshot), as: UTF8.self)
        for forbidden in [
            "collectionSlug", "providerHadithId", "position", "account", "note", "volumeId", "arabicExcerpt",
            "translationExcerpt",
        ] {
            XCTAssertFalse(encoded.contains(forbidden), "Continue widget cache must not contain \(forbidden)")
        }
    }

    func testContinuePresentationKeepsOnlyOneReferenceAndSemanticProgress() {
        let presentation = ContinueWidgetPresentation(
            reference: "Bukhari · Hadith 57", progressFraction: 0.57, progressOrdinal: 57, progressTotal: 100,
            locale: "en"
        )
        XCTAssertEqual(presentation.compactLines, ["Bukhari · Hadith 57", "Hadith 57 of 100"])
        XCTAssertEqual(presentation.progressLabel(for: .systemMedium), "Hadith 57 of 100")
        XCTAssertEqual(presentation.progressLabel(for: .systemLarge), "Hadith 57 of 100")
        XCTAssertEqual(presentation.accessoryInlineText, "Resume reading")
        let withoutOrdinal = ContinueWidgetPresentation(
            reference: "Bukhari · Hadith 57", progressFraction: nil, progressOrdinal: nil, progressTotal: nil,
            locale: "en")
        XCTAssertNil(withoutOrdinal.progressLabel(for: .systemMedium))
        XCTAssertNil(withoutOrdinal.progressLabel(for: .systemLarge))
        XCTAssertEqual(withoutOrdinal.progressLabel(for: .systemSmall), "Resume reading")
        XCTAssertFalse(presentation.isRightToLeft)
        XCTAssertEqual(WidgetCopy.text(.continueEmpty, locale: "en"), "Read a hadith to continue here.")
        XCTAssertEqual(WidgetCopy.text(.continueLocked, locale: "en"), "Unlock your device to resume reading.")
    }

    func testContinuePresentationMirrorsUrdu() {
        let presentation = ContinueWidgetPresentation(
            reference: "Bukhari · Hadith 57", progressFraction: 0.5, progressOrdinal: 57, progressTotal: 100,
            locale: "ur")
        XCTAssertTrue(presentation.isRightToLeft)
        XCTAssertEqual(presentation.reference, "Bukhari · Hadith 57")
        XCTAssertTrue(presentation.progressLabel.contains("حدیث"))
    }

    func testContinueProgressUsesOrdinalWhenTotalIsUnavailable() {
        let presentation = ContinueWidgetPresentation(
            reference: "Bukhari · Hadith 57", progressFraction: nil, progressOrdinal: 57, progressTotal: nil,
            locale: "ar")
        XCTAssertEqual(
            presentation.progressLabel, WidgetCopy.format(.continueProgressPartial, locale: "ar", numbers: 57))
    }

    func testWidgetEmptyCopyUsesSelectedLocale() {
        XCTAssertEqual(WidgetCopy.text(.dailyTitle, locale: "ar"), "الحديث اليومي")
        XCTAssertEqual(WidgetCopy.text(.dailyEmpty, locale: "ur"), "آج کی حدیث تیار کرنے کے لیے حدیثلی کھولیں۔")
        XCTAssertEqual(
            ContinueWidgetPresentation(
                reference: "", progressFraction: nil, progressOrdinal: nil, progressTotal: nil, locale: "ar"
            ).localizedEmptyMessage, "اقرأ حديثًا للمتابعة هنا.")
    }

    func testNativeGaugeReceivesAClampedRoundedFraction() {
        XCTAssertEqual(WidgetProgressGaugeValue(fraction: 251.0 / 7277.0).value, 0.03)
        XCTAssertEqual(WidgetProgressGaugeValue(fraction: 3).value, 1)
    }

    func testNativeGaugeHasNoValueWhenProgressIsUnavailable() {
        XCTAssertNil(WidgetProgressGaugeValue(fraction: nil).value)
    }

    @MainActor
    func testDailyWidgetWriteFenceRejectsStaleOutcomesWhenModesChangeAndReturn() {
        let both = DailyWidgetProjection(
            locale: "en", timezone: "Asia/Almaty", arabicVisible: true, translationVisible: true)
        let arabic = DailyWidgetProjection(
            locale: "en", timezone: "Asia/Almaty", arabicVisible: true, translationVisible: false)
        let writes = DailyWidgetWriteFence()
        var value: String? = "existing"
        let oldToday = writes.begin(both)
        let settings = writes.begin(arabic)

        writes.applyIfCurrent(settings, projection: arabic) { value = "Arabic only" }
        writes.applyIfCurrent(oldToday, projection: arabic) { value = "old Both response" }
        XCTAssertEqual(value, "Arabic only")
        writes.applyIfCurrent(oldToday, projection: arabic) { value = nil }
        XCTAssertEqual(value, "Arabic only")
        writes.applyIfCurrent(oldToday, projection: arabic) { value = "old offline cache" }
        XCTAssertEqual(value, "Arabic only")

        let newToday = writes.begin(both)
        writes.applyIfCurrent(newToday, projection: both) { value = "new Both response" }
        writes.applyIfCurrent(oldToday, projection: both) { value = nil }
        XCTAssertEqual(value, "new Both response")
        writes.applyIfCurrent(newToday, projection: arabic) { value = nil }
        XCTAssertEqual(value, "new Both response")
        writes.applyIfCurrent(newToday, projection: both) { value = nil }
        XCTAssertNil(value)
    }

    @MainActor
    func testCancelledDailyWidgetRequestCannotApplyEvenIfCurrent() async {
        let projection = DailyWidgetProjection(
            locale: "en", timezone: "Asia/Almaty", arabicVisible: true, translationVisible: false)
        let writes = DailyWidgetWriteFence()
        let request = writes.begin(projection)
        let applied = await Task { @MainActor in
            withUnsafeCurrentTask { $0?.cancel() }
            var didApply = false
            writes.applyIfCurrent(request, projection: projection) { didApply = true }
            return didApply
        }.value
        XCTAssertFalse(applied)
    }

    @MainActor
    func testAbandonedTodayDoesNotStealLiveSettingsWidgetRefresh() {
        let arabic = DailyWidgetProjection(
            locale: "en", timezone: "Asia/Almaty", arabicVisible: true, translationVisible: false)
        let writes = DailyWidgetWriteFence()
        let settings = writes.begin(arabic)
        let today = writes.observe(arabic)
        var value: String? = "existing"
        writes.applyOfflineIfIdle(today, projection: arabic) { value = nil }
        XCTAssertEqual(value, "existing")
        writes.applyIfCurrent(settings, projection: arabic) { value = "Arabic only" }
        XCTAssertEqual(value, "Arabic only")
        writes.finish(settings)
        writes.applyOfflineIfIdle(today, projection: arabic) { value = nil }
        XCTAssertEqual(value, "Arabic only")

        let newToday = writes.observe(arabic)
        writes.applyOfflineIfIdle(newToday, projection: arabic) { value = "matching offline snapshot" }
        XCTAssertEqual(value, "matching offline snapshot")
    }

    func testDailyOfflineCacheRequiresSameVisibilityLocaleAndTimezone() {
        let snapshot = WidgetDailySnapshot(
            collectionSlug: "bukhari", providerHadithId: "1", reference: "Bukhari · 1",
            text: "translation", arabicText: "نص", locale: "en", arabicVisible: true, translationVisible: true,
            isAI: false, sourceScope: "Sunnah.now", localDate: "2026-12-18", timezone: "Asia/Almaty",
            isOffline: false, updatedAt: Date(timeIntervalSince1970: 1_000)
        )
        XCTAssertTrue(
            DailyWidgetProjection(locale: "en", timezone: "Asia/Almaty", arabicVisible: true, translationVisible: true)
                .matches(snapshot))
        XCTAssertFalse(
            DailyWidgetProjection(locale: "en", timezone: "Asia/Almaty", arabicVisible: true, translationVisible: false)
                .matches(snapshot))
        XCTAssertFalse(
            DailyWidgetProjection(locale: "en", timezone: "Asia/Almaty", arabicVisible: false, translationVisible: true)
                .matches(snapshot))
        XCTAssertFalse(
            DailyWidgetProjection(locale: "ur", timezone: "Asia/Almaty", arabicVisible: true, translationVisible: true)
                .matches(snapshot))
        XCTAssertFalse(
            DailyWidgetProjection(locale: "en", timezone: "UTC", arabicVisible: true, translationVisible: true).matches(
                snapshot))
    }
}
