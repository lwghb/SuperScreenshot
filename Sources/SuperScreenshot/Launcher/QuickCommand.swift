import Foundation

struct WebEngine: Codable, Equatable, Identifiable {
    let keyword: String
    let template: String
    var id: String { keyword }

    static let builtins = [
        WebEngine(keyword: "bd", template: "https://www.baidu.com/s?wd={query}"),
        WebEngine(keyword: "gg", template: "https://www.google.com/search?q={query}")
    ]

    func destination(_ text: String) -> URL? {
        guard template.contains("{query}"),
              let escaped = text.addingPercentEncoding(withAllowedCharacters: .alphanumerics),
              let parts = URLComponents(string: template.replacingOccurrences(of: "{query}", with: escaped)),
              parts.scheme == "https", let host = parts.host, !host.isEmpty,
              parts.user == nil, parts.password == nil,
              let slash = template.dropFirst(8).firstIndex(of: "/"),
              template[slash...].contains("{query}"),
              !template[..<slash].contains("{query}") else { return nil }
        return parts.url
    }

    func valid(among others: [WebEngine]) -> Bool {
        keyword.range(of: "^[a-z][a-z0-9_-]{0,19}$", options: .regularExpression) != nil &&
        keyword != "ds" && keyword != "db" && !(Self.builtins + others).contains { $0.keyword == keyword } &&
        destination("test") != nil
    }
}

enum QuickCommand: Equatable {
    case calculation(QuickCalculation)
    case web(URL)
    case chat(String)
    case movie(String)

    static func parse(_ input: String, engines: [WebEngine]) -> Self? {
        if let calculation = QuickCalculation.parse(input.trimmingCharacters(in: .whitespacesAndNewlines)) {
            return .calculation(calculation)
        }
        let parts = input.split(maxSplits: 1, whereSeparator: { $0.isWhitespace })
        guard let first = parts.first else { return nil }
        let key = first.lowercased()
        let body = parts.count == 2 ? String(parts[1]).trimmingCharacters(in: .whitespacesAndNewlines) : ""
        if key == "db" { return .movie(body) }
        if key == "ds" { return .chat(body) }
        if body.isEmpty && key == "gg" { return .web(URL(string: "https://www.google.com")!) }
        if body.isEmpty && key == "bd" { return .web(URL(string: "https://www.baidu.com")!) }
        guard !body.isEmpty, let engine = (WebEngine.builtins + engines).first(where: { $0.keyword == key }),
              let url = engine.destination(body) else { return nil }
        return .web(url)
    }
}
