import XCTest
@testable import BustedCore

final class TelegramBridgeTests: XCTestCase {
    func test_parseUpdate_acceptsOwnerCommand() {
        let body = #"""
        {"ok":true,"result":[{"update_id":1,"message":{"message_id":2,"chat":{"id":42},"text":"/disarm"}}]}
        """#
        let cmds = TelegramBridge.parseCommands(body: Data(body.utf8), ownerChatID: 42)
        XCTAssertEqual(cmds.map(\.command), [.disarm])
    }

    func test_parseUpdate_ignoresNonOwnerChat() {
        let body = #"""
        {"ok":true,"result":[{"update_id":1,"message":{"message_id":2,"chat":{"id":999},"text":"/disarm"}}]}
        """#
        let cmds = TelegramBridge.parseCommands(body: Data(body.utf8), ownerChatID: 42)
        XCTAssertTrue(cmds.isEmpty)
    }

    func test_parseUpdate_recognizesAllCommands() {
        for (text, expected) in [
            ("/photo", TelegramCommand.photo), ("/siren", .siren), ("/stop", .stopShow),
            ("/arm", .arm), ("/disarm", .disarm), ("/status", .status), ("/gallery", .gallery),
        ] {
            let body = #"{"ok":true,"result":[{"update_id":1,"message":{"chat":{"id":7},"text":"\#(text)"}}]}"#
            let cmds = TelegramBridge.parseCommands(body: Data(body.utf8), ownerChatID: 7)
            XCTAssertEqual(cmds.first?.command, expected, "for \(text)")
        }
    }

    func test_parseUpdate_returnsMaxUpdateIdForOffsetAdvance() {
        let body = #"{"ok":true,"result":[{"update_id":10,"message":{"chat":{"id":7},"text":"/arm"}},{"update_id":11,"message":{"chat":{"id":7},"text":"x"}}]}"#
        XCTAssertEqual(TelegramBridge.maxUpdateID(body: Data(body.utf8)), 11)
    }

    func test_notify_whenOffline_queues_thenFlushesOnReconnect() async {
        let http = FakeHTTPClient()
        http.failGet = true
        let bridge = TelegramBridge(http: http, token: "T", ownerChatID: 5)

        await bridge.notifyIntrusionAsync(
            IntrusionEvent(timestamp: Date(timeIntervalSince1970: 1), reason: .camera,
                           imagePath: "shame/x.jpg"))
        XCTAssertEqual(bridge.queuedCount, 1)
        XCTAssertTrue(http.postCalls.isEmpty)

        http.failGet = false
        await bridge.flushQueue()
        XCTAssertEqual(bridge.queuedCount, 0)
        XCTAssertEqual(http.postCalls.count, 1)
        XCTAssertEqual(http.postCalls.first?.fields["chat_id"], "5")
    }

    func test_setMyCommandsURL_encodesAllSevenCommands() throws {
        let url = TelegramBridge.setMyCommandsURL(token: "T123")
        XCTAssertTrue(url.hasPrefix("https://api.telegram.org/botT123/setMyCommands?commands="),
                      "prefix wrong: \(url)")
        let encoded = String(url.split(separator: "=", maxSplits: 1)[1])
        let json = encoded.removingPercentEncoding ?? ""
        let cmds = try JSONDecoder().decode([BotCommand].self, from: Data(json.utf8))
        XCTAssertEqual(cmds.map(\.command),
                       ["arm","disarm","stop","photo","siren","status","gallery"])
        XCTAssertTrue(cmds.allSatisfy { !$0.description.isEmpty })
        XCTAssertTrue(cmds.allSatisfy { $0.command == $0.command.lowercased() && !$0.command.contains("/") })
    }
}
