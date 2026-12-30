import XCTest
@testable import FinderTools

final class ActionValidatorTests: XCTestCase {
    private let desktop = URL(fileURLWithPath: "/Users/test/Desktop", isDirectory: true)
    private let downloads = URL(fileURLWithPath: "/Users/test/Downloads", isDirectory: true)
    private let textEditPath = "/System/Applications/TextEdit.app"

    private func validateParameters(_ command: FinderCommand) throws {
        try ActionValidator.validateParameters(command) { [textEditPath] }
    }

    // MARK: - URL 解析

    func testParsesCreateCommand() throws {
        let url = try XCTUnwrap(URL(
            string: "findertools://create?directory=/Users/test/Desktop&type=txt"
        ))
        let command = try FinderCommand(url: url)

        guard case .create(let directory, let fileExtension) = command.action else {
            return XCTFail("应当解析成 create 命令")
        }
        XCTAssertEqual(directory.path, desktop.path)
        XCTAssertEqual(fileExtension, "txt")
    }

    func testParsesOpenCommand() throws {
        let url = try XCTUnwrap(URL(
            string: "findertools://open?application=\(textEditPath)&item=/Users/test/Desktop/a.txt"
        ))
        let command = try FinderCommand(url: url)

        guard case .open(let application, let items) = command.action else {
            return XCTFail("应当解析成 open 命令")
        }
        XCTAssertEqual(application.path, textEditPath)
        XCTAssertEqual(items.map(\.path), ["/Users/test/Desktop/a.txt"])
    }

    func testRejectsMissingOrUnknownParameters() throws {
        let invalidURLs = [
            "findertools://create?directory=/Users/test/Desktop",          // 缺 type
            "findertools://create?type=txt",                                // 缺 directory
            "findertools://terminal",                                       // 缺 directory
            "findertools://open?application=\(textEditPath)",               // 缺 item
            "findertools://open?item=/Users/test/Desktop/a.txt",            // 缺 application
            "findertools://choose",                                         // 缺 item
            "findertools://unknown?item=/tmp/a",                            // 未知 action
            "other://create?directory=/Users/test/Desktop&type=txt"         // 非 findertools scheme
        ]

        for rawURL in invalidURLs {
            let url = try XCTUnwrap(URL(string: rawURL))
            XCTAssertThrowsError(try FinderCommand(url: url), "应当拒绝 \(rawURL)") { error in
                XCTAssertEqual(error as? ActionValidationError, .invalidCommand)
            }
        }
    }

    func testParsesFinderPathsWithReservedCharactersInSelectionOrder() throws {
        let paths = ["/Users/test/Desktop/中文 空格+&=#%?.txt", "/Users/test/Desktop/Second.txt"]
        var components = URLComponents()
        components.scheme = "findertools"
        for action in ["open", "choose"] {
            components.host = action
            let application = action == "open" ? [URLQueryItem(name: "application", value: textEditPath)] : []
            components.queryItems = application + paths.map { URLQueryItem(name: "item", value: $0) }
            let url = try XCTUnwrap(components.url)
            let command = try FinderCommand(url: url)
            let items = paths.map { URL(fileURLWithPath: $0) }
            let expected: FinderCommand.Action = action == "open"
                ? .open(application: URL(fileURLWithPath: textEditPath), items: items)
                : .choose(items: items)
            XCTAssertEqual(command.action, expected)
            XCTAssertEqual(command.targetURLs.map(\.path), paths)
        }
    }

    func testParsesTerminalAtRoot() throws {
        let url = try XCTUnwrap(URL(string: "findertools://terminal?directory=/"))
        XCTAssertEqual(try FinderCommand(url: url).action, .terminal(directory: URL(fileURLWithPath: "/")))
    }

