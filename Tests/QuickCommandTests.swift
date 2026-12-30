import AppKit
import Testing
@testable import SuperScreenshot

struct QuickCommandTests {
    @Test func keywordParsingAndEncoding() throws {
        #expect(QuickCommand.parse("super", engines: []) == nil)
        #expect(QuickCommand.parse("ds", engines: []) == .chat(""))
        #expect(QuickCommand.parse("DS  怎么做？ ", engines: []) == .chat("怎么做？"))
        #expect(QuickCommand.parse("dsfile", engines: []) == nil)
        #expect(QuickCommand.parse("bd", engines: []) == .web(URL(string: "https://www.baidu.com")!))
        for (key, host) in [("bd", "www.baidu.com"), ("GG", "www.google.com")] {
            let text = "中文 a+b & ?/#=%"
            guard case let .web(url) = QuickCommand.parse(key + " " + text, engines: []) else {
                Issue.record("Expected browser command")
                return
            }
            #expect(url.host == host)
            let parts = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
            #expect(parts.queryItems?.count == 1 && parts.queryItems?.first?.value == text)
            #expect(url.absoluteString.contains("%2B"))
        }
    }

    @MainActor @Test func localEnginesAndExplicitExecution() throws {
        let name = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let template = "https://example.org/find?q={query}"
        let engine = WebEngine(keyword: "wk", template: template)
        #expect(engine.valid(among: []))
        #expect(!engine.valid(among: [engine]))
        for word in ["bd", "ds", "gg", "db", "a b"] {
            #expect(!WebEngine(keyword: word, template: template).valid(among: []))
        }
        for bad in ["file:///{query}", "https://{query}.test/", "https://u:p@test/{query}", "https://example.org"] {
            #expect(!WebEngine(keyword: "wk", template: bad).valid(among: []))
        }
        let model = QuickLauncher(preferences: defaults)
        model.saveEngines([engine])
        #expect(QuickLauncher(preferences: defaults).engines == [engine])
        var visited: [URL] = []
        #expect(QuickCommand.parse("g test", engines: []) == nil)
        model.openWeb = { visited.append($0); return true }
        model.makeChat = { ChatSession { _, _, receive in await receive("OK") } }
        let enter = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
            timestamp: 0, windowNumber: 0, context: nil, characters: "\r", charactersIgnoringModifiers: "\r",
            isARepeat: false, keyCode: 36))
        model.committedQuery = "wk cats"
        #expect(visited.isEmpty && model.chat == nil)
        #expect(model.handleKey(enter))
        #expect(visited.first?.absoluteString == "https://example.org/find?q=cats")
        model.committedQuery = "ds test"
        #expect(model.chat == nil)
        #expect(model.handleKey(enter))
        #expect(model.chat?.turns.first?.question == "test" && visited.count == 1)
        model.saveEngines([])
        #expect(QuickLauncher(preferences: defaults).engines.isEmpty)
    }

    @Test func deepSeekOnlySendsCompletedContextAndPrompt() throws {
        let history = [ChatTurn(question: "1", answer: "2", complete: true), ChatTurn(question: "partial")]
        var prefs = ScreenshotTranslationPreferences()
        prefs.apply(.openAI)
        let request = try DeepSeekChat.request(question: "3", past: history, key: "test-token", preferences: prefs)
        #expect(request.url?.host == "api.deepseek.com")
        let data = try #require(request.httpBody)
        #expect(!String(decoding: data, as: UTF8.self).contains("test-token"))
        let body = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(body["model"] as? String == "deepseek-flash")
        let messages = try #require(body["messages"] as? [[String:String]])
        #expect(messages.compactMap { $0["content"] } == ["1","2","3"])
        #expect(throws: ChatFailure.missingKey) {
            _ = try DeepSeekChat.request(question: "hello", past: [], key: "", preferences: prefs)
        }
    }

    @Test func independentChatOptions() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let initial = ChatOptions(defaults: defaults)
        #expect(!initial.thinking && !initial.search)
        var prefs = ScreenshotTranslationPreferences()
        prefs.apply(.deepSeek)
        prefs.model = "deepseek-v4-pro"
        for thinking in [false, true] {
            for search in [false, true] {
                prefs.deepThinking = !thinking
                defaults.set(thinking, forKey: ChatOptions.thinkingKey)
                defaults.set(search, forKey: ChatOptions.searchKey)
                let request = try DeepSeekChat.request(question: "test", past: [], key: "test",
                    preferences: prefs, options: ChatOptions(defaults: defaults))
                let data = try #require(request.httpBody)
                let body = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
                let mode = body["thinking"] as? [String: String]
                #expect(mode?["type"] == (thinking ? "enabled" : "disabled"))
                let tools = body["tools"] as? [[String: String]]
                #expect(tools == (search ? [["type": "deepseek_web_search"]] : nil))
                #expect(body["model"] as? String == (search ? "deepseek-flash" : prefs.model))
            }
        }
    }

    @Test func streamingAndTruncation() throws {
        var parser = ChatStream()
        #expect(try parser.consume(": heartbeat").isEmpty)
        #expect(try parser.consume(#"data: {"choices":[{"delta":{"reasoning_content":"hidden"}}]}"#).isEmpty)
        #expect(try parser.consume(#"data: {"choices":[{"delta":{"content":"你好"}}]}"#) == "你好")
        #expect(throws: ChatFailure.interrupted) { _ = try parser.consume("data: [DONE]") }
        _ = try parser.consume(#"data: {"choices":[{"delta":{},"finish_reason":"stop"}]}"#)
        _ = try parser.consume("data: [DONE]")
        #expect(parser.done)
        var partial = ChatStream()
        #expect(throws: ChatFailure.limit) {
            _ = try partial.consume(#"data: {"choices":[{"delta":{},"finish_reason":"length"}]}"#)
        }
    }

    @MainActor @Test func chatFollowupAndCancellation() async throws {
        let chat = ChatSession { question, history, receive in
            if question == "wait" { try? await Task.sleep(nanoseconds: 200_000_000) }
            await receive(question + String(history.count))
        }
        for question in ["a", "b"] {
            chat.draft = question
            chat.send()
            for _ in 0..<100 where chat.busy { try await Task.sleep(nanoseconds: 5_000_000) }
        }
        #expect(chat.turns.map(\.answer) == ["a0", "b1"])
        chat.draft = "wait"
        chat.send()
        chat.stop()
        try await Task.sleep(nanoseconds: 30_000_000)
        #expect(chat.turns.last?.answer == "")
        chat.reset()
        #expect(chat.turns.isEmpty && !chat.busy)
    }
}
