import SwiftUI
import UIKit
import UserNotifications

fileprivate struct GT4PanelCommand: Identifiable {
    let id: String
    let label: String
    let title: String
}

// Original HelloFeature plus an opt-in, one-shot shortcut notification test.
// V4: fixed, opt-in notification triggers for personal Shortcuts automations.
// No vehicle keys, tokens, arbitrary URLs or direct vehicle API access.
@MainActor
final class HelloFeature: WatchFeature, ObservableObject {
    private weak var host: WatchFeatureHost?
    private let testPackage = "com.burakarslan.teslagt4"
    private enum TestMode: Equatable { case foregroundURL, lockNotification }
    private var armedUntil: Date?
    private var armedMode: TestMode?
    private var permissionRequest: UUID?
    @Published private(set) var status = "Test kapali."

    // Only the installed GT4 package may request a fixed command. All vehicle commands
    // require per-command user opt-in plus the session switch; test is harmless.
    fileprivate static let panelCommands: [GT4PanelCommand] = [
        .init(id: "test", label: "Kilit ekranı testi", title: "GT4 Kilit Testi"),
        .init(id: "rear", label: "Arka bagajı aç", title: "GT4 V4 REAR"),
        .init(id: "front", label: "Ön bagajı aç", title: "GT4 V4 FRONT"),
        .init(id: "lock", label: "Kapıları kilitle", title: "GT4 V4 LOCK"),
        .init(id: "unlock", label: "Kapı kilidini aç", title: "GT4 V4 UNLOCK"),
        .init(id: "climate_on", label: "Klimayı aç", title: "GT4 V4 HVAC ON"),
        .init(id: "climate_off", label: "Klimayı kapat", title: "GT4 V4 HVAC OFF"),
        .init(id: "charge", label: "Şarj kapağını aç", title: "GT4 V4 CHARGE OPEN"),
        .init(id: "flash", label: "Farları yakıp söndür", title: "GT4 V4 FLASH")
    ]
    @Published private(set) var panelEnabled = false
    @Published private(set) var panelAllowed: Set<String> = ["test"]
    @Published private(set) var panelStatus = "Panel kapalı."
    private var panelPermission: UUID?
    private var panelBusy = false
    private var panelLastSend: TimeInterval?
    private var panelSeen: [String: TimeInterval] = [:]

    var watchPackages: [String] { [] }

    func attach(to host: WatchFeatureHost) {
        self.host = host
    }

