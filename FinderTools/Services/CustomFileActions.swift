import AppKit

@MainActor
enum CustomFileActions {
    static func perform(_ action: CustomAction, on selection: CustomSelection) {
        let urls = selection.urls
        guard let first = urls.first, selection.scope.defaults.contains(action) else { return }
        if action == .terminal {
            FinderActionHandler.shared.execute(.terminal(directory: first))
            return
        }
        if action == .copyPath {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(urls.map(\.path).joined(separator: "\n"), forType: .string)
            return
        }
        let editsParent = [.trash, .rename, .duplicate].contains(action)
        let targets = editsParent ? urls.map { $0.deletingLastPathComponent() } : urls
        guard AuthorizationLocationPolicy.areTargetsSupported(urls + targets) else {
            ActionAlerts.showUnsupportedLocation(for: urls)
            return
        }
        let access = FolderAccessManager.shared
        var token = access.beginAccess(to: targets)
        if token == nil {
            guard ActionAlerts.requestFolderAuthorization(for: targets, suggestedDirectory: ActionAlerts.suggestedAuthorizationDirectory(for: targets)) else { return }
            token = access.beginAccess(to: targets)
        }
        guard let token, (targets + urls).allSatisfy(access.isAuthorized) else {
            ActionAlerts.showError("文件夹权限不足", message: ActionAlerts.targetsDescription(for: urls))
            return
        }
        defer { withExtendedLifetime(token) {} }
        let manager = FileManager.default
        do {
            switch action {
            case .open:
                for url in urls where !NSWorkspace.shared.open(url) {
                    ActionAlerts.showError("无法打开", message: url.path)
                    break
                }
            case .copy:
                NSPasteboard.general.clearContents()
                NSPasteboard.general.writeObjects(urls as [NSURL])
            case .info:
                let alert = NSAlert()
                alert.messageText = urls.count == 1 ? first.lastPathComponent : "\(urls.count) 个项目"
                alert.informativeText = ActionAlerts.targetsDescription(for: urls)
                if urls.count == 1 {
                    let values = try first.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey, .localizedTypeDescriptionKey])
                    if let type = values.localizedTypeDescription { alert.informativeText += "\n类型  \(type)" }
                    if let bytes = values.fileSize { alert.informativeText += "\n大小  \(ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file))" }
                    if let date = values.contentModificationDate { alert.informativeText += "\n修改时间  \(date.formatted())" }
                }
                NSApp.activate()
                alert.runModal()
            case .newFolder, .rename, .duplicate:
                guard urls.count == 1, let name = prompt(action, first) else { return }
                let parent = action == .newFolder ? first : first.deletingLastPathComponent()
                let destination = parent.appendingPathComponent(name)
                guard access.isAuthorized(destination), !manager.fileExists(atPath: destination.path) else {
                    ActionAlerts.showError("不能使用这个名称", message: "同名项目已存在，或目标位置未获授权。")
                    return
                }
                if action == .newFolder { try manager.createDirectory(at: destination, withIntermediateDirectories: false) }
                if action == .rename { try manager.moveItem(at: first, to: destination) }
                if action == .duplicate { try manager.copyItem(at: first, to: destination) }
                NSWorkspace.shared.activateFileViewerSelecting([destination])
            case .trash:
                let alert = NSAlert()
                alert.messageText = "将这 \(urls.count) 个项目移到废纸篓？"
                alert.informativeText = ActionAlerts.targetsDescription(for: urls)
                alert.addButton(withTitle: "取消")
                alert.addButton(withTitle: "移到废纸篓").hasDestructiveAction = true
                NSApp.activate()
                guard alert.runModal() == .alertSecondButtonReturn else { return }
                for url in urls { try manager.trashItem(at: url, resultingItemURL: nil) }
            default: break
            }
        } catch { ActionAlerts.showError("操作未全部完成", message: error.localizedDescription) }
    }

    private static func prompt(_ action: CustomAction, _ url: URL) -> String? {
        let alert = NSAlert()
        alert.messageText = action.title
        alert.informativeText = url.path
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 24))
        switch action {
        case .newFolder: field.stringValue = "未命名文件夹"
        case .duplicate:
            let suffix = url.pathExtension.isEmpty ? "" : "." + url.pathExtension
            field.stringValue = url.deletingPathExtension().lastPathComponent + " 副本" + suffix
        default: field.stringValue = url.lastPathComponent
        }
        alert.accessoryView = field
        alert.addButton(withTitle: "确定")
        alert.addButton(withTitle: "取消")
        alert.window.initialFirstResponder = field
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        guard CustomSelection.validName(field.stringValue) else {
            ActionAlerts.showError("名称无效", message: "请输入一个不含斜杠或冒号的名称。")
            return nil
        }
        return field.stringValue
    }
}
