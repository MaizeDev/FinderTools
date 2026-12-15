import AppKit
import FinderSync
import SwiftUI

struct SystemMenusView: View {
    @State private var failedToOpen = false

    var body: some View {
        PageContainer {
            VStack(alignment: .leading, spacing: 20) {
                PageHeader(title: "系统菜单", subtitle: "在 macOS 中精简访达的右键菜单。这里的更改在退出 FinderTools 后仍然有效。")
                SettingsCard {
                    SettingsRow {
                        guide("快速操作与访达扩展", "bolt", "在“登录项与扩展”中查看访达扩展。也可以右键点文件，在“快速操作”中选择“自定”。关闭 FinderTools 扩展也会隐藏标准菜单。")
                    } trailing: {
                        Button("管理扩展…") { FIFinderSyncController.showExtensionManagementInterface() }
                    }
                    Divider()
                    SettingsRow {
                        guide("服务", "keyboard", "在“键盘”中打开“键盘快捷键” → “服务”，取消勾选不常用的操作。这也会影响其他 App 的服务菜单。")
                    } trailing: {
                        Button("键盘设置…") {
                            let link = URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension")
                            if link.map({ NSWorkspace.shared.open($0) }) != true {
                                failedToOpen = true
                            }
                        }
                    }
                    Divider()
                    SettingsRow {
                        guide("常用标签", "tag", "前往访达后按 ⌘, 打开设置，选择“标签”。将标签拖出底部的个人收藏区域，或拖动调整顺序。无需删除标签。")
                    } trailing: {
                        Button("前往访达") {
                            failedToOpen = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first?.activate() != true
                        }
                    }
                }
                InfoCard(icon: "info.circle", text: "访达没有提供逐项编辑“显示简介”“制作替身”等内建命令的公开接口。以上按钮只打开对应入口，具体选项由你在系统中更改。")
            }
        }
        .alert("无法打开设置入口", isPresented: $failedToOpen) {
            Button("好", role: .cancel) {}
        } message: { Text("请按照页面说明手动前往系统设置或访达。") }
    }

    private func guide(_ title: String, _ icon: String, _ instructions: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: icon).font(.headline)
            Text(instructions).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}
