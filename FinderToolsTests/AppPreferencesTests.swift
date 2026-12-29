import XCTest
@testable import FinderTools

final class AppPreferencesTests: XCTestCase {
    // Each test owns a distinct suite; never clear a domain or fall back to the app's preferences.
    private let suiteName = "com.wheat.FinderToolsTests.preferences.\(UUID().uuidString)"

    private func preferences() throws -> AppPreferences {
        AppPreferences(defaults: try XCTUnwrap(UserDefaults(suiteName: suiteName)))
    }

    func testDefaultKeepsDockIcon() throws {
        XCTAssertFalse(try preferences().hideDockIconAfterLastWindowClosed)
    }

    func testSettingIsPersisted() throws {
        try preferences().hideDockIconAfterLastWindowClosed = true

        let reloaded = try preferences()
        XCTAssertTrue(reloaded.hideDockIconAfterLastWindowClosed)
    }

    func testSettingCanBeTurnedOffAgain() throws {
        try preferences().hideDockIconAfterLastWindowClosed = true
        try preferences().hideDockIconAfterLastWindowClosed = false

        XCTAssertFalse(try preferences().hideDockIconAfterLastWindowClosed)
    }

    // MARK: - 第 20 步：登录启动提示条

    func testLaunchAtLoginHintIsShownByDefault() throws {
        XCTAssertFalse(try preferences().hasDismissedLaunchAtLoginHint)
    }

    func testLaunchAtLoginHintDismissalIsPersisted() throws {
        try preferences().hasDismissedLaunchAtLoginHint = true

        let reloaded = try preferences()
        XCTAssertTrue(reloaded.hasDismissedLaunchAtLoginHint)
    }
}
