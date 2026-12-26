import Foundation

/// Test-only entry points must not be reachable by launching an ordinary
/// Debug app with a copied command-line argument.
enum AutomationContext {
    static var isActive: Bool {
        #if DEBUG && HADITHLY_FUNCTIONAL_LOCAL_PREVIEW
        false
        #elseif DEBUG && HADITHLY_DEVICE_LIVE_PREVIEW
        true
        #elseif DEBUG || DIAGNOSTICS_VERIFICATION
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
            || ProcessInfo.processInfo.environment["HADITHLY_UI_TESTING"] == "1"
        #else
        false
#endif
    }

    static var finishingScreen: String? {
        #if DEBUG && HADITHLY_FUNCTIONAL_LOCAL_PREVIEW
        nil
        #elseif DEBUG && HADITHLY_DEVICE_LIVE_PREVIEW
        ProcessInfo.processInfo.environment["FINISH_SCREEN"] ?? "welcome"
        #else
        ProcessInfo.processInfo.environment["FINISH_SCREEN"]
        #endif
    }

    static func allows(_ argument: String) -> Bool {
        #if DEBUG && HADITHLY_FUNCTIONAL_LOCAL_PREVIEW
        false
        #elseif DEBUG && HADITHLY_DEVICE_LIVE_PREVIEW
        ["-NativeFinishingFixture", "-IsolatedReaderFixture", "-WadiLaunchSplash", "-WadiFirstReadingDelay"].contains(
            argument)
        #else
        isActive && ProcessInfo.processInfo.arguments.contains(argument)
        #endif
    }
}
