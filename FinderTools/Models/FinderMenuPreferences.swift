import Foundation
import os

enum FinderMenuPreferences {
    static let store = UserDefaults.standard

    private static let logger = Logger(
        subsystem: "com.wheat.FinderTools",
        category: "MenuPreferences"
    )

    /// C-06：短时间内的多次设置变更合并成一次广播（尾随去抖）。
    private static let broadcastDebounceDelay = Duration.milliseconds(300)

    static let newFileDefaults: [(id: String, isEnabled: Bool)] =
        NewFileType.allCases.map { ($0.preferenceID, $0.isEnabledByDefault) }

    private static let applicationCatalogKey = "installedApplicationCatalog"
    private static let applicationCatalogRefreshDateKey = "installedApplicationCatalogRefreshDate"
    private static var catalogCache = CatalogCache()

    private static var syncRequestObserver: NSObjectProtocol?
    private static var pendingBroadcastTask: Task<Void, Never>?
    private static var hasPendingSettings = false
    private static var pendingCatalogData: Data?

    static func enabledKey(group: String, id: String) -> String {
        "menu.\(group).\(id).enabled"
    }

    static func placementKey(group: String, id: String) -> String {
        "menu.\(group).\(id).placement"
    }

    static func startSyncingWithExtension() {
        guard syncRequestObserver == nil else { return }

        syncRequestObserver = DistributedNotificationCenter.default().addObserver(
            forName: MenuNotificationName.syncRequest,
            object: nil,
            queue: .main
        ) { _ in
            Task { @MainActor in
                broadcastConfiguration()
            }
        }

        broadcastConfiguration()
    }

    /// 设置页里拨开关时调用：0.3 秒内的多次变更合并成一条小负载广播（C-06）。
    static func notifyExtension() {
        scheduleBroadcast(settingsChanged: true, catalogData: nil)
    }

    static func updateApplications(_ snapshot: CatalogCache) {
        guard let data = snapshot.encodedData else { return }
        store.set(Date(), forKey: applicationCatalogRefreshDateKey)

        // 目录没有变化就不重写大负载、不广播；刷新时间始终更新。有变化时两段一起发，
        // 直接复用刚编码好的目录 JSON，避免第二次编码（C-06）。
        let catalogChanged = data != store.data(forKey: applicationCatalogKey)
        catalogCache = snapshot
        guard catalogChanged else { return }
        store.set(data, forKey: applicationCatalogKey)
        scheduleBroadcast(settingsChanged: true, catalogData: data)
    }

    static var installedCatalog: CatalogCache {
        _ = catalogCache.read(store.data(forKey: applicationCatalogKey))
        return catalogCache
    }

    /// 已启用的“打开方式”应用，是 `findertools://open` 校验时“已启用应用目录”的单一来源。
    /// `choose` 流程从 `NSOpenPanel` 选 App，不受这份名单限制。
    static var enabledApplications: [ApplicationMenuOption] {
        let applications = installedCatalog.applications
        let applicationSettings = settings(
            group: "application",
            defaults: applications.map { ($0.preferenceID, $0.isEnabledByDefault) }
        )
        return applications.filter { applicationSettings[$0.preferenceID]?.isEnabled == true }
    }

    static var applicationCatalogRefreshDate: Date? {
        store.object(forKey: applicationCatalogRefreshDateKey) as? Date
    }

    /// C-06 的设置段：`newFiles` + 所有已知应用的设置（含被关闭的应用）。
    ///
    /// 必须包含被关闭的应用：拆分后扩展手里有完整的应用目录（含图标），
    /// 它靠这份设置判断每个 App 是否显示；缺项会被 `applicationSetting(for:)`
    /// 当成“旧配置没有这一项”回退到默认值，导致已关闭的精选 App 又冒出来。
    private static var settingsConfiguration: MenuConfiguration {
        MenuConfiguration(
            newFiles: settings(group: "newFile", defaults: newFileDefaults),
            applications: applicationSettingsForSync(installedCatalog.applications, store: store),
            applicationOptions: nil,
            // 第 19 步：扩展不再用授权路径限制菜单；仍随设置段发送，
            // 让升级期间还在运行的旧扩展进程与回滚版本继续工作（新扩展会忽略它）。
            authorizedFolderPaths: FolderAccessManager.shared.authorizedFolderPaths
        )
    }

    static func applicationSettingsForSync(
        _ applications: [ApplicationMenuOption],
        store: UserDefaults
    ) -> [String: MenuItemSetting] {
        var result = settings(
            group: "application",
            defaults: applications.map { ($0.preferenceID, $0.isEnabledByDefault) } + [("other", true)],
            store: store
        )

        // 设置可能先于目录到达，扩展还在使用旧目录或兜底列表。即使本轮没扫到，
        // 也要保留用户明确关闭的默认项；不把它们加入实际可打开的应用目录。
        let missing = ApplicationMenuOption.defaults
            .filter { result[$0.preferenceID] == nil }
            .map { ($0.preferenceID, $0.isEnabledByDefault) }
        let fallbacks = settings(group: "application", defaults: missing, store: store)
        for (id, setting) in fallbacks where !setting.isEnabled {
            result[id] = setting
        }
        return result
    }

