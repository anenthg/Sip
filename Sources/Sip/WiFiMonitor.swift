import CoreLocation
import CoreWLAN
import Foundation

/// Reads the current Wi-Fi SSID. Since macOS 14, CoreWLAN only returns the SSID
/// to apps that have Location Services permission, so this also owns that request.
@MainActor
final class WiFiMonitor: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published private(set) var ssid: String?
    @Published private(set) var wifiPoweredOn = false
    @Published private(set) var authorization: CLAuthorizationStatus

    private let locationManager = CLLocationManager()

    override init() {
        authorization = locationManager.authorizationStatus
        super.init()
        locationManager.delegate = self
        refresh()
    }

    var locationAuthorized: Bool {
        authorization == .authorizedAlways || authorization == .authorized
    }

    /// True when Wi-Fi is on and associated but macOS is hiding the name from us.
    var ssidHidden: Bool { wifiPoweredOn && ssid == nil && !locationAuthorized }

    func requestPermission() {
        locationManager.requestWhenInUseAuthorization()
    }

    func refresh() {
        let iface = CWWiFiClient.shared().interface()
        let power = iface?.powerOn() ?? false
        if power != wifiPoweredOn { wifiPoweredOn = power }
        let name = iface?.ssid()
        if name != ssid { ssid = name }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            self.authorization = status
            self.refresh()
        }
    }
}