    func testRejectsMalformedPathsAndDuplicateScalars() throws {
        let cases = [
            "terminal?directory=Desktop",
            "terminal?directory=/tmp&directory=/Users/test/Desktop",
            "terminal?directory&directory=/tmp",
            "create?directory=/tmp&type=txt&type=md",
            "open?application=TextEdit.app&item=/tmp/a",
            "open?application=\(textEditPath)&application=\(textEditPath)&item=/tmp/a",
            "open?application=\(textEditPath)&item=/tmp/a&item=relative.txt",
            "choose?item=/tmp/a&item=",
            "choose?item=/tmp/a&item",
            "choose?item=/tmp/a%00.txt"
        ]
        for query in cases {
            let url = try XCTUnwrap(URL(string: "findertools://" + query))
            XCTAssertThrowsError(try FinderCommand(url: url), query) { error in
                XCTAssertEqual(error as? ActionValidationError, .invalidCommand)
            }
        }
    }

    // MARK: - 参数校验（与授权无关）

    func testCreateRejectsUnsupportedFileType() {
        let command = FinderCommand(action: .create(directory: desktop, fileExtension: "exe"))
        XCTAssertThrowsError(try validateParameters(command)) { error in
            XCTAssertEqual(error as? ActionValidationError, .unsupportedFileType)
        }
    }

    func testOpenRejectsApplicationOutsideEnabledList() {
        // Calculator 存在且以 .app 结尾，但不在“已启用应用”名单里。
        let command = FinderCommand(action: .open(
            application: URL(fileURLWithPath: "/System/Applications/Calculator.app"),
            items: [desktop.appendingPathComponent("a.txt")]
        ))
        XCTAssertThrowsError(try validateParameters(command)) { error in
            XCTAssertEqual(error as? ActionValidationError, .applicationNotAllowed)
        }
    }

    func testOpenRejectsNonApplicationPath() {
        let command = FinderCommand(action: .open(
            application: desktop.appendingPathComponent("a.txt"),
            items: [desktop.appendingPathComponent("b.txt")]
        ))
        XCTAssertThrowsError(try validateParameters(command)) { error in
            XCTAssertEqual(error as? ActionValidationError, .applicationNotAllowed)
        }
    }

    func testOpenRejectsMissingApplication() {
        let command = FinderCommand(action: .open(
            application: URL(fileURLWithPath: "/Applications/DoesNotExist.app"),
            items: [desktop.appendingPathComponent("a.txt")]
        ))
        XCTAssertThrowsError(try validateParameters(command)) { error in
            XCTAssertEqual(error as? ActionValidationError, .applicationNotAllowed)
        }
    }

    func testOpenAcceptsEnabledApplication() {
        let command = FinderCommand(action: .open(
            application: URL(fileURLWithPath: textEditPath),
            items: [desktop.appendingPathComponent("a.txt")]
        ))
        XCTAssertNoThrow(try validateParameters(command))
    }

    func testSelectionCountBoundaryForBothActionsWithoutParsing() {
        let items = Array(repeating: desktop, count: 500)
        let application = URL(fileURLWithPath: textEditPath)
        func actions(_ selection: [URL]) -> [FinderCommand.Action] {
            [.open(application: application, items: selection), .choose(items: selection)]
        }
        for action in actions(items) {
            XCTAssertNoThrow(try validateParameters(FinderCommand(action: action)))
        }
        for action in actions(items + [desktop]) {
            XCTAssertThrowsError(try validateParameters(FinderCommand(action: action))) { error in
                XCTAssertEqual(error as? ActionValidationError, .tooManyItems(limit: 500))
            }
        }
    }

    func testOversizedLegacyURLsAndPathFreeFeedbackFailBeforeDispatch() throws {
        let items = Array(repeating: "item=/sample/file.txt", count: 500).joined(separator: "&")
        var oversized = ["findertools://too-many-items"]
        for prefix in ["findertools://open?application=\(textEditPath)&", "findertools://choose?"] {
            let url = try XCTUnwrap(URL(string: prefix + items))
            XCTAssertEqual(try FinderCommand(url: url).targetURLs.count, 500)
            oversized.append(prefix + items + "&item=/sample/last.txt")
        }
        for rawURL in oversized {
            let url = try XCTUnwrap(URL(string: rawURL))
            XCTAssertThrowsError(try FinderCommand(url: url)) { error in
                XCTAssertEqual(error as? ActionValidationError, .tooManyItems(limit: 500))
                XCTAssertEqual(error.localizedDescription, "一次最多只能操作 500 个项目。")
            }
        }
    }

