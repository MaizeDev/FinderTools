import Foundation

enum SidebarItem: String, CaseIterable, Identifiable {
    case editor
    case createFiles
    case openWith
    case permissions
    case general

    var id: String { rawValue }

    var title: String {
        switch self {
        case .editor: "菜单编辑器"
        case .createFiles: "新建文件"
        case .openWith: "打开方式"
        case .permissions: "扩展权限"
        case .general: "通用"
        }
    }

    var systemImage: String {
        switch self {
        case .editor: "list.bullet.indent"
        case .createFiles: "doc.badge.plus"
        case .openWith: "macwindow.on.rectangle"
        case .permissions: "checkmark.shield"
        case .general: "gearshape"
        }
    }

    var subtitle: String {
        switch self {
        case .editor: "排序、分组与隐藏"
        case .createFiles: "管理右键新建菜单"
        case .openWith: "选择常用打开应用"
        case .permissions: "检查扩展与文件夹权限"
        case .general: "窗口与 Dock 图标"
        }
    }
}
