import SwiftUI

struct ContentView: View {
    @StateObject private var net = NetworkInfo()
    @State private var pingResult = ""
    @State private var pinging = false

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(net.connected ? "Terhubung ke WiFi" : "Tidak terhubung ke WiFi")
                        .font(.title2).bold()
                    Group {
                        Text("Nama (SSID): \(net.ssid)")
                        Text("Alamat IP: \(net.ipAddress)")
                    }
                    .font(.body)

                    Button(pinging ? "Menguji..." : "Tes Ping (8.8.8.8)") {
                        pinging = true
                        pingResult = ""
                        DispatchQueue.global().async {
                            let r = Ping.host("8.8.8.8", timeout: 2)
                            DispatchQueue.main.async {
                                pingResult = r.ok ? String(format: "Berhasil, %.0f ms", r.ms) : "Gagal / tidak ada respons"
                                pinging = false
                            }
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(pinging)

                    if !pingResult.isEmpty {
                        Text(pingResult).font(.system(.body, design: .monospaced))
                    }

                    NavigationLink("Pindai Perangkat di Jaringan") {
                        DeviceScanView()
                    }
                    .buttonStyle(.bordered)
                    .padding(.top, 8)
                }
                .padding()
            }
            .navigationTitle("Pantau WiFi")
            .onAppear { net.refresh() }
        }
    }
}
