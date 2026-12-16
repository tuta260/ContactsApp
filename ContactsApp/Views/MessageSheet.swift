import SwiftUI
#if os(iOS)
import MessageUI
#endif

/// Pre-fills the bucket's check-in message. On iPhone it opens the Messages
/// composer and marks the person as reached out once sent. On Mac it copies
/// the text and opens Messages or Mail.
struct MessageSheet: View {
    let contact: TrackedContact

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var text = ""
    @State private var channel: Channel?
    @State private var handedOff = false
    #if os(iOS)
    @State private var showComposer = false
    #endif

    enum Channel: Hashable {
        case phone(String)
        case email(String)

        var label: String {
            switch self {
            case .phone(let number): "Text \(number)"
            case .email(let address): "Email \(address)"
            }
        }
    }

    private var channels: [Channel] {
        contact.phoneNumbers.map(Channel.phone) + contact.emails.map(Channel.email)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Send to") {
                    if channels.isEmpty {
                        Text("No phone number or email for this contact.")
                            .foregroundStyle(.secondary)
                    } else {
                        Picker("Send to", selection: $channel) {
                            ForEach(channels, id: \.self) { channel in
                                Text(channel.label).tag(Optional(channel))
                            }
                        }
                        .pickerStyle(.inline)
                        .labelsHidden()
                    }
                }

                Section("Message") {
                    TextEditor(text: $text)
                        .frame(minHeight: 120)
                }

                Section {
                    Button(sendLabel, systemImage: "paperplane", action: send)
                        .disabled(channel == nil)
                    Button("Mark as reached out", systemImage: "checkmark.circle") {
                        contact.markReachedOut()
                        dismiss()
                    }
                } footer: {
                    if handedOff {
                        Text("Message copied. Paste it in if it isn't filled in, then mark as reached out once you've sent it.")
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(contact.displayName)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
        .onAppear {
            text = contact.bucket?.message(for: contact) ?? ""
            channel = channels.first
        }
        #if os(iOS)
        .sheet(isPresented: $showComposer) {
            if case .phone(let number) = channel {
                MessageComposeView(recipient: number, body: text) { sent in
                    showComposer = false
                    if sent {
                        contact.markReachedOut()
                        dismiss()
                    }
                }
                .ignoresSafeArea()
            }
        }
        #endif
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 480)
        #endif
    }

    private var sendLabel: String {
        switch channel {
        case .email: "Open in Mail"
        default: "Open in Messages"
        }
    }

    private func send() {
        switch channel {
        case .phone(let number):
            #if os(iOS)
            if MessageComposeView.canSend {
                showComposer = true
                return
            }
            #endif
            SystemLinks.copyToClipboard(text)
            if let url = SystemLinks.sms(to: number, body: text) { openURL(url) }
            handedOff = true
        case .email(let address):
            SystemLinks.copyToClipboard(text)
            if let url = SystemLinks.mail(to: address, body: text) { openURL(url) }
            handedOff = true
        case nil:
            break
        }
    }
}

#if os(iOS)
/// The system iMessage/SMS composer. Apps can pre-fill it, but you tap Send.
struct MessageComposeView: UIViewControllerRepresentable {
    let recipient: String
    let body: String
    let onFinish: (_ sent: Bool) -> Void

    static var canSend: Bool { MFMessageComposeViewController.canSendText() }

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    func makeUIViewController(context: Context) -> MFMessageComposeViewController {
        let controller = MFMessageComposeViewController()
        controller.recipients = [recipient]
        controller.body = body
        controller.messageComposeDelegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: MFMessageComposeViewController, context: Context) {}

    final class Coordinator: NSObject, MFMessageComposeViewControllerDelegate {
        let onFinish: (Bool) -> Void

        init(onFinish: @escaping (Bool) -> Void) {
            self.onFinish = onFinish
        }

        func messageComposeViewController(
            _ controller: MFMessageComposeViewController,
            didFinishWith result: MessageComposeResult
        ) {
            onFinish(result == .sent)
        }
    }
}
#endif
