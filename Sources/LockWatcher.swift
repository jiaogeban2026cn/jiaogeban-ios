import UIKit

/// 真·锁屏监听。
///
/// 网页永远拿不到这个信号，原生可以：
/// 手机设了密码后，锁屏那一刻系统会把「受保护的数据」加密不可读，
/// 解锁后再放开。系统为此发两条通知，就是这里挂的两个：
///   protectedDataWillBecomeUnavailable  → 锁屏
///   protectedDataDidBecomeAvailable     → 解锁
///
/// 注意：**必须设了锁屏密码**这两条才会来（没密码的手机没有受保护数据这回事）。
/// 免费签名安装的 App 用不了更底层的 SpringBoard 通知，所以密码是硬前提。
final class LockWatcher {
    static let shared = LockWatcher()

    private(set) var locked = false
    var onChange: ((Bool) -> Void)?

    private var started = false
    private var bgTask: UIBackgroundTaskIdentifier = .invalid

    func start() {
        guard !started else { return }
        started = true

        let nc = NotificationCenter.default
        nc.addObserver(forName: UIApplication.protectedDataWillBecomeUnavailableNotification,
                       object: nil, queue: .main) { [weak self] _ in
            self?.set(true)
        }
        nc.addObserver(forName: UIApplication.protectedDataDidBecomeAvailableNotification,
                       object: nil, queue: .main) { [weak self] _ in
            self?.set(false)
        }
    }

    private func set(_ value: Bool) {
        guard value != locked else { return }
        locked = value
        // 锁屏/解锁这一下系统随时可能把 App 挂起，抢几秒钟把上报发出去
        beginGrace()
        onChange?(value)
    }

    private func beginGrace() {
        endGrace()
        bgTask = UIApplication.shared.beginBackgroundTask(withName: "jgb-lock-report") { [weak self] in
            self?.endGrace()
        }
    }

    func endGrace() {
        guard bgTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(bgTask)
        bgTask = .invalid
    }
}
