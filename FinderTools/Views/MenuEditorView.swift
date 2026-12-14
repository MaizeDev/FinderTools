import SwiftUI

struct MenuEditorView: View {
    @Environment(ApplicationCatalog.self) private var catalog
    @State private var context = MenuLayout.Context.background
    @State private var layout = FinderMenuPreferences.layout
    @State private var configuration = FinderMenuPreferences.settingsConfiguration
    @State private var showHidden = false

    private var available: [String] {
        context == .background ? NewFileType.allCases.map(\.id) : catalog.applications.map(\.id)
    }

    private func name(_ id: String) -> String {
        switch id {
        case MenuLayout.groupID: return context.submenu
        case MenuLayout.terminalID: return "在终端中打开"
        case "other": return "选择其他软件…"
        default:
            if context == .background { return NewFileType.allCases.first { $0.id == id }?.menuTitle ?? id }
            return catalog.applications.first { $0.id == id }?.name ?? id
        }
    }

    private func setting(_ id: String) -> MenuItemSetting {
        context == .background ? configuration.newFileSetting(for: id) : configuration.applicationSetting(for: id)
    }

    var body: some View {
        let section = layout.resolve(context, available: available, setting: setting)
        let visible = Set(section.primary + section.submenu + [MenuLayout.groupID])
        let hidden = layout.order(context, available: available).filter { !visible.contains($0) }
        VStack(alignment: .leading, spacing: 14) {
            PageHeader(title: "菜单编辑器", subtitle: "拖动行来调整 FinderTools 菜单。访达自带项目的位置由系统决定。")
            HStack {
                Picker("右键位置", selection: $context) {
                    ForEach(MenuLayout.Context.allCases) { Text($0.title).tag($0) }
                }
                .labelsHidden().pickerStyle(.segmented).frame(maxWidth: 260)
                Spacer()
                Menu("预览") {
                    ForEach(section.primary, id: \.self) { id in
                        if id == MenuLayout.groupID {
                            Menu(context.submenu) {
                                ForEach(section.submenu, id: \.self) { Text(name($0)) }
                            }
                        } else { Text(name(id)) }
                    }
                }
                .fixedSize().disabled(section.primary.isEmpty)
                Button("重置顺序") {
                    layout[context] = []
                    FinderMenuPreferences.layout = layout
                }.disabled(layout[context].isEmpty)
            }
            List {
                Section("一级菜单") {
                    if section.primary.isEmpty { Text("没有启用任何项目").foregroundStyle(.secondary) }
                    rows(section.primary, placement: .primary)
                }
                if !section.submenu.isEmpty {
                    Section("二级菜单 · \(context.submenu)") {
                        rows(section.submenu, placement: .submenu)
                    }
                }
                if !hidden.isEmpty {
                    DisclosureGroup("已隐藏（\(hidden.count)）", isExpanded: $showHidden) {
                        ForEach(hidden, id: \.self) { id in
                            HStack {
                                Text(name(id)).lineLimit(1)
                                Spacer()
                                Button("显示") { enable(id, true) }.buttonStyle(.borderless)
                            }.padding(.vertical, 4)
                        }
                    }
                }
            }
            .listStyle(.inset).clipShape(.rect(cornerRadius: 10))
            .id(context)
            Text(context == .background ? "隐藏的项目可在列表底部恢复。" : "预览包含全部已启用的软件，访达中仅显示与所选项目匹配的软件。")
                .font(.callout).foregroundStyle(.secondary)
        }
        .padding(24)
        .onChange(of: context) { showHidden = false }
        .onChange(of: catalog.lastRefreshDate) { configuration = FinderMenuPreferences.settingsConfiguration }
    }

    private func rows(_ ids: [String], placement: MenuPlacement) -> some View {
        ForEach(Array(ids.enumerated()), id: \.element) { index, id in
            HStack(spacing: 10) {
                Image(systemName: "line.3.horizontal").foregroundStyle(.secondary)
                if id == MenuLayout.groupID {
                    Label(context.submenu, systemImage: "folder").fontWeight(.medium)
                    Spacer()
                    Text("子菜单").foregroundStyle(.secondary)
                } else {
                    Text(name(id)).lineLimit(1)
                    Spacer()
                    if id != MenuLayout.terminalID {
                        Button(placement == .primary ? "移入二级" : "移到一级") {
                            let key = FinderMenuPreferences.placementKey(group: context.group, id: id)
                            let next: MenuPlacement = placement == .primary ? .submenu : .primary
                            FinderMenuPreferences.store.set(next.rawValue, forKey: key)
                            reload()
                        }.buttonStyle(.borderless)
                    }
                    Button { enable(id, false) } label: { Image(systemName: "eye.slash") }
                        .buttonStyle(.borderless).help("隐藏\(name(id))").accessibilityLabel("隐藏\(name(id))")
                }
                MenuOrderButtons(name: name(id), index: index, count: ids.count) {
                    move(ids, from: $0, to: $1)
                }
            }
            .padding(.vertical, 6).contentShape(.rect)
        }
        .onMove { move(ids, from: $0, to: $1) }
    }

    private func move(_ ids: [String], from source: IndexSet, to destination: Int) {
        var reordered = ids
        reordered.move(fromOffsets: source, toOffset: destination)
        layout.replace(context, available: available, moving: ids, with: reordered)
        FinderMenuPreferences.layout = layout
    }

    private func enable(_ id: String, _ enabled: Bool) {
        if id == MenuLayout.terminalID {
            layout.terminalEnabled = enabled
            FinderMenuPreferences.layout = layout
        } else {
            FinderMenuPreferences.store.set(enabled, forKey: FinderMenuPreferences.enabledKey(group: context.group, id: id))
            reload()
        }
    }

    private func reload() {
        configuration = FinderMenuPreferences.settingsConfiguration
        FinderMenuPreferences.notifyExtension()
    }
}
