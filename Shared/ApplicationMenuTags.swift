/// Finder 菜单可能在配置更新前已经打开。不要让旧菜单项的数字 tag 指向另一个 App。
/// 保留仍启用的路径的 tag，移除失效的映射；进程生命周期内不重新分配旧 tag。
nonisolated struct ApplicationMenuTags {
    private var nextTag = 0
    private var tagsByPath: [String: Int] = [:]
    private var pathsByTag: [Int: String] = [:]

    mutating func update(paths: [String]) {
        var updatedTags: [String: Int] = [:]
        var updatedPaths: [Int: String] = [:]
        for path in paths where updatedTags[path] == nil {
            let tag: Int
            if let existingTag = tagsByPath[path] {
                tag = existingTag
            } else {
                tag = nextTag
                nextTag += 1
            }
            updatedTags[path] = tag
            updatedPaths[tag] = path
        }
        tagsByPath = updatedTags
        pathsByTag = updatedPaths
    }

    func tag(forPath path: String) -> Int? { tagsByPath[path] }
    func path(forTag tag: Int) -> String? { pathsByTag[tag] }
}
