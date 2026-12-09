import Foundation
import UIKit
import CoreLocation
import Network
import WebKit
import UserNotifications

/// 壳的中枢。
///
/// 分工是这样的：
///   · 网页（WKWebView）负责一切界面和业务：菜谱、识图、聊天、相册、搜索
///   · 原生只负责网页永远拿不到的四样东西：真锁屏事件、真实电量、真实网络类型、锁屏后仍在跑的定位
///   · 两边通过 `window.__jgbNative` 这一个对象对接，网页读它，不读就完全不受影响
///
/// 配对码和设备 ID 不自己造，而是从网页的 localStorage 里读同一份，
/// 这样原生上报和网页上报写的是同一行记录，不会在对方那里冒出两个「你」。
final class AppModel: ObservableObject {
    // 界面用
    @Published var locked = false
    @Published var peers: [Peer] = []
    @Published var reportCount = 0
    @Published var lastReportText = "还没上报"
    @Published var locText = "还没拿到位置"
    @Published var batteryText = "—"
    @Published var networkText = "—"
    @Published var webError = ""
    @Published var webLoading = true
    @Published var needGuide = false
    @Published var showSettings = false
    @Published var baseURL = ""
    @Published var shareCode = ""
    @Published var locationAuthorized = false
    @Published var notifyAuthorized = false
    @Published var pairText = "还没配对"

    // 内部
    private weak var web: WKWebView?
    private var timer: Timer?
    private var lastReportAt: Date = .distantPast
    private var lastPeerState: [String: String] = [:]
    private var lastLoc: CLLocation?
    private var batteryLevel: Int?
    private var charging = false
    private var network = ""
    private var booted = false
    private var webReady = false
    private var lastInjectAt: Date = .distantPast

    private var code = ""
    private var device = ""
    private let pathMonitor = NWPathMonitor()
    private let monitorQueue = DispatchQueue(label: "jgb.net")

    private let kCode = "jgb.code"
    private let kDevice = "jgb.device"
    private let kGuide = "jgb.guide.done"
    private let kBase = "jgb.base"
    private let kShare = "jgb.share"

    init() {
        code = UserDefaults.standard.string(forKey: kCode) ?? ""
        var d = UserDefaults.standard.string(forKey: kDevice) ?? ""
        if d.isEmpty {
            d = "iphone-" + String(UUID().uuidString.prefix(4)).lowercased()
            UserDefaults.standard.set(d, forKey: kDevice)
        }
        device = d
        needGuide = !UserDefaults.standard.bool(forKey: kGuide)
        baseURL = Net.base
        shareCode = Net.share
    }

    // MARK: - 启动

