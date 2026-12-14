import Foundation

enum SidebarItem: String, CaseIterable, Identifiable {
    case editor
    case custom
    case createFiles
    case openWith
    case systemMenus
    case permissions
    case general

    var id: String { rawValue }

    var title: String {
        switch self {
        case .editor: "菜单编辑器"
        case .custom: "自定菜单"
        case .createFiles: "新建文件"
        case .openWith: "打开方式"
        case .systemMenus: "系统菜单"
        case .permissions: "扩展权限"
        case .general: "通用"
        }
    }

    var systemImage: String {
        switch self {
        case .editor: "list.bullet.indent"
        case .custom: "cursorarrow.click.2"
        case .createFiles: "doc.badge.plus"
        case .openWith: "macwindow.on.rectangle"
        case .systemMenus: "slider.horizontal.3"
        case .permissions: "checkmark.shield"
        case .general: "gearshape"
        }
    }

    var subtitle: String {
        switch self {
        case .editor: "排序、分组与隐藏"
        case .custom: "高级模式与常用操作"
        case .createFiles: "管理右键新建菜单"
        case .openWith: "选择常用打开应用"
        case .systemMenus: "服务、快速操作与标签"
        case .permissions: "检查扩展与文件夹权限"
        case .general: "窗口与 Dock 图标"
        }
    }
}
