import AppKit
import Testing
@testable import SuperScreenshot

@Suite(.serialized)
struct InlineCommandTests {
    @MainActor @Test func chatHistoryResumesAndDeletes() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ChatHistory(directory: root)
        let chat = ChatSession(history: store) { _, _, receive in await receive("first answer") }
        chat.draft = "first question"
        chat.send()
        for _ in 0..<100 where chat.busy { try await Task.sleep(nanoseconds: 10_000_000) }
        store.refresh()
        for _ in 0..<100 where store.entries.isEmpty { try await Task.sleep(nanoseconds: 10_000_000) }
        let id = try #require(store.entries.first?.id)
        let relaunched = ChatHistory(directory: root)
        let model = QuickLauncher(chatHistory: relaunched)
        defer { model.stop() }
        model.showChatHistory()
        model.resumeChat(id)
        for _ in 0..<100 where model.chat == nil { try await Task.sleep(nanoseconds: 10_000_000) }
        let restored = try #require(model.chat)
        #expect(!restored.busy && restored.turns.first?.answer == "first answer")
        let record = ChatRecord(id: id, modified: Date(), turns: restored.turns, error: nil)
        let next = ChatSession(history: relaunched, record: record) { _, past, receive in
            await receive("context " + String(past.count))
        }
        next.draft = "follow up"
        next.send()
        for _ in 0..<100 where next.busy { try await Task.sleep(nanoseconds: 10_000_000) }
        #expect(next.turns.last?.answer == "context 1")
        let other = UUID()
        relaunched.save(ChatRecord(id: other, modified: Date(), turns: restored.turns, error: nil))
        relaunched.refresh()
        for _ in 0..<100 where relaunched.entries.count != 2 { try await Task.sleep(nanoseconds: 10_000_000) }
        #expect(relaunched.entries.map(\.id) == [other, id])
        relaunched.delete(id)
        for _ in 0..<100 where relaunched.entries.count != 1 { try await Task.sleep(nanoseconds: 10_000_000) }
        #expect(relaunched.entries.first?.id == other)
        relaunched.delete(nil)
        for _ in 0..<100 where !relaunched.entries.isEmpty { try await Task.sleep(nanoseconds: 10_000_000) }
        #expect(relaunched.entries.isEmpty && !relaunched.failed)
    }

    @MainActor @Test func deepSeekArtworkLoadsInOriginalColor() throws {
        let image = try #require(LauncherBrand.deepSeek.artwork)
        #expect(!image.isTemplate)
        #expect(image.representations.contains { $0.pixelsWide == 128 && $0.pixelsHigh == 128 })
    }

    @Test func movieParsingAndFractionalStars() throws {
        #expect(QuickCommand.parse("DB  测试", engines: []) == .movie("测试"))
        #expect(QuickCommand.parse("douban test", engines: []) == nil)
        let sample = #"[{"type":"book","id":"5","title":"书"},{"type":"movie","id":"../","title":"无效"},{"type":"movie","id":"13","title":"测试","year":"2020","img":"https://img1.doubanio.com/view/photo/test.jpg"}]"#
        let matches = try Douban.suggestions(Data(sample.utf8))
        #expect(matches.count == 1)
        let movie = try #require(matches.first)
        #expect(movie.poster != nil && movie.id == "13")
        #expect(Douban.posterURL("https://img1.doubanio.com.example.org/view/photo/1.jpg") == nil)
        let title = #"<meta property="og:title" content="测试 - 电影">"#
        let details = try Douban.parse(title + """
        <meta content="9.7" itemprop="ratingValue">
        <meta itemprop="reviewCount" content="3200">
        <section class="subject-intro"><p>第一段<script>bad()</script></p><p>第二段</p></section>
        """, for: movie)
        #expect(details.summary == "第一段\n\n第二段")
        #expect(details.rating == 9.7 && details.votes == 3200)
        #expect(abs(details.star(4) - 0.85) < 0.001)
        #expect(details.star(0) == 1)
        let unrated = try Douban.parse(title + "暂无评分", for: movie)
        #expect(unrated.rating == nil && !unrated.unavailable)
        #expect(try Douban.parse(title, for: movie).unavailable)
        #expect(throws: URLError.self) { _ = try Douban.parse(title.replacingOccurrences(of: "测试", with: "其他"), for: movie) }
    }

}

extension LauncherInputTests {
    @Test func inlineSessionAndKeyboardRouting() async throws {
        _ = NSApplication.shared
        let model = QuickLauncher()
        defer { model.stop() }
        model.makeChat = { ChatSession { _, history, receive in await receive("reply \(history.count)") } }
        let panel = model.prepareForPresentation(in: CGRect(x: 0,y: 0,width: 1440,height: 900))
        let original = panel.bodyFrame
        model.committedQuery = "ds hello"
        model.executeCommand(try #require(model.command))
        let chat = try #require(model.chat)
        try await Task.sleep(nanoseconds: 200_000_000)
        #expect(model.presented && panel.bodyFrame.height > original.height)
        #expect(chat.turns.first?.answer == "reply 0")
        let editor = try #require(panel.firstResponder as? FollowUpTextView)
        editor.insertText("next", replacementRange: NSRange(location: NSNotFound, length: 0))
        func enter(_ modifiers: NSEvent.ModifierFlags) throws -> NSEvent {
            try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers,
                timestamp: 0, windowNumber: panel.windowNumber, context: nil, characters: "\r",
                charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36))
        }
        editor.keyDown(with: try enter(.shift))
        #expect(editor.string.contains("\n") && chat.turns.count == 1)
        editor.keyDown(with: try enter([]))
        try await Task.sleep(nanoseconds: 100_000_000)
        #expect(chat.turns.last?.answer == "reply 1")
        #expect(model.query == "ds hello")
        model.committedQuery = "super"
        #expect(model.chat == nil && chat.turns.isEmpty && panel.bodyFrame == original)
        model.committedQuery = "db sample"
        let pending = try #require(model.movies)
        #expect(pending.loading)
        model.committedQuery = "bd cats"
        #expect(model.movies == nil && !pending.loading && panel.bodyFrame == original)
        model.committedQuery = "ds"
        model.executeCommand(try #require(model.command))
        #expect(model.chat?.turns.isEmpty == true)
        model.hide()
        #expect(model.chat == nil && !model.presented)
    }
}
