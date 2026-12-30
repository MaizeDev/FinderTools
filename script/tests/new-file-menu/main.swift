import AppKit

// Only provides the selectors that MenuBuilder wires to its action target.
final class FinderSync: NSObject {
    @objc func createFile(_ sender: NSMenuItem) {}
    @objc func openDirectoryInTerminal(_ sender: NSMenuItem) {}
    @objc func openWithApplication(_ sender: NSMenuItem) {}
    @objc func chooseOtherApplication(_ sender: NSMenuItem) {}
}

func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
    precondition(condition(), message)
    print("PASS: \(message)")
}

let finder = FinderSync()
let folder = URL(fileURLWithPath: "/tmp", isDirectory: true)
func builder(_ settings: [String: MenuItemSetting] = [:]) -> MenuBuilder {
    MenuBuilder(configuration: MenuConfiguration(newFiles: settings, applications: [:], applicationOptions: []))
}
func verifyTypes(_ items: [NSMenuItem], _ types: [NewFileType], _ message: String) {
    expect(items.map(\.tag) == types.map(\.rawValue)
           && items.map(\.title) == types.map(\.menuTitle)
           && items.allSatisfy { $0.target === finder && $0.action == #selector(FinderSync.createFile(_:)) }, message)
}

func hasFreshItems(_ first: NSMenu, _ second: NSMenu) -> Bool {
    first !== second && first.items.count == second.items.count
        && zip(first.items, second.items).allSatisfy { $0 !== $1 }
}

let defaults = builder()
expect(defaults.makeCreateMenu(targetedURL: nil, target: finder) == nil, "missing folder returns no menu")
let defaultMenu = defaults.makeCreateMenu(targetedURL: folder, target: finder)!
expect(defaultMenu.items.map(\.title) == ["新建文件", "在终端中打开"], "default root menu contains a submenu and terminal")
verifyTypes(defaultMenu.items[0].submenu!.items, [.text, .word, .excel, .powerPoint], "default items keep their order and actions")

let customized = builder([
    NewFileType.python.preferenceID: MenuItemSetting(isEnabled: true, placement: .primary),
    NewFileType.word.preferenceID: MenuItemSetting(isEnabled: false, placement: .primary),
    NewFileType.json.preferenceID: MenuItemSetting(isEnabled: true, placement: .submenu),
    NewFileType.excel.preferenceID: MenuItemSetting(isEnabled: true, placement: .primary),
])
let first = customized.makeCreateMenu(targetedURL: folder, target: finder)!
let second = customized.makeCreateMenu(targetedURL: folder, target: finder)!
expect(first.items.count == 4 && first.items[2].title == "新建文件", "custom root retains both groups and terminal")
verifyTypes(Array(first.items.prefix(2)), [.excel, .python], "primary group follows case order")
verifyTypes(first.items[2].submenu!.items, [.text, .powerPoint, .json], "submenu follows case order and excludes disabled types")
expect(first.items[3].title == "在终端中打开" && first.items[3].target === finder && first.items[3].action == #selector(FinderSync.openDirectoryInTerminal(_:)), "terminal target and action are preserved")
expect(hasFreshItems(first, second), "menu and root items are fresh on every call")
let firstSubmenu = first.items[2].submenu!
let secondSubmenu = second.items[2].submenu!
expect(hasFreshItems(firstSubmenu, secondSubmenu), "submenu and its items are fresh on every call")

let disabled = builder(Dictionary(uniqueKeysWithValues: NewFileType.allCases.map {
    ($0.preferenceID, MenuItemSetting(isEnabled: false, placement: .submenu))
})).makeCreateMenu(targetedURL: folder, target: finder)!
expect(disabled.items.map(\.title) == ["在终端中打开"], "a disabled file catalog still shows the terminal action")

checkOpenWithMenu(target: finder)
