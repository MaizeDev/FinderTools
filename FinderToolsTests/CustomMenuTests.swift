import AppKit
import XCTest
@testable import FinderTools

final class CustomMenuTests: XCTestCase {
    func testMenuChannelMatchesHostAndRejectsOtherBuild() throws {
        XCTAssertEqual(Bundle.main.bundleIdentifier, FinderToolsChannel.appID)
        let handlers = try XCTUnwrap(Bundle.main.infoDictionary?["CFBundleURLTypes"] as? [[String: Any]])
        XCTAssertEqual(handlers.first?["CFBundleURLSchemes"] as? [String], [FinderToolsChannel.scheme])
        XCTAssertEqual(MenuNotificationName.settings.rawValue, FinderToolsChannel.appID + ".menuSettingsDidChange")
        XCTAssertEqual(AutomaticMenu.heartbeat.rawValue, FinderToolsChannel.appID + ".automatic.heartbeat")
        let other = FinderToolsChannel.isTrial ? "findertools" : "findertools.trial"
        XCTAssertNil(CustomSelection(request: try XCTUnwrap(URL(string: "\(other)://menu?scope=file&item=/a"))))
        let command = try XCTUnwrap(URL(string: "\(other)://choose?item=/a"))
        XCTAssertThrowsError(try FinderCommand(url: command))
    }

    func testPanelSelectionPreservesScopeAndLimits() throws {
        let folder = URL(fileURLWithPath: "/example", isDirectory: true)
        let files = (0..<500).map { folder.appendingPathComponent("\($0).txt") }
        XCTAssertEqual(CustomSelection(scope: .folder, urls: [folder])?.scope, .folder)
        XCTAssertEqual(CustomSelection(scope: .background, urls: [folder])?.scope, .background)
        XCTAssertEqual(CustomSelection(scope: .file, urls: files)?.urls, files)
        XCTAssertNil(CustomSelection(scope: .file, urls: files + [folder]))
        XCTAssertNil(CustomSelection(scope: .folder, urls: files))
        XCTAssertNil(CustomSelection(scope: .file, urls: []))
        XCTAssertNil(CustomSelection(scope: .file, urls: [files[0], files[0]]))
        XCTAssertNil(CustomSelection(scope: .file, urls: [try XCTUnwrap(URL(string: "https://example.com"))]))
    }

    @MainActor
    func testAppKitMenuUsesVisibleActionsAndRoutesChoice() throws {
        let url = try XCTUnwrap(URL(string: "\(FinderToolsChannel.scheme)://menu?scope=file&item=/a&item=/b"))
        let selection = try XCTUnwrap(CustomSelection(request: url))
        let layout = CustomLayout(order: ["copyPath", "separator", "copy"], hidden: ["open", "openWith", "info", "trash"])
        let presenter = CustomMenuPresenter()
        let menu = presenter.makeMenu(selection, layout: layout)
        XCTAssertEqual(menu.items.map(\.title), ["已选 2 项", "拷贝路径", "", "拷贝"])
        XCTAssertFalse(menu.items[0].isEnabled)
        XCTAssertTrue(menu.items[2].isSeparatorItem)
        XCTAssertNil(presenter.chosen)
        menu.performActionForItem(at: 1)
        guard case .operation(.copyPath) = presenter.chosen else { return XCTFail("Incorrect menu target") }
    }

    func testSelection() throws {
        let request = try XCTUnwrap(URL(string: "\(FinderToolsChannel.scheme)://menu?scope=file&item=/a%20b&item=/a%26b"))
        let selection = try XCTUnwrap(CustomSelection(request: request))
        XCTAssertEqual(selection.urls.map(\.path), ["/a b", "/a&b"])
        XCTAssertEqual(selection.scope, .file)
        for query in ["scope=unknown&item=/a", "scope=file", "scope=background&item=/a&item=/b",
                      "scope=file&item=relative", "scope=file&item=/a&item=/a", "scope=file&item=/a/../x",
                      "scope=file&item=/a&action=trash", "scope=file&item=/a%00x",
                      "scope=file" + (0...500).map { "&item=/\($0)" }.joined()] {
            XCTAssertNil(CustomSelection(request: try XCTUnwrap(URL(string: "\(FinderToolsChannel.scheme)://menu?" + query))))
        }
    }

    func testLayoutNormalizationAndStorage() throws {
        let suite = UUID().uuidString
        let store = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { store.removePersistentDomain(forName: suite) }
        let layout = CustomLayout(order: ["separator", "copyPath", "copyPath", "old", "terminal"], hidden: ["open"])
        layout.save(.file, store: store)
        XCTAssertEqual(CustomLayout.load(.file, store: store), layout)
        XCTAssertEqual(CustomLayout.load(.folder, store: store), CustomLayout())
        XCTAssertEqual(layout.visible(.file, count: 2), [.copyPath, .openWith, .copy, .info, .trash])
        XCTAssertEqual(layout.rows(.background).count, MenuScope.background.defaults.count)
    }

    func testNamesAndProtocol() throws {
        for name in ["", "  ", ".", "..", "x/y", "../x", "a:b", "a\0b"] {
            XCTAssertFalse(CustomSelection.validName(name))
        }
        XCTAssertTrue(CustomSelection.validName("项目 1.md"))
        let config = MenuConfiguration(newFiles: [:], applications: [:], applicationOptions: [], customMenuEnabled: true)
        let data = try JSONEncoder().encode(config.removingApplicationOptions())
        let result = try JSONDecoder().decode(MenuConfiguration.self, from: data)
        XCTAssertEqual(result.merging(applicationOptions: []).customMenuEnabled, true)
        XCTAssertNil(MenuConfiguration.defaults.customMenuEnabled)
    }
}
