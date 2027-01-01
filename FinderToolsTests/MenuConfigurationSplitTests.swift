import XCTest
@testable import FinderTools

private final class MenuSettingsMemoryPreferences: UserDefaults, @unchecked Sendable {
    var values: [String: Any] = [:]

    override func object(forKey key: String) -> Any? { values[key] }
    override func bool(forKey key: String) -> Bool { values[key] as? Bool ?? false }
    override func string(forKey key: String) -> String? { values[key] as? String }
    override func set(_ value: Any?, forKey key: String) { values[key] = value }
    override func set(_ value: Bool, forKey key: String) { values[key] = value }
}

final class MenuConfigurationSplitTests: XCTestCase {
    private let application = ApplicationMenuOption(
        preferenceID: "vscode",
        name: "Visual Studio Code",
        path: "/Applications/Visual Studio Code.app",
        fallbackSymbol: "chevron.left.forwardslash.chevron.right",
        supportedExtensions: ["swift"],
        opensDirectories: true,
        opensAnyFile: true
    )

    private let authorizedFolderPaths = ["/Users/example/Desktop", "/Users/example/Downloads"]

    private func fullConfiguration(authorizedFolderPaths: [String]? = nil) -> MenuConfiguration {
        MenuConfiguration(
            newFiles: ["text": MenuItemSetting(isEnabled: true, placement: .submenu)],
            applications: ["vscode": MenuItemSetting(isEnabled: false, placement: .primary)],
            applicationOptions: [application],
            authorizedFolderPaths: authorizedFolderPaths
        )
    }

