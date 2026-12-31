import AppKit
import SwiftUI
import UnlaggedCore

struct MailView: View {
    @EnvironmentObject var model: AppModel
    @State private var olderThanDays = 0
    @State private var bulkOnly = false
    @State private var confirming = false
    @State private var leaving: URL?
    @State private var noLink = false
    @State private var looking: String?

    private var senders: [MailSender] {
        let cutoff = Date().addingTimeInterval(-Double(olderThanDays) * 86_400)
        let messages = olderThanDays == 0 ? model.mail : model.mail.filter {
            ($0.date ?? .distantFuture) < cutoff
        }
        let found = MailSender.group(messages)
        return bulkOnly ? found.filter(\.looksLikeBulk) : found
    }

    var body: some View {
        let shown = senders
        let chosen = shown.filter { model.selection.contains($0.id) }.flatMap(\.messages)
        VStack(spacing: 0) {
            HStack {
                Picker("Folder", selection: $model.mailFolder) {
                    ForEach(MailFolder.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
                Spacer()
                Picker("Received", selection: $olderThanDays) {
                    Text("Any time").tag(0)
                    Text("Over 6 months ago").tag(182)
                    Text("Over a year ago").tag(365)
                }
                .fixedSize()
                Toggle("Likely newsletters", isOn: $bulkOnly)
            }
            .disabled(model.busy != nil)
            .padding(12)
            Divider()
            if !model.mailScanned || shown.isEmpty {
                EmptyState(title: title, message: message, action: "Scan") {
                    Task { await model.scanMail() }
                }
            } else {
                List(shown) { row($0) }
                Divider()
                bar(chosen)
            }
        }
        .navigationTitle("Email")
        .onChange(of: model.mailFolder) { _ in model.clearMail() }
        .confirmationDialog(
            "Delete \(counted(chosen.count, "message"))?", isPresented: $confirming
        ) {
            Button("Move to Mail's Trash", role: .destructive) {
                Task { await model.deleteMail(chosen) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("They're removed on all your devices. Most services keep them in Trash for "
                 + "about 30 days, so you can still get them back.")
        }
        .alert("Unsubscribe at \(place(leaving))?", isPresented: Binding(
            get: { leaving != nil }, set: { if !$0 { leaving = nil } }
        ), presenting: leaving) { link in
            Button(link.scheme == "mailto" ? "Write the email" : "Open the page") {
                NSWorkspace.shared.open(link)
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("The sender chose this address. Continue only if you recognize them, "
                 + "and don't enter a password.")
        }
        .alert("No unsubscribe link", isPresented: $noLink) {
            Button("OK") {}
        } message: {
            Text("This sender's latest message doesn't include one. You can still delete their email.")
        }
        .alert("Some messages weren't deleted", isPresented: Binding(
            get: { model.mailProblems > 0 }, set: { if !$0 { model.mailProblems = 0 } }
        )) {
            Button("OK") {}
        } message: {
            Text("\(counted(model.mailProblems, "message")) stayed in Mail. Scan again and retry.")
        }
    }

    private func place(_ link: URL?) -> String {
        guard let link else { return "" }
        if let host = link.host { return host }
        return link.absoluteString.replacingOccurrences(of: "mailto:", with: "")
            .components(separatedBy: "?")[0]
    }

    private func findLink(_ sender: MailSender) {
        guard let latest = sender.messages.first else { return }
        looking = sender.id
        let folder = model.mailFolder
        Task {
            let link = await Task.detached {
                MailBridge.unsubscribeLink(for: latest, in: folder)
            }.value
            looking = nil
            if let link { leaving = link } else { noLink = true }
        }
    }

    private var title: String {
        if model.mailFailed { return "Mail didn't answer" }
        return model.mailScanned ? "Nothing here" : "Clear out old email"
    }

    private var message: String {
        if model.mailFailed {
            return "Open the Mail app and check your accounts. Then allow Unlagged to control Mail "
                + "in System Settings, Privacy & Security, Automation."
        }
        if model.mailScanned { return "Try another folder or a wider date range." }
        return "Groups messages by sender. Works with Gmail, Outlook, iCloud and any other account "
            + "you've added to Apple's Mail app. Unlagged never sees your password."
    }

    private func row(_ sender: MailSender) -> some View {
        DisclosureGroup {
            ForEach(sender.messages.prefix(15)) { message in
                HStack {
                    Text(message.subject.isEmpty ? "No subject" : message.subject).lineLimit(1)
                    Spacer()
                    if let date = message.date {
                        Text(date.formatted(date: .abbreviated, time: .omitted))
                            .foregroundStyle(.secondary)
                    }
                }
                .font(.callout)
            }
            // Answering spam only confirms that your address works.
            if model.mailFolder == .inbox {
                Button(looking == sender.id ? "Looking for the link…" : "Unsubscribe…") {
                    findLink(sender)
                }
                .disabled(looking != nil)
            }
            if sender.messages.count > 15 {
                Text("and \(sender.messages.count - 15) more").foregroundStyle(.secondary)
            }
        } label: {
            HStack(spacing: 12) {
                Toggle("Select messages from \(sender.name)", isOn: Binding(
                    get: { model.selection.contains(sender.id) },
                    set: { on in
                        if on {
                            model.selection.insert(sender.id)
                        } else {
                            model.selection.remove(sender.id)
                        }
                    }))
                    .labelsHidden()
                VStack(alignment: .leading, spacing: 2) {
                    Text(sender.name).lineLimit(1)
                    Text(sender.address).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                if sender.unread > 0 {
                    Text("\(sender.unread) unread").font(.caption).foregroundStyle(.secondary)
                }
                Text("\(counted(sender.messages.count, "message")), \(sender.bytes.fileSize)")
                    .monospacedDigit().foregroundStyle(.secondary)
            }
            .padding(.vertical, 3)
        }
    }

    private func bar(_ chosen: [MailMessage]) -> some View {
        HStack(spacing: 12) {
            if let busy = model.busy {
                ProgressView().controlSize(.small)
                Text(busy)
            } else {
                Text("\(counted(chosen.count, "message")) selected").monospacedDigit()
            }
            Spacer()
            Button("Scan again") { Task { await model.scanMail() } }.disabled(model.busy != nil)
            Button("Delete…") { confirming = true }
                .buttonStyle(.borderedProminent)
                .disabled(chosen.isEmpty || model.busy != nil)
        }
        .padding(14)
    }
}
