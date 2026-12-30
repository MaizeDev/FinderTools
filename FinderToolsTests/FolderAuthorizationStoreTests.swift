import XCTest
@testable import FinderTools

final class FolderAuthorizationStoreTests: XCTestCase {
    private let entriesKey = "authorizedFolderEntries"
    private let legacyBookmarksKey = "authorizedFolderBookmarks"
    private let legacyBookmarkKey = "authorizedFolderBookmark"
    private let legacyBookmark = Data([0x01])

    private func isolatedDefaults() throws -> UserDefaults {
        try XCTUnwrap(UserDefaults(suiteName: "com.wheat.FinderToolsTests.authorization.\(UUID().uuidString)"))
    }

    @MainActor
    func testLegacyArrayReadDoesNotWriteMigration() async throws {
        let defaults = try isolatedDefaults()
        let legacyArray = [Data([0x02]), Data([0x03])]
        defaults.set(legacyArray, forKey: legacyBookmarksKey)
        defaults.set(legacyBookmark, forKey: legacyBookmarkKey)
        let store = FolderAuthorizationStore(defaults: defaults)

        XCTAssertTrue(store.needsMigration)
        XCTAssertEqual(store.storedRecords().map(\.bookmarkData), legacyArray)
        XCTAssertNil(defaults.object(forKey: entriesKey))
    }

    @MainActor
    func testLegacySingleBookmarkWhenArrayIsAbsent() async throws {
        let defaults = try isolatedDefaults()
        defaults.set(legacyBookmark, forKey: legacyBookmarkKey)
        let store = FolderAuthorizationStore(defaults: defaults)

        XCTAssertTrue(store.needsMigration)
        XCTAssertEqual(store.storedRecords().map(\.bookmarkData), [legacyBookmark])
        XCTAssertNil(defaults.object(forKey: entriesKey))
    }

    @MainActor
    func testPersistingEmptyRecordsDoesNotReviveOrOverwriteLegacyValues() async throws {
        let defaults = try isolatedDefaults()
        let legacyArray = [Data([0x02])]
        defaults.set(legacyArray, forKey: legacyBookmarksKey)
        defaults.set(legacyBookmark, forKey: legacyBookmarkKey)
        let store = FolderAuthorizationStore(defaults: defaults)
        store.persist([])

        XCTAssertFalse(store.needsMigration)
        XCTAssertEqual(store.storedRecords(), [])
        XCTAssertEqual(defaults.array(forKey: legacyBookmarksKey) as? [Data], legacyArray)
        XCTAssertEqual(defaults.data(forKey: legacyBookmarkKey), legacyBookmark)
    }

    @MainActor
    func testWrongEntriesTypeDoesNotReviveLegacyValues() async throws {
        let defaults = try isolatedDefaults()
        defaults.set("wrong type", forKey: entriesKey)
        defaults.set(legacyBookmark, forKey: legacyBookmarkKey)
        let store = FolderAuthorizationStore(defaults: defaults)

        XCTAssertFalse(store.needsMigration)
        XCTAssertEqual(store.storedRecords(), [])
        XCTAssertEqual(defaults.string(forKey: entriesKey), "wrong type")
    }

    @MainActor
    func testCorruptEntriesDoNotReviveLegacyValues() async throws {
        let defaults = try isolatedDefaults()
        let corruptData = Data([0xFF])
        defaults.set(corruptData, forKey: entriesKey)
        defaults.set(legacyBookmark, forKey: legacyBookmarkKey)
        let store = FolderAuthorizationStore(defaults: defaults)

        XCTAssertFalse(store.needsMigration)
        XCTAssertEqual(store.storedRecords(), [])
        XCTAssertEqual(defaults.data(forKey: entriesKey), corruptData)
    }

    @MainActor
    func testUnavailableBookmarkKeepsItsIDAndLastKnownPath() async throws {
        let defaults = try isolatedDefaults()
        let store = FolderAuthorizationStore(defaults: defaults)
        let record = StoredFolderAuthorization(
            id: UUID(), bookmarkData: legacyBookmark, lastKnownPath: "/Unavailable Volume/Work"
        )
        store.persist([record])

        XCTAssertEqual(store.storedRecords(), [record])
        let folder = try XCTUnwrap(store.resolvedRecords().first)
        XCTAssertEqual(folder.id, record.id)
        XCTAssertEqual(folder.url?.path(percentEncoded: false), record.lastKnownPath)
        XCTAssertFalse(folder.isAvailable)
    }

