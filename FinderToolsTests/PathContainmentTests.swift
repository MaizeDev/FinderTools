import XCTest
@testable import FinderTools

/// D-09：路径包含判断的规则（大小写、符号链接、路径组件边界）。
final class PathContainmentTests: XCTestCase {
    private let desktop = URL(fileURLWithPath: "/Users/test/Desktop", isDirectory: true)

    func testAcceptsSamePathAndDescendants() {
        XCTAssertTrue(PathContainment.isInside(desktop, folder: desktop))
        XCTAssertTrue(
            PathContainment.isInside(
                desktop.appendingPathComponent("a/b.txt"),
                folder: desktop
            )
        )
    }

    func testRejectsSiblingWithSamePrefix() {
        XCTAssertFalse(
            PathContainment.isInside(
                URL(fileURLWithPath: "/Users/test/Desktop-old", isDirectory: true),
                folder: desktop
            )
        )
        XCTAssertFalse(
            PathContainment.isInside(
                URL(fileURLWithPath: "/Users/test", isDirectory: true),
                folder: desktop
            )
        )
    }

    func testCaseSensitivityFollowsVolume() throws {
        let base = URL(fileURLWithPath: "/System/Library", isDirectory: true)
        let upperCased = URL(fileURLWithPath: "/System/LIBRARY", isDirectory: true)
        let isCaseSensitive = try XCTUnwrap(base.resourceValues(
            forKeys: [.volumeSupportsCaseSensitiveNamesKey]
        ).volumeSupportsCaseSensitiveNames)

        XCTAssertEqual(PathContainment.isInside(upperCased, folder: base), !isCaseSensitive)
    }

    func testResolvesSymbolicLinks() throws {
        // Use the system time-zone symlink and a real descendant without creating fixtures.
        let link = URL(fileURLWithPath: "/usr/share/zoneinfo", isDirectory: true)
        let target = try FileManager.default.destinationOfSymbolicLink(atPath: link.path)
        let realFolder = URL(
            fileURLWithPath: target,
            isDirectory: true,
            relativeTo: link.deletingLastPathComponent()
        ).absoluteURL
        let descendant = "Etc/UTC"
        XCTAssertTrue(FileManager.default.fileExists(atPath: realFolder.appendingPathComponent(descendant).path))
        XCTAssertTrue(PathContainment.isInside(link.appendingPathComponent(descendant), folder: realFolder))
        XCTAssertTrue(PathContainment.areEquivalent(link, realFolder))
    }

    func testEquivalentIgnoresStandardization() {
        let messy = URL(fileURLWithPath: "/Users/test/Desktop/../Desktop", isDirectory: true)
        XCTAssertTrue(PathContainment.areEquivalent(messy, desktop))
        XCTAssertFalse(
            PathContainment.areEquivalent(
                desktop,
                desktop.appendingPathComponent("sub", isDirectory: true)
            )
        )
    }
}
