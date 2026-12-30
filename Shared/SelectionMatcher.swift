import Foundation
import UniformTypeIdentifiers

/// 一个选中项的文件系统元数据（C-03）。
///
/// 扩展在真实运行时用 `SelectionItem.make(for:)` 读取；单元测试可以直接构造，
/// 因此 `SelectionMatcher` 保持纯逻辑、不依赖 AppKit。
nonisolated struct SelectionItem: Sendable {
    let url: URL
    let isDirectory: Bool
    let isPackage: Bool
    let contentTypeIdentifier: String?

    /// 通过 `resourceValues` 询问文件系统，不用 `URL.hasDirectoryPath`：
    /// 后者只看 URL 本身是否带目录标记，Finder 传来的 URL 不一定带。
    static func make(for url: URL) -> SelectionItem {
        let values = try? url.resourceValues(
            forKeys: [.isDirectoryKey, .isPackageKey, .contentTypeKey]
        )
        return SelectionItem(
            url: url,
            isDirectory: values?.isDirectory ?? false,
            isPackage: values?.isPackage ?? false,
            contentTypeIdentifier: values?.contentType?.identifier
        )
    }

    var filenameExtension: String { url.pathExtension.lowercased() }

    var contentType: UTType? {
        contentTypeIdentifier.flatMap { UTType($0) }
    }
}

/// 根据选中项和菜单快照决定应显示哪些 App（C-02 / C-03 / C-04）。
///
/// 纯逻辑，不依赖 AppKit（D-02；单元测试见 `FinderToolsTests/SelectionMatcherTests.swift`）。
nonisolated struct SelectionMatcher: Sendable {
    let allApplications: [ApplicationMenuOption]
    let applicationsByExtension: [String: [ApplicationMenuOption]]
    let directoryApplications: [ApplicationMenuOption]

    /// 扩展的运行入口：没有启用的 App 或交集已为空时，不再读取选区元数据。
    func applications(
        for selectedURLs: [URL],
        readItem: (URL) -> SelectionItem = SelectionItem.make(for:)
    ) -> [ApplicationMenuOption] {
        matchingApplications(for: selectedURLs, resolveItem: readItem)
    }

    func applications(for items: [SelectionItem]) -> [ApplicationMenuOption] {
        matchingApplications(for: items) { $0 }
    }

    /// 多选取交集：只有支持所有选中项的 App 才显示。
    private func matchingApplications<Item>(
        for items: [Item],
        resolveItem: (Item) -> SelectionItem
    ) -> [ApplicationMenuOption] {
        guard !allApplications.isEmpty else { return [] }

        var matchingIDs: Set<String>?
        // 同一选区内，普通目录、无扩展名文件和每种非空快照各只需求交一次。
        // 先读取元数据再分类，包和按内容类型兜底的文件仍逐项匹配。
        var matchedDirectory = false
        var matchedExtensionlessFile = false
        var matchedExtensions = Set<String>()
        for item in items {
            let selection = resolveItem(item)
            let candidates: [ApplicationMenuOption]
            if selection.isDirectory && selection.isPackage {
                candidates = packageApplications(for: selection)
            } else if selection.isDirectory {
                if matchedDirectory { continue }
                matchedDirectory = true
                candidates = directoryApplications
            } else {
                let fileExtension = selection.filenameExtension
                if fileExtension.isEmpty {
                    // 无扩展名的文件（Makefile、Dockerfile 等）只给编辑器类 App。
                    if matchedExtensionlessFile { continue }
                    matchedExtensionlessFile = true
                    candidates = allApplications.filter(\.opensAnyFile)
                } else if let snapshot = applicationsByExtension[fileExtension], !snapshot.isEmpty {
                    if items.count > 1, !matchedExtensions.insert(fileExtension).inserted { continue }
                    candidates = snapshot
                } else {
                    candidates = fallbackApplications(for: selection)
                }
            }

            let itemIDs = Set(candidates.map(\.preferenceID))
            matchingIDs = matchingIDs.map { $0.intersection(itemIDs) } ?? itemIDs
            if matchingIDs?.isEmpty == true { return [] }
        }

        guard let matchingIDs else { return [] }
        return allApplications.filter { matchingIDs.contains($0.preferenceID) }
    }

    // MARK: - 单个选中项

    /// 快照里没有这个扩展名时的兜底：符合声明 UTType 的 App，加上能打开任意文件的编辑器。
    private func fallbackApplications(for item: SelectionItem) -> [ApplicationMenuOption] {
        applications(matching: item.contentType, includingAnyFile: true)
    }

    /// 包（`.app`、`.rtfd`、`.xcodeproj` 等）单独处理（C-03）：
    /// 优先显示声明了该包类型的 App；否则交给能打开文件夹的 App（终端、编辑器、IDE）。
    private func packageApplications(for item: SelectionItem) -> [ApplicationMenuOption] {
        let conforming = applications(matching: item.contentType, includingAnyFile: false)
        if !conforming.isEmpty { return conforming }
        if !directoryApplications.isEmpty { return directoryApplications }
        return allApplications.filter(\.isBundleOpener)
    }

    /// 选中项的类型只解析一次，再与各个 App 声明的类型比较。
    private func applications(
        matching contentType: UTType?,
        includingAnyFile: Bool
    ) -> [ApplicationMenuOption] {
        guard let contentType else {
            return includingAnyFile ? allApplications.filter(\.opensAnyFile) : []
        }
        return allApplications.filter { application in
            if includingAnyFile && application.opensAnyFile { return true }
            return application.supportedTypeIdentifiers.contains { identifier in
                if identifier == contentType.identifier { return true }
                guard let declaredType = UTType(identifier) else { return false }
                return contentType.conforms(to: declaredType)
            }
        }
    }
}
