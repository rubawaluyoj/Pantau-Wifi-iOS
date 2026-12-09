import Foundation

/// Ping ICMP tanpa perlu akses root/entitlement khusus (iOS/BSD mengizinkan
/// soket ICMP SOCK_DGRAM biasa untuk aplikasi, sama seperti aplikasi "SimplePing" Apple).
enum Ping {
    struct Result { let ok: Bool; let ms: Double }

    static func host(_ host: String, timeout: TimeInterval = 1.0) -> Result {
        guard let he = gethostbyname2(host, AF_INET), he.pointee.h_addr_list[0] != nil else {
            return Result(ok: false, ms: 0)
        }
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        memcpy(&addr.sin_addr, he.pointee.h_addr_list[0]!, Int(he.pointee.h_length))

        let sock = socket(AF_INET, SOCK_DGRAM, IPPROTO_ICMP)
        guard sock >= 0 else { return Result(ok: false, ms: 0) }
        defer { close(sock) }

        var tv = timeval(tv_sec: Int(timeout), tv_usec: 0)
        setsockopt(sock, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))

        let identifier = UInt16(ProcessInfo.processInfo.processIdentifier & 0xFFFF)
        var packet = [UInt8](repeating: 0, count: 8)
        packet[0] = 8 // ICMP Echo Request
        packet[4] = UInt8(identifier >> 8)
        packet[5] = UInt8(identifier & 0xFF)
        packet[7] = 1
        let sum = checksum(packet)
        packet[2] = UInt8(sum >> 8)
        packet[3] = UInt8(sum & 0xFF)

        let start = Date()
        let sent = withUnsafePointer(to: &addr) { p -> Int in
            p.withMemoryRebound(to: sockaddr.self, capacity: 1) { sp in
                sendto(sock, packet, packet.count, 0, sp, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard sent > 0 else { return Result(ok: false, ms: 0) }

        var buffer = [UInt8](repeating: 0, count: 128)
        let received = recv(sock, &buffer, buffer.count, 0)
        return Result(ok: received > 0, ms: Date().timeIntervalSince(start) * 1000)
    }

    private static func checksum(_ data: [UInt8]) -> UInt16 {
        var sum: UInt32 = 0
        var i = 0
        while i < data.count - 1 {
            sum += UInt32(data[i]) << 8 | UInt32(data[i + 1])
            i += 2
        }
        if i < data.count { sum += UInt32(data[i]) << 8 }
        while sum >> 16 != 0 { sum = (sum & 0xFFFF) + (sum >> 16) }
        return ~UInt16(sum & 0xFFFF)
    }
}