    @MainActor
    func testRefreshMigratesOnceAndRetriesUnavailableBookmarksNextTime() async throws {
        let defaults = try isolatedDefaults()
        let bookmarks = [Data([1]), Data([2])]
        defaults.set(bookmarks, forKey: legacyBookmarksKey)
        let store = FolderAuthorizationStore(defaults: defaults)
        let work = URL(fileURLWithPath: "/Volume/Work", isDirectory: true)
        var calls: [Data] = []
        let first = store.refreshRecords { data in
            calls.append(data)
            return data == bookmarks[0] ? .init(url: work, isStale: false) : nil
        } rebuild: { _ in
            XCTFail("No stale bookmarks")
            return nil
        }

        let records = store.storedRecords()
        XCTAssertEqual(calls, bookmarks)
        XCTAssertEqual(records.map(\.bookmarkData), bookmarks)
        XCTAssertEqual(records.map(\.lastKnownPath), [work.path, ""])
        XCTAssertEqual(first.folders.map(\.id), records.map(\.id))
        XCTAssertEqual(first.folders.map(\.isAvailable), [true, false])
        XCTAssertEqual(first.folders.map(\.url), [work, nil])
        XCTAssertFalse(first.pathsChanged)
        XCTAssertEqual(defaults.array(forKey: legacyBookmarksKey) as? [Data], bookmarks)

        let other = URL(fileURLWithPath: "/Volume/Other", isDirectory: true)
        let second = store.refreshRecords { data in
            calls.append(data)
            return data == bookmarks[1] ? .init(url: other, isStale: false) : nil
        } rebuild: { _ in
            XCTFail("No stale bookmarks")
            return nil
        }
        XCTAssertEqual(calls, bookmarks + bookmarks)
        XCTAssertEqual(second.folders.map(\.id), records.map(\.id))
        XCTAssertEqual(second.folders.map(\.isAvailable), [false, true])
        XCTAssertEqual(second.folders.map { $0.url?.path }, [work.path, other.path])
        XCTAssertEqual(store.storedRecords().map(\.lastKnownPath), [work.path, other.path])
    }

    @MainActor
    func testFailedRebuildKeepsBookmarkAndUpdatesLastKnownPathWithoutNotifying() async throws {
        let store = FolderAuthorizationStore(defaults: try isolatedDefaults())
        var record = StoredFolderAuthorization(id: UUID(), bookmarkData: legacyBookmark, lastKnownPath: "/Old")
        store.persist([record])
        let moved = URL(fileURLWithPath: "/Moved", isDirectory: true)
        var calls: [Data] = []
        var attempts: [URL] = []
        let result = store.refreshRecords { data in
            calls.append(data)
            return .init(url: moved, isStale: true)
        } rebuild: { url in
            attempts.append(url)
            return nil
        }
        XCTAssertEqual(calls, [legacyBookmark])
        XCTAssertEqual(attempts, [moved])
        record.lastKnownPath = moved.path
        XCTAssertEqual(store.storedRecords(), [record])
        XCTAssertEqual(result.folders, [AuthorizedFolder(id: record.id, url: moved, isAvailable: true)])
        XCTAssertFalse(result.pathsChanged)
    }

    @MainActor
    func testRefreshRechecksNewBookmarkAndComparesEffectivePaths() async throws {
        let store = FolderAuthorizationStore(defaults: try isolatedDefaults())
        let old = URL(fileURLWithPath: "/Work", isDirectory: true)
        let moved = URL(fileURLWithPath: "/Moved", isDirectory: true)
        let replacement = Data([2])
        for newURL in [old, moved, nil] {
            let record = StoredFolderAuthorization(id: UUID(), bookmarkData: legacyBookmark, lastKnownPath: "")
            store.persist([record])
            var calls: [Data] = []
            let result = store.refreshRecords { data in
                calls.append(data)
                if data == record.bookmarkData { return .init(url: old, isStale: true) }
                return newURL.map { .init(url: $0, isStale: false) }
            } rebuild: { _ in replacement }

            XCTAssertEqual(calls, [legacyBookmark, replacement])
            // 与 authorizedFolderPaths 一致：回退 URL 未必保留目录的尾斜杠。
            let expectedURL = newURL ?? URL(fileURLWithPath: old.path)
            XCTAssertEqual(result.pathsChanged, old.path(percentEncoded: false) != expectedURL.path(percentEncoded: false))
            let folder = try XCTUnwrap(result.folders.first)
            XCTAssertEqual(folder.id, record.id)
            XCTAssertEqual(folder.isAvailable, newURL != nil)
            XCTAssertEqual(folder.url, expectedURL)
            XCTAssertEqual(store.storedRecords(), [
                StoredFolderAuthorization(id: record.id, bookmarkData: replacement, lastKnownPath: old.path)
            ])
        }
    }
}
