import Foundation

/// D-09：授权判断的路径比较只保留一份规则。
///
/// 之前 `FolderAccessManager` 与 `ActionValidator` 各写了一次“前缀 + 大小写敏感”的判断，
/// 在 APFS 默认不区分大小写的卷上会误判，也没有处理符号链接。现在统一为：
/// 1. 先展开符号链接，再标准化 URL（消除 `/private`、`..`、结尾斜杠等差异）；
/// 2. 大小写规则跟随目标卷——区分大小写的卷按原样比较，其余按不区分大小写比较；
/// 3. 按路径组件逐段比较，`Desktop-old` 不会被当成 `Desktop` 的子路径。
nonisolated enum PathContainment {
    /// 用于比较的规范路径：展开符号链接后再标准化。
    static func canonicalPath(_ url: URL) -> String {
        canonicalURL(url).path
    }

    static func canonicalURL(_ url: URL) -> URL {
        url.resolvingSymlinksInPath().standardizedFileURL
    }

    /// `target` 等于 `folder` 或位于 `folder` 之内时返回 `true`。
    static func isInside(_ target: URL, folder: URL) -> Bool {
        Folder(folder).contains(canonicalURL(target).pathComponents)
    }

    /// 两个 URL 指向同一路径。用于“这个文件夹是否已经授权过”的去重。
    static func areEquivalent(_ lhs: URL, _ rhs: URL) -> Bool {
        let lhsURL = canonicalURL(lhs)
        let rhsURL = canonicalURL(rhs)
        return isPrefix(lhsURL, of: rhsURL) && isPrefix(rhsURL, of: lhsURL)
    }

    /// 在同一批匹配中复用目录的规范路径和卷规则。
    struct Folder {
        private let components: [String]
        private let isCaseSensitive: Bool
        let canonicalPathLength: Int

        init(_ url: URL) {
            let canonicalURL = PathContainment.canonicalURL(url)
            components = canonicalURL.pathComponents
            isCaseSensitive = PathContainment.isCaseSensitiveVolume(canonicalURL)
            canonicalPathLength = canonicalURL.path.count
        }

        func contains(_ targetComponents: [String]) -> Bool {
            PathContainment.isPrefix(components, of: targetComponents, caseSensitive: isCaseSensitive)
        }

        /// 根目录规则要求同一路径，不包含子目录；仍按双方各自的卷规则比较。
        func matches(_ canonicalTarget: URL, components targetComponents: [String]) -> Bool {
            guard components.count == targetComponents.count, contains(targetComponents) else {
                return false
            }
            return components == targetComponents || PathContainment.isPrefix(
                targetComponents, of: components, caseSensitive: PathContainment.isCaseSensitiveVolume(canonicalTarget)
            )
        }
    }

    /// 按原顺序列出未覆盖的目标；多选时每个目标只展开一次符号链接。
    static func uncoveredTargets(_ targets: [URL], folders: [URL]) -> [URL] {
        guard !targets.isEmpty, !folders.isEmpty else { return targets }
        let scopes = folders.map(Folder.init)
        return targets.filter { target in
            let targetComponents = canonicalURL(target).pathComponents
            return !scopes.contains { $0.contains(targetComponents) }
        }
    }

    /// 为每个目标选最具体的授权目录；任何目标未被覆盖就返回 nil。
    /// 保留书签原始 URL 和首次匹配的顺序，以便调用方按原方式开启安全作用域。
    static func mostSpecificFolders(for targets: [URL], in folders: [URL]) -> [URL]? {
        guard !targets.isEmpty else { return [] }
        guard !folders.isEmpty else { return nil }
        let candidates = folders.map { (url: $0, scope: Folder($0)) }
        var matches: [URL] = []
        for target in targets {
            let targetComponents = canonicalURL(target).pathComponents
            guard let match = candidates.lazy
                .filter({ $0.scope.contains(targetComponents) })
                .max(by: { $0.scope.canonicalPathLength < $1.scope.canonicalPathLength }) else {
                return nil
            }
            if !matches.contains(where: { $0 == match.url || areEquivalent($0, match.url) }) {
                matches.append(match.url)
            }
        }
        return matches
    }

    private static func isPrefix(_ base: URL, of candidate: URL) -> Bool {
        isPrefix(base.pathComponents, of: candidate.pathComponents, caseSensitive: isCaseSensitiveVolume(base))
    }

    private static func isPrefix(_ base: [String], of candidate: [String], caseSensitive: Bool) -> Bool {
        guard candidate.count >= base.count else { return false }
        return zip(base, candidate).allSatisfy { baseComponent, candidateComponent in
            caseSensitive
                ? baseComponent == candidateComponent
                : baseComponent.compare(candidateComponent, options: .caseInsensitive) == .orderedSame
        }
    }

    /// 目标卷是否区分大小写。取不到卷信息时按 macOS 默认（APFS 不区分大小写）处理。
    private static func isCaseSensitiveVolume(_ url: URL) -> Bool {
        if let values = try? url.resourceValues(forKeys: [.volumeSupportsCaseSensitiveNamesKey]),
           let isCaseSensitive = values.volumeSupportsCaseSensitiveNames {
            return isCaseSensitive
        }
        return false
    }
}
