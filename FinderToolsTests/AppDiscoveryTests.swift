import XCTest
@testable import FinderTools

final class AppDiscoveryTests: XCTestCase {
    func testEnabledDefaultWinsEvenWhenItsPathIsLonger() {
        let disabled = option(id: "editor", path: "/A.app", enabled: false)
        let enabled = option(id: "editor", path: "/Applications/A.app")

        XCTAssertEqual(AppDiscovery.menuOptions(from: [disabled, enabled]).map(\.path), [enabled.path])
        XCTAssertEqual(AppDiscovery.menuOptions(from: [enabled, disabled]).map(\.path), [enabled.path])
    }

    func testShorterPathWinsAmongEquallyEnabledInstallations() {
        let long = option(id: "editor", path: "/Applications/A.app")
        let short = option(id: "editor", path: "/B.app")

        XCTAssertEqual(AppDiscovery.menuOptions(from: [long, short]).map(\.path), [short.path])
        XCTAssertEqual(AppDiscovery.menuOptions(from: [short, long]).map(\.path), [short.path])
    }

    func testEqualLengthPathsChooseTheSameInstallationInEitherOrder() {
        let first = option(id: "editor", path: "/Applications/A.app")
        let second = option(id: "editor", path: "/Applications/B.app")

        XCTAssertEqual(AppDiscovery.menuOptions(from: [first, second]).map(\.path), [first.path])
        XCTAssertEqual(AppDiscovery.menuOptions(from: [second, first]).map(\.path), [first.path])
    }

    func testCatalogSortsByDefaultThenNameAndBreaksTiesByID() {
        let options = [
            option(id: "disabled", name: "A", path: "/Disabled.app", enabled: false),
            option(id: "z-editor", name: "Editor", path: "/Z.app"),
            option(id: "a-editor", name: "Editor", path: "/A.app"),
            option(id: "number10", name: "Editor 10", path: "/Editor10.app"),
            option(id: "number2", name: "Editor 2", path: "/Editor2.app")
        ]

        let expected = ["a-editor", "z-editor", "number2", "number10", "disabled"]
        XCTAssertEqual(AppDiscovery.menuOptions(from: options).map(\.preferenceID), expected)
        XCTAssertEqual(AppDiscovery.menuOptions(from: options.reversed()).map(\.preferenceID), expected)
    }

    func testRendersIconsOnlyForPreferredInstallationsInMenuOrder() {
        let other = option(id: "reader", name: "Reader", path: "/Reader.app")
        let duplicate = option(id: "editor", path: "/A.app", enabled: false)
        let preferred = option(id: "editor", path: "/Applications/A.app")
        var paths: [String] = []

        let result = AppDiscovery.menuOptions(from: [other, duplicate, preferred]) { path in
            paths.append(path)
            return Data(path.utf8)
        }

        XCTAssertEqual(paths, [preferred.path, other.path])
        XCTAssertEqual(result.map(\.path), paths)
        XCTAssertEqual(result.map(\.menuIconData), paths.map { Data($0.utf8) })
    }

    func testMissingIconKeepsPreferredCapabilitiesAndFallbackSymbol() {
        let preferred = ApplicationMenuOption(
            preferenceID: "editor", name: "Editor", path: "/A.app", fallbackSymbol: "doc.text",
            supportedExtensions: ["md"], opensDirectories: true, opensAnyFile: true,
            supportedTypeIdentifiers: ["public.text"], isBundleOpener: true
        )
        let duplicate = option(id: "editor", path: "/Other/A.app")
        let result = AppDiscovery.menuOptions(from: [duplicate, preferred]) { path in
            XCTAssertEqual(path, preferred.path)
            return nil
        }

        XCTAssertEqual(result, [preferred])
    }

    func testScanChecksEachPathOnceAndCollectsAllMatchedExtensions() {
        let accepted = "/Applications/Editor.app"
        let rejected = "/Applications/Background.app"
        let alternateSpelling = "/Applications/Subfolder/../Editor.app"
        let matches = [
            "txt": [accepted, rejected, accepted],
            "md": [alternateSpelling, rejected],
            "png": [rejected]
        ]
        var checkedPaths: [String] = []

        let result = AppDiscovery.matchedExtensions(
            for: ["txt", "md", "png"],
            applicationURLs: { (matches[$0] ?? []).map { URL(fileURLWithPath: $0) } },
            isEligiblePath: { path in
                checkedPaths.append(path)
                return path == accepted
            }
        )

        XCTAssertEqual(checkedPaths, [accepted, rejected])
        XCTAssertEqual(result, [accepted: ["txt", "md"]])
    }

    private func option(
        id: String,
        name: String = "Editor",
        path: String,
        enabled: Bool = true
    ) -> ApplicationMenuOption {
        ApplicationMenuOption(
            preferenceID: id,
            name: name,
            path: path,
            fallbackSymbol: "app",
            isEnabledByDefault: enabled
        )
    }
}
