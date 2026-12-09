import SwiftUI
import UIKit

/// 整个 App 只有这一个页面：网页铺满全屏，原生只在背后干活。
struct RootView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        ZStack(alignment: .top) {
            WebShell()
                .ignoresSafeArea()

            if model.webLoading {
                VStack(spacing: 12) {
                    ProgressView()
                    Text("正在打开…")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(.systemBackground))
                .transition(.opacity)
            }

            if !model.webError.isEmpty {
                errorBar
                    .padding(.horizontal, 14)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: model.webLoading)
        .animation(.easeInOut(duration: 0.2), value: model.webError)
        .sheet(isPresented: $model.showSettings) {
            SettingsView().environmentObject(model)
        }
        .fullScreenCover(isPresented: $model.needGuide) {
            GuideView().environmentObject(model)
        }
        .onAppear {
            model.boot()
            model.refreshPermissionState()
        }
    }

    private var errorBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "wifi.exclamationmark")
                .foregroundColor(.orange)
            Text(model.webError)
                .font(.footnote)
                .foregroundColor(.primary)
            Spacer(minLength: 4)
            Button("重试") {
                model.reload()
            }
            .font(.footnote.weight(.semibold))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color.orange.opacity(0.35), lineWidth: 1)
        )
    }
}
