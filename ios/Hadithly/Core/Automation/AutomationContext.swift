import Foundation

enum AutomationContext {
    static var isActive: Bool {
#if DEBUG || DIAGNOSTICS_VERIFICATION
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil ||
            ProcessInfo.processInfo.environment["HADITHLY_UI_TESTING"] == "1"
#else
        false
#endif
    }

    static func allows(_ argument: String) -> Bool {
        isActive && ProcessInfo.processInfo.arguments.contains(argument)
    }
}
