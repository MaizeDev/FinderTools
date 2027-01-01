import Foundation
import os

/// 授权书签的持久化与解析，从 `FolderAccessManager` 拆出。
///
/// - 读取方法（`storedRecords`、`resolvedRecords`）绝不写 `UserDefaults`。
/// - 只有 `persist(_:)` 会写；旧键 `authorizedFolderBookmarks` /
///   `authorizedFolderBookmark` 只读、不删除，留作回退。
struct FolderAuthorizationStore {
    private let defaults: UserDefaults
    private let entriesKey = "authorizedFolderEntries"
    private let legacyBookmarksKey = "authorizedFolderBookmarks"
    private let legacyBookmarkKey = "authorizedFolderBookmark"
    private let logger = Logger(subsystem: "com.wheat.FinderTools", category: "FolderAccess")

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// 书签解析结果。`isStale` 表示可以（也需要）用当前 URL 重新生成书签数据。
    struct BookmarkResolution {
        let url: URL
        let isStale: Bool
    }

    /// 新键缺失，说明还没做过一次性迁移。
    var needsMigration: Bool {
        defaults.object(forKey: entriesKey) == nil
    }

    /// 读取完整记录（只读）。
    /// 新键存在时只认新键；不存在时在内存里把旧格式转换成记录，写入由调用方决定。
    func storedRecords() -> [StoredFolderAuthorization] {
        readRecords(resolvingLegacyPaths: true)
    }

    // 展示和刷新本身就要解析书签，读取旧格式时不必提前为它们解析路径。
    private func readRecords(resolvingLegacyPaths: Bool) -> [StoredFolderAuthorization] {
        guard let value = defaults.object(forKey: entriesKey) else {
            return legacyRecords(resolvingPaths: resolvingLegacyPaths)
        }

        // 新键已存在，即使类型错误或无法解码，也不能恢复用户可能已移除的旧授权。
        guard let data = value as? Data else {
            logger.error("Unexpected preference type for stored folder authorizations")
            return []
        }
        do {
            return try JSONDecoder().decode([StoredFolderAuthorization].self, from: data)
        } catch {
            logger.error("Could not decode stored folder authorizations: \(error.localizedDescription, privacy: .private)")
            return []
        }
    }

    /// 解析全部记录并构造展示模型（只读）。
    /// 解析失败的记录以 `isAvailable == false` 返回，绝不丢弃。
    func resolvedRecords() -> [AuthorizedFolder] {
        readRecords(resolvingLegacyPaths: false).map { record in
            folder(for: record, resolution: Self.resolve(record.bookmarkData))
        }
    }

    private func folder(for record: StoredFolderAuthorization, resolution: BookmarkResolution?) -> AuthorizedFolder {
        if let resolution {
            return AuthorizedFolder(id: record.id, url: resolution.url, isAvailable: true)
        }
        let fallbackURL = record.lastKnownPath.isEmpty ? nil : URL(fileURLWithPath: record.lastKnownPath)
        return AuthorizedFolder(id: record.id, url: fallbackURL, isAvailable: false)
    }

    /// 每次刷新重新解析。展示、路径更新与过期判断共用本次结果，重建后只复查新书签。
    func refreshRecords(
        resolve: @MainActor (Data) -> BookmarkResolution? = Self.resolve,
        rebuild: @MainActor (URL) -> Data?
    ) -> (folders: [AuthorizedFolder], pathsChanged: Bool) {
        var records = readRecords(resolvingLegacyPaths: false)
        var changed = needsMigration
        var folders: [AuthorizedFolder] = []
        var pathsBeforeRebuild: [String] = []
        var pathsAfterRebuild: [String] = []

        for index in records.indices {
            let record = records[index]
            guard let resolution = resolve(record.bookmarkData) else {
                logger.notice("A saved folder authorization is currently unavailable")
                folders.append(folder(for: record, resolution: nil))
                continue
            }

            if record.lastKnownPath != resolution.url.path {
                records[index].lastKnownPath = resolution.url.path
                changed = true
            }

            guard resolution.isStale, let data = rebuild(resolution.url), data != record.bookmarkData else {
                folders.append(folder(for: record, resolution: resolution))
                continue
            }

            // 重建成功不代表新书签一定能解析；验证失败时保留本次仍可用的原授权。
            guard let refreshed = resolve(data) else {
                folders.append(folder(for: record, resolution: resolution))
                continue
            }
            records[index].bookmarkData = data
            records[index].lastKnownPath = refreshed.url.path
            changed = true
            folders.append(folder(for: records[index], resolution: refreshed))

            // 未重建的条目前后有效路径相同。只需比较重建部分，仍保留排序和重复路径语义。
            pathsBeforeRebuild.append(resolution.url.path(percentEncoded: false))
            pathsAfterRebuild.append(refreshed.url.path(percentEncoded: false))
        }

        if changed {
            persist(records)
        }
        return (folders, pathsBeforeRebuild.sorted() != pathsAfterRebuild.sorted())
    }

