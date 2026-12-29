import XCTest
@testable import FinderTools

final class FileCreatorTests: XCTestCase {
    private let directory = URL(fileURLWithPath: "/tmp/FinderTools-fixture", isDirectory: true)

    func testUsesTheOriginalNameWhenItIsAvailable() throws {
        var tried: [String] = []
        let destination = try FileCreator.createAtUniqueDestination(in: directory, fileExtension: "txt") {
            tried.append($0.lastPathComponent)
        }

        XCTAssertEqual(tried, ["未命名.txt"])
        XCTAssertEqual(destination.deletingLastPathComponent(), directory)
        XCTAssertEqual(destination.lastPathComponent, "未命名.txt")
    }

    func testFileExistsDuringWriteTriesTheNextName() throws {
        var tried: [String] = []
        let destination = try FileCreator.createAtUniqueDestination(in: directory, fileExtension: "docx") {
            tried.append($0.lastPathComponent)
            if tried.count < 3 {
                throw CocoaError(.fileWriteFileExists)
            }
        }

        XCTAssertEqual(tried, ["未命名.docx", "未命名 2.docx", "未命名 3.docx"])
        XCTAssertEqual(destination.lastPathComponent, "未命名 3.docx")
    }

    func testPermissionErrorAfterAConflictDoesNotRetry() {
        var tried: [String] = []
        XCTAssertThrowsError(try FileCreator.createAtUniqueDestination(in: directory, fileExtension: "txt") {
            tried.append($0.lastPathComponent)
            throw CocoaError(tried.count == 1 ? .fileWriteFileExists : .fileWriteNoPermission)
        }) { error in
            XCTAssertEqual((error as? CocoaError)?.code, .fileWriteNoPermission)
        }

        XCTAssertEqual(tried, ["未命名.txt", "未命名 2.txt"])
    }
}
