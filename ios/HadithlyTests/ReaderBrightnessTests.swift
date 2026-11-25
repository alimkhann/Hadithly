import XCTest
@testable import Hadithly

@MainActor
final class ReaderBrightnessTests: XCTestCase {
    func testRestoresOwnedBrightnessAndResumesWithoutOverwritingExternalChange() {
        var screen: CGFloat = 0.6
        let session = ReaderBrightnessSession(read: { screen }, write: { screen = $0 })
        session.resume()
        session.set(0.3)
        XCTAssertEqual(screen, 0.3, accuracy: 0.001)
        session.suspend()
        XCTAssertEqual(screen, 0.6, accuracy: 0.001)
        session.resume()
        XCTAssertEqual(screen, 0.3, accuracy: 0.001)
        screen = 0.8
        session.observeSystemChange()
        session.finish()
        XCTAssertEqual(screen, 0.8, accuracy: 0.001)
    }

    func testExternalChangeBeforeFirstAdjustmentBecomesRestoreBaseline() {
        var screen: CGFloat = 0.6
        let session = ReaderBrightnessSession(read: { screen }, write: { screen = $0 })
        session.resume()
        screen = 0.8
        session.observeSystemChange()
        XCTAssertEqual(session.value, 0.8, accuracy: 0.001)
        session.set(0.2)
        session.finish()
        XCTAssertEqual(screen, 0.8, accuracy: 0.001)
    }

    func testExternalChangeWhileSuspendedIsNotOverwrittenOnResume() {
        var screen: CGFloat = 0.6
        let session = ReaderBrightnessSession(read: { screen }, write: { screen = $0 })
        session.resume()
        session.set(0.2)
        session.suspend()
        screen = 0.9
        session.resume()
        XCTAssertEqual(screen, 0.9, accuracy: 0.001)
        session.finish()
        XCTAssertEqual(screen, 0.9, accuracy: 0.001)
    }
}
