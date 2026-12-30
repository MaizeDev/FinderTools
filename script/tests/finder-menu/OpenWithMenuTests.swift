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
    ), previous: builder)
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

    checkMenuRebuilds(target: target, file: file)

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

private func checkMenuRebuilds(target: FinderSync, file: URL) {
    let primary = MenuItemSetting(isEnabled: true, placement: .primary)
    let disabled = MenuItemSetting(isEnabled: false, placement: .submenu)
    func viewer(red: Int, blue: Int, opensDirectories: Bool = false) -> ApplicationMenuOption {
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1, pixelsHigh: 1,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        var pixel = [red, 0, blue, 255]
        bitmap.setPixel(&pixel, atX: 0, y: 0)
        return ApplicationMenuOption(preferenceID: "Viewer", name: "Viewer", path: "/sample/Viewer.app",
            fallbackSymbol: "app", supportedExtensions: ["swift"], opensDirectories: opensDirectories,
            menuIconData: bitmap.representation(using: .png, properties: [:])!)
    }
    let folder = file.deletingLastPathComponent()
    let original = viewer(red: 255, blue: 0)
    let initial = MenuConfiguration(newFiles: [:], applications: ["Viewer": primary, "other": disabled],
                                    applicationOptions: [original])
    let first = MenuBuilder(configuration: initial)
    let openMenu = first.makeOpenWithMenu(selectedURLs: [file], target: target)!
    let oldItem = openMenu.items[0]
    let oldIcon = oldItem.image!.tiffRepresentation!
    let changed = MenuConfiguration(newFiles: [NewFileType.python.preferenceID: primary],
                                    applications: initial.applications, applicationOptions: initial.applicationOptions)
    let second = MenuBuilder(configuration: changed, previous: first)
    let item = second.makeOpenWithMenu(selectedURLs: [file], target: target)!.items[0]
    expect(second.makeCreateMenu(targetedURL: folder, target: target)?.items.first?.title
           == NewFileType.python.menuTitle, "new-file changes take effect when reusing the application snapshot")
    expect(item !== oldItem && item.tag == oldItem.tag && second.applicationPath(forTag: oldItem.tag) == original.path
           && item.image != nil && item.image === oldItem.image,
           "a new-file change reuses the prepared icon and tag, not the open menu item")

    let blue = changed.merging(applicationOptions: [viewer(red: 0, blue: 255)])
    let refreshed = MenuBuilder(configuration: blue, previous: second)
    let newItem = refreshed.makeOpenWithMenu(selectedURLs: [file], target: target)!.items[0]
    expect(newItem.image!.tiffRepresentation! != oldIcon && oldItem.image?.tiffRepresentation == oldIcon
           && newItem.tag == oldItem.tag && refreshed.applicationPath(forTag: oldItem.tag) == original.path,
           "an icon-only catalog change updates the new menu without changing the old tag or icon")
    let both = blue.merging(applicationOptions: [viewer(red: 0, blue: 255, opensDirectories: true)])
    let expanded = MenuBuilder(configuration: both, previous: refreshed)
    expect(refreshed.makeOpenWithMenu(selectedURLs: [folder], target: target) == nil
           && expanded.makeOpenWithMenu(selectedURLs: [folder], target: target)?.items.first?.tag == oldItem.tag,
           "a capability-only change refreshes directory matching for the same app")

    let off = MenuBuilder(configuration: MenuConfiguration(
        newFiles: both.newFiles, applications: ["Viewer": disabled, "other": disabled],
        applicationOptions: both.applicationOptions
    ), previous: expanded)
    expect(off.applicationPath(forTag: oldItem.tag) == nil
           && off.makeOpenWithMenu(selectedURLs: [file], target: target) == nil,
           "disabling an app invalidates its open item even with the same catalog")
    let on = MenuBuilder(configuration: both, previous: off)
    let reenabled = on.makeOpenWithMenu(selectedURLs: [file], target: target)!.items[0]
    expect(on.applicationPath(forTag: oldItem.tag) == nil && on.applicationPath(forTag: reenabled.tag) == original.path,
           "re-enabling the same app does not revive a stale tag")
    let empty = MenuBuilder(configuration: blue.merging(applicationOptions: []), previous: on)
    expect(empty.makeOpenWithMenu(selectedURLs: [file], target: target) == nil
           && empty.applicationPath(forTag: reenabled.tag) == nil, "an explicit empty catalog clears the snapshot")
    let fallback = MenuBuilder(configuration: blue.merging(applicationOptions: nil), previous: empty)
    expect(fallback.makeOpenWithMenu(selectedURLs: [file], target: target) != nil,
           "a missing catalog restores default apps instead of reusing an empty snapshot")
}
