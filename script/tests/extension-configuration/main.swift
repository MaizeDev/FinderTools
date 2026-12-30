import Foundation

// Store test data only in memory. Unhandled preferences operations are not part
// of this harness; the production store uses data(forKey:) and set(_:forKey:).
final class MemoryPreferences: UserDefaults, @unchecked Sendable {
    var values: [String: Data] = [:]
    var writes: [String] = []

    override func data(forKey key: String) -> Data? { values[key] }

    override func set(_ value: Any?, forKey key: String) {
        guard let bytes = value as? Data else { preconditionFailure("Expected data for \(key)") }
        values[key] = bytes
        writes.append(key)
    }
}

let settingsKey = "menuSettings"
let catalogKey = "menuApplicationOptions"
let legacyKey = "menuConfiguration"
let malformed = Data("invalid JSON".utf8)
let defaults = MenuConfiguration.defaults
let changedSettings = MenuConfiguration(
    newFiles: ["text": MenuItemSetting(isEnabled: false, placement: .primary)],
    applications: [:], applicationOptions: nil, authorizedFolderPaths: []
)
let apps = Array(ApplicationMenuOption.defaults.prefix(2))
let legacy = defaults.merging(applicationOptions: apps)
let explicitEmpty = defaults.merging(applicationOptions: [])
let catalog = try ApplicationMenuOption.encodeCatalog(apps)
let emptyCatalog = try ApplicationMenuOption.encodeCatalog([])
let legacyBytes = try JSONEncoder().encode(legacy)
let emptyLegacyBytes = try JSONEncoder().encode(explicitEmpty)
let defaultsBytes = try JSONEncoder().encode(defaults)
var passed = 0

func check(_ condition: @autoclosure () throws -> Bool, _ description: String) rethrows {
    guard try condition() else {
        print("FAIL: \(description)")
        exit(1)
    }
    passed += 1
}

do {
    let preferences = MemoryPreferences()
    preferences.values[settingsKey] = malformed
    let store = ExtensionConfigurationStore(preferences: preferences)
    check(!store.updateSettings(from: legacy), "persisting fallback settings does not change the menu")
    check(preferences.writes == [settingsKey], "the first valid settings repair the corrupt cache")
    check(store.applicationOptions == nil, "settings messages do not adopt a catalog")
    check(store.updateSettings(from: changedSettings), "new settings signal a change")
    check(store.mergedConfiguration.hasSameSettings(as: changedSettings), "changed settings reach the menu")
    check(store.settings.authorizedFolderPaths == [], "empty authorization differs from the legacy nil field")
    let restarted = ExtensionConfigurationStore(preferences: preferences)
    check(!restarted.updateSettings(from: changedSettings), "settings replay is skipped after reinitialization")
    check(preferences.writes == [settingsKey, settingsKey], "replayed settings do not write")
}

do {
    let preferences = MemoryPreferences()
    let store = ExtensionConfigurationStore(preferences: preferences)
    try check(store.updateApplicationOptions(encodedData: catalog), "new catalog signals a change")
    try check(!store.updateApplicationOptions(encodedData: catalog), "byte-identical catalog does not update")
    let restarted = ExtensionConfigurationStore(preferences: preferences)
    try check(!restarted.updateApplicationOptions(encodedData: catalog), "catalog replay is skipped after reinitialization")
    do {
        _ = try restarted.updateApplicationOptions(encodedData: malformed)
        check(false, "malformed catalog must throw")
    } catch is DecodingError {
        check(restarted.applicationOptions == apps, "malformed catalog does not replace the active catalog")
        check(preferences.values[catalogKey] == catalog, "malformed catalog does not replace saved bytes")
    }
    try check(restarted.updateApplicationOptions(encodedData: emptyCatalog), "explicit empty catalog signals a change")
    check(restarted.applicationOptions == [], "explicit empty catalog does not use the fallback list")
    check(preferences.writes == [catalogKey, catalogKey], "only valid, changed catalog snapshots write")
}

do {
    let preferences = MemoryPreferences()
    let validSplitCatalog = Data("  ".utf8) + catalog
    preferences.values = [legacyKey: emptyLegacyBytes, catalogKey: validSplitCatalog]
    let store = ExtensionConfigurationStore(preferences: preferences)
    check(store.applicationOptions == apps, "migration keeps the valid split catalog instead of using the legacy one")
    check(preferences.writes == [settingsKey], "partial migration fills only the missing settings")
    try check(!store.updateApplicationOptions(encodedData: validSplitCatalog), "migration preserves raw split bytes for replay detection")
    check(!store.adoptLegacyConfiguration(legacy, encodedData: legacyBytes), "equivalent legacy update does not rebuild")
    check(preferences.writes == [settingsKey, legacyKey], "equivalent legacy update writes rollback bytes only")
    check(preferences.values[legacyKey] == legacyBytes, "rollback data keeps original bytes")
    check(!store.adoptLegacyConfiguration(legacy, encodedData: legacyBytes), "byte-identical legacy replay does not rebuild")
    check(preferences.writes == [settingsKey, legacyKey], "byte-identical legacy replay does not write")

    check(store.updateSettings(from: changedSettings), "a split settings update can change menu state")
    try check(store.updateApplicationOptions(encodedData: emptyCatalog), "a split catalog update can change menu state")
    check(store.adoptLegacyConfiguration(legacy, encodedData: legacyBytes), "legacy replay can override changes to both split settings and catalog")
    check(store.settings.hasSameSettings(as: defaults) && store.applicationOptions == apps, "legacy override restores both splits")
    check(!store.adoptLegacyConfiguration(defaults, encodedData: defaultsBytes), "omitted catalog does not cause a rebuild")
    check(store.applicationOptions == apps, "omitted catalog leaves the current catalog alone")
    check(store.adoptLegacyConfiguration(explicitEmpty, encodedData: emptyLegacyBytes), "explicit empty legacy catalog clears the list")
    check(store.applicationOptions == [], "legacy empty catalog remains distinct from an omitted one")
    try check(!store.updateApplicationOptions(encodedData: emptyCatalog), "legacy adoption keeps split replay detection current")
}

do {
    let preferences = MemoryPreferences()
    preferences.values = [settingsKey: defaultsBytes, catalogKey: malformed, legacyKey: legacyBytes]
    let store = ExtensionConfigurationStore(preferences: preferences)
    check(store.applicationOptions == apps, "legacy cache recovers a malformed split catalog")
    check(preferences.writes == [catalogKey], "catalog recovery does not rewrite valid settings or legacy data")
    try check(!store.updateApplicationOptions(encodedData: catalog), "recovered catalog is used for replay detection")
}

print("Extension configuration checks passed: \(passed)")
