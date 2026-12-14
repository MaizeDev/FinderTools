import AppKit
import ApplicationServices

/// A passive Finder-only tap. The helper never receives file selections or paths.
@main @MainActor
final class MenuHelper: NSObject, NSApplicationDelegate {
    private static let delegate = MenuHelper()
    private let center = DistributedNotificationCenter.default()
    private var lease = ProcessInfo.processInfo.systemUptime + 8
    private var confirmed = false
    private var requestedTrust = false
    private var host: NSRunningApplication?
    private var finder: NSRunningApplication?
    private var tap: CFMachPort?
    private var observer: AXObserver?
    private var gate = ClickGate()
    private var status = AutomaticMenu.Status.waiting
    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    static func main() {
        let app = NSApplication.shared
        app.delegate = delegate
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let parent = Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        host = NSRunningApplication.runningApplications(withBundleIdentifier: FinderToolsChannel.appID).first {
            $0.bundleURL?.standardizedFileURL.path == parent.standardizedFileURL.path
        }
        guard host != nil else { stop(); return }
        center.addObserver(self, selector: #selector(heartbeat(_:)), name: AutomaticMenu.heartbeat, object: nil, suspensionBehavior: .deliverImmediately)
        center.addObserver(self, selector: #selector(stopNotification(_:)), name: AutomaticMenu.stop, object: nil, suspensionBehavior: .deliverImmediately)
        let timer = Timer(timeInterval: 1, target: self, selector: #selector(checkSession), userInfo: nil, repeats: true)
        RunLoop.main.add(timer, forMode: .common)
    }

    @objc private func stopNotification(_ notification: Notification) { stop() }

    private func stop() {
        detach()
        NSApp.terminate(nil)
    }

    @objc private func heartbeat(_ notification: Notification) {
        lease = now + 6
        report(status)
        guard !confirmed else { return }
        confirmed = true
        checkSession()
    }

    private func report(_ next: AutomaticMenu.Status) {
        status = next
        center.post(name: AutomaticMenu.status, object: next.rawValue, userInfo: nil)
    }

    @objc private func checkSession() {
        guard now < lease, host?.isTerminated == false else { stop(); return }
        guard confirmed else { return }
        guard AXIsProcessTrusted() else {
            if tap != nil { detach() }
            if !requestedTrust {
                requestedTrust = true
                _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
            }
            if status != .waiting { report(.waiting) }
            return
        }
        if let tap, finder?.isTerminated == false, CGEvent.tapIsEnabled(tap: tap) { return }
        detach()
        guard let candidate = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first,
              attach(candidate) else { report(.unavailable); return }
        report(.ready)
    }

    private func detach() {
        gate.click(now: now, modified: true)
        if let tap { CFMachPortInvalidate(tap) }
        if let observer { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes) }
        tap = nil
        observer = nil
        finder = nil
    }

    private func attach(_ app: NSRunningApplication) -> Bool {
        let pid = app.processIdentifier
        let mask: CGEventMask = 1 << CGEventType.rightMouseDown.rawValue
        let callback: CGEventTapCallBack = { _, type, event, _ in
            if type == .rightMouseDown {
                let modified = !event.flags.intersection([.maskAlternate, .maskCommand, .maskShift, .maskControl]).isEmpty
                MainActor.assumeIsolated { MenuHelper.delegate.clicked(modified: modified) }
            }
            return Unmanaged.passUnretained(event)
        }
        let opened: AXObserverCallback = { _, menu, _, _ in
            MainActor.assumeIsolated { MenuHelper.delegate.menuOpened(menu) }
        }
        var ax: AXObserver?
        guard AXObserverCreate(pid, opened, &ax) == .success, let ax,
              AXObserverAddNotification(ax, AXUIElementCreateApplication(pid), kAXMenuOpenedNotification as CFString, nil) == .success,
              let port = CGEvent.tapCreateForPid(pid: pid, place: .tailAppendEventTap, options: .listenOnly,
                                                eventsOfInterest: mask, callback: callback, userInfo: nil),
              let source = CFMachPortCreateRunLoopSource(nil, port, 0) else { return false }
        finder = app
        observer = ax
        tap = port
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(ax), .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        return true
    }

    private func clicked(modified: Bool) {
        gate.click(now: now, modified: modified)
        guard !modified else { return }
        let ticket = gate.generation
        Task {
            try? await Task.sleep(for: .milliseconds(680))
            if gate.pending(ticket) { report(.missed) }
        }
    }

    private func menuOpened(_ menu: AXUIElement) {
        let ticket = gate.generation
        guard gate.accepts(ticket, now: now) else { return }
        Task {
            // Finder may populate extension items a little after AXMenuOpened.
            for delay in [0, 55, 95, 150] {
                if delay > 0 { try? await Task.sleep(for: .milliseconds(delay)) }
                var pid: pid_t = 0
                guard gate.accepts(ticket, now: now), now < lease, host?.isTerminated == false,
                      !NSEvent.modifierFlags.contains(.option), AXUIElementGetPid(menu, &pid) == .success,
                      pid == finder?.processIdentifier, finder?.isActive == true,
                      attribute(menu, kAXRoleAttribute) as? String == kAXMenuRole else { return }
                guard let children = attribute(menu, kAXChildrenAttribute) as? [AXUIElement], children.count <= 150 else { continue }
                var matches: [AXUIElement] = []
                for child in children {
                    guard gate.accepts(ticket, now: now) else { return }
                    if attribute(child, kAXTitleAttribute) as? String == AutomaticMenu.title,
                       attribute(child, kAXRoleAttribute) as? String == kAXMenuItemRole,
                       attribute(child, kAXEnabledAttribute) as? Bool == true { matches.append(child) }
                }
                if matches.isEmpty { continue }
                guard let item = matches.first, !NSEvent.modifierFlags.contains(.option),
                      gate.consume(ticket, now: now, matches: matches.count) else { return }
                report(AXUIElementPerformAction(item, kAXPressAction as CFString) == .success ? .opened : .missed)
                return
            }
        }
    }

    private func attribute(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
        var value: CFTypeRef?
        AXUIElementSetMessagingTimeout(element, 0.08)
        guard AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success else { return nil }
        return value
    }
}
