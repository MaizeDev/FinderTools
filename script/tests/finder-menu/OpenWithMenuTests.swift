import AppKit

func checkOpenWithMenu(target: FinderSync) {
    // Use this source file and its directory so metadata reads need no temporary fixtures.
    let file = URL(fileURLWithPath: #filePath)
    let folder = file.deletingLastPathComponent()
    let primary = MenuItemSetting(isEnabled: true, placement: .primary)
    let disabled = MenuItemSetting(isEnabled: false, placement: .submenu)

    func app(_ name: String, opensDirectories: Bool = false) -> ApplicationMenuOption {
        ApplicationMenuOption(
            preferenceID: name, name: name, path: "/Applications/\(name).app",
            fallbackSymbol: "app", supportedExtensions: ["SWIFT"], opensDirectories: opensDirectories
        )
    }
    let editor = app("Editor", opensDirectories: true)
    let viewer = app("Viewer")
    let reader = app("Reader")
    let browser = app("Browser")
    let catalog = [viewer, app("Hidden"), editor, reader, browser]
    let settings: [String: MenuItemSetting] = [
        "Editor": primary, "Browser": primary, "Viewer": .defaults, "Reader": .defaults, "Hidden": disabled
    ]
    let builder = MenuBuilder(configuration: MenuConfiguration(
        newFiles: [:], applications: settings, applicationOptions: catalog
    ))
    func isChooseOther(_ item: NSMenuItem) -> Bool {
        item.target === target && item.action == #selector(FinderSync.chooseOtherApplication(_:))
    }
    func opens(_ item: NSMenuItem, _ option: ApplicationMenuOption) -> Bool {
        item.target === target && item.action == #selector(FinderSync.openWithApplication(_:))
            && builder.applicationPath(forTag: item.tag) == option.path
    }

    expect(builder.makeOpenWithMenu(selectedURLs: nil, target: target) == nil
           && builder.makeOpenWithMenu(selectedURLs: [], target: target) == nil,
           "missing and empty selections suppress Open With")
    let root = builder.makeOpenWithMenu(selectedURLs: [file], target: target)!.items
    expect(root.map(\.title) == ["使用Editor打开", "使用Browser打开", "使用软件打开"]
           && opens(root[0], editor) && opens(root[1], browser),
           "primary apps retain catalog order, targets, selectors and paths")
    let submenu = root[2].submenu!.items
    expect(submenu.count == 4 && submenu.prefix(2).map(\.title) == ["Viewer", "Reader"]
           && opens(submenu[0], viewer) && opens(submenu[1], reader),
           "submenu retains catalog order and tag mappings while excluding disabled apps")
    expect(submenu[2].isSeparatorItem && submenu[3].title == "选择其他软件…" && isChooseOther(submenu[3]),
           "default chooser follows a separator after matching apps")

    let mixed = builder.makeOpenWithMenu(selectedURLs: [file, folder], target: target)!.items
    expect(mixed.map(\.title) == ["使用Editor打开", "使用软件打开"] && opens(mixed[0], editor),
           "mixed selection retains only apps that handle the file and directory")
    let chooserOnly = mixed[1].submenu!.items
    expect(chooserOnly.count == 1 && isChooseOther(chooserOnly[0]),
           "a chooser-only submenu has no leading separator")

    let replacement = app("Replacement")
    let updated = MenuBuilder(configuration: MenuConfiguration(
        newFiles: [:], applications: ["Replacement": .defaults, "Editor": primary, "other": primary],
        applicationOptions: [editor, replacement]
    ), previousTags: builder.applicationTags)
    let refreshed = updated.makeOpenWithMenu(selectedURLs: [file], target: target)!.items
    expect(refreshed.map(\.title) == ["使用Editor打开", "选择其他软件打开…", "使用软件打开"]
           && isChooseOther(refreshed[1]), "primary chooser sits after apps and before the submenu")
    let replaced = refreshed[2].submenu!.items
    expect(replaced.map(\.title) == ["Replacement"] && updated.applicationPath(forTag: replaced[0].tag) == replacement.path,
           "moving the chooser leaves no trailing separator in the submenu")
    expect(updated.applicationPath(forTag: root[0].tag) == editor.path
           && updated.applicationPath(forTag: submenu[0].tag) == nil,
           "previously issued menu tags still identify the same app or become invalid")

    let allDisabled = MenuBuilder(configuration: MenuConfiguration(
        newFiles: [:], applications: ["Viewer": disabled], applicationOptions: [viewer]
    ))
    let chooserMenu = allDisabled.makeOpenWithMenu(selectedURLs: [file], target: target)
    expect(chooserMenu?.items.map(\.title) == ["使用软件打开"]
           && chooserMenu?.items.first?.submenu?.items.map(isChooseOther) == [true],
           "disabling all catalog apps preserves the default chooser")

    let noChooser = MenuBuilder(configuration: MenuConfiguration(
        newFiles: [:], applications: ["Viewer": primary, "other": disabled], applicationOptions: [viewer]
    ))
    expect(noChooser.makeOpenWithMenu(selectedURLs: [folder], target: target) == nil,
           "no matches and no chooser suppress the entire menu")
    expect(noChooser.makeOpenWithMenu(selectedURLs: [file], target: target)?.items.map(\.title) == ["使用Viewer打开"],
           "primary-only matches do not create an empty submenu")

    let atLimit = Array(repeating: file, count: 500)
    let oversized = atLimit + [file]
    expect(builder.makeOpenWithMenu(selectedURLs: atLimit, target: target)?.items.map(\.title) == root.map(\.title),
           "500 items retain the normal Open With menu")
    for (label, enabled) in [("apps and chooser", builder), ("chooser only", allDisabled), ("apps only", noChooser)] {
        let items = enabled.makeOpenWithMenu(selectedURLs: oversized, target: target)?.items ?? []
        expect(items.count == 1 && items[0].title.contains("500") && !items[0].isEnabled
               && items[0].action == nil && items[0].submenu == nil,
               "501 items show only a disabled limit hint (\(label))")
    }
    let none = MenuBuilder(configuration: MenuConfiguration(
        newFiles: [:], applications: ["Viewer": disabled, "other": disabled], applicationOptions: [viewer]
    ))
    expect(none.makeOpenWithMenu(selectedURLs: oversized, target: target) == nil,
           "disabling both catalog apps and the chooser also hides the limit hint")

    // The selection may grow between displaying the menu and clicking an action.
    let paths = (0..<500).map { URL(fileURLWithPath: "/sample/中文 & #\($0).txt", isDirectory: false) }
    for application in [editor.path, nil] {
        let url = CommandSender.selectionURL(items: paths, applicationPath: application)!
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!
        let action = application == nil ? "choose" : "open"
        let appQuery = application.map { [URLQueryItem(name: "application", value: $0)] } ?? []
        let itemQuery = paths.map { URLQueryItem(name: "item", value: $0.path) }
        expect(url.scheme == "findertools" && url.host == action && query == appQuery + itemQuery,
               "\(action) preserves all 500 paths in order")
        let feedback = CommandSender.selectionURL(items: paths + [file], applicationPath: application)
        expect(feedback?.absoluteString == "findertools://too-many-items",
               "\(action) sends only path-free feedback at 501 items")
    }
}
