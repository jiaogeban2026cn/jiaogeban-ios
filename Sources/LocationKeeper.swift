import Foundation
import CoreLocation

/// 后台保活：开着「始终允许」的定位更新，系统就不会把 App 挂起，
/// 锁屏以后 didUpdateLocations 还在来，顺便把「我还在」报上去。
/// 代价是状态栏会有一个定位箭头，耗电比不开高一些 —— 这是原生拿真锁屏事件的必然代价。
final class LocationKeeper: NSObject, CLLocationManagerDelegate {
    static let shared = LocationKeeper()

    private let manager = CLLocationManager()
    private(set) var started = false
    private(set) var authorized = false
    var onLoc: ((CLLocation) -> Void)?
    var onAuth: ((Bool) -> Void)?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        // 5 米有点密，城市里会一直抖；30 米对「在不在一起」完全够
        manager.distanceFilter = 30
        manager.pausesLocationUpdatesAutomatically = false
        manager.showsBackgroundLocationIndicator = true
        manager.allowsBackgroundLocationUpdates = true
    }

    func start() {
        started = true
        // 已经有授权就别再弹窗（弹多了 iOS 会直接不理）
        if manager.authorizationStatus == .notDetermined {
            manager.requestAlwaysAuthorization()
        }
        if manager.authorizationStatus == .authorizedAlways
            || manager.authorizationStatus == .authorizedWhenInUse {
            authorized = true
            manager.startUpdatingLocation()
        }
    }

    func requestPermission() {
        if manager.authorizationStatus == .notDetermined {
            manager.requestAlwaysAuthorization()
        } else if manager.authorizationStatus == .authorizedWhenInUse {
            // 已经是「使用期间」，再请求一次会把系统引导到「始终允许」
            manager.requestAlwaysAuthorization()
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let ok = (manager.authorizationStatus == .authorizedAlways
                  || manager.authorizationStatus == .authorizedWhenInUse)
        authorized = ok
        onAuth?(ok)
        if ok {
            manager.startUpdatingLocation()
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        // 精度差到 500 米以上的点直接扔，否则地图上会跳舞
        if loc.horizontalAccuracy < 0 || loc.horizontalAccuracy > 500 { return }
        onLoc?(loc)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // 拿不到点就算了，不打扰界面
    }
}
