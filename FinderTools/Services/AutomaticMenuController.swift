import AppKit
import Observation

@MainActor @Observable
final class AutomaticMenuController: NSObject {
    static let shared = AutomaticMenuController()
    private(set) var enabled = false
    private(set) var message = "本次运行自动选择自定菜单，访达菜单可能短暂出现。"
    private var task: Task<Void, Never>?
    private var lastReply = Date.distantPast
    private let center = DistributedNotificationCenter.default()

    override private init() {
        super.init()
        center.addObserver(self, selector: #selector(receive(_:)), name: AutomaticMenu.status,
                           object: nil, suspensionBehavior: .deliverImmediately)
    }

    func start() {
        guard !enabled, UserDefaults.standard.bool(forKey: MenuConfiguration.customMenuKey) else { return }
        enabled = true
        message = "正在连接助手…"
        lastReply = Date()
        let url = Bundle.main.bundleURL.appendingPathComponent(AutomaticMenu.helperPath)
        task = Task {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = false
            config.addsToRecentItems = false
            config.allowsRunningApplicationSubstitution = false
            do {
                let app = try await NSWorkspace.shared.openApplication(at: url, configuration: config)
                guard !Task.isCancelled else { return }
                while !Task.isCancelled {
                    if app.isTerminated || Date().timeIntervalSince(lastReply) > 8 {
                        stop()
                        message = "助手没有响应。请检查辅助功能权限并重试。"
                        return
                    }
                    center.post(name: AutomaticMenu.heartbeat, object: nil, userInfo: nil)
                    try await Task.sleep(for: .seconds(2))
                }
            } catch {
                guard !Task.isCancelled else { return }
                stop()
                message = error.localizedDescription
            }
        }
    }

    func stop() {
        guard enabled else { return }
        enabled = false
        task?.cancel()
        task = nil
        center.post(name: AutomaticMenu.stop, object: nil, userInfo: nil)
        message = "已关闭自动弹出，可从访达右键手动打开。"
    }

    @objc private func receive(_ notification: Notification) {
        guard enabled, let text = notification.object as? String, let status = AutomaticMenu.Status(rawValue: text) else { return }
        lastReply = Date()
        if message != status.text { message = status.text }
    }
}
