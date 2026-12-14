import Foundation

nonisolated enum MenuScope: String, CaseIterable, Identifiable, Codable {
    case file, folder, background
    var id: Self { self }
    var title: String {
        switch self {
        case .file: "文件与多选"
        case .folder: "文件夹"
        case .background: "空白处"
        }
    }
    var defaults: [CustomAction] {
        switch self {
        case .file: [.open, .openWith, .separator, .copy, .copyPath, .rename, .duplicate, .info, .trash]
        case .folder: [.open, .openWith, .terminal, .separator, .copy, .copyPath, .rename, .duplicate, .info, .trash]
        case .background: [.newFolder, .newFile, .separator, .terminal, .copyPath, .info]
        }
    }
}

nonisolated enum CustomAction: String, Identifiable, Codable {
    case open, openWith, copy, copyPath, rename, duplicate, trash, newFolder, newFile, terminal, info, separator
    var id: Self { self }
    var title: String {
        switch self {
        case .open: "打开"
        case .openWith: "打开方式"
        case .copy: "拷贝"
        case .copyPath: "拷贝路径"
        case .rename: "重新命名…"
        case .duplicate: "制作副本…"
        case .trash: "移到废纸篓…"
        case .newFolder: "新建文件夹…"
        case .newFile: "新建文件"
        case .terminal: "在终端中打开"
        case .info: "项目详情…"
        case .separator: "分隔线"
        }
    }
    var symbol: String {
        switch self {
        case .open: "arrow.up.forward.app"
        case .openWith: "macwindow.on.rectangle"
        case .copy: "doc.on.doc"
        case .copyPath: "link"
        case .rename: "pencil"
        case .duplicate: "plus.square.on.square"
        case .trash: "trash"
        case .newFolder: "folder.badge.plus"
        case .newFile: "doc.badge.plus"
        case .terminal: "terminal"
        case .info: "info.circle"
        case .separator: "minus"
        }
    }
}

nonisolated struct CustomLayout: Codable, Equatable {
    var order: [String] = []
    var hidden: Set<String> = []

    func rows(_ scope: MenuScope) -> [CustomAction] {
        var remaining = Set(scope.defaults)
        return (order.compactMap(CustomAction.init(rawValue:)) + scope.defaults).filter { remaining.remove($0) != nil }
    }

    func visible(_ scope: MenuScope, count: Int = 1) -> [CustomAction] {
        var actions = rows(scope).filter {
            !hidden.contains($0.rawValue) && (count == 1 || ![.rename, .duplicate].contains($0))
        }
        if actions.first == .separator { actions.removeFirst() }
        if actions.last == .separator { actions.removeLast() }
        return actions
    }

    static func load(_ scope: MenuScope, store: UserDefaults = .standard) -> Self {
        guard let data = store.data(forKey: "custom.\(scope.rawValue)"),
              let value = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        return value
    }

    func save(_ scope: MenuScope, store: UserDefaults = .standard) {
        store.set(try? JSONEncoder().encode(self), forKey: "custom.\(scope.rawValue)")
    }
}

/// Keep the original selection for the lifetime of the menu. A menu URL can
/// only present the menu, never invoke its commands.
nonisolated struct CustomSelection: Equatable {
    let scope: MenuScope
    let urls: [URL]

    init?(scope: MenuScope, urls: [URL]) {
        guard !urls.isEmpty, urls.count <= ActionValidator.maximumItemCount,
              scope == .file || urls.count == 1, urls.allSatisfy(\.isFileURL),
              Set(urls).count == urls.count else { return nil }
        self.scope = scope
        self.urls = urls
    }

    init?(request: URL) {
        guard request.scheme == FinderToolsChannel.scheme, request.host == "menu",
              let query = URLComponents(url: request, resolvingAgainstBaseURL: false)?.queryItems,
              let first = query.first, first.name == "scope", let raw = first.value,
              let scope = MenuScope(rawValue: raw), query.count > 1,
              query.count <= ActionValidator.maximumItemCount + 1,
              scope == .file || query.count == 2 else { return nil }
        var urls: [URL] = []
        for item in query.dropFirst() {
            guard item.name == "item", let path = item.value, path.hasPrefix("/"), !path.contains("\0"),
                  !path.split(separator: "/").contains("..") else { return nil }
            urls.append(URL(fileURLWithPath: path, isDirectory: scope != .file))
        }
        self.init(scope: scope, urls: urls)
    }

    static func validName(_ name: String) -> Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && name != "." && name != ".."
            && !name.contains("/") && !name.contains(":") && !name.contains("\0")
    }
}
