import Foundation
import SystemConfiguration.CaptiveNetwork
import NetworkExtension
import CoreLocation

/// Membaca status WiFi: SSID (butuh izin Lokasi karena pembatasan iOS, bukan karena
/// aplikasi ini memakai lokasi untuk hal lain), serta alamat IP dan gateway lokal.
final class NetworkInfo: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published var connected = false
    @Published var ssid = "-"
    @Published var ipAddress = "-"

    private let locationManager = CLLocationManager()

    override init() {
        super.init()
        locationManager.delegate = self
    }

    func refresh() {
        ipAddress = wifiIPAddress() ?? "-"
        connected = ipAddress != "-"
        if locationManager.authorizationStatus == .notDetermined {
            locationManager.requestWhenInUseAuthorization()
        } else {
            fetchSSID()
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        fetchSSID()
    }

    private func fetchSSID() {
        if #available(iOS 14.0, *) {
            NEHotspotNetwork.fetchCurrent { [weak self] network in
                DispatchQueue.main.async {
                    self?.ssid = network?.ssid ?? self?.legacySSID() ?? "Tidak terbaca (periksa izin Lokasi di Pengaturan)"
                }
            }
        } else {
            ssid = legacySSID() ?? "Tidak terbaca"
        }
    }

    private func legacySSID() -> String? {
        guard let interfaces = CNCopySupportedInterfaces() as? [String] else { return nil }
        for ifName in interfaces {
            if let info = CNCopyCurrentNetworkInfo(ifName as CFString) as? [String: AnyObject] {
                return info[kCNNetworkInfoKeySSID as String] as? String
            }
        }
        return nil
    }

    private func wifiIPAddress() -> String? {
        var address: String?
        var ifaddrPtr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddrPtr) == 0, let first = ifaddrPtr else { return nil }
        defer { freeifaddrs(ifaddrPtr) }
        for ptr in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let iface = ptr.pointee
            guard iface.ifa_addr.pointee.sa_family == UInt8(AF_INET) else { continue }
            let name = String(cString: iface.ifa_name)
            if name == "en0" {
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                getnameinfo(iface.ifa_addr, socklen_t(iface.ifa_addr.pointee.sa_len),
                            &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST)
                address = String(cString: host)
            }
        }
        return address
    }
}
