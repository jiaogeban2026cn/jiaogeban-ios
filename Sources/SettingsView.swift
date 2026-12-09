import SwiftUI

/// 三指长按 1.2 秒打开。平时完全看不见，出问题时能一眼看出卡在哪。
struct SettingsView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var draftBase = ""
    @State private var draftShare = ""

    var body: some View {
        NavigationView {
            Form {
                Section {
                    row("前台状态", model.locked ? "锁屏中" : "在用", model.locked ? .orange : .green)
                    row("电量", model.batteryText, .primary)
                    row("网络", model.networkText, .primary)
                    row("位置", model.locText, .secondary)
                } header: {
                    Text("我这台手机（原生读数）")
                }

                Section {
                    row("配对码", model.pairCode, .primary)
                    row("设备 ID", model.deviceID, .secondary)
                    row("上报次数", "\(model.reportCount)", .secondary)
                    row("最近一次", model.lastReportText, .secondary)
                } header: {
                    Text("配对与上报")
                } footer: {
                    Text("配对码是从网页里读的，和网页写的是同一行记录。在网页里改配对码，这里几秒后跟着变。")
                }

                Section {
                    if model.peers.isEmpty {
                        Text("还没有对方的数据").foregroundColor(.secondary)
                    } else {
                        ForEach(model.peers) { p in
                            HStack {
                                Text(p.id).font(.subheadline)
                                Spacer()
                                Text(p.text)
                                    .font(.subheadline)
                                    .foregroundColor(p.kind == "lock" ? .orange : .primary)
                            }
                        }
                    }
                } header: {
                    Text("TA 那边")
                }

                Section {
                    row("定位", model.locationAuthorized ? "已授权" : "未授权",
                        model.locationAuthorized ? .green : .red)
                    if !model.locationAuthorized {
                        Button("去开定位（选「始终允许」）") { model.askLocation() }
                    }
                    row("通知", model.notifyAuthorized ? "已开启" : "未开启",
                        model.notifyAuthorized ? .green : .secondary)
                    if !model.notifyAuthorized {
                        Button("去开通知") { model.askNotify() }
                    }
                    Button("刷新权限状态") { model.refreshPermissionState() }
                } header: {
                    Text("权限")
                } footer: {
                    if !model.locationAuthorized {
                        Text("定位没给「始终允许」，锁屏后 App 会被系统挂起，上报就断了。")
                    }
                }

                Section {
                    TextField("服务地址", text: $draftBase)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled(true)
                        .keyboardType(.URL)
                        .font(.system(.footnote, design: .monospaced))
                    TextField("sharecode", text: $draftShare)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled(true)
                        .font(.system(.footnote, design: .monospaced))
                    Button("保存并重新加载") {
                        model.saveEndpoint(base: draftBase, share: draftShare)
                        dismiss()
                    }
                    Button("恢复默认") {
                        model.saveEndpoint(base: "", share: "")
                        dismiss()
                    }
                } header: {
                    Text("服务地址")
                } footer: {
                    Text("换域名或换分享码时改这里，不用重新打包。")
                }

                Section {
                    Button("重新加载页面") {
                        model.reload()
                        dismiss()
                    }
                } footer: {
                    Text("版本 2.0.0 · 原生壳。免费签名 7 天到期，到期打不开就重新签一次。")
                }
            }
            .navigationTitle("诊断")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .onAppear {
                draftBase = model.baseURL
                draftShare = model.shareCode
                model.refreshPermissionState()
            }
        }
    }

    private func row(_ label: String, _ value: String, _ color: Color) -> some View {
        HStack(alignment: .top) {
            Text(label).font(.subheadline)
            Spacer(minLength: 12)
            Text(value)
                .font(.subheadline)
                .foregroundColor(color)
                .multilineTextAlignment(.trailing)
        }
    }
}
