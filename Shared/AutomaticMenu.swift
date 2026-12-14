import Foundation

/// No paths or menu contents travel over the helper's status channel.
nonisolated enum AutomaticMenu {
    static let title = "FinderTools 自定菜单…"
    static let helperPath = "Contents/Helpers/FinderToolsMenuHelper.app"
    static let appID = "com.wheat.FinderTools"
    static let heartbeat = Notification.Name("com.wheat.FinderTools.automatic.heartbeat")
    static let stop = Notification.Name("com.wheat.FinderTools.automatic.stop")
    static let status = Notification.Name("com.wheat.FinderTools.automatic.status")
    enum Status: String {
        case waiting, ready, unavailable, missed, opened
        var text: String {
            switch self {
            case .waiting: "请在“隐私与安全性 → 辅助功能”中允许 FinderToolsMenuHelper。"
            case .ready: "已就绪。按住 Option 右键可保留访达菜单。"
            case .unavailable: "助手暂时无法连接访达，请检查权限或重新开启。"
            case .missed: "未找到唯一的自定菜单入口，请检查访达扩展或手动选择。"
            case .opened: "已触发自定菜单。按住 Option 右键可保留访达菜单。"
            }
        }
    }
}

/// One short-lived attempt per physical secondary click. A new click (including
/// an Option-click) invalidates all pending work from the previous one.
nonisolated struct ClickGate {
    private(set) var generation = 0
    private var deadline: TimeInterval?

    mutating func click(now: TimeInterval, modified: Bool) {
        generation &+= 1
        deadline = modified ? nil : now + 0.65
    }

    func pending(_ ticket: Int) -> Bool { generation == ticket && deadline != nil }

    func accepts(_ ticket: Int, now: TimeInterval) -> Bool {
        guard let deadline else { return false }
        return ticket == generation && now <= deadline
    }

    mutating func consume(_ ticket: Int, now: TimeInterval, matches: Int) -> Bool {
        guard accepts(ticket, now: now), matches == 1 else { return false }
        deadline = nil
        return true
    }
}
