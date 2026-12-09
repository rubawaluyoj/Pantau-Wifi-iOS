import SwiftUI

struct DeviceScanView: View {
    @StateObject private var scanner = DeviceScanner()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Memindai perangkat yang terhubung ke WiFi yang sama. Menganggap subnet /24 (umum untuk jaringan rumah/kantor kecil). iOS tidak memberi akses MAC address perangkat lain, jadi tidak ada info vendor di sini.")
                .font(.caption).foregroundColor(.secondary)

            Button(scanner.running ? "Memindai..." : "Mulai Pindai") {
                scanner.startScan()
            }
            .buttonStyle(.borderedProminent)
            .disabled(scanner.running)

            if !scanner.progress.isEmpty {
                Text(scanner.progress).font(.footnote)
            }

            List(scanner.devices) { device in
                NavigationLink(destination: DeviceDetailView(ip: device.ip, name: device.name, store: scanner.store)) {
                    VStack(alignment: .leading) {
                        Text(device.ip).bold()
                        Text(device.name).font(.subheadline).foregroundColor(.secondary)
                    }
                }
            }
            .listStyle(.plain)
        }
        .padding()
        .navigationTitle("Pindai Jaringan")
    }
}