    func boot() {
        guard !booted else { return }
        booted = true

        UIDevice.current.isBatteryMonitoringEnabled = true
        readBattery()
        NotificationCenter.default.addObserver(
            forName: UIDevice.batteryLevelDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.readBattery() }
        NotificationCenter.default.addObserver(
            forName: UIDevice.batteryStateDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.readBattery() }

        startNetworkMonitor()

        // 真·锁屏/解锁 → 立刻上报，抢在系统挂起之前
        LockWatcher.shared.onChange = { [weak self] v in
            guard let self = self else { return }
            self.locked = v
            self.inject(force: true)
            self.report(kind: v ? "lock" : "unlock")
        }
        LockWatcher.shared.start()

        // 定位：既用来算距离，也用来保活
        LocationKeeper.shared.onLoc = { [weak self] loc in
            guard let self = self else { return }
            self.lastLoc = loc
            self.locText = String(format: "%.5f, %.5f  精度 %.0f 米",
                                  loc.coordinate.latitude,
                                  loc.coordinate.longitude,
                                  max(loc.horizontalAccuracy, 0))
            self.inject()
            // 后台定时器不一定跑得动，靠定位回调顺手续命
            if Date().timeIntervalSince(self.lastReportAt) > 10 {
                self.report(kind: "beat")
            }
        }
        LocationKeeper.shared.onAuth = { [weak self] ok in
            self?.locationAuthorized = ok
        }
        LocationKeeper.shared.start()
        locationAuthorized = LocationKeeper.shared.authorized

        Notify.ask { [weak self] granted in
            self?.notifyAuthorized = granted
        }

        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            self.syncFromWeb()
            self.inject()
            self.report(kind: "beat")
            self.pull()
        }
    }

    func guideDone() {
        UserDefaults.standard.set(true, forKey: kGuide)
        needGuide = false
    }

    /// 网页加载完成：把配对信息读过来，再把原生能力接上去
    func attach(web wv: WKWebView) {
        web = wv
    }

    func loadHome(in wv: WKWebView) {
        guard let url = URL(string: homeURL) else { return }
        var req = URLRequest(url: url)
        req.cachePolicy = .reloadRevalidatingCacheData
        req.timeoutInterval = 25
        wv.load(req)
    }

    func reload() {
        webError = ""
        webLoading = true
        guard let wv = web else { return }
        loadHome(in: wv)
    }

    var homeURL: String {
        let base = Net.base.hasSuffix("/") ? String(Net.base.dropLast()) : Net.base
        let sc = Net.share.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? Net.share
        return base + "/?sharecode=" + sc
    }

    func webDidLoad(_: WKWebView) {
        webReady = true
        webLoading = false
        webError = ""
        syncFromWeb()
        inject(force: true)
        // 网页刚起来时业务脚本可能还没跑完，200ms 后再补一次
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            self?.syncFromWeb()
            self?.inject(force: true)
        }
        report(kind: "boot")
        pull()
    }

    func webFailed(_ error: Error) {
        webLoading = false
        let ns = error as NSError
        // 取消不算错（比如用户快速切页）
        if ns.code == NSURLErrorCancelled { return }
        webError = "页面没加载出来，检查一下网络"
    }

    // MARK: - 与网页对接

    /// 从网页的 localStorage 里读配对码和设备 ID —— 保证两边写的是同一行记录
    private func syncFromWeb() {
        guard let wv = web, webReady else { return }
        let js = """
        (function(){
          try {
            var raw = localStorage.getItem('dongximerge.state.v1');
            if (!raw) return '';
            var st = JSON.parse(raw);
            var p = st.pair || {};
            var me = st.me || {};
            return [p.code || '', p.device || '', me.name || ''].join('|');
          } catch (e) { return ''; }
        })()
        """
        wv.evaluateJavaScript(js) { [weak self] result, _ in
            guard let self = self, let str = result as? String, !str.isEmpty else { return }
            let parts = str.components(separatedBy: "|")
            guard parts.count >= 2 else { return }
            var changed = false
            if !parts[0].isEmpty, parts[0] != self.code {
                self.code = parts[0]
                UserDefaults.standard.set(self.code, forKey: self.kCode)
                changed = true
            }
            if !parts[1].isEmpty, parts[1] != self.device {
                self.device = parts[1]
                UserDefaults.standard.set(self.device, forKey: self.kDevice)
                changed = true
            }
            if changed || self.pairText != (self.code.isEmpty ? "还没配对" : "已配对") {
                self.pairText = self.code.isEmpty ? "还没配对" : "已配对"
            }
        }
    }

    /// 把原生的真实状态写进网页的 `window.__jgbNative`
    func inject(force: Bool = false) {
        guard let wv = web, webReady else { return }
        if !force, Date().timeIntervalSince(lastInjectAt) < 2 { return }
        lastInjectAt = Date()

        let loc: String
        if let l = lastLoc {
            loc = String(format: "{\"lat\":%.7f,\"lng\":%.7f,\"acc\":%.0f,\"ts\":%.0f}",
                         l.coordinate.latitude, l.coordinate.longitude,
                         max(l.horizontalAccuracy, 0),
                         l.timestamp.timeIntervalSince1970 * 1000)
        } else {
            loc = "null"
        }
        let b = batteryLevel.map { "\($0)" } ?? "null"
        let net = network.replacingOccurrences(of: "'", with: "")
        let js = """
        (function(){
          var n = window.__jgbNative;
          if (!n) {
            n = window.__jgbNative = { shell: true, version: '2.0.0' };
          }
          n.ready = true;
          n.shell = true;
          n.version = '2.0.0';
          n.locked = \(locked);
          n.screen = \(locked ? "'off'" : "'on'");
          n.battery = \(b);
          n.charging = \(charging);
          n.network = '\(net)';
          n.loc = \(loc);
          n.at = Date.now();
        })();
        """
        wv.evaluateJavaScript(js, completionHandler: nil)
    }

    // MARK: - 上报

    func report(kind: String) {
        let c = code.trimmingCharacters(in: .whitespaces)
        guard !c.isEmpty else {
            lastReportText = "还没配对"
            return
        }
        let state = locked ? "off" : "on"
        Net.report(code: c, device: device, state: state, kind: kind) { [weak self] ok in
            guard let self = self else { return }
            if ok {
                self.reportCount += 1
                self.lastReportAt = Date()
                let f = DateFormatter()
                f.dateFormat = "HH:mm:ss"
                self.lastReportText = "\(f.string(from: Date()))  \(kind)  \(state)"
                LockWatcher.shared.endGrace()
            } else {
                self.lastReportText = "上报失败，检查网络"
            }
        }
    }

    func pull() {
        let c = code.trimmingCharacters(in: .whitespaces)
        guard !c.isEmpty else { return }
        Net.fetch(code: c) { [weak self] list in
            guard let self = self else { return }
            self.peers = list.filter { $0.id != self.device }
            self.checkPeerChange(list)
        }
    }

    private func checkPeerChange(_ list: [Peer]) {
        for p in list where p.id != device {
            let now = p.state + "|" + p.kind
            let before = lastPeerState[p.id]
            lastPeerState[p.id] = now
            guard let before = before, before != now else { continue }
            if p.kind == "lock" {
                Notify.fire(title: "TA 锁屏了", body: "手机刚刚锁上了")
            } else if p.kind == "unlock" {
                Notify.fire(title: "TA 解锁了", body: "手机刚刚亮起来")
            }
        }
    }

    // MARK: - 设备信息

    private func readBattery() {
        let lv = UIDevice.current.batteryLevel
        batteryLevel = lv < 0 ? nil : Int((lv * 100).rounded())
        let st = UIDevice.current.batteryState
        charging = (st == .charging || st == .full)
        batteryText = batteryLevel.map { "\($0)%" + (charging ? " 充电中" : "") } ?? "未知"
    }

    private func startNetworkMonitor() {
        pathMonitor.pathUpdateHandler = { [weak self] path in
            var t = ""
            if path.status != .satisfied {
                t = "offline"
            } else if path.usesInterfaceType(.wifi) {
                t = "wifi"
            } else if path.usesInterfaceType(.cellular) {
                t = "4g"
            } else if path.usesInterfaceType(.wiredEthernet) {
                t = "wifi"
            } else {
                t = "other"
            }
            DispatchQueue.main.async {
                guard let self = self else { return }
                if self.network != t {
                    self.network = t
                    self.networkText = t == "offline" ? "没网" : (t == "wifi" ? "Wi-Fi" : (t == "4g" ? "蜂窝" : "其他"))
                    self.inject(force: true)
                }
            }
        }
        pathMonitor.start(queue: monitorQueue)
    }

    // MARK: - 权限

    func askLocation() {
        LocationKeeper.shared.requestPermission()
    }

    func askNotify() {
        Notify.ask { [weak self] granted in
            self?.notifyAuthorized = granted
        }
    }

    func refreshPermissionState() {
        locationAuthorized = LocationKeeper.shared.authorized
        UNUserNotificationCenter.current().getNotificationSettings { s in
            let ok = s.authorizationStatus == .authorized || s.authorizationStatus == .provisional
            DispatchQueue.main.async { self.notifyAuthorized = ok }
        }
    }

    // MARK: - 设置

    func saveEndpoint(base: String, share: String) {
        let b = base.trimmingCharacters(in: .whitespacesAndNewlines)
        let s = share.trimmingCharacters(in: .whitespacesAndNewlines)
        UserDefaults.standard.set(b, forKey: kBase)
        UserDefaults.standard.set(s, forKey: kShare)
        baseURL = Net.base
        shareCode = Net.share
        reload()
    }

    var deviceID: String { device }
    var pairCode: String { code.isEmpty ? "（网页里还没配对）" : code }
}
