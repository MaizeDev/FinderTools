import AppKit
import os

/// `create` 动作：在目标文件夹里创建唯一命名的文件，并让 Finder 选中它。
///
/// Office 三种类型复制主 App Resources 里的空白模板，其余写初始文本。
@MainActor
enum FileCreator {
    private static let logger = Logger(subsystem: "com.wheat.FinderTools", category: "FinderActionHandler")

    static func create(in directoryURL: URL, fileExtension: String) throws {
        guard let fileType = NewFileType(fileExtension: fileExtension) else {
            throw FinderActionError.unsupportedFileType
        }

        let destinationURL: URL
        if fileType.usesBlankTemplate {
            // 空白模板随主 App 打包（FinderTools/Resources/blank.*），不再去扩展 bundle 里取。
            guard let templateURL = Bundle.main.url(
                forResource: "blank",
                withExtension: fileType.fileExtension
            ) else {
                throw FinderActionError.missingTemplate(fileType.fileExtension)
            }
            destinationURL = try createAtUniqueDestination(in: directoryURL, fileExtension: fileType.fileExtension) {
                try FileManager.default.copyItem(at: templateURL, to: $0)
            }
        } else {
            let contents = Data(fileType.initialText.utf8)
            destinationURL = try createAtUniqueDestination(in: directoryURL, fileExtension: fileType.fileExtension) {
                try contents.write(to: $0, options: .withoutOverwriting)
            }
        }

        logger.notice("Created a file")
        NSWorkspace.shared.activateFileViewerSelecting([destinationURL])
    }

    /// `write` 必须在目标已存在时失败，不能覆盖；仅遇到重名时尝试下一个名称。
    /// 直接尝试独占写入，避免预先检查后被抢占，也能跳过指向不存在文件的符号链接。
    nonisolated static func createAtUniqueDestination(
        in directoryURL: URL,
        fileExtension: String,
        write: (URL) throws -> Void
    ) throws -> URL {
        var index = 1

        while true {
            let suffix = index == 1 ? "" : " \(index)"
            let candidate = directoryURL.appendingPathComponent("未命名\(suffix).\(fileExtension)", isDirectory: false)
            do {
                try write(candidate)
                return candidate
            } catch let error as CocoaError where error.code == .fileWriteFileExists {
                index += 1
            }
        }
    }
}

private enum FinderActionError: LocalizedError {
    case unsupportedFileType
    case missingTemplate(String)

    var errorDescription: String? {
        switch self {
        case .unsupportedFileType:
            "不支持这种文件类型。"
        case .missingTemplate(let fileExtension):
            "找不到 .\(fileExtension) 空白模板。"
        }
    }
}