    /// C-06：设置段编码后不得再带 applicationOptions（图标），否则负载没有变小。
    /// C-05：授权文件夹路径是设置段的一部分，必须跟着设置段一起发。
    func testSettingsSegmentOmitsApplicationCatalog() throws {
        let data = try JSONEncoder().encode(
            fullConfiguration(authorizedFolderPaths: authorizedFolderPaths).removingApplicationOptions()
        )
        let object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: data) as? [String: Any]
        )

        XCTAssertEqual(
            Set(object.keys),
            ["newFiles", "applications", "authorizedFolderPaths"]
        )

        let decoded = try JSONDecoder().decode(MenuConfiguration.self, from: data)
        XCTAssertNil(decoded.applicationOptions)
        XCTAssertEqual(decoded.newFiles["text"]?.isEnabled, true)
        XCTAssertEqual(decoded.applications["vscode"]?.placement, .primary)
        XCTAssertEqual(decoded.authorizedFolderPaths, authorizedFolderPaths)
    }

    /// C-06：旧版整份配置到达时，要能拆成设置段 + 应用目录段。
    func testLegacyFullConfigurationSplitsIntoBothSegments() throws {
        let data = try JSONEncoder().encode(fullConfiguration())
        let legacy = try JSONDecoder().decode(MenuConfiguration.self, from: data)

        let settings = legacy.removingApplicationOptions()
        XCTAssertNil(settings.applicationOptions)
        XCTAssertEqual(settings.applications["vscode"]?.isEnabled, false)
        // 旧版配置没有这个字段，保持 nil，扩展据此判断“还不知道授权文件夹”。
        XCTAssertNil(settings.authorizedFolderPaths)

        let options = try XCTUnwrap(legacy.applicationOptions)
        XCTAssertEqual(options.map(\.preferenceID), ["vscode"])
        XCTAssertEqual(options.first?.supportedExtensions, ["swift"])
    }

    /// C-06：两段合并后必须还原成 `MenuBuilder` 需要的整份配置。
    /// C-05：拆分/合并都不得丢掉授权文件夹路径。
    func testMergingSegmentsRestoresMenuBuilderConfiguration() throws {
        let legacy = try JSONDecoder().decode(
            MenuConfiguration.self,
            from: try JSONEncoder().encode(
                fullConfiguration(authorizedFolderPaths: authorizedFolderPaths)
            )
        )

        let merged = legacy.removingApplicationOptions()
            .merging(applicationOptions: legacy.applicationOptions)

        XCTAssertEqual(merged.newFiles["text"]?.isEnabled, true)
        XCTAssertEqual(merged.applications["vscode"]?.placement, .primary)
        XCTAssertEqual(merged.applicationOptions?.first?.preferenceID, "vscode")
        XCTAssertEqual(merged.applicationSetting(for: "vscode").isEnabled, false)
        XCTAssertEqual(merged.authorizedFolderPaths, authorizedFolderPaths)
    }

    /// C-06：扩展的 `menuSettings` 键里没有 applicationOptions，
    /// 旧的解码路径（整份配置）也必须能读这份 JSON。
    func testSettingsPayloadIsReadableByTheLegacyDecoder() throws {
        let settingsData = try JSONEncoder().encode(
            fullConfiguration().removingApplicationOptions()
        )

        let decoded = try JSONDecoder().decode(MenuConfiguration.self, from: settingsData)

        XCTAssertEqual(decoded.newFiles.count, 1)
        XCTAssertEqual(decoded.applications.count, 1)
        XCTAssertNil(decoded.applicationOptions)
    }

    func testSettingsEqualityIgnoresCatalogChanges() {
        let full = fullConfiguration(authorizedFolderPaths: authorizedFolderPaths)
        XCTAssertTrue(full.hasSameSettings(as: full.removingApplicationOptions()))
        XCTAssertTrue(full.hasSameSettings(as: full.merging(applicationOptions: [])))
    }

    func testSettingsEqualityIncludesBothMenuDictionariesAndLegacyAuthorizationField() {
        let original = fullConfiguration()
        let newFileChange = MenuConfiguration(
            newFiles: ["text": MenuItemSetting(isEnabled: false, placement: .submenu)],
            applications: original.applications,
            applicationOptions: nil
        )
        let placementChange = MenuConfiguration(
            newFiles: original.newFiles,
            applications: ["vscode": MenuItemSetting(isEnabled: false, placement: .submenu)],
            applicationOptions: nil
        )

        XCTAssertFalse(original.hasSameSettings(as: newFileChange))
        XCTAssertFalse(original.hasSameSettings(as: placementChange))
        XCTAssertFalse(original.hasSameSettings(as: fullConfiguration(authorizedFolderPaths: [])))
    }

    func testEmptyConfigurationDefaultsToOfficeTemplatesAndPlainText() {
        let types = NewFileType.allCases.filter {
            MenuConfiguration.defaults.newFileSetting(for: $0).isEnabled
        }

        XCTAssertEqual(types, [.text, .word, .excel, .powerPoint])
        XCTAssertTrue(types.allSatisfy {
            MenuConfiguration.defaults.newFileSetting(for: $0).placement == .submenu
        })
    }

    func testExplicitNewFileSettingsOverrideDefaultsAndKeepTheirPlacement() {
        let configuration = MenuConfiguration(
            newFiles: [
                "text": MenuItemSetting(isEnabled: false, placement: .submenu),
                "markdown": MenuItemSetting(isEnabled: true, placement: .primary)
            ],
            applications: [:],
            applicationOptions: nil
        )

        XCTAssertFalse(configuration.newFileSetting(for: .text).isEnabled)
        XCTAssertTrue(configuration.newFileSetting(for: .markdown).isEnabled)
        XCTAssertEqual(configuration.newFileSetting(for: .markdown).placement, .primary)
    }

    func testMissingApplicationSettingsKeepLegacyFallback() {
        let configuration = MenuConfiguration.defaults
        XCTAssertTrue(ApplicationMenuOption.defaults.allSatisfy {
            configuration.applicationSetting(for: $0.preferenceID).isEnabled
        })
        XCTAssertTrue(configuration.applicationSetting(for: "other").isEnabled)
        XCTAssertFalse(configuration.applicationSetting(for: "bundle.example").isEnabled)
        XCTAssertEqual(configuration.applicationSetting(for: "other").placement, .submenu)
    }

    @MainActor
    func testSyncKeepsDisabledFallbackWhenMissingFromHostCatalog() async throws {
        let store = MenuSettingsMemoryPreferences()
        store.set(false, forKey: "menu.application.vscode.enabled")
        store.set("primary", forKey: "menu.application.vscode.placement")
        let settings = FinderMenuPreferences.applicationSettingsForSync([], store: store)
        let configuration = MenuConfiguration(newFiles: [:], applications: settings, applicationOptions: nil)

        XCTAssertEqual(Set(settings.keys), Set(ApplicationMenuOption.defaults.map(\.preferenceID) + ["other"]))
        XCTAssertFalse(configuration.applicationSetting(for: application.id).isEnabled)
        let withCatalog = configuration.merging(applicationOptions: [application])
        XCTAssertEqual(
            withCatalog.applicationSetting(for: application.id),
            MenuItemSetting(isEnabled: false, placement: .primary)
        )
    }

    @MainActor
    func testSyncKeepsEnabledFallbackPlacementWhenMissingFromHostCatalog() async throws {
        let store = MenuSettingsMemoryPreferences()
        store.set(true, forKey: "menu.application.vscode.enabled")
        store.set("primary", forKey: "menu.application.vscode.placement")
        let settings = FinderMenuPreferences.applicationSettingsForSync([], store: store)
        let payload = try JSONEncoder().encode(
            MenuConfiguration(newFiles: [:], applications: settings, applicationOptions: nil)
        )
        let configuration = try JSONDecoder().decode(MenuConfiguration.self, from: payload)
        let expected = MenuItemSetting(isEnabled: true, placement: .primary)

        XCTAssertNil(configuration.applicationOptions)
        XCTAssertEqual(configuration.applicationSetting(for: application.id), expected)
        XCTAssertEqual(
            configuration.merging(applicationOptions: [application]).applicationSetting(for: application.id),
            expected
        )
    }

    func testCatalogEncodingUsesStableKeysWithoutReorderingApplications() throws {
        let catalog = [application, try XCTUnwrap(ApplicationMenuOption.defaults.first)]

        let data = try ApplicationMenuOption.encodeCatalog(catalog)
        let object = try JSONSerialization.jsonObject(with: data)
        let sortedData = try JSONSerialization.data(withJSONObject: object, options: .sortedKeys)
        XCTAssertEqual(data, sortedData)

        let decoded = try JSONDecoder().decode([ApplicationMenuOption].self, from: data)
        XCTAssertEqual(decoded.map(\.preferenceID), catalog.map(\.preferenceID))
        XCTAssertEqual(data, try ApplicationMenuOption.encodeCatalog(decoded))
    }

    func testUnchangedCatalogIsDecodedOnlyOnce() throws {
        var cache = FinderMenuPreferences.CatalogCache()
        let data = try ApplicationMenuOption.encodeCatalog([application])
        var decodeCount = 0
        func decode(_ data: Data) throws -> [ApplicationMenuOption] {
            decodeCount += 1
            return try JSONDecoder().decode([ApplicationMenuOption].self, from: data)
        }

        XCTAssertEqual(cache.read(data, decode: decode).map(\.preferenceID), [application.preferenceID])
        XCTAssertEqual(cache.read(data, decode: decode).map(\.preferenceID), [application.preferenceID])
        XCTAssertEqual(decodeCount, 1)
    }

    func testCatalogSnapshotMatchesDisplayedContentIndependentlyOfPreferenceReads() throws {
        func option(path: String = "/A.app", opensDirectories: Bool = false, icon: UInt8 = 1) -> ApplicationMenuOption {
            ApplicationMenuOption(
                preferenceID: "same", name: "A", path: path, fallbackSymbol: "doc",
                opensDirectories: opensDirectories, menuIconData: Data([icon])
            )
        }

        var preferences = FinderMenuPreferences.CatalogCache()
        _ = preferences.read(try ApplicationMenuOption.encodeCatalog([option()]))
        let displayed = preferences
        _ = preferences.read(try ApplicationMenuOption.encodeCatalog([option(icon: 2)]))

        XCTAssertTrue(displayed.matches(.init(discovered: [option()])))
        XCTAssertTrue(preferences.matches(.init(discovered: [option(icon: 2)])))
        XCTAssertFalse(displayed.matches(preferences))
        XCTAssertFalse(displayed.matches(.init(discovered: [option(path: "/B.app")])))
        XCTAssertFalse(displayed.matches(.init(discovered: [option(opensDirectories: true)])))
        XCTAssertFalse(displayed.matches(.init(discovered: [])))
    }

    func testCatalogCacheFollowsChangedBytesAndDoesNotReuseStaleApps() throws {
        let first = [application]
        let second = [try XCTUnwrap(ApplicationMenuOption.defaults.first)]
        let firstData = try ApplicationMenuOption.encodeCatalog(first)
        let secondData = try ApplicationMenuOption.encodeCatalog(second)

        var cache = FinderMenuPreferences.CatalogCache(discovered: first)
        XCTAssertEqual(cache.read(firstData) { _ in
            XCTFail("A catalog just written by this process does not need decoding")
            return []
        }.map(\.preferenceID), first.map(\.preferenceID))
        XCTAssertEqual(cache.read(secondData).map(\.preferenceID), second.map(\.preferenceID))
        XCTAssertTrue(cache.read(Data("not JSON".utf8)).isEmpty)
        XCTAssertEqual(cache.read(firstData).map(\.preferenceID), first.map(\.preferenceID))
        XCTAssertTrue(cache.read(nil).isEmpty)
    }

    // MARK: - C-05 向后兼容

    /// 升级前的主 App / 扩展发来的 JSON 没有 `authorizedFolderPaths` 键，必须能解码成 nil。
    func testLegacyJSONWithoutAuthorizedFolderPathsDecodesAsNil() throws {
        let legacyJSON = #"{"newFiles":{},"applications":{},"applicationOptions":null}"#
        let decoded = try JSONDecoder().decode(
            MenuConfiguration.self,
            from: Data(legacyJSON.utf8)
        )

        XCTAssertNil(decoded.authorizedFolderPaths)
    }

    /// 新版主 App 没有任何授权文件夹时仍然显式发送空数组（区别于旧数据的 nil）。
    ///
    /// 第 19 步起扩展不再用这个字段限制菜单出现范围，但字段仍随协议保留：
    /// 编码形态与旧版本一致，升级/回滚时才不会丢配置。
    func testEmptyAuthorizedFolderListIsEncodedExplicitly() throws {
        let data = try JSONEncoder().encode(fullConfiguration(authorizedFolderPaths: []))
        let object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: data) as? [String: Any]
        )

        XCTAssertEqual(object["authorizedFolderPaths"] as? [String], [])

        let decoded = try JSONDecoder().decode(MenuConfiguration.self, from: data)
        XCTAssertEqual(decoded.authorizedFolderPaths, [])
    }
}
