import Foundation
import UserNotifications

/// 本地通知：对方锁屏/解锁时直接弹一条。
/// 免费签名不能用远程推送（APNs 需要付费账号的 capability），本地通知完全够用——
/// App 在后台靠着定位保活还活着，拉到对方状态就自己弹。
enum Notify {
    static func ask(completion: ((Bool) -> Void)? = nil) {
        UNUserNotificationCenter.current()
            .requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
                DispatchQueue.main.async { completion?(granted) }
            }
    }

    static func fire(title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default

        let req = UNNotificationRequest(identifier: UUID().uuidString,
                                        content: content,
                                        trigger: nil)
        UNUserNotificationCenter.current().add(req, withCompletionHandler: nil)
    }
}
