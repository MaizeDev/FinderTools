import Foundation

/// Order is independent of enum raw values and app tags. The submenu itself
/// occupies a movable slot; its children follow the same relative order.
nonisolated struct MenuLayout: Codable, Equatable, Sendable {
    enum Context: String, CaseIterable, Identifiable {
        case background, items
        var id: Self { self }
        var group: String { self == .background ? "newFile" : "application" }
        var title: String { self == .background ? "空白处" : "文件与文件夹" }
        var submenu: String { self == .background ? "新建文件" : "使用软件打开" }
    }

    static let groupID = "@submenu"
    static let terminalID = "@terminal"
    var background: [String] = []
    var items: [String] = []
    var terminalEnabled = true

    subscript(context: Context) -> [String] {
        get { context == .background ? background : items }
        set {
            if context == .background { background = newValue } else { items = newValue }
        }
    }

    func order(_ context: Context, available: [String]) -> [String] {
        let defaults = available + (context == .background ? [Self.groupID, Self.terminalID] : ["other", Self.groupID])
        var remaining = Set(defaults)
        return (self[context] + defaults).filter { remaining.remove($0) != nil }
    }

    struct Section: Equatable {
        let primary: [String]
        let submenu: [String]
    }

    func resolve(_ context: Context, available: [String], setting: (String) -> MenuItemSetting) -> Section {
        var primary: [String] = [], submenu: [String] = []
        for id in order(context, available: available) {
            switch id {
            case Self.groupID: primary.append(id)
            case Self.terminalID:
                if terminalEnabled { primary.append(id) }
            default:
                let option = setting(id)
                guard option.isEnabled else { continue }
                if option.placement == .primary { primary.append(id) } else { submenu.append(id) }
            }
        }
        if submenu.isEmpty { primary.removeAll { $0 == Self.groupID } }
        return Section(primary: primary, submenu: submenu)
    }
}

nonisolated extension MenuLayout {
    /// Only move the visible slots. Keep hidden items and the other level in place.
    mutating func replace(_ context: Context, available: [String], moving old: [String], with new: [String]) {
        let slots = Set(old)
        let all = order(context, available: available)
        guard slots.count == new.count, slots == Set(new), slots.isSubset(of: all) else { return }
        var replacements = new.makeIterator()
        self[context] = all.map { slots.contains($0) ? (replacements.next() ?? $0) : $0 }
    }
}
