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
checkNewFileMenu(target: finder)
checkOpenWithMenu(target: finder)