    private static func resolve(_ bookmarkData: Data) -> BookmarkResolution? {
        var isStale = false
        guard let url = try? URL(
            resolvingBookmarkData: bookmarkData,
            options: .withSecurityScope,
            relativeTo: nil,
            bookmarkDataIsStale: &isStale
        ) else {
            return nil
        }
        return BookmarkResolution(url: url.standardizedFileURL, isStale: isStale)
    }

    func resolvedPath(of bookmarkData: Data) -> String? {
        Self.resolve(bookmarkData)?.url.path
    }

    /// 保存授权；返回是否更新了持久化记录，供调用方决定是否通知扩展。
    func saveAuthorization(
        for url: URL,
        bookmarkData: Data,
        resolve: @MainActor (Data) -> BookmarkResolution? = Self.resolve
    ) -> Bool {
        let normalizedURL = url.standardizedFileURL
        let isMigrating = needsMigration
        var records = readRecords(resolvingLegacyPaths: false)
        var replacementIndex: Int?
        for index in records.indices {
            let record = records[index]
            if let resolution = resolve(record.bookmarkData) {
                // 添加新授权也可能触发旧格式迁移，保留其他授权已解析出的展示路径。
                if isMigrating { records[index].lastKnownPath = resolution.url.path }
                // 当前解析结果优先于历史路径，也优先于更早遇到的失效记录。
                if PathContainment.areEquivalent(resolution.url, normalizedURL) { return false }
            } else if replacementIndex == nil, !record.lastKnownPath.isEmpty,
                      PathContainment.areEquivalent(URL(fileURLWithPath: record.lastKnownPath), normalizedURL) {
                replacementIndex = index
            }
        }
        if let index = replacementIndex {
            records[index].bookmarkData = bookmarkData
            records[index].lastKnownPath = normalizedURL.path
        } else {
            records.append(StoredFolderAuthorization(
                id: UUID(), bookmarkData: bookmarkData, lastKnownPath: normalizedURL.path
            ))
        }
        persist(records)
        return true
    }

    /// 唯一的写入点。旧键保持不动，方便回退。
    func persist(_ records: [StoredFolderAuthorization]) {
        do {
            let data = try JSONEncoder().encode(records)
            defaults.set(data, forKey: entriesKey)
        } catch {
            logger.error("Could not save folder authorizations: \(error.localizedDescription, privacy: .private)")
        }
    }

    /// 旧格式（`[Data]` 数组或更旧的单条 `Data`）只在内存中转换成新记录。
    private func legacyRecords(resolvingPaths: Bool) -> [StoredFolderAuthorization] {
        let legacyData: [Data]
        if let bookmarks = defaults.array(forKey: legacyBookmarksKey) as? [Data] {
            legacyData = bookmarks
        } else if let bookmark = defaults.data(forKey: legacyBookmarkKey) {
            legacyData = [bookmark]
        } else {
            legacyData = []
        }

        return legacyData.map { data in
            StoredFolderAuthorization(
                id: UUID(),
                bookmarkData: data,
                lastKnownPath: resolvingPaths ? (resolvedPath(of: data) ?? "") : ""
            )
        }
    }
}
