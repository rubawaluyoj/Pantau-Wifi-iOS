import Foundation

/// Menyimpan riwayat perangkat yang pernah terlihat, dicatat tiap kali pengguna
/// menekan "Mulai Pindai". iOS tidak memberi akses ke MAC address perangkat lain,
/// jadi identitas perangkat di sini memakai alamat IP (kurang stabil dibanding MAC
/// karena IP bisa berpindah lewat DHCP).
final class DeviceStore {
    struct Entry: Codable {
        var firstSeen: Double
        var lastSeen: Double
        var online: Bool
        var history: [(Double, String)]

        enum CodingKeys: String, CodingKey { case firstSeen, lastSeen, online, history }
        init(firstSeen: Double, lastSeen: Double, online: Bool, history: [(Double, String)]) {
            self.firstSeen = firstSeen; self.lastSeen = lastSeen; self.online = online; self.history = history
        }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            firstSeen = try c.decode(Double.self, forKey: .firstSeen)
            lastSeen = try c.decode(Double.self, forKey: .lastSeen)
            online = try c.decode(Bool.self, forKey: .online)
            let pairs = try c.decode([[Double]].self, forKey: .history)
            history = pairs.map { ($0[0], $0[1] == 1 ? "online" : "offline") }
        }
        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(firstSeen, forKey: .firstSeen)
            try c.encode(lastSeen, forKey: .lastSeen)
            try c.encode(online, forKey: .online)
            try c.encode(history.map { [$0.0, $0.1 == "online" ? 1 : 0] }, forKey: .history)
        }
    }

    private let defaults = UserDefaults.standard
    private let key = "device_history"
    private let lock = NSLock()

    private func load() -> [String: Entry] {
        guard let data = defaults.data(forKey: key),
              let decoded = try? JSONDecoder().decode([String: Entry].self, from: data) else { return [:] }
        return decoded
    }

    private func save(_ dict: [String: Entry]) {
        if let data = try? JSONEncoder().encode(dict) { defaults.set(data, forKey: key) }
    }

    func recordSeen(ip: String, now: Double) {
        lock.lock(); defer { lock.unlock() }
        var all = load()
        var entry = all[ip] ?? Entry(firstSeen: now, lastSeen: now, online: false, history: [])
        entry.lastSeen = now
        if !entry.online { entry.history.append((now, "online")) }
        entry.online = true
        if entry.history.count > 20 { entry.history.removeFirst(entry.history.count - 20) }
        all[ip] = entry
        save(all)
    }

    func recordMissing(seenIps: Set<String>, now: Double) {
        lock.lock(); defer { lock.unlock() }
        var all = load()
        for (ip, var entry) in all where !seenIps.contains(ip) {
            if entry.online {
                entry.history.append((now, "offline"))
                entry.online = false
                if entry.history.count > 20 { entry.history.removeFirst(entry.history.count - 20) }
                all[ip] = entry
            }
        }
        save(all)
    }

    func get(_ ip: String) -> Entry? { load()[ip] }
}
