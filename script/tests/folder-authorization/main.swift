import Foundation

nonisolated final class MemoryPreferences: UserDefaults, @unchecked Sendable {
    var values: [String: Any] = [:]
    var writes = 0

    override func object(forKey key: String) -> Any? { values[key] }
    override func array(forKey key: String) -> [Any]? { values[key] as? [Any] }
    override func data(forKey key: String) -> Data? { values[key] as? Data }
    override func set(_ value: Any?, forKey key: String) {
        values[key] = value
        writes += 1
    }
}

func sameRecords(_ lhs: [StoredFolderAuthorization], _ rhs: [StoredFolderAuthorization]) -> Bool {
    lhs.count == rhs.count && zip(lhs, rhs).allSatisfy {
        $0.id == $1.id && $0.bookmarkData == $1.bookmarkData && $0.lastKnownPath == $1.lastKnownPath
    }
}

var passed = 0
var failed = 0
func check(_ condition: @autoclosure () -> Bool, _ description: String) {
    if condition() {
        passed += 1
    } else {
        print("FAIL: \(description)")
        failed += 1
    }
}

let oldData = Data([1])
let newData = Data([2])
let work = URL(fileURLWithPath: "/AuthorizationTests/Work", isDirectory: true)
let moved = URL(fileURLWithPath: "/AuthorizationTests/Moved", isDirectory: true)
func record(_ data: Data = oldData, path: String = work.path) -> StoredFolderAuthorization {
    .init(id: UUID(), bookmarkData: data, lastKnownPath: path)
}

// Validate replacement before committing it, including the last-known path.
for newURL in [work, moved, nil] {
    let preferences = MemoryPreferences()
    let store = FolderAuthorizationStore(defaults: preferences)
    let original = record(path: "/Old")
    store.persist([original])
    var calls: [Data] = []
    let result = store.refreshRecords { data in
        calls.append(data)
        if data == oldData { return .init(url: work, isStale: true) }
        return newURL.map { .init(url: $0, isStale: false) }
    } rebuild: { _ in newData }
    let effectiveURL = newURL ?? work
    let expected = StoredFolderAuthorization(
        id: original.id, bookmarkData: newURL == nil ? oldData : newData, lastKnownPath: effectiveURL.path
    )
    check(calls == [oldData, newData], "refresh resolves each original and replacement once")
    check(sameRecords(store.storedRecords(), [expected]), "refresh stores only a valid bookmark and its resolved path (replacement: \(String(describing: newURL)))")
    check(result.folders.count == 1 && result.folders[0].id == original.id && result.folders[0].url == effectiveURL && result.folders[0].isAvailable,
          "failed replacement retains the original usable resolution")
    check(result.pathsChanged == (newURL == moved), "only an effective path change requires notification")
}

// A failed replacement with an already-current path must not write at all.
do {
    let preferences = MemoryPreferences()
    let store = FolderAuthorizationStore(defaults: preferences)
    let original = record()
    store.persist([original])
    let result = store.refreshRecords { data in
        data == oldData ? .init(url: work, isStale: true) : nil
    } rebuild: { _ in newData }
    check(preferences.writes == 1, "invalid replacement with unchanged path does not write")
    check(sameRecords(store.storedRecords(), [original]), "invalid replacement preserves the original bytes")
    check(!result.pathsChanged, "invalid replacement with unchanged path does not notify")
}

// Reauthorization repairs the unavailable row in place.
do {
    let preferences = MemoryPreferences()
    let store = FolderAuthorizationStore(defaults: preferences)
    let original = record()
    let unrelated = record(Data([3]), path: moved.path)
    store.persist([unrelated, original])
    let changed = store.saveAuthorization(for: work, bookmarkData: newData) { _ in nil }
    let expected = StoredFolderAuthorization(id: original.id, bookmarkData: newData, lastKnownPath: work.path)
    check(changed, "reauthorizing an unavailable folder reports a change")
    check(sameRecords(store.storedRecords(), [unrelated, expected]), "reauthorization replaces bytes while retaining ID, order and unrelated rows")
    check(preferences.writes == 2, "reauthorization persists exactly once")
}

