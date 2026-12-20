import SwiftUI

// Features tab: send a vibrating notification to the watch
struct NotificationSection: View {
    @ObservedObject var link: WatchLink
    @State private var title = ""
    @State private var message = ""
    @State private var sentAt: Date?
    @FocusState private var focused: Bool

    private var canSend: Bool { link.busy == nil && !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        Section {
            TextField(L("Title (optional)", "Başlık (isteğe bağlı)"), text: $title)
                .focused($focused)
            TextField(L("Message", "Mesaj"), text: $message, axis: .vertical)
                .lineLimit(1...4)
                .focused($focused)
                .toolbar {
                    ToolbarItemGroup(placement: .keyboard) {
                        Spacer()
                        Button(L("Done", "Bitti")) { focused = false }
                    }
                }

            Button {
                focused = false
                link.sendMessage(message, title: title) {
                    sentAt = Date()
                    Task {
                        try? await Task.sleep(for: .seconds(2))
                        sentAt = nil
                    }
                }
            } label: {
                Label(sentAt == nil ? L("Send to the watch", "Saate gönder") : L("Sent", "Gönderildi"),
                      systemImage: sentAt == nil ? "paperplane.fill" : "checkmark")
                    .frame(maxWidth: .infinity)
                    .fontWeight(.semibold)
            }
            .buttonStyle(.borderedProminent)
            .tint(sentAt == nil ? .accentColor : .green)
            .disabled(!canSend)
            .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
            if let error = link.messageError {
                Text(error).font(.footnote).foregroundStyle(.red)
            }
        } header: {
            HStack {
                Text(L("Notification", "Bildirim"))
                Spacer()
                Button(L("Clear", "Temizle"), systemImage: "xmark.circle.fill") {
                    title = ""
                    message = ""
                }
                .labelStyle(.iconOnly)
                .disabled(title.isEmpty && message.isEmpty)
            }
        } footer: {
            Text(L("The watch vibrates and shows it.", "Saat titrer ve gösterir."))
        }
    }
}
