import Foundation

public struct MailMessage: Identifiable, Codable, Sendable, Equatable {
    public let id: Int
    public let sender: String
    public let subject: String
    public let bytes: Int64
    public let date: Date?
    public let isRead: Bool
}

public enum MailFolder: String, CaseIterable, Identifiable, Sendable {
    case inbox = "Inbox"
    case junk = "Junk"
    case drafts = "Drafts"

    public var id: String { rawValue }

    /// What Apple's Mail app calls this folder in its scripting commands.
    var scriptName: String {
        switch self {
        case .inbox: return "inbox"
        case .junk: return "junkMailbox"
        case .drafts: return "draftsMailbox"
        }
    }
}

public struct MailSender: Identifiable, Codable, Sendable {
    public let address: String
    public let name: String
    public let messages: [MailMessage]
    public var id: String { address }
    public var bytes: Int64 { messages.reduce(0) { $0 + $1.bytes } }
    public var unread: Int { messages.filter { !$0.isRead }.count }

    /// A guess from the address. Used for sorting, never for choosing what to delete.
    public var looksLikeBulk: Bool {
        let words = ["noreply", "no-reply", "donotreply", "newsletter", "news@", "marketing",
                     "promo", "offers", "deals", "updates@", "mailer", "notifications"]
        return words.contains { address.contains($0) }
    }

    public static func group(_ messages: [MailMessage]) -> [MailSender] {
        Dictionary(grouping: messages) { split($0.sender).address }
            .map { address, messages in
                MailSender(
                    address: address, name: split(messages[0].sender).name,
                    messages: messages.sorted {
                        ($0.date ?? .distantPast) > ($1.date ?? .distantPast)
                    })
            }
            .sorted { ($1.messages.count, $0.address) < ($0.messages.count, $1.address) }
    }

    /// "Shop <news@shop.com>" becomes "Shop" and "news@shop.com".
    static func split(_ sender: String) -> (name: String, address: String) {
        guard let open = sender.lastIndex(of: "<"), let close = sender.lastIndex(of: ">"),
              open < close
        else {
            let plain = sender.trimmingCharacters(in: .whitespaces)
            return (plain.isEmpty ? "No sender" : plain, plain.lowercased())
        }
        let address = sender[sender.index(after: open)..<close].lowercased()
        let name = sender[..<open].trimmingCharacters(in: CharacterSet(charactersIn: " \""))
        return (name.isEmpty ? address : name, address)
    }
}

/// Works through Apple's Mail app, so any account added there is covered and
/// Unlagged never handles a password. Messages stay in memory and aren't saved.
public enum MailBridge {
    static let listScript = """
    function run(argv) {
      const box = Application("Mail")[argv[0]].messages;
      const id = box.id(), sender = box.sender(), subject = box.subject();
      const size = box.messageSize(), date = box.dateReceived(), read = box.readStatus();
      const n = id.length;
      if ([sender, subject, size, date, read].some(list => list.length !== n)) {
        throw new Error("Mail changed while it was being read");
      }
      return JSON.stringify(id.map((value, i) => ({
        id: value, sender: sender[i] || "", subject: subject[i] || "", bytes: size[i] || 0,
        date: date[i] ? date[i].getTime() / 1000 : null, read: !!read[i]
      })));
    }
    """

    /// Finds each message by its own number and checks it again before deleting.
    static let deleteScript = """
    function run(argv) {
      const mail = Application("Mail"), box = mail[argv[0]], done = [];
      for (const text of argv.slice(1)) {
        const id = Number(text);
        try {
          const message = box.messages.byId(id);
          if (message.id() === id) { mail.delete(message); done.push(id); }
        } catch (error) {}
      }
      return JSON.stringify(done);
    }
    """

    static let headerScript = """
    function run(argv) {
      return Application("Mail")[argv[0]].messages.byId(Number(argv[1])).allHeaders();
    }
    """

    /// The sender's own unsubscribe link, if the message carries one.
    public static func unsubscribeLink(for message: MailMessage, in folder: MailFolder) -> URL? {
        script(headerScript, [folder.scriptName, String(message.id)])
            .flatMap { unsubscribeLink(in: String(decoding: $0, as: UTF8.self)) }
    }

    /// Prefers a secure web page over an email. Any other kind of link is refused.
    static func unsubscribeLink(in headers: String) -> URL? {
        var value = ""
        var reading = false
        for line in headers.components(separatedBy: .newlines) {
            if line.first == " " || line.first == "\t" {
                if reading { value += line }
            } else {
                reading = line.lowercased().hasPrefix("list-unsubscribe:")
                if reading { value += line.dropFirst("list-unsubscribe:".count) }
            }
        }
        let links = value.split(separator: "<").compactMap { part -> URL? in
            guard let end = part.firstIndex(of: ">") else { return nil }
            return URL(string: part[..<end].trimmingCharacters(in: .whitespaces))
        }
        return links.first { $0.scheme?.lowercased() == "https" && $0.host != nil }
            ?? links.first { $0.scheme?.lowercased() == "mailto" }
    }

    /// Nil when Mail didn't answer or the user hasn't allowed access.
    public static func list(_ folder: MailFolder) -> [MailMessage]? {
        script(listScript, [folder.scriptName]).flatMap(parse)
    }

    /// Returns the messages that went. Mail puts them in the account's own Trash.
    public static func delete(_ messages: [MailMessage], from folder: MailFolder) -> Set<Int> {
        var deleted = Set<Int>()
        let ids = messages.map { String($0.id) }
        for start in stride(from: 0, to: ids.count, by: 100) {
            let batch = Array(ids[start..<min(start + 100, ids.count)])
            guard let output = script(deleteScript, [folder.scriptName] + batch),
                  let done = try? JSONDecoder().decode([Int].self, from: output)
            else { break }
            deleted.formUnion(done)
        }
        return deleted
    }

    private static func script(_ text: String, _ arguments: [String]) -> Data? {
        Tool.run("/usr/bin/osascript", ["-l", "JavaScript", "-e", text] + arguments)
    }

    static func parse(_ data: Data) -> [MailMessage]? {
        struct Row: Decodable {
            let id: Int
            let sender: String
            let subject: String
            let bytes: Double
            let date: Double?
            let read: Bool
        }
        guard let rows = try? JSONDecoder().decode([Row].self, from: data) else { return nil }
        return rows.map {
            MailMessage(
                id: $0.id, sender: $0.sender, subject: $0.subject, bytes: Int64($0.bytes),
                date: $0.date.map(Date.init(timeIntervalSince1970:)), isRead: $0.read)
        }
    }
}
