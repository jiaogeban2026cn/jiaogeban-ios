import SwiftUI
import UIKit

/// 第一次打开时的三句话说明 + 两个必须给的权限。
/// 只出现一次，之后不再打扰。
struct GuideView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("恋爱小记")
                        .font(.system(size: 34, weight: .bold, design: .rounded))
                    Text("原生版：比网页多知道三件事")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
                .padding(.top, 44)

                VStack(alignment: .leading, spacing: 16) {
                    feature(icon: "lock.shield.fill", color: .orange,
                            title: "真的锁屏、真的解锁",
                            desc: "网页只能猜「你在不在页面上」，原生能拿到系统的锁屏事件，一秒不差。")
                    feature(icon: "battery.75", color: .green,
                            title: "真实电量与网络",
                            desc: "网页永远读不到电量，这里能直接把准确数字报给 TA。")
                    feature(icon: "location.fill", color: .blue,
                            title: "锁屏后还在报",
                            desc: "靠后台定位保活，熄屏以后心跳也不断。")
                }

                Divider().padding(.vertical, 2)

                VStack(alignment: .leading, spacing: 12) {
                    Text("两个权限，缺一不可")
                        .font(.headline)

                    permissionRow(
                        title: "定位",
                        detail: "必须选「始终允许」。选「使用期间」的话，一锁屏就会被系统停掉。",
                        granted: model.locationAuthorized,
                        action: { model.askLocation() }
                    )

                    permissionRow(
                        title: "通知",
                        detail: "TA 锁屏、解锁时给你弹一条。不给也能用，只是不提醒。",
                        granted: model.notifyAuthorized,
                        action: { model.askNotify() }
                    )
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("还有一件事")
                        .font(.footnote.weight(.semibold))
                        .foregroundColor(.secondary)
                    Text("手机必须设了锁屏密码。没密码的手机，系统根本不会发锁屏事件，这一条绕不过去。")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(.secondarySystemBackground), in:
                            RoundedRectangle(cornerRadius: 12, style: .continuous))

                Button {
                    model.askLocation()
                    model.askNotify()
                    model.guideDone()
                } label: {
                    Text("开始使用")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Color.accentColor, in:
                                    RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .foregroundColor(.white)
                }
                .padding(.top, 4)

                Text("配对码在网页里填，两台手机填同一个。三指长按屏幕 1.2 秒可以打开诊断页。")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .multilineTextAlignment(.center)
                    .padding(.bottom, 30)
            }
            .padding(.horizontal, 24)
        }
        .background(Color(.systemBackground))
        .interactiveDismissDisabled()
        .onAppear { model.refreshPermissionState() }
    }

    private func feature(icon: String, color: Color, title: String, desc: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .semibold))
                .foregroundColor(color)
                .frame(width: 34, height: 34)
                .background(color.opacity(0.12), in:
                            RoundedRectangle(cornerRadius: 9, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(desc)
                    .font(.footnote)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func permissionRow(title: String, detail: String, granted: Bool,
                               action: @escaping () -> Void) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 6)
            if granted {
                Label("已开", systemImage: "checkmark.circle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.green)
                    .labelStyle(.titleAndIcon)
            } else {
                Button("去开") { action() }
                    .font(.caption.weight(.semibold))
                    .buttonStyle(.bordered)
            }
        }
    }
}
