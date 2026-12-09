import Foundation

/// 对方（或自己）某一台设备的最新状态，服务端 /api/screen 返回的一条。
struct Peer: Identifiable {
    let id: String
    let state: String      // "on" 在用 / "off" 锁屏或后台
    let kind: String       // lock / unlock / beat / boot / app / charge / focus / auto
    let ts: Double

    /// 给人看的一句话
    var text: String {
        switch kind {
        case "lock": return "锁屏了"
        case "unlock": return "解锁了"
        case "beat", "boot": return state == "on" ? "手机在用" : "手机锁着"
        case "app": return "在用手机"
        case "charge": return "插上充电"
        case "focus": return "开了专注"
        default: return state == "on" ? "在用手机" : "锁屏/后台"
        }
    }
}

/// 直接打线上那个已经存在的 /api/screen 接口，不碰数据库、不需要登录。
/// 地址和 sharecode 都可以在 App 的设置页里改，改完立刻生效（不写死）。
enum Net {
    static var base: String {
        let v = UserDefaults.standard.string(forKey: "jgb.base") ?? ""
        return v.isEmpty ? "https://jiaogeban.app.workbuddy.host" : v
    }

    static var share: String {
        let v = UserDefaults.standard.string(forKey: "jgb.share") ?? ""
        return v.isEmpty ? "3JJIQUYPND" : v
    }

    private static func makeURL(_ items: [String: String]) -> URL? {
        var comp = URLComponents(string: base + "/api/screen")
        comp?.queryItems = items.map { URLQueryItem(name: $0.key, value: $0.value) }
        return comp?.url
    }

    /// 上报一次自己的状态
    static func report(code: String, device: String, state: String, kind: String,
                       completion: @escaping (Bool) -> Void) {
        guard let url = makeURL([
            "c": code, "d": device, "s": state, "k": kind, "sharecode": share
        ]) else { completion(false); return }

        var req = URLRequest(url: url)
        req.timeoutInterval = 12
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.setValue("no-cache", forHTTPHeaderField: "Cache-Control")

        URLSession.shared.dataTask(with: req) { _, resp, err in
            let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
            let ok = err == nil && status == 200
            DispatchQueue.main.async { completion(ok) }
        }.resume()
    }

    /// 拉这个配对码下所有设备的最新状态
    static func fetch(code: String, completion: @escaping ([Peer]) -> Void) {
        guard let url = makeURL(["c": code, "sharecode": share]) else {
            completion([])
            return
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 12
        req.cachePolicy = .reloadIgnoringLocalCacheData

        URLSession.shared.dataTask(with: req) { data, _, _ in
            var out: [Peer] = []
            if let data = data,
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let list = obj["list"] as? [[String: Any]] {
                for d in list {
                    let dev = (d["device"] as? String) ?? "?"
                    out.append(Peer(
                        id: dev,
                        state: (d["state"] as? String) ?? "",
                        kind: (d["kind"] as? String) ?? "",
                        ts: (d["ts"] as? NSNumber)?.doubleValue ?? 0
                    ))
                }
            }
            DispatchQueue.main.async { completion(out) }
        }.resume()
    }
}
