import XCTest
@testable import FinderTools

/// Checks the built product without registering the extension, opening a URL or writing a file.
@MainActor
final class AppBundleTests: XCTestCase {
    private var appBundle: Bundle { Bundle(for: AppDelegate.self) }

    func testHostDeclaresFinderCommandURLScheme() async throws {
        XCTAssertEqual(appBundle.bundleIdentifier, FinderToolsBundleIdentifier.mainApp)

        let registrations = try XCTUnwrap(
            appBundle.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]]
        )
        let schemes = registrations.flatMap { $0["CFBundleURLSchemes"] as? [String] ?? [] }
        XCTAssertTrue(schemes.contains("findertools"))
    }

    func testFinderSyncExtensionIsEmbeddedAsAnExecutableBundle() async throws {
        let plugins = try XCTUnwrap(appBundle.builtInPlugInsURL)
        let url = plugins.appendingPathComponent("FinderToolsExtension.appex", isDirectory: true)
        let extensionBundle = try XCTUnwrap(Bundle(url: url))
        let extensionInfo = try XCTUnwrap(
            extensionBundle.object(forInfoDictionaryKey: "NSExtension") as? [String: Any]
        )

        XCTAssertEqual(extensionBundle.bundleIdentifier, "\(FinderToolsBundleIdentifier.mainApp).FinderToolsExtension")
        XCTAssertEqual(extensionInfo["NSExtensionPointIdentifier"] as? String, "com.apple.FinderSync")
        XCTAssertEqual(extensionInfo["NSExtensionPrincipalClass"] as? String, "FinderToolsExtension.FinderSync")
        let executable = try XCTUnwrap(extensionBundle.executableURL)
        XCTAssertTrue(FileManager.default.isExecutableFile(atPath: executable.path))
    }

    func testOfficeTemplatesAreInTheHostResources() async throws {
        let fileTypes = NewFileType.allCases.filter(\.usesBlankTemplate)
        XCTAssertEqual(Set(fileTypes.map(\.fileExtension)), ["docx", "xlsx", "pptx"])

        for fileType in fileTypes {
            let url = try XCTUnwrap(appBundle.url(forResource: "blank", withExtension: fileType.fileExtension))
            let data = try Data(contentsOf: url)
            // Office Open XML templates are ZIP archives; this catches empty or placeholder files.
            XCTAssertEqual(Array(data.prefix(4)), [0x50, 0x4B, 0x03, 0x04], url.lastPathComponent)
        }
    }
}
