import Foundation

enum ChatFailure: Error, Equatable {
    case missingKey, rejected, quota, unavailable, interrupted, limit

    var message: String {
        switch self {
        case .missingKey: L("请在翻译设置中配置 DeepSeek API Key")
        case .rejected: L("请检查 DeepSeek API Key")
        case .quota: L("请检查 DeepSeek 余额或请求频率")
        case .unavailable: L("DeepSeek 暂时不可用")
        case .interrupted: L("回答中断，请重试")
        case .limit: L("已达到回答长度限制")
        }
    }
}

struct ChatTurn: Identifiable, Sendable, Codable {
    var id = UUID()
    let question: String
    var answer = ""
    var complete = false
}

struct ChatStream {
    private struct Chunk: Decodable {
        struct Choice: Decodable {
            struct Delta: Decodable { let content: String? }
            let delta: Delta
            let finish_reason: String?
        }
        let choices: [Choice]
    }

    private(set) var done = false
    private var count = 0
    private var stopped = false

    mutating func consume(_ line: String) throws -> String {
        guard line.hasPrefix("data:") else { return "" }
        let data = line.dropFirst(5).trimmingCharacters(in: .whitespacesAndNewlines)
        if data == "[DONE]" {
            guard stopped, count > 0 else { throw ChatFailure.interrupted }
            done = true
            return ""
        }
        guard let event = try? JSONDecoder().decode(Chunk.self, from: Data(data.utf8)) else {
            throw ChatFailure.interrupted
        }
        guard let first = event.choices.first else { return "" }
        if let finish = first.finish_reason {
            guard finish == "stop" else { throw finish == "length" ? ChatFailure.limit : ChatFailure.interrupted }
            stopped = true
        }
        let text = first.delta.content ?? ""
        count += text.count
        guard count <= 100_000 else { throw ChatFailure.limit }
        return text
    }
}

struct ChatOptions: Sendable {
    static let thinkingKey = "launcher.deepSeek.thinking"
    static let searchKey = "launcher.deepSeek.search"
    let thinking: Bool
    let search: Bool

    init(defaults: UserDefaults = .standard) {
        thinking = defaults.bool(forKey: Self.thinkingKey)
        search = defaults.bool(forKey: Self.searchKey)
    }
}

enum DeepSeekChat {
    static let preset = ScreenshotTranslationProvider.deepSeek.configuration
    static let endpoint = URL(string: preset.endpoint)!

    static func request(question: String, past: [ChatTurn], key: String,
                        preferences: ScreenshotTranslationPreferences, options: ChatOptions = ChatOptions()) throws -> URLRequest {
        guard !key.isEmpty else { throw ChatFailure.missingKey }
        guard !question.isEmpty, question.count <= 8000 else { throw ChatFailure.limit }
        var messages = [["role": "user", "content": question]]
        var budget = 32000 - question.count
        for turn in past.reversed() where turn.complete {
            budget -= turn.question.count + turn.answer.count
            if budget < 0 { break }
            messages.insert(contentsOf: [["role": "user", "content": turn.question],
                                         ["role": "assistant", "content": turn.answer]], at: 0)
        }
        let shared = preferences.endpoint == preset.endpoint && !preferences.model.isEmpty
        // DeepSeek's server-side search tool requires the Flash model.
        let model = shared && !options.search ? preferences.model : preset.model
        var body: [String: Any] = ["model": model,
                                   "stream": true, "messages": messages,
                                   "thinking": ["type": options.thinking ? "enabled" : "disabled"]]
        if options.search { body["tools"] = [["type": "deepseek_web_search"]] }
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    static func stream(question: String, past: [ChatTurn],
                       receive: @MainActor @Sendable (String) -> Void) async throws {
        let key = try ScreenshotTranslationKeyStore.applicationStore().readKey(for: endpoint)
        let request = try request(question: question, past: past, key: key, preferences: .init())
        try Task.checkCancellation()
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForResource = 120
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        let (bytes, response) = try await session.bytes(for: request, delegate: RejectTranslationRedirects())
        switch (response as? HTTPURLResponse)?.statusCode {
        case 200: break
        case 401, 403: throw ChatFailure.rejected
        case 402, 429: throw ChatFailure.quota
        default: throw ChatFailure.unavailable
        }
        var parser = ChatStream()
        var pending = ""
        var last = Date.distantPast
        do {
            for try await line in bytes.lines {
                try Task.checkCancellation()
                pending += try parser.consume(line)
                if !pending.isEmpty && (parser.done || Date().timeIntervalSince(last) > 0.05) {
                    await receive(pending)
                    pending = ""
                    last = Date()
                }
                if parser.done { return }
            }
            throw ChatFailure.interrupted
        } catch {
            if !pending.isEmpty && !Task.isCancelled { await receive(pending) }
            throw error
        }
    }
}
