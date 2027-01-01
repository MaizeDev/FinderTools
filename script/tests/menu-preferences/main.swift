import Foundation

// Only the host's pure settings builder is exercised; any accidental attempt to
// construct a broadcast or read folder authorization must fail this harness.
final class FolderAccessManager {
    static var shared: FolderAccessManager { preconditionFailure("Unexpected authorization access") }
    var authorizedFolderPaths: [String] { preconditionFailure("Unexpected authorization access") }
}

nonisolated final class MemoryPreferences: UserDefaults, @unchecked Sendable {
    var values: [String: Any] = [:]
    var writes = 0

    override func object(forKey key: String) -> Any? { values[key] }
    override func bool(forKey key: String) -> Bool { values[key] as? Bool ?? false }
    override func string(forKey key: String) -> String? { values[key] as? String }
    override func data(forKey key: String) -> Data? { values[key] as? Data }
    override func set(_ value: Any?, forKey key: String) {
        values[key] = value
        writes += 1
    }
}

var passed = 0
var failed = 0
func check(_ condition: @autoclosure () -> Bool, _ description: String) {
    if condition() { passed += 1 } else {
        print("FAIL: \(description)")
        failed += 1
    }
}

let vscode = ApplicationMenuOption.defaults.first { $0.preferenceID == "vscode" }!
let otherApp = ApplicationMenuOption(
    preferenceID: "bundle.example", name: "Example", path: "/Applications/Example.app",
    fallbackSymbol: "app", isEnabledByDefault: false
)

// Host catalogs: unavailable/empty, partial, and containing the selected app.
// Extension catalogs: no cache, or a previous complete snapshot.
for hostCatalog in [[], [otherApp], [vscode, otherApp]] {
    for isEnabled in [true, false] {
        for placement in MenuPlacement.allCases {
            let host = MemoryPreferences()
            host.values["menu.application.vscode.enabled"] = isEnabled
            host.values["menu.application.vscode.placement"] = placement.rawValue
            let settings = FinderMenuPreferences.applicationSettingsForSync(hostCatalog, store: host)
            let payload = try JSONEncoder().encode(MenuConfiguration(
                newFiles: [:], applications: settings, applicationOptions: nil
            ))
            let decoded = try JSONDecoder().decode(MenuConfiguration.self, from: payload)
            let expected = MenuItemSetting(isEnabled: isEnabled, placement: placement)

            for cachedCatalog: [ApplicationMenuOption]? in [nil, [vscode]] {
                let preferences = MemoryPreferences()
                if let cachedCatalog {
                    preferences.values["menuApplicationOptions"] = try ApplicationMenuOption.encodeCatalog(cachedCatalog)
                }
                let receiver = ExtensionConfigurationStore(preferences: preferences)
                receiver.updateSettings(from: decoded)
                let configuration = receiver.mergedConfiguration
                check(configuration.applicationSetting(for: vscode.id) == expected,
                      "sync retains enabled=\(isEnabled), placement=\(placement) with host=\(hostCatalog.count), cache=\(cachedCatalog != nil)")
                check(configuration.applicationOptions == cachedCatalog, "settings do not invent or replace the catalog")
                let restarted = ExtensionConfigurationStore(preferences: preferences)
                check(restarted.mergedConfiguration.applicationSetting(for: vscode.id) == expected,
                      "settings survive extension store reinitialization")
                check(!restarted.updateSettings(from: decoded), "replayed settings are unchanged")
            }
            check(host.writes == 0, "building settings does not write host preferences")
            check(decoded.applicationSetting(for: "other").isEnabled, "other applications remain enabled by default")
            check(!decoded.applicationSetting(for: otherApp.id).isEnabled, "unknown or default-disabled applications stay disabled")
        }
    }
}
print("Menu preferences checks: \(passed) passed, \(failed) failed")
if failed > 0 { exit(1) }
