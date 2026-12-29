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
        XCTAssertTrue(PathContainment.uncoveredTargets(
            [link.appendingPathComponent(descendant)], folders: [realFolder]
        ).isEmpty)
    }

    func testBatchCoverageKeepsOnlyUncoveredTargetsInOrder() {
        let sibling = URL(fileURLWithPath: "/Users/test/Desktop-old/file.txt")
        let documents = URL(fileURLWithPath: "/Users/test/Documents", isDirectory: true)
        let downloads = URL(fileURLWithPath: "/Users/test/Downloads", isDirectory: true)
        let targets = [sibling, desktop, documents.appendingPathComponent("a.txt"), downloads]

        XCTAssertEqual(PathContainment.uncoveredTargets(targets, folders: [desktop, documents]), [sibling, downloads])
        XCTAssertEqual(PathContainment.uncoveredTargets(targets, folders: []), targets)
        XCTAssertTrue(PathContainment.uncoveredTargets([], folders: [desktop]).isEmpty)
    }

    func testMostSpecificFoldersDeduplicatesInFirstMatchOrder() {
        let home = desktop.deletingLastPathComponent()
        let documents = home.appendingPathComponent("Documents", isDirectory: true)
        let targets = [
            documents.appendingPathComponent("draft.txt"),
            desktop.appendingPathComponent("notes.txt"),
            documents.appendingPathComponent("final.txt"),
            home.appendingPathComponent("file.txt")
        ]

        XCTAssertEqual(
            PathContainment.mostSpecificFolders(for: targets, in: [home, desktop, documents]),
            [documents, desktop, home]
        )
    }

    func testMostSpecificFoldersRejectsTheEntireSelectionIfOneTargetIsOutside() {
        let outside = URL(fileURLWithPath: "/Users/test/Desktop-old/file.txt")
        XCTAssertNil(PathContainment.mostSpecificFolders(for: [desktop, outside], in: [desktop]))
        XCTAssertNil(PathContainment.mostSpecificFolders(for: [desktop], in: []))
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
