import AppKit
import SwiftUI

struct CustomMenuView: View {
    @AppStorage(MenuConfiguration.customMenuKey) private var enabled = false
    @State private var scope = MenuScope.file
    @State private var layout = CustomLayout.load(.file)
    @State private var reset = false
    private let automatic = AutomaticMenuController.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                PageHeader(title: "自定菜单", subtitle: "在访达右键中选择“\(MenuConfiguration.customMenuTitle)”打开独立菜单。")
                Spacer()
                Toggle("启用自定菜单", isOn: $enabled).toggleStyle(.switch).labelsHidden()
                    .accessibilityLabel("启用自定菜单")
            }
            if enabled {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Toggle("自动弹出（实验）", isOn: Binding(get: { automatic.enabled }, set: { on in
                            if on { automatic.start() } else { automatic.stop() }
                        })).toggleStyle(.switch).controlSize(.small)
                        Spacer()
                        if automatic.enabled {
                            Button("辅助功能设置…") {
                                if let link = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                                    NSWorkspace.shared.open(link)
                                }
                            }.controlSize(.small)
                        }
                    }
                    Text(automatic.message).font(.callout).foregroundStyle(.secondary)
                    Text("仅本次运行。助手需要辅助功能权限，只监听访达右键。按住 Option 可跳过。")
                        .font(.caption).foregroundStyle(.secondary)
                }.padding(10).background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 9))
            }
            HStack {
                Picker("右键位置", selection: $scope) {
                    ForEach(MenuScope.allCases) { Text($0.title).tag($0) }
                }.labelsHidden().pickerStyle(.segmented).frame(maxWidth: 290)
                Spacer()
                Menu("预览") {
                    ForEach(layout.visible(scope)) { action in
                        if action == .separator { Divider() } else { Label(action.title, systemImage: action.symbol) }
                    }
                }.fixedSize()
                Button("试用…") { tryMenu() }
                    .help("选择测试项目并打开可执行操作的菜单，无需启用访达扩展。")
                Button("重置…") { reset = true }
            }
            let actions = layout.rows(scope)
            List {
                ForEach(Array(actions.enumerated()), id: \.element) { index, action in
                    HStack(spacing: 10) {
                        Image(systemName: "line.3.horizontal").foregroundStyle(.secondary)
                        Image(systemName: action.symbol).frame(width: 20).foregroundStyle(.tint)
                        Text(action.title)
                        Spacer()
                        MenuOrderButtons(name: action.title, index: index, count: actions.count, move: move)
                        Toggle(action.title, isOn: visibility(action)).toggleStyle(.switch).labelsHidden()
                            .disabled(action != .separator && layout.visible(scope) == [action])
                    }.padding(.vertical, 4).contentShape(.rect)
                }.onMove(perform: move)
            }.listStyle(.inset).clipShape(.rect(cornerRadius: 10)).id(scope)
            Text("拖动排序，关闭开关隐藏操作。多选时不显示重新命名和制作副本。文件操作沿用文件夹授权。")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(24)
        .onChange(of: enabled) {
            if !enabled { automatic.stop() }
            FinderMenuPreferences.notifyExtension()
        }
        .onChange(of: scope) { layout = CustomLayout.load(scope) }
        .alert("重置“\(scope.title)”的顺序和可见性？", isPresented: $reset) {
            Button("取消", role: .cancel) {}
            Button("重置", role: .destructive) { layout = CustomLayout(); layout.save(scope) }
        }
    }

    private func move(_ offsets: IndexSet, _ destination: Int) {
        var rows = layout.rows(scope)
        rows.move(fromOffsets: offsets, toOffset: destination)
        layout.order = rows.map(\.rawValue)
        layout.save(scope)
    }

    private func tryMenu() {
        let panel = NSOpenPanel()
        panel.title = "试用“\(scope.title)”菜单"
        panel.message = (scope == .background ? "选择要模拟右键空白处的文件夹。" : "")
            + "菜单操作会作用于所选项目。建议使用测试副本，按 Esc 可关闭菜单。"
        panel.canChooseFiles = scope == .file
        panel.canChooseDirectories = scope != .file
        panel.allowsMultipleSelection = scope == .file
        panel.canCreateDirectories = false
        panel.prompt = "打开菜单"
        guard panel.runModal() == .OK else { return }
        guard let selection = CustomSelection(scope: scope, urls: panel.urls) else {
            ActionAlerts.showError("无法试用菜单", message: "请选择不超过 \(MenuConfiguration.maximumMenuItems) 个本地项目。")
            return
        }
        CustomMenuPresenter.shared.present(selection)
    }

    private func visibility(_ action: CustomAction) -> Binding<Bool> {
        Binding { !layout.hidden.contains(action.rawValue) } set: { value in
            if value { layout.hidden.remove(action.rawValue) } else { layout.hidden.insert(action.rawValue) }
            layout.save(scope)
        }
    }
}
