import AppKit
import os

/// 把菜单动作拼成 `findertools://` URL 并发给主 App（D-02）。
nonisolated struct CommandSender {
    private let logger = Logger(subsystem: "com.wheat.FinderTools", category: "FinderSync")

    func createFile(in directoryURL: URL, fileExtension: String) {
        send(Self.commandURL(
            action: "create",
            queryItems: [
                URLQueryItem(name: "directory", value: directoryURL.path),
                URLQueryItem(name: "type", value: fileExtension)
            ]
        ))
    }

    func openInTerminal(directoryURL: URL) {
        send(Self.commandURL(
            action: "terminal",
            queryItems: [URLQueryItem(name: "directory", value: directoryURL.path)]
        ))
    }

    func open(items itemURLs: [URL], applicationPath: String) {
        send(Self.selectionURL(items: itemURLs, applicationPath: applicationPath))
    }

    func chooseOther(items itemURLs: [URL]) {
        send(Self.selectionURL(items: itemURLs, applicationPath: nil))
    }

    static func selectionURL(items: [URL], applicationPath: String?) -> URL? {
        guard items.count <= FinderSelectionLimit.maximumItemCount else {
            return commandURL(action: FinderSelectionLimit.exceededAction, queryItems: nil)
        }

        var queryItems: [URLQueryItem] = []
        if let applicationPath {
            queryItems.append(URLQueryItem(name: "application", value: applicationPath))
        }
        for item in items {
            queryItems.append(URLQueryItem(name: "item", value: item.path))
        }
        return commandURL(action: applicationPath == nil ? "choose" : "open", queryItems: queryItems)
    }

    private static func commandURL(action: String, queryItems: [URLQueryItem]?) -> URL? {
        var components = URLComponents()
        components.scheme = "findertools"
        components.host = action
        components.queryItems = queryItems
        return components.url
    }

    private func send(_ commandURL: URL?) {
        guard let commandURL, let action = commandURL.host else {
            logger.error("Could not send Finder action to the main app")
            return
        }

        let mainAppIsRunning = MainAppLiveness.isMainAppRunning()
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.addsToRecentItems = false
        configuration.hides = !mainAppIsRunning

        NSWorkspace.shared.open(commandURL, configuration: configuration) { [logger] _, error in
            if let error {
                logger.error("Could not send Finder action to the main app: \(error.localizedDescription, privacy: .private)")
            } else {
                logger.notice("Sent Finder action to the main app: \(action, privacy: .public)")
            }
        }
    }
}
