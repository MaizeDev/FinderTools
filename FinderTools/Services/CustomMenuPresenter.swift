import AppKit

@MainActor
final class CustomMenuPresenter: NSObject {
    static let shared = CustomMenuPresenter()
    private var presenting = false
    private(set) var chosen: Choice?

    enum Choice {
        case operation(CustomAction), create(NewFileType), openWith(ApplicationMenuOption), choose
    }

    func present(_ selection: CustomSelection) {
        guard !presenting, NSApp.modalWindow == nil, let first = selection.urls.first else { return }
        presenting = true
        defer { presenting = false; chosen = nil }
        let menu = makeMenu(selection, layout: .load(selection.scope))
        let location = NSEvent.mouseLocation
        menu.popUp(positioning: nil, at: location, in: nil)
        guard let chosen else { return }
        switch chosen {
        case .operation(let action): CustomFileActions.perform(action, on: selection)
        case .create(let type): FinderActionHandler.shared.execute(.create(directory: first, fileExtension: type.fileExtension))
        case .openWith(let app): FinderActionHandler.shared.execute(.open(application: app.url, items: selection.urls))
        case .choose: FinderActionHandler.shared.execute(.choose(items: selection.urls))
        }
    }

    func makeMenu(_ selection: CustomSelection, layout: CustomLayout) -> NSMenu {
        let first = selection.urls[0]
        let menu = NSMenu()
        menu.autoenablesItems = false
        let header = menu.addItem(withTitle: selection.urls.count == 1 ? first.lastPathComponent : "已选 \(selection.urls.count) 项", action: nil, keyEquivalent: "")
        header.isEnabled = false
        for action in layout.visible(selection.scope, count: selection.urls.count) {
            switch action {
            case .separator:
                if menu.items.count > 1 { menu.addItem(.separator()) }
            case .newFile, .openWith:
                let sub = submenu(for: action, selection: selection)
                guard sub.numberOfItems > 0 else { continue }
                let item = menu.addItem(withTitle: action.title, action: nil, keyEquivalent: "")
                item.image = NSImage(systemSymbolName: action.symbol, accessibilityDescription: nil)
                item.submenu = sub
            default:
                add(.operation(action), title: action.title, symbol: action.symbol, to: menu)
            }
        }
        if menu.items.last?.isSeparatorItem == true { menu.removeItem(at: menu.numberOfItems - 1) }
        if menu.numberOfItems == 1 {
            menu.addItem(withTitle: "没有适用于此次选择的操作", action: nil, keyEquivalent: "").isEnabled = false
        }
        return menu
    }

    private func submenu(for action: CustomAction, selection: CustomSelection) -> NSMenu {
        let menu = NSMenu(title: action.title)
        let settings = FinderMenuPreferences.settingsConfiguration
        let layout = settings.layout ?? MenuLayout()
        if action == .newFile {
            let types = NewFileType.allCases
            for id in layout.order(.background, available: types.map(\.id)) {
                guard let type = types.first(where: { $0.id == id }), settings.newFileSetting(for: id).isEnabled else { continue }
                add(.create(type), title: type.menuTitle, symbol: type.systemImage, to: menu)
            }
        } else {
            let apps = ApplicationCatalog.shared.applications.filter { settings.applicationSetting(for: $0.id).isEnabled }
            var index: [String: [ApplicationMenuOption]] = [:]
            for app in apps {
                for ext in app.supportedExtensions { index[ext.lowercased(), default: []].append(app) }
            }
            let matcher = SelectionMatcher(allApplications: apps, applicationsByExtension: index, directoryApplications: apps.filter(\.opensDirectories))
            let matches = matcher.applications(for: selection.urls)
            for id in layout.order(.items, available: matches.map(\.id)) {
                if id == "other", settings.applicationSetting(for: id).isEnabled {
                    add(.choose, title: "选择其他软件…", symbol: "plus.app", to: menu)
                } else if let app = matches.first(where: { $0.id == id }) {
                    add(.openWith(app), title: app.name, symbol: app.fallbackSymbol, to: menu)
                }
            }
        }
        return menu
    }

    private func add(_ choice: Choice, title: String, symbol: String, to menu: NSMenu) {
        let item = menu.addItem(withTitle: title, action: #selector(selectItem(_:)), keyEquivalent: "")
        item.target = self
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        item.representedObject = choice
    }

    @objc private func selectItem(_ item: NSMenuItem) { chosen = item.representedObject as? Choice }
}
