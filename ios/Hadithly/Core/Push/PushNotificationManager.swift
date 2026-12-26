import ConvexMobile
import Foundation
import Observation
import UIKit
import UserNotifications

/// Registers the device for APNs and uploads the token to Convex so the
/// scheduled daily hadith send can reach this device. A singleton because
/// the UIApplicationDelegate receives the token with no view context.
@MainActor
@Observable
final class PushNotificationManager: NSObject {
    enum RegistrationState: Equatable {
        case unknown
        case notAuthorized
        case registered(String)
        case failed(String)
    }

    static let shared = PushNotificationManager()

    private(set) var state: RegistrationState = .unknown
    private(set) var authorizationGranted = false

    /// Set by AppEnvironment: uploads the token once a Convex session exists.
    /// Injected as a closure to keep this type free of app wiring.
    var uploadHandler: ((String) async -> Void)?
    /// Installed by AppEnvironment so the UIKit delegate does not own SwiftUI navigation.
    var openHandler: (([AnyHashable: Any]) -> Void)?

    private static let tokenKey = "push.deviceToken"

    private override init() {
        super.init()
        if let saved = UserDefaults.standard.string(forKey: Self.tokenKey) {
            state = .registered(saved)
        }
    }

    /// Requests notification permission and an APNs token. The token arrives
    /// asynchronously through the app delegate; the return value here only
    /// reflects authorization.
    @discardableResult
    func requestAuthorizationAndRegister() async -> Bool {
        let center = UNUserNotificationCenter.current()
        do {
            authorizationGranted = try await center.requestAuthorization(
                options: [.alert, .sound, .badge]
            )
        } catch {
            state = .failed(error.localizedDescription)
            return false
        }
        guard authorizationGranted else {
            state = .notAuthorized
            return false
        }
        if !AppMode.isFunctionalLocalPreview {
            UIApplication.shared.registerForRemoteNotifications()
        }
        return true
    }

    func handleDeviceToken(_ deviceToken: Data) {
        let hex = deviceToken.map { String(format: "%02x", $0) }.joined()
        state = .registered(hex)
        UserDefaults.standard.set(hex, forKey: Self.tokenKey)
        uploadCurrentToken()
    }

    func handleRegistrationFailure(_ error: Error) {
        state = .failed(error.localizedDescription)
    }

    /// Called after sign-in once the Convex session is live.
    func uploadTokenIfNeeded() async {
        uploadCurrentToken()
    }

    private func uploadCurrentToken() {
        guard case .registered(let token) = state else { return }
        Task { await uploadHandler?(token) }
    }
}


@MainActor
final class GoalReminderScheduler {
    static let shared = GoalReminderScheduler()
    static let prefix = "hadithly-reading-goal-"
    static let permissionChanged = Notification.Name("hadithlyReadingGoalPermissionChanged")

    private let center = UNUserNotificationCenter.current()
    private let defaults = UserDefaults.standard
    private let armedKey = "notifications.goalReminder.armed.v1"
    private let consumedKey = "notifications.goalReminder.consumedDay.v1"
    private var generation = UUID()
    private var lastApplied: GoalReminderPlan?
    private var applied = false
    private var lastClockRevision = -1

    func reconcile(_ plan: GoalReminderPlan?, clockRevision: Int = 0) async {
        let ticket = UUID()
        generation = ticket
        let authorization = await center.notificationSettings().authorizationStatus
        guard !Task.isCancelled, generation == ticket else { return }
        let allowed = authorization == .authorized || authorization == .provisional || authorization == .ephemeral
        let effective = allowed ? plan : nil
        if applied, lastApplied == effective, lastClockRevision == clockRevision { return }
        lastClockRevision = clockRevision

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let now = Date.now
        let today = GoalReminderPlan.dayKey(now, calendar: calendar)
        let previous = defaults.dictionary(forKey: armedKey) as? [String: Double] ?? [:]
        if let due = previous[today], due <= now.timeIntervalSince1970 {
            defaults.set(today, forKey: consumedKey)
        }
        let consumed = defaults.string(forKey: consumedKey)
        let pending = await center.pendingNotificationRequests()
        guard !Task.isCancelled, generation == ticket else { return }
        center.removePendingNotificationRequests(
            withIdentifiers: pending.filter {
                $0.identifier.hasPrefix(Self.prefix)
            }.map(\.identifier))
        defaults.removeObject(forKey: armedKey)
        applied = false

        if effective == nil || effective?.completedToday == true {
            let delivered = await center.deliveredNotifications()
            guard !Task.isCancelled, generation == ticket else { return }
            center.removeDeliveredNotifications(
                withIdentifiers: delivered.filter {
                    $0.request.identifier.hasPrefix(Self.prefix)
                }.map { $0.request.identifier })
        }

        guard let effective else {
            lastApplied = nil
            applied = true
            return
        }
        let dates = effective.dates(after: now, calendar: calendar, consumedDay: consumed)
        var armed: [String: Double] = [:]
        var success = true
        for date in dates {
            guard !Task.isCancelled, generation == ticket else { return }
            let day = GoalReminderPlan.dayKey(date, calendar: calendar)
            let id = Self.prefix + day + "-" + ticket.uuidString
            let content = UNMutableNotificationContent()
            let locale = Locale(identifier: effective.locale)
            content.title = String(localized: "Reading goal", locale: locale)
            content.body = String(localized: "Time to read", locale: locale)
            content.sound = .default
            var parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
            parts.calendar = calendar
            do {
                try await center.add(
                    UNNotificationRequest(
                        identifier: id, content: content,
                        trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)))
                guard !Task.isCancelled, generation == ticket else {
                    center.removePendingNotificationRequests(withIdentifiers: [id])
                    return
                }
                armed[day] = date.timeIntervalSince1970
                defaults.set(armed, forKey: armedKey)
            } catch {
                success = false
            }
        }
        guard generation == ticket else { return }
        lastApplied = effective
        applied = success
    }
}

/// Bridges APNs callbacks into PushNotificationManager and shows the daily
/// hadith banner while the app is in the foreground.
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(
        _ application: UIApplication,
        configurationForConnecting session: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        if #available(iOS 27, *) {
            configuration.delegateClass = ReaderOrientationSceneDelegate.self
        }
        return configuration
    }

    func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        ReaderOrientation.supportedOrientations(in: window?.windowScene)
    }

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        if !AppMode.isPrivatePreview { UNUserNotificationCenter.current().delegate = self }
        return true
    }

    func application(
        _ application: UIApplication,
        didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
    ) {
        Task { @MainActor in
            PushNotificationManager.shared.handleDeviceToken(deviceToken)
        }
    }

    func application(
        _ application: UIApplication,
        didFailToRegisterForRemoteNotificationsWithError error: Error
    ) {
        Task { @MainActor in
            PushNotificationManager.shared.handleRegistrationFailure(error)
        }
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        #if DEBUG && HADITHLY_FUNCTIONAL_LOCAL_PREVIEW
        if notification.request.identifier.hasPrefix("hadithly-local-test-") {
            return [.banner, .list, .sound]
        }
        #endif
        return [.banner, .sound, .badge]
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let request = response.notification.request
        let payload = request.content.userInfo
        await MainActor.run {
            if request.identifier.hasPrefix(GoalReminderScheduler.prefix) {
                ReadingShortcutInbox.shared.enqueue(.goal)
            } else {
                PushNotificationManager.shared.openHandler?(payload)
            }
        }
    }
}
