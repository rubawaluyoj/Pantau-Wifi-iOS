import SwiftUI

struct DeviceDetailView: View {
    let ip: String
    let name: String
    let store: DeviceStore

    private var fmt: DateFormatter {
        let f = DateFormatter()
        f.dateFormat = "dd MMM yyyy HH:mm"
        f.locale = Locale(identifier: "id_ID")
        return f
    }

    var body: some View {
        let entry = store.get(ip)
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text("IP: \(ip)")
                Text("Nama: \(name)")
                if let entry = entry {
                    Text("Pertama terdeteksi: \(fmt.string(from: Date(timeIntervalSince1970: entry.firstSeen)))")
                    Text("Status saat pindai terakhir: \(entry.online ? "Online" : "Offline")")
                    Text("Riwayat online/offline (per sesi pindai):").bold().padding(.top, 8)
                    ForEach(entry.history.reversed(), id: \.0) { (time, status) in
                        Text("\(fmt.string(from: Date(timeIntervalSince1970: time))) — \(status == "online" ? "Online" : "Offline")")
                            .font(.system(.body, design: .monospaced))
                    }
                } else {
                    Text("Belum ada riwayat tersimpan untuk perangkat ini.")
                }
            }
            .padding()
        }
        .navigationTitle("Detail Perangkat")
    }
}
