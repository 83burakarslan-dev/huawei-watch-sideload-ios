import SwiftUI
import UIKit
import UserNotifications

// Original HelloFeature plus an opt-in, one-shot shortcut notification test.
// V3: optional one-shot local notification for iOS notification automations.
// No vehicle actions, tokens, arbitrary URLs or direct background shortcut execution.
@MainActor
final class HelloFeature: WatchFeature, ObservableObject {
    private weak var host: WatchFeatureHost?
    private let testPackage = "com.burakarslan.teslagt4"
    private enum TestMode: Equatable { case foregroundURL, lockNotification }
    private var armedUntil: Date?
    private var armedMode: TestMode?
    private var permissionRequest: UUID?
    @Published private(set) var status = "Test kapali."

    var watchPackages: [String] { [] }

    func attach(to host: WatchFeatureHost) {
        self.host = host
    }

    func connectionLost() {
        disarm()
        status = "Bağlantı kesildi. Test kapalı."
    }

    func arm() {
        guard host?.isPaired == true, UIApplication.shared.applicationState == .active else {
            status = "Once saati baglayin."
            return
        }
        permissionRequest = nil
        armedMode = .foregroundURL
        armedUntil = Date().addingTimeInterval(60)
        status = "60 saniye icinde saatten Kestirme Test'e basin."
    }

    func armLock() async {
        guard host?.isPaired == true, UIApplication.shared.applicationState == .active else {
            status = "Önce saati bağlayın."
            return
        }

        disarm()
        let token = UUID()
        permissionRequest = token
        status = "Bildirim izni kontrol ediliyor."
        do {
            let allowed = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
            guard permissionRequest == token else { return }
            permissionRequest = nil
            guard allowed else {
                status = "Bildirim izni yok. iPhone Ayarlar > Bildirimler bölümünden izin verin."
                return
            }
            guard host?.isPaired == true, UIApplication.shared.applicationState == .active else {
                status = "Testi açık uygulamada yeniden etkinleştirin."
                return
            }
            armedMode = .lockNotification
            armedUntil = Date().addingTimeInterval(120)
            status = "120 saniye içinde iPhone'u kilitleyin ve saatten Kestirme Test'e basın."
        } catch {
            guard permissionRequest == token else { return }
            permissionRequest = nil
            status = "Bildirim izni alınamadı."
            host?.log(.error, "GT4: notification permission request failed")
        }
    }

    func disarm() {
        permissionRequest = nil
        armedUntil = nil
        armedMode = nil
        status = "Test kapalı."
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

        guard host?.isPaired == true,
              let mode = armedMode,
              let deadline = armedUntil, Date() < deadline,
              mode == .lockNotification || UIApplication.shared.applicationState == .active else {
            disarm()
            status = "Test etkin değil veya süresi doldu."
            bridge.send(["t": "gt4_ack", "id": id, "s": "iPhone'da testi ac"])
            host?.log(.info, "GT4: test not armed or app not active")
            return true
        }

        // Consume the one-shot permit before any asynchronous work.
        armedUntil = nil
        armedMode = nil
        status = "Saatten istek alındı."

        if mode == .lockNotification {
            let center = UNUserNotificationCenter.current()
            let content = UNMutableNotificationContent()
            content.title = "GT4 Kilit Testi"
            content.body = "Saatten bir defalik bildirim testi alindi."
            content.sound = .default
            let request = UNNotificationRequest(identifier: "gt4-lock-test-" + UUID().uuidString, content: content, trigger: nil)
            do {
                try await center.add(request)
                status = "Bildirim isteği kabul edildi. Kestirmeler sonucunu kontrol edin."
                bridge.send(["t": "gt4_ack", "id": id, "s": "Bildirim istendi"])
                host?.log(.info, "GT4: local notification scheduled (automation not verified)")
            } catch {
                status = "Bildirim gönderilemedi."
                bridge.send(["t": "gt4_ack", "id": id, "s": "Bildirim hatasi"])
                host?.log(.error, "GT4: local notification scheduling failed")
            }
            return true
        }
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
            Button("Kilit testini etkinleştir (1 kez)") {
                Task { await feature.armLock() }
            }
            Button("Testi kapat") { feature.disarm() }
            Text(feature.status)
                .font(.footnote)
        } header: {
            Text("GT4 Bridge Test")
        } footer: {
            Text("V3: Normal test iPhone açıkken Kestirmeler’i açar. Kilit testi yalnızca GT4 Kilit Testi başlıklı yerel bildirim gönderir. Otomasyonun çalışmasını iOS belirler. Araç komutu yoktur.")
        }
    }
}
