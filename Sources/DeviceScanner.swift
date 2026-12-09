import Foundation
import Network

struct ScannedDevice: Identifiable {
    let id: String   // alamat IP
    let ip: String
    var name: String
}

/// Memindai perangkat yang aktif di WiFi yang SEDANG DIPAKAI HP INI saja.
/// Tidak bisa dan tidak dimaksudkan untuk melihat perangkat di jaringan lain atau lokasinya.
final class DeviceScanner: ObservableObject {
    @Published var devices: [ScannedDevice] = []
    @Published var progress = ""
    @Published var running = false

    let store = DeviceStore()
    private var browsers: [NWBrowser] = []

    private func localBaseIP() -> String? {
        var ifaddrPtr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddrPtr) == 0, let first = ifaddrPtr else { return nil }
        defer { freeifaddrs(ifaddrPtr) }
        for ptr in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let iface = ptr.pointee
            guard iface.ifa_addr.pointee.sa_family == UInt8(AF_INET), String(cString: iface.ifa_name) == "en0" else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            getnameinfo(iface.ifa_addr, socklen_t(iface.ifa_addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST)
            let ip = String(cString: host)
            return ip.split(separator: ".").dropLast().joined(separator: ".")
        }
        return nil
    }

    private let mdnsTypes = ["_device-info._tcp", "_airplay._tcp", "_googlecast._tcp", "_raop._tcp", "_http._tcp", "_ipp._tcp", "_workstation._tcp"]

    private func scanMdns(duration: TimeInterval, completion: @escaping ([String: String]) -> Void) {
        var found: [String: String] = [:]
        let lock = NSLock()
        browsers = mdnsTypes.map { type in
            let browser = NWBrowser(for: .bonjour(type: type, domain: nil), using: .tcp)
            browser.browseResultsChangedHandler = { results, _ in
                for result in results {
                    guard case let .service(name, _, _, _) = result.endpoint else { continue }
                    let connection = NWConnection(to: result.endpoint, using: .tcp)
                    connection.stateUpdateHandler = { state in
                        if case .ready = state, let host = connection.currentPath?.remoteEndpoint {
                            if case let .hostPort(h, _) = host {
                                lock.lock(); found["\(h)"] = name; lock.unlock()
                            }
                        }
                    }
                    connection.start(queue: .global())
                    DispatchQueue.global().asyncAfter(deadline: .now() + 0.6) { connection.cancel() }
                }
            }
            browser.start(queue: .global())
            return browser
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + duration) {
            self.browsers.forEach { $0.cancel() }
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.5) { completion(found) }
        }
    }

    private func reverseDns(_ ip: String) -> String? {
        var hints = addrinfo(ai_flags: AI_NUMERICHOST, ai_family: AF_INET, ai_socktype: SOCK_STREAM, ai_protocol: 0, ai_addrlen: 0, ai_canonname: nil, ai_addr: nil, ai_next: nil)
        var result: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(ip, nil, &hints, &result) == 0, let res = result else { return nil }
        defer { freeaddrinfo(result) }
        var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        guard getnameinfo(res.pointee.ai_addr, res.pointee.ai_addrlen, &host, socklen_t(host.count), nil, 0, 0) == 0 else { return nil }
        let name = String(cString: host)
        return name != ip ? name : nil
    }

    private func httpTitle(_ ip: String) -> String? {
        guard let sock = try? TCPQuick.connect(ip: ip, port: 80, timeoutMs: 250) else { return nil }
        defer { close(sock) }
        let request = "GET / HTTP/1.0\r\nHost: \(ip)\r\n\r\n"
        _ = request.withCString { send(sock, $0, strlen($0), 0) }
        var buf = [UInt8](repeating: 0, count: 4096)
        let n = recv(sock, &buf, buf.count, 0)
        guard n > 0, let text = String(bytes: buf[0..<n], encoding: .utf8) else { return nil }
        guard let range = text.range(of: "<title>", options: .caseInsensitive),
              let end = text.range(of: "</title>", options: .caseInsensitive) else { return nil }
        let title = text[range.upperBound..<end.lowerBound].trimmingCharacters(in: .whitespacesAndNewlines)
        return title.isEmpty ? nil : title
    }

    private func isUp(_ ip: String) -> Bool {
        if Ping.host(ip, timeout: 0.3).ok { return true }
        for port: UInt16 in [80, 443, 445, 22, 8080] {
            if (try? TCPQuick.connect(ip: ip, port: port, timeoutMs: 120)) != nil { return true }
        }
        return false
    }

    func startScan() {
        guard let base = localBaseIP() else {
            progress = "Tidak terhubung ke WiFi."
            return
        }
        running = true
        devices = []
        progress = "Mencari nama perangkat (mDNS)..."
        scanMdns(duration: 3.0) { mdnsNames in
            self.runPingSweep(base: base, mdnsNames: mdnsNames)
        }
    }

    private func runPingSweep(base: String, mdnsNames: [String: String]) {
        let group = DispatchGroup()
        let queue = DispatchQueue(label: "scan", attributes: .concurrent)
        var seen = Set<String>()
        let lock = NSLock()
        var doneCount = 0

        DispatchQueue.main.async { self.progress = "Memindai 0/254..." }

        for host in 1...254 {
            group.enter()
            queue.async {
                let ip = "\(base).\(host)"
                if self.isUp(ip) {
                    let name = mdnsNames[ip] ?? self.reverseDns(ip) ?? self.httpTitle(ip) ?? "(nama tidak diketahui)"
                    self.store.recordSeen(ip: ip, now: Date().timeIntervalSince1970)
                    lock.lock(); seen.insert(ip); lock.unlock()
                    DispatchQueue.main.async { self.devices.append(ScannedDevice(id: ip, ip: ip, name: name)) }
                }
                lock.lock(); doneCount += 1; let n = doneCount; lock.unlock()
                DispatchQueue.main.async { self.progress = "Memindai \(n)/254..." }
                group.leave()
            }
        }

        group.notify(queue: .main) {
            self.store.recordMissing(seenIps: seen, now: Date().timeIntervalSince1970)
            self.running = false
            self.progress = "Selesai. Ditemukan \(self.devices.count) perangkat aktif. Ketuk salah satu untuk detail riwayatnya."
        }
    }
}

/// Soket TCP sederhana dengan timeout singkat, dipakai untuk cek port terbuka dan ambil judul halaman web.
enum TCPQuick {
    enum Err: Error { case failed }
    static func connect(ip: String, port: UInt16, timeoutMs: Int32) throws -> Int32 {
        let sock = socket(AF_INET, SOCK_STREAM, 0)
        guard sock >= 0 else { throw Err.failed }
        var tv = timeval(tv_sec: 0, tv_usec: timeoutMs * 1000)
        setsockopt(sock, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(sock, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        addr.sin_addr.s_addr = inet_addr(ip)
        let result = withUnsafePointer(to: &addr) { p -> Int32 in
            p.withMemoryRebound(to: sockaddr.self, capacity: 1) { sp in
                Foundation.connect(sock, sp, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard result == 0 else { close(sock); throw Err.failed }
        return sock
    }
}
