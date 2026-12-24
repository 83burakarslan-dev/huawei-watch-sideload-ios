import SwiftUI
import UIKit

// Original HelloFeature plus an opt-in, one-shot shortcut notification test.
// No vehicle actions, tokens, arbitrary URLs or background shortcut execution.
@MainActor
final class HelloFeature: WatchFeature, ObservableObject {
    private weak var host: WatchFeatureHost?
    private let testPackage = "com.burakarslan.teslagt4"
    private var armedUntil: Date?
    @Published private(set) var status = "Test kapali."

    var watchPackages: [String] { [] }

    func attach(to host: WatchFeatureHost) {
        self.host = host
    }

    func connectionLost() {
        armedUntil = nil
        status = "Baglanti kesildi. Test kapali."
    }

    func arm() {
        guard host?.isPaired == true, UIApplication.shared.applicationState == .active else {
            status = "Once saati baglayin."
            return
        }
        armedUntil = Date().addingTimeInterval(60)
        status = "60 saniye icinde saatten Kestirme Test'e basin."
    }

    func disarm() {
        armedUntil = nil
        status = "Test kapali."
    }

    func sections() -> AnyView {
        AnyView(GT4TestSection(feature: self))
    }

    func handle(_ message: [String: Any], from package: String) async -> Bool {
        if message["t"] as? String == "hello", let bridge = host?.bridge(for: package) {
            let time = Date().formatted(date: .omitted, time: .shortened)
            bridge.send(["t": "hello", "s": L("Hello from the iPhone 👋 \(time)", "iPhone'dan selam 👋 \(time)")])
            host?.log(.info, "⌚ \(package): hello")
            return true
        }

        guard package == testPackage,
              let type = message["t"] as? String,
              type == "gt4_ping" || type == "gt4_test",
              let id = message["id"] as? String, !id.isEmpty, id.utf8.count <= 64,
              let bridge = host?.bridge(for: package) else { return false }

        if type == "gt4_ping" {
            bridge.send(["t": "gt4_ack", "id": id, "s": "iPhone yanit verdi"])
            host?.log(.info, "GT4: ping received")
            return true
        }

        guard UIApplication.shared.applicationState == .active,
              host?.isPaired == true,
              let deadline = armedUntil, Date() < deadline else {
            armedUntil = nil
            status = "Test reddedildi. iPhone acik olmali ve test etkinlestirilmeli."
            bridge.send(["t": "gt4_ack", "id": id, "s": "iPhone'da testi ac"])
            host?.log(.info, "GT4: test not armed or app not active")
            return true
        }

        // Consume permission before opening an app; duplicate packets cannot run it again.
        armedUntil = nil
        status = "Saatten istek alindi."
        host?.log(.info, "GT4: shortcut test request received")
        bridge.send(["t": "gt4_ack", "id": id, "s": "iPhone istegi aldi"])
        if let url = URL(string: "shortcuts://run-shortcut?name=GT4%20Test") {
            UIApplication.shared.open(url, options: [:]) { [weak self] opened in
                Task { @MainActor in
                    self?.status = opened ? "Kestirmeler acildi. Bildirimi kontrol edin." : "Kestirmeler acilamadi."
                    self?.host?.log(opened ? .info : .error, opened ? "GT4: shortcut URL opened (execution not verified)" : "GT4: shortcut URL refused")
                }
            }
        }
        return true
    }
}

@MainActor
private struct GT4TestSection: View {
    @ObservedObject var feature: HelloFeature

    var body: some View {
        Section {
            Text("Telefon uygulama kimliği")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(WatchAppBridge.phonePackage)
                .font(.footnote.monospaced())
                .textSelection(.enabled)
            Button("Kimliği kopyala") {
                UIPasteboard.general.string = WatchAppBridge.phonePackage
            }
            Button("Testi etkinleştir (1 kez)") { feature.arm() }
            Button("Testi kapat") { feature.disarm() }
            Text(feature.status)
                .font(.footnote)
        } header: {
            Text("GT4 Bridge Test")
        } footer: {
            Text("iPhone açık ve bu uygulama ön planda olmalı. Sadece GT4 Test kestirmesi denenir; araç komutu yoktur.")
        }
    }
}
