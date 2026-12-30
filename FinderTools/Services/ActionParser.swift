import Foundation

/// `findertools://` 解析后的命令。
///
/// 纯类型：不访问 AppKit、不持有状态，便于 `ActionValidator` 做校验和单元测试。
/// 解析检查格式和选区大小，文件系统与授权规则由 `ActionValidator` 负责。
nonisolated struct FinderCommand: Equatable {
    enum Action: Equatable {
        case create(directory: URL, fileExtension: String)
        case terminal(directory: URL)
        case open(application: URL, items: [URL])
        case choose(items: [URL])
    }

    let action: Action

    init(url: URL) throws {
        guard url.scheme == "findertools",
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let actionName = components.host else {
            throw ActionValidationError.invalidCommand
        }

        if actionName == FinderSelectionLimit.exceededAction {
            throw ActionValidationError.tooManyItems(limit: ActionValidator.maximumItemCount)
        }

        let query = Dictionary(grouping: components.queryItems ?? [], by: \.name)
        // 旧扩展仍会发送完整选区，构造应用和选中项的文件 URL 之前先检查数量。
        if actionName == "open" || actionName == "choose" {
            try ActionValidator.validateItemCount(query["item"]?.count ?? 0)
        }

        func scalar(_ name: String) throws -> String {
            guard let entries = query[name], entries.count == 1,
                  let value = entries[0].value, !value.isEmpty else {
                throw ActionValidationError.invalidCommand
            }
            return value
        }

        func fileURL(_ path: String?, isDirectory: Bool = false) throws -> URL {
            // Foundation otherwise resolves relative input against the working directory.
            guard let path, path.hasPrefix("/"), !path.utf8.contains(0) else {
                throw ActionValidationError.invalidCommand
            }
            return isDirectory ? URL(fileURLWithPath: path, isDirectory: true) : URL(fileURLWithPath: path)
        }

        func items() throws -> [URL] {
            guard let entries = query["item"], !entries.isEmpty else {
                throw ActionValidationError.invalidCommand
            }
            return try entries.map { try fileURL($0.value) }
        }

        switch actionName {
        case "create":
            action = try .create(
                directory: fileURL(scalar("directory"), isDirectory: true),
                fileExtension: scalar("type").lowercased()
            )

        case "terminal":
            action = try .terminal(directory: fileURL(scalar("directory"), isDirectory: true))

        case "open":
            action = try .open(application: fileURL(scalar("application")), items: items())

        case "choose":
            action = try .choose(items: items())

        default:
            throw ActionValidationError.invalidCommand
        }
    }

    /// 供单元测试直接构造命令，跳过 URL 解析。
    init(action: Action) {
        self.action = action
    }

    /// 需要访问的目标路径（用于“必须在授权文件夹内”的校验）。
    var targetURLs: [URL] {
        switch action {
        case .create(let directory, _): [directory]
        case .terminal(let directory): [directory]
        case .open(_, let items): items
        case .choose(let items): items
        }
    }
}
