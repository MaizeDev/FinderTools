import AppKit
import os

/// 构建 Finder 右键菜单：吃一份 `MenuConfiguration`，在这里维护 App 快照、tag 和图标缓存（D-02）。
final class MenuBuilder {
    private let logger = Logger(subsystem: "com.wheat.FinderTools", category: "FinderSync")
    private let configuration: MenuConfiguration
    private let selectionMatcher: SelectionMatcher
    private let applicationTagByID: [String: Int]
    private let applicationPathByTag: [Int: String]
    private let cachedMenuIcons: [String: NSImage]

    init(configuration: MenuConfiguration) {
        self.configuration = configuration

        let enabledApplications = (configuration.applicationOptions ?? ApplicationMenuOption.defaults)
            .filter {
                configuration.applicationSetting(for: $0.preferenceID).isEnabled
            }

        var applicationsByExtension: [String: [ApplicationMenuOption]] = [:]
        var tagByID: [String: Int] = [:]
        var pathByTag: [Int: String] = [:]
        var icons: [String: NSImage] = [:]

        for (tag, application) in enabledApplications.enumerated() {
            tagByID[application.preferenceID] = tag
            pathByTag[tag] = application.path

            for fileExtension in application.supportedExtensions {
                applicationsByExtension[fileExtension.lowercased(), default: []].append(application)
            }

            let icon = application.menuIconData.flatMap(NSImage.init(data:))
                ?? application.fallbackMenuIcon
            icon?.size = NSSize(width: 18, height: 18)
            icons[application.preferenceID] = icon
        }

        selectionMatcher = SelectionMatcher(
            allApplications: enabledApplications,
            applicationsByExtension: applicationsByExtension,
            directoryApplications: enabledApplications.filter(\.opensDirectories)
        )
        applicationTagByID = tagByID
        applicationPathByTag = pathByTag
        cachedMenuIcons = icons

        logger.notice(
            "Prepared \(enabledApplications.count, privacy: .public) enabled app menu entries and \(applicationsByExtension.count, privacy: .public) file-type snapshots"
        )
    }

    func applicationPath(forTag tag: Int) -> String? {
        applicationPathByTag[tag]
    }

    // MARK: - 新建文件菜单

    func makeCreateMenu(targetedURL: URL?, target: FinderSync) -> NSMenu? {
        guard targetedURL != nil else {
            return nil
        }

        let types = NewFileType.allCases
        let section = (configuration.layout ?? MenuLayout()).resolve(
            .background, available: types.map(\.preferenceID), setting: configuration.newFileSetting
        )
        return buildMenu(.background, section: section) { id, _ in
            if id == MenuLayout.terminalID {
                let item = NSMenuItem(title: "在终端中打开", action: #selector(FinderSync.openDirectoryInTerminal(_:)), keyEquivalent: "")
                item.target = target
                item.image = NSImage(systemSymbolName: "terminal", accessibilityDescription: nil)
                return item
            }
            return types.first { $0.preferenceID == id }.map { makeCreateMenuItem(for: $0, target: target) }
        }
    }

    private func makeCreateMenuItem(for fileType: NewFileType, target: FinderSync) -> NSMenuItem {
        let item = NSMenuItem(
            title: fileType.menuTitle,
            action: #selector(FinderSync.createFile(_:)),
            keyEquivalent: ""
        )
        item.target = target
        item.tag = fileType.rawValue
        let symbolConfiguration = NSImage.SymbolConfiguration(
            hierarchicalColor: fileType.menuColor
        )
        let icon = NSImage(
            systemSymbolName: fileType.systemImage,
            accessibilityDescription: nil
        )?.withSymbolConfiguration(symbolConfiguration)
        icon?.isTemplate = false
        item.image = icon
        return item
    }

    // MARK: - 使用软件打开菜单

    func makeOpenWithMenu(selectedURLs: [URL]?, target: FinderSync) -> NSMenu? {
        guard let selectedURLs, !selectedURLs.isEmpty else {
            return nil
        }

        let applicationOptions = selectionMatcher.applications(for: selectedURLs)
        let options = Dictionary(applicationOptions.map { ($0.preferenceID, $0) }, uniquingKeysWith: { first, _ in first })
        let section = (configuration.layout ?? MenuLayout()).resolve(
            .items, available: applicationOptions.map(\.preferenceID), setting: configuration.applicationSetting
        )
        return buildMenu(.items, section: section) { id, primary in
            if id == "other" { return makeChooseOtherMenuItem(isPrimary: primary, target: target) }
            return options[id].map { makeApplicationMenuItem($0, isPrimary: primary, target: target) }
        }
    }

    private func buildMenu(
        _ context: MenuLayout.Context, section: MenuLayout.Section,
        makeItem: (String, Bool) -> NSMenuItem?
    ) -> NSMenu? {
        let menu = NSMenu(title: "")
        for id in section.primary {
            if id == MenuLayout.groupID {
                let submenu = NSMenu(title: context.submenu)
                for child in section.submenu {
                    guard let item = makeItem(child, false) else { continue }
                    if child == "other", submenu.numberOfItems > 0 { submenu.addItem(.separator()) }
                    submenu.addItem(item)
                }
                guard submenu.numberOfItems > 0 else { continue }
                let parent = NSMenuItem(title: context.submenu, action: nil, keyEquivalent: "")
                let icon = context == .background ? "doc.badge.plus" : "macwindow.on.rectangle"
                parent.image = NSImage(systemSymbolName: icon, accessibilityDescription: nil)
                parent.submenu = submenu
                menu.addItem(parent)
            } else if let item = makeItem(id, true) {
                menu.addItem(item)
            }
        }
        return menu.numberOfItems == 0 ? nil : menu
    }

    private func makeApplicationMenuItem(
        _ option: ApplicationMenuOption,
        isPrimary: Bool,
        target: FinderSync
    ) -> NSMenuItem {
        let title = isPrimary ? "使用\(option.name)打开" : option.name
        let item = NSMenuItem(
            title: title,
            action: #selector(FinderSync.openWithApplication(_:)),
            keyEquivalent: ""
        )
        item.target = target
        item.tag = applicationTagByID[option.preferenceID] ?? -1
        item.image = cachedMenuIcons[option.preferenceID] ?? option.fallbackMenuIcon
        item.image?.size = NSSize(width: 18, height: 18)
        return item
    }

    private func makeChooseOtherMenuItem(isPrimary: Bool, target: FinderSync) -> NSMenuItem {
        let item = NSMenuItem(
            title: isPrimary ? "选择其他软件打开…" : "选择其他软件…",
            action: #selector(FinderSync.chooseOtherApplication(_:)),
            keyEquivalent: ""
        )
        item.target = target
        item.image = NSImage(systemSymbolName: "plus.app", accessibilityDescription: nil)
        return item
    }
}