    func connectionLost() {
        disarm()
        stopPanel()
        panelAllowed = ["test"]
        panelStatus = "Bağlantı kesildi. Güvenlik için panel kapatıldı."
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

    func startPanel() async {
        guard !panelEnabled, panelPermission == nil, host?.isPaired == true,
              UIApplication.shared.applicationState == .active else {
            if !panelEnabled && panelPermission == nil { panelStatus = "Önce saati bağlayın." }
            return
        }
        let token = UUID()
        panelPermission = token
        panelStatus = "Bildirim izni kontrol ediliyor."
        do {
            let allowed = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
            guard panelPermission == token else { return }
            panelPermission = nil
            guard allowed else {
                panelStatus = "Bildirim izni yok."
                return
            }
            guard host?.isPaired == true, UIApplication.shared.applicationState == .active else {
                panelStatus = "Paneli açık uygulamada yeniden etkinleştirin."
                return
            }
            panelEnabled = true
            panelStatus = "Panel açık. Süre sınırı yok; bağlı oturum boyunca çalışır."
        } catch {
            guard panelPermission == token else { return }
            panelPermission = nil
            panelStatus = "Bildirim izni alınamadı."
        }
    }

    func stopPanel() {
        panelPermission = nil
        panelEnabled = false
        panelStatus = "Panel kapalı."
    }

    fileprivate func choosePanelCommand(_ id: String, enabled: Bool) {
        guard UIApplication.shared.applicationState == .active,
              Self.panelCommands.contains(where: { $0.id == id }), id != "test" else { return }
        if enabled { panelAllowed.insert(id) } else { panelAllowed.remove(id) }
    }

    private func handlePanel(_ message: [String: Any], id: String, bridge: WatchAppBridge) async {
        func reply(_ text: String) {
            bridge.send(["t": "gt4_ack", "id": id, "s": text])
        }
        guard panelEnabled, host?.isPaired == true else {
            reply("iPhone panelini ac")
            return
        }
        guard let key = message["cmd"] as? String, let command = Self.panelCommands.first(where: { $0.id == key }),
              panelAllowed.contains(key) else {
            reply("Komut etkin degil")
            return
        }

        // Fresh, unique requests only. No retry, no queue of vehicle commands.
        let parts = id.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 2,
              parts[0].count == 13, let milliseconds = Double(String(parts[0])),
              !parts[1].isEmpty, parts[1].count <= 8,
              parts[1].utf8.allSatisfy({ $0 >= 48 && $0 <= 57 }),
              abs(Date().timeIntervalSince1970 - milliseconds / 1000) <= 20 else {
            reply("Istek eski veya gecersiz")
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        panelSeen = panelSeen.filter { now - $0.value < 90 }
        guard panelSeen[id] == nil else {
            reply("Tekrar engellendi")
            return
        }
        guard !panelBusy, (panelLastSend.map({ now - $0 >= 3 }) ?? true),
              panelSeen.count < 128 else {
            reply("Bekleyip tekrar dene")
            return
        }
        panelSeen[id] = now
        panelLastSend = now
        panelBusy = true
        defer { panelBusy = false }

        let content = UNMutableNotificationContent()
        content.title = command.title
        content.body = key == "test" ? "Saatten V4 kilit ekranı testi." : "Saatten istek: " + command.label
        content.sound = .default
        let request = UNNotificationRequest(identifier: "gt4-v4-" + id, content: content, trigger: nil)
        do {
            try await UNUserNotificationCenter.current().add(request)
            if panelEnabled { panelStatus = "Bildirim kabul edildi: " + command.label + ". Kestirme/araç sonucu doğrulanmadı." }
            reply("Istek gonderildi")
            host?.log(.info, "GT4 V4: notification scheduled: " + key + " (result not verified)")
        } catch {
            if panelEnabled { panelStatus = "Bildirim gönderilemedi." }
            reply("Bildirim hatasi")
            host?.log(.error, "GT4 V4: notification scheduling failed")
        }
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
              type == "gt4_ping" || type == "gt4_test" || type == "gt4_command",
              let id = message["id"] as? String, !id.isEmpty, id.utf8.count <= 64,
              let bridge = host?.bridge(for: package) else { return false }

        if type == "gt4_ping" {
            bridge.send(["t": "gt4_ack", "id": id, "s": "iPhone yanit verdi"])
            host?.log(.info, "GT4: ping received")
            return true
        }

        if type == "gt4_command" {
            await handlePanel(message, id: id, bridge: bridge)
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
            Text("Tesla GT4 V4")
                .font(.headline)
            Button("Sürekli paneli etkinleştir") {
                Task { await feature.startPanel() }
            }
            .disabled(feature.panelEnabled)
            Button("Sürekli paneli kapat", role: .destructive) { feature.stopPanel() }
            Text(feature.panelStatus)
                .font(.footnote)
            ForEach(HelloFeature.panelCommands) { command in
                if command.id == "test" {
                    VStack(alignment: .leading) {
                        Text(command.label)
                        Text(command.title).font(.caption.monospaced()).foregroundStyle(.secondary)
                    }
                } else {
                    Toggle(isOn: Binding(
                        get: { feature.panelAllowed.contains(command.id) },
                        set: { feature.choosePanelCommand(command.id, enabled: $0) }
                    )) {
                        VStack(alignment: .leading) {
                            Text(command.label)
                            Text(command.title).font(.caption.monospaced()).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            Text("Önce her bildirim başlığına doğru otomasyonu kurup test edin. Gerçek komutlar başlangıçta kapalıdır.")
                .font(.caption)
                .foregroundStyle(.secondary)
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
            Text("V4: Sürekli panelin zaman sınırı yoktur. Bağlantı kesilirse ya da uygulama yeniden başlarsa güvenlik için kapanır. Bildirim onayı araç sonucu değildir. V3 testleri korundu.")
        }
    }
}