    /// 将目录和对应的 JSON 保存在同一份值快照中；读取偏好不会改动界面正在显示的快照。
    nonisolated struct CatalogCache {
        private(set) var encodedData: Data?
        private(set) var applications: [ApplicationMenuOption] = []

        init() {}

        init(discovered applications: [ApplicationMenuOption]) {
            self.applications = applications
            encodedData = try? ApplicationMenuOption.encodeCatalog(applications)
        }

        func matches(_ other: Self) -> Bool {
            // 编码失败时不能认定两次扫描相同，仍需展示新结果。
            encodedData != nil && encodedData == other.encodedData
        }

        mutating func read(
            _ data: Data?,
            decode: (Data) throws -> [ApplicationMenuOption] = {
                try JSONDecoder().decode([ApplicationMenuOption].self, from: $0)
            }
        ) -> [ApplicationMenuOption] {
            if encodedData != data {
                applications = data.flatMap { try? decode($0) } ?? []
                encodedData = data
            }
            return applications
        }
    }

    private static func settings(
        group: String,
        defaults: [(id: String, isEnabled: Bool)],
        store: UserDefaults = FinderMenuPreferences.store
    ) -> [String: MenuItemSetting] {
        // D-08：同一 id 出现多次时保留第一个，避免 `uniqueKeysWithValues` 崩溃。
        // 设置值只由 id 决定，重复项的取值本来也相同。
        Dictionary(
            defaults.map { id, defaultEnabled in
                let enabledKey = enabledKey(group: group, id: id)
                let placementKey = placementKey(group: group, id: id)
                let isEnabled = store.object(forKey: enabledKey) == nil
                    ? defaultEnabled
                    : store.bool(forKey: enabledKey)
                let placement = store.string(forKey: placementKey)
                    .flatMap(MenuPlacement.init(rawValue:)) ?? .submenu

                return (id, MenuItemSetting(isEnabled: isEnabled, placement: placement))
            },
            uniquingKeysWith: { first, _ in first }
        )
    }

    // MARK: - 广播（C-06）

    /// 启动 / syncRequest：立即补发完整状态（设置段 + 应用目录段）。
    ///
    /// 冷启动（Finder 右键拉起）时扩展可能刚请求过配置但主 App 还没运行，
    /// 所以这里两段都补发一次。不再发旧版整份配置：升级前就在运行的旧扩展
    /// 进程只认旧通知名，重启 Finder 后加载新扩展即恢复（验收清单写明）。
    private static func broadcastConfiguration() {
        pendingBroadcastTask?.cancel()
        pendingBroadcastTask = nil
        hasPendingSettings = false
        pendingCatalogData = nil

        postSettings()
        if let catalogData = store.data(forKey: applicationCatalogKey) {
            postApplicationCatalog(catalogData)
        }
    }

    private static func scheduleBroadcast(settingsChanged: Bool, catalogData: Data?) {
        if settingsChanged {
            hasPendingSettings = true
        }
        if let catalogData {
            pendingCatalogData = catalogData
        }

        pendingBroadcastTask?.cancel()
        pendingBroadcastTask = Task { @MainActor in
            try? await Task.sleep(for: broadcastDebounceDelay)
            guard !Task.isCancelled else { return }
            flushPendingBroadcast()
        }
    }

    private static func flushPendingBroadcast() {
        guard hasPendingSettings || pendingCatalogData != nil else { return }

        let shouldSendSettings = hasPendingSettings
        let catalogData = pendingCatalogData
        hasPendingSettings = false
        pendingCatalogData = nil
        pendingBroadcastTask = nil

        if shouldSendSettings {
            postSettings()
        }
        if let catalogData {
            postApplicationCatalog(catalogData)
        }
    }

    private static func postSettings() {
        let settings = settingsConfiguration
        guard let data = try? JSONEncoder().encode(settings) else {
            logger.error("Failed to encode menu settings")
            return
        }

        let encoded = data.base64EncodedString()
        logger.notice(
            "Broadcast menu settings: json=\(data.count, privacy: .public) bytes, base64=\(encoded.count, privacy: .public) chars"
        )
        DistributedNotificationCenter.default().post(
            name: MenuNotificationName.settings,
            object: encoded,
            userInfo: nil
        )
    }

    private static func postApplicationCatalog(_ data: Data) {
        let encoded = data.base64EncodedString()
        logger.notice(
            "Broadcast application catalog: json=\(data.count, privacy: .public) bytes, base64=\(encoded.count, privacy: .public) chars"
        )
        DistributedNotificationCenter.default().post(
            name: MenuNotificationName.applicationCatalog,
            object: encoded,
            userInfo: nil
        )
    }
}
