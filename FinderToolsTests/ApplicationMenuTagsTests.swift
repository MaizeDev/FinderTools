import XCTest
@testable import FinderTools

final class ApplicationMenuTagsTests: XCTestCase {
    private let editor = "/Applications/Editor.app"
    private let viewer = "/Applications/Viewer.app"
    private let terminal = "/Applications/Terminal.app"

    func testReorderingPreservesTagsForExistingMenuItems() throws {
        var tags = ApplicationMenuTags()
        tags.update(paths: [editor, viewer])
        let editorTag = try XCTUnwrap(tags.tag(forPath: editor))
        let viewerTag = try XCTUnwrap(tags.tag(forPath: viewer))

        tags.update(paths: [terminal, viewer, editor])

        XCTAssertEqual(tags.tag(forPath: editor), editorTag)
        XCTAssertEqual(tags.path(forTag: editorTag), editor)
        XCTAssertEqual(tags.tag(forPath: viewer), viewerTag)
        XCTAssertEqual(tags.path(forTag: viewerTag), viewer)
    }

    func testRemovedMenuTagNeverOpensAReplacementApp() throws {
        var tags = ApplicationMenuTags()
        tags.update(paths: [editor, viewer])
        let oldTag = try XCTUnwrap(tags.tag(forPath: editor))

        tags.update(paths: [terminal, viewer])
        XCTAssertNil(tags.path(forTag: oldTag))
        XCTAssertNil(tags.tag(forPath: editor))
        XCTAssertNotEqual(tags.tag(forPath: terminal), oldTag)

        tags.update(paths: [])
        XCTAssertNil(tags.tag(forPath: terminal))
        tags.update(paths: [editor])
        XCTAssertNotEqual(tags.tag(forPath: editor), oldTag)
        XCTAssertNil(tags.path(forTag: oldTag))
    }

    func testDuplicatePathsResolveToTheSameTag() throws {
        var tags = ApplicationMenuTags()
        tags.update(paths: [editor, editor, viewer])
        let editorTag = try XCTUnwrap(tags.tag(forPath: editor))
        let viewerTag = try XCTUnwrap(tags.tag(forPath: viewer))

        XCTAssertNotEqual(editorTag, viewerTag)
        XCTAssertEqual(tags.path(forTag: editorTag), editor)
        XCTAssertEqual(tags.path(forTag: viewerTag), viewer)
    }
}
