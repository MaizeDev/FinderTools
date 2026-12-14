import AppKit
import os

/// 把菜单动作拼成 `findertools://` URL 并发给主 App（D-02）。
nonisolated struct CommandSender {
    private let logger = Logger(subsystem: "com.wheat.FinderTools", category: "FinderSync")

    func createFile(in directoryURL: URL, fileExtension: String) {
        send(
            action: "create",
            queryItems: [
                URLQueryItem(name: "directory", value: directoryURL.path),
                URLQueryItem(name: "type", value: fileExtension)
            ]
        )
    }

    func openInTerminal(directoryURL: URL) {
        send(
            action: "terminal",
            queryItems: [URLQueryItem(name: "directory", value: directoryURL.path)]
        )
    }

    func open(items itemURLs: [URL], applicationPath: String) {
        var queryItems = [URLQueryItem(name: "application", value: applicationPath)]
        queryItems.append(contentsOf: itemURLs.map { URLQueryItem(name: "item", value: $0.path) })
        send(action: "open", queryItems: queryItems)
    }

    func chooseOther(items itemURLs: [URL]) {
        send(
            action: "choose",
            queryItems: itemURLs.map { URLQueryItem(name: "item", value: $0.path) }
        )
    }

    func showMenu(scope: String, urls: [URL]) {
        guard !urls.isEmpty, urls.count <= MenuConfiguration.maximumMenuItems, urls.allSatisfy(\.isFileURL) else { return }
        send(action: "menu", queryItems: [URLQueryItem(name: "scope", value: scope)]
            + urls.map { URLQueryItem(name: "item", value: $0.path) })
    }

    private func send(action: String, queryItems: [URLQueryItem]) {
        var components = URLComponents()
        components.scheme = FinderToolsChannel.scheme
        components.host = action
        components.queryItems = queryItems

        guard let commandURL = components.url else {
            logger.error("Could not send Finder action to the main app")
            return
        }

        let mainAppIsRunning = MainAppLiveness.isMainAppRunning()
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.addsToRecentItems = false
        configuration.hides = !mainAppIsRunning

        let completion: @Sendable (NSRunningApplication?, Error?) -> Void = { [logger] _, error in
            if let error {
                logger.error("Could not send Finder action to the main app: \(error.localizedDescription, privacy: .public)")
            }
        }
        if action == "menu" {
            guard let host = MainAppLiveness.runningHostURL() else { return }
            configuration.allowsRunningApplicationSubstitution = false
            NSWorkspace.shared.open([commandURL], withApplicationAt: host, configuration: configuration, completionHandler: completion)
        } else {
            NSWorkspace.shared.open(commandURL, configuration: configuration, completionHandler: completion)
        }
        logger.notice("Sent Finder action to the main app: \(action, privacy: .public)")
    }
}
