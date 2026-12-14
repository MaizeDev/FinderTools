import SwiftUI

struct ContentView: View {
    @State private var selection: SidebarItem?

    init(selection: SidebarItem = .editor) {
        _selection = State(initialValue: selection)
    }

    var body: some View {
        VStack(spacing: 0) {
            LaunchAtLoginHintBar(onOpenSettings: { selection = .general })
            // Use a native divider without a second navigation toolbar over the editor.
            HSplitView {
                SidebarView(selection: $selection)
                    .frame(minWidth: 210, idealWidth: 240, maxWidth: 300)
                detailView
                    .frame(minWidth: 500, maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(minWidth: 760, minHeight: 500)
        }
    }

    @ViewBuilder
    private var detailView: some View {
        switch selection ?? .editor {
        case .editor:
            MenuEditorView()
        case .custom:
            CustomMenuView()
        case .createFiles:
            CreateFilesView()
        case .openWith:
            OpenWithView()
        case .systemMenus:
            SystemMenusView()
        case .permissions:
            PermissionView()
        case .general:
            SettingsView()
        }
    }
}

#Preview("新建文件") {
    ContentView(selection: .createFiles)
        .frame(width: 900, height: 620)
}

#Preview("打开方式") {
    ContentView(selection: .openWith)
        .frame(width: 900, height: 620)
        .environment(ApplicationCatalog.shared)
}

#Preview("扩展权限") {
    ContentView(selection: .permissions)
        .frame(width: 900, height: 620)
}