// A valid match wins even if an earlier unavailable row has the same history.
for validFirst in [false, true] {
    let preferences = MemoryPreferences()
    let store = FolderAuthorizationStore(defaults: preferences)
    let unavailable = record()
    let valid = record(Data([3]), path: moved.path)
    let originals = validFirst ? [valid, unavailable] : [unavailable, valid]
    store.persist(originals)
    let changed = store.saveAuthorization(for: work, bookmarkData: newData) { data in
        data == valid.bookmarkData ? .init(url: work, isStale: false) : nil
    }
    check(!changed, "valid match prevents reauthorization regardless of record order")
    check(sameRecords(store.storedRecords(), originals), "valid match preserves all rows")
    check(preferences.writes == 1, "duplicate authorization does not persist or notify")
}

// A moved, still-valid bookmark must not claim or be replaced at its old path.
do {
    let preferences = MemoryPreferences()
    let store = FolderAuthorizationStore(defaults: preferences)
    let original = record()
    store.persist([original])
    let changed = store.saveAuthorization(for: work, bookmarkData: newData) { _ in
        .init(url: moved, isStale: false)
    }
    let saved = store.storedRecords()
    check(changed && saved.count == 2, "reauthorizing an old path appends when the old bookmark now resolves elsewhere")
    check(saved.first == original, "moved bookmark is preserved")
    check(saved.last?.bookmarkData == newData && saved.last?.lastKnownPath == work.path, "new row contains the selected folder")
    check(saved.last?.id != original.id, "new folder receives a new identity")
}

// Unknown history cannot identify a row to replace, and valid equivalent URLs deduplicate.
do {
    let preferences = MemoryPreferences()
    let store = FolderAuthorizationStore(defaults: preferences)
    let unknown = record(path: "")
    store.persist([unknown])
    check(store.saveAuthorization(for: work, bookmarkData: newData, resolve: { _ in nil }),
          "unknown historical path does not block an added authorization")
    let saved = store.storedRecords()
    check(saved.count == 2 && saved.first == unknown, "unknown authorization is preserved")
    let equivalent = work.appendingPathComponent("child").appendingPathComponent("..")
    check(!store.saveAuthorization(for: equivalent, bookmarkData: Data([4])) { data in
        data == newData ? .init(url: work, isStale: false) : nil
    }, "equivalent resolved paths deduplicate")
    check(preferences.writes == 2, "equivalent authorization does not write")
}

// Refresh keeps unavailable records, migrates once, and retries them later.
do {
    let preferences = MemoryPreferences()
    preferences.values["authorizedFolderBookmarks"] = [oldData, newData]
    let store = FolderAuthorizationStore(defaults: preferences)
    let first = store.refreshRecords { data in
        data == oldData ? .init(url: work, isStale: false) : nil
    } rebuild: { _ in preconditionFailure("No stale bookmarks") }
    let originals = store.storedRecords()
    check(!store.needsMigration && originals.count == 2, "legacy records migrate without dropping unavailable data")
    check(first.folders.map(\.isAvailable) == [true, false], "unavailable legacy record remains visible")
    let second = store.refreshRecords { data in
        data == newData ? .init(url: moved, isStale: false) : nil
    } rebuild: { _ in preconditionFailure("No stale bookmarks") }
    check(second.folders.map(\.id) == originals.map(\.id), "migration identities remain stable")
    check(second.folders.map(\.isAvailable) == [false, true], "subsequent refresh retries unavailable bookmarks")
    check(!first.pathsChanged && !second.pathsChanged, "refresh without rebuilt paths does not notify")
}

// Adding a folder during legacy migration retains paths for other valid grants.
do {
    let preferences = MemoryPreferences()
    preferences.values["authorizedFolderBookmarks"] = [oldData, newData]
    let store = FolderAuthorizationStore(defaults: preferences)
    let addedData = Data([3])
    check(store.saveAuthorization(for: moved, bookmarkData: addedData) { data in
        data == oldData ? .init(url: work, isStale: false) : nil
    }, "adding an authorization migrates legacy records")
    let saved = store.storedRecords()
    check(saved.map(\.bookmarkData) == [oldData, newData, addedData], "migration retains all existing bookmark bytes")
    check(saved.map(\.lastKnownPath) == [work.path, "", moved.path], "migration retains resolved legacy paths for offline display")
    check(preferences.values["authorizedFolderBookmarks"] as? [Data] == [oldData, newData], "migration leaves the legacy key intact")
}

print("Folder authorization checks: \(passed) passed, \(failed) failed")
if failed > 0 { exit(1) }
