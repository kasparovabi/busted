import Foundation

public enum TelegramCommand: String, Sendable, Equatable {
    case photo, siren, stopShow, arm, disarm, status, gallery

    init?(text: String) {
        switch text.split(separator: " ").first.map(String.init) ?? text {
        case "/photo": self = .photo
        case "/siren": self = .siren
        case "/stop": self = .stopShow
        case "/arm": self = .arm
        case "/disarm": self = .disarm
        case "/status": self = .status
        case "/gallery": self = .gallery
        default: return nil
        }
    }
}

public struct ParsedCommand: Sendable, Equatable {
    public let command: TelegramCommand
}

public struct BotCommand: Codable, Sendable, Equatable {
    public let command: String
    public let description: String
    public init(command: String, description: String) {
        self.command = command
        self.description = description
    }
}

/// Telegram notifier + long-poll command source. Only the single configured
/// owner chat is honoured (spec §10). Events are queued locally while offline
/// and flushed on reconnect; the show + evidence work fully offline.
public final class TelegramBridge: Notifying, @unchecked Sendable {
    private let http: HTTPClient
    private let token: String
    private let ownerChatID: Int64
    private let lock = NSLock()
    private var queue: [IntrusionEvent] = []

    public init(http: HTTPClient, token: String, ownerChatID: Int64) {
        self.http = http
        self.token = token
        self.ownerChatID = ownerChatID
    }

    public var queuedCount: Int { lock.withLock { queue.count } }

    public var tokenForPolling: String { token }
    public var ownerChatIDForPolling: Int64 { ownerChatID }

    // MARK: Notifying (sync entry points used by SentinelCore)

    public func notifyIntrusion(_ event: IntrusionEvent) {
        Task { await notifyIntrusionAsync(event) }
    }
    public func notifyText(_ text: String) {
        Task { try? await sendMessage(text) }
    }

    // MARK: Async core

    public func notifyIntrusionAsync(_ event: IntrusionEvent) async {
        let caption = Self.caption(for: event)
        do {
            // Cheap connectivity probe before any heavier send: if offline this
            // throws and we queue for later instead of spamming send endpoints
            // (and avoids a half-recorded failed upload).
            _ = try await http.get("https://api.telegram.org/bot\(token)/getMe")
            if let path = event.imagePath {
                let data = (try? Data(contentsOf:
                    EvidenceDirectory.url.appendingPathComponent(path))) ?? Data()
                _ = try await http.postMultipartJPEG(
                    "https://api.telegram.org/bot\(token)/sendPhoto",
                    fields: ["chat_id": String(ownerChatID), "caption": caption],
                    jpeg: data)
            } else {
                try await sendMessage(caption)
            }
        } catch {
            queueEvent(event)
        }
    }

    private func queueEvent(_ event: IntrusionEvent) {
        lock.withLock { queue.append(event) }
    }

    public func flushQueue() async {
        let pending = lock.withLock { let p = queue; queue.removeAll(); return p }
        for event in pending { await notifyIntrusionAsync(event) }
    }

    @discardableResult
    public func sendMessage(_ text: String) async throws -> Bool {
        var cs = CharacterSet.urlQueryAllowed
        cs.remove(charactersIn: "&=+#")
        let encoded = text.addingPercentEncoding(withAllowedCharacters: cs) ?? text
        let q = "chat_id=\(ownerChatID)&text=\(encoded)"
        let resp = try await http.get("https://api.telegram.org/bot\(token)/sendMessage?\(q)")
        return resp.status == 200
    }

    // MARK: Long-poll parsing (pure, unit-tested)

    public static let menuCommands: [BotCommand] = [
        BotCommand(command: "arm", description: "Arm Busted"),
        BotCommand(command: "disarm", description: "Disarm Busted"),
        BotCommand(command: "stop", description: "Stop the on-screen show"),
        BotCommand(command: "photo", description: "Take a photo now"),
        BotCommand(command: "siren", description: "Sound the siren"),
        BotCommand(command: "status", description: "Show status"),
        BotCommand(command: "gallery", description: "Show recent captures"),
    ]

    public static func setMyCommandsURL(token: String) -> String {
        let enc = JSONEncoder()
        enc.outputFormatting = [.sortedKeys]
        let json = (try? enc.encode(menuCommands)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
        let q = json.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        return "https://api.telegram.org/bot\(token)/setMyCommands?commands=\(q)"
    }

    public func registerCommands() async {
        _ = try? await http.get(Self.setMyCommandsURL(token: token))
    }

    public static func parseCommands(body: Data, ownerChatID: Int64) -> [ParsedCommand] {
        guard let root = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              let result = root["result"] as? [[String: Any]] else { return [] }
        return result.compactMap { update in
            guard let msg = update["message"] as? [String: Any],
                  let chat = msg["chat"] as? [String: Any],
                  let id = (chat["id"] as? NSNumber)?.int64Value, id == ownerChatID,
                  let text = msg["text"] as? String,
                  let cmd = TelegramCommand(text: text) else { return nil }
            return ParsedCommand(command: cmd)
        }
    }

    public static func maxUpdateID(body: Data) -> Int64? {
        guard let root = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              let result = root["result"] as? [[String: Any]] else { return nil }
        return result.compactMap { ($0["update_id"] as? NSNumber)?.int64Value }.max()
    }

    static func caption(for e: IntrusionEvent) -> String {
        let f = DateFormatter(); f.dateFormat = "HH:mm"
        let reasonTR: [TriggerReason: String] = [
            .keyboard: "keyboard", .mouse: "mouse", .camera: "camera", .power: "power"]
        return "\(f.string(from: e.timestamp)) — biri Mac'e dokundu! Tetik: \(reasonTR[e.reason] ?? e.reason.rawValue)"
    }
}

/// Shared evidence directory location (single source of truth, used by the
/// Telegram bridge to read JPEGs and by the app to construct EvidenceStore).
public enum EvidenceDirectory {
    public static var url: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory,
                                            in: .userDomainMask)[0]
        return base.appendingPathComponent("Busted", isDirectory: true)
    }
}
