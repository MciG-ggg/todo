import SwiftUI

/// The settings, as a page of the desktop app: what the board looks like, what the menu bar shows,
/// and where the app keeps its state.
struct SettingsView: View {
    @ObservedObject var state: AppState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                section("菜单栏") {
                    LabeledContent {
                        Picker("数字口径", selection: Binding(
                            get: { state.countMode },
                            set: { state.setCountMode($0) }
                        )) {
                            ForEach(CountMode.allCases) { mode in
                                Text(mode.title).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 160)
                    } label: {
                        Text("数字口径")
                    }

                    LabeledContent {
                        Toggle("显示桌面贴片", isOn: Binding(
                            get: { state.showDesktopPanel },
                            set: { state.showDesktopPanel = $0 }
                        ))
                    } label: {
                        Text("显示桌面贴片")
                    }

                    LabeledContent {
                        Picker("贴片层级", selection: Binding(
                            get: { state.panelLevel },
                            set: { state.setPanelLevel($0) }
                        )) {
                            Text("桌面层").tag(DesktopPanelController.Level.desktop)
                            Text("悬浮层").tag(DesktopPanelController.Level.floating)
                        }
                        .frame(width: 160)
                    } label: {
                        Text("贴片层级")
                    }
                    Text("桌面层在普通窗口下面，悬浮层在窗口上面。贴片所在的屏幕一进全屏，贴片就先让开。")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }

                section("启动") {
                    LabeledContent {
                        Toggle("登录时启动", isOn: Binding(
                            get: { state.launchAtLogin },
                            set: { state.setLaunchAtLogin($0) }
                        ))
                    } label: {
                        Text("登录时启动")
                    }
                    if let error = state.loginError {
                        Text(error)
                            .font(.system(size: 11))
                            .foregroundStyle(.red)
                    }
                }

                section("连接") {
                    LabeledContent {
                        Text(TodoCredentials.boardURL().absoluteString)
                            .font(.system(size: 12).monospaced())
                            .textSelection(.enabled)
                    } label: {
                        Text("看板地址")
                    }
                    LabeledContent {
                        Text(TodoCredentials.password() == nil ? "没有密码" : "已配置")
                            .font(.system(size: 12))
                            .foregroundStyle(TodoCredentials.password() == nil ? Color.secondary : Color.green)
                    } label: {
                        Text("看板密码")
                    }
                    Text("密码写在 ~/.config/todo/password；从访达启动时读不到 shell 的环境变量。")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }

                section("看板") {
                    Button {
                        state.openBoard()
                    } label: {
                        Label("在浏览器里打开看板", systemImage: "safari")
                    }
                    .buttonStyle(.bordered)
                }
            }
            .padding(.horizontal, 34)
            .padding(.vertical, 28)
            .frame(maxWidth: 720, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(size: 15, weight: .semibold))
            VStack(alignment: .leading, spacing: 8) {
                content()
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .controlBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
            )
        }
    }
}
