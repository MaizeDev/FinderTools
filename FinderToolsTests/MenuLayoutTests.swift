import XCTest
@testable import FinderTools

final class MenuLayoutTests: XCTestCase {
    func testLegacyOrderAndEmptyMenu() throws {
        let legacy = try JSONDecoder().decode(MenuConfiguration.self, from: Data(#"{"newFiles":{},"applications":{}}"#.utf8))
        XCTAssertNil(legacy.layout)
        var layout = MenuLayout()
        let standard = layout.resolve(.background, available: ["text", "json"], setting: legacy.newFileSetting)
        XCTAssertEqual(standard.primary, [MenuLayout.groupID, MenuLayout.terminalID])
        XCTAssertEqual(standard.submenu, ["text"])
        layout.terminalEnabled = false
        XCTAssertTrue(layout.resolve(.background, available: ["json"], setting: legacy.newFileSetting).primary.isEmpty)
    }

    func testRelativeMovePreservesHiddenAndSubmenuSlots() {
        let all = ["text", "word", "swift"]
        var layout = MenuLayout()
        layout.replace(.background, available: all, moving: ["text", MenuLayout.terminalID], with: [MenuLayout.terminalID, "text"])
        XCTAssertEqual(layout.background, [MenuLayout.terminalID, "word", "swift", MenuLayout.groupID, "text"])
        XCTAssertTrue(layout.items.isEmpty)
    }

    func testCatalogFilteringAndSettingsRoundTrip() throws {
        let layout = MenuLayout(items: ["missing", "other", "b", "b", MenuLayout.groupID, "a"])
        let config = MenuConfiguration(newFiles: [:], applications: [:], applicationOptions: [], layout: layout)
        let data = try JSONEncoder().encode(config.removingApplicationOptions())
        let restored = try JSONDecoder().decode(MenuConfiguration.self, from: data).merging(applicationOptions: [])
        XCTAssertEqual(restored.layout, layout)
        let menu = layout.resolve(.items, available: ["a", "c", "b"]) { id in
            MenuItemSetting(isEnabled: id != "c", placement: id == "a" ? .primary : .submenu)
        }
        XCTAssertEqual(menu.primary, [MenuLayout.groupID, "a"])
        XCTAssertEqual(menu.submenu, ["other", "b"])
    }
}