    func testOnlyValidOpenCommandsReadTheApplicationCatalog() {
        let item = desktop.appendingPathComponent("a.txt")
        let application = URL(fileURLWithPath: textEditPath)
        let otherActions: [FinderCommand.Action] = [
            .create(directory: desktop, fileExtension: "txt"),
            .terminal(directory: desktop),
            .choose(items: [item])
        ]
        var catalogReads = 0
        func enabledPaths() -> Set<String> {
            catalogReads += 1
            return [textEditPath]
        }

        for action in otherActions {
            XCTAssertNoThrow(try ActionValidator.validateParameters(
                FinderCommand(action: action), enabledApplicationPaths: enabledPaths
            ))
        }
        let oversized = Array(repeating: item, count: ActionValidator.maximumItemCount + 1)
        XCTAssertThrowsError(try ActionValidator.validateParameters(
            FinderCommand(action: .open(application: application, items: oversized)),
            enabledApplicationPaths: enabledPaths
        ))
        XCTAssertEqual(catalogReads, 0)
        XCTAssertNoThrow(try ActionValidator.validateParameters(
            FinderCommand(action: .open(application: application, items: [item])),
            enabledApplicationPaths: enabledPaths
        ))
        XCTAssertEqual(catalogReads, 1)
    }

    // MARK: - 目标必须在授权文件夹内

    func testAcceptsTargetsInsideAuthorizedFolder() {
        let command = FinderCommand(action: .terminal(directory: desktop))
        XCTAssertNoThrow(try ActionValidator.validateAuthorizedTargets(command, authorizedFolders: [desktop]))
    }

    func testRejectsTargetsOutsideAuthorizedFolder() {
        let command = FinderCommand(action: .choose(items: [downloads.appendingPathComponent("a.txt")]))
        XCTAssertThrowsError(try ActionValidator.validateAuthorizedTargets(command, authorizedFolders: [desktop])) { error in
            XCTAssertEqual(error as? ActionValidationError, .targetOutsideAuthorizedFolders)
        }
    }

    func testRejectsFolderNamePrefixSibling() {
        // /Users/test/Desktop-old 只是名字前缀相同，不是 /Users/test/Desktop 的子路径。
        let sibling = URL(fileURLWithPath: "/Users/test/Desktop-old", isDirectory: true)
        let command = FinderCommand(action: .terminal(directory: sibling))
        XCTAssertThrowsError(try ActionValidator.validateAuthorizedTargets(command, authorizedFolders: [desktop])) { error in
            XCTAssertEqual(error as? ActionValidationError, .targetOutsideAuthorizedFolders)
        }
    }

    // MARK: - create 限流

    func testCreateRateLimiterAllowsFiveCreatesPerSecondPerDirectory() {
        var rateLimiter = CreateRateLimiter()
        let now: TimeInterval = 10

        for _ in 0..<CreateRateLimiter.maximumCreates {
            XCTAssertTrue(rateLimiter.allowCreate(in: desktop, now: now))
        }
        XCTAssertFalse(rateLimiter.allowCreate(in: desktop, now: now))

        // 另一个目录有自己的额度。
        XCTAssertTrue(rateLimiter.allowCreate(in: downloads, now: now))

        // 时间窗口过去后恢复。
        let later = now + CreateRateLimiter.window
        XCTAssertTrue(rateLimiter.allowCreate(in: desktop, now: later))
    }

    func testCreateRateLimiterExpiresEachAllowedCreateIndependently() {
        var rateLimiter = CreateRateLimiter()
        XCTAssertTrue(rateLimiter.allowCreate(in: desktop, now: 10))
        for _ in 1..<CreateRateLimiter.maximumCreates {
            XCTAssertTrue(rateLimiter.allowCreate(in: desktop, now: 10.5))
        }

        XCTAssertFalse(rateLimiter.allowCreate(in: desktop, now: 10.75))
        XCTAssertTrue(rateLimiter.allowCreate(in: desktop, now: 11))
        XCTAssertFalse(rateLimiter.allowCreate(in: desktop, now: 11.25))
        XCTAssertTrue(rateLimiter.allowCreate(in: desktop, now: 11.5))
    }
}
