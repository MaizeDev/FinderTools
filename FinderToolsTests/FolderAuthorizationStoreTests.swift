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
}
