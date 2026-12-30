import Foundation
import ImageIO

struct Movie: Identifiable, Sendable {
    let id: String
    let title: String
    let year: String
    var poster: URL?
    var rating: Double?
    var votes: Int?
    var summary = ""
    var unavailable = false
    var url: URL { URL(string: "https://movie.douban.com/subject/\(id)/")! }

    func star(_ index: Int) -> Double {
        min(1, max(0, (rating ?? 0) / 2 - Double(index)))
    }
}

enum Douban {
    static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForResource = 15
        config.httpMaximumConnectionsPerHost = 2
        config.httpShouldSetCookies = false
        return URLSession(configuration: config)
    }()

    static func posterURL(_ text: String?) -> URL? {
        guard let text, text.count <= 2048, let url = URL(string: text),
              url.scheme == "https", url.user == nil, url.password == nil, url.port == nil,
              url.host?.range(of: #"^img[0-9]*\.doubanio\.com$"#, options: .regularExpression) != nil,
              url.path.hasPrefix("/view/photo/") else { return nil }
        return url
    }

    static func searchURL(_ query: String) -> URL {
        var parts = URLComponents(string: "https://search.douban.com/movie/subject_search")!
        parts.queryItems = [URLQueryItem(name: "search_text", value: query)]
        return parts.url!
    }

    private static func read(_ url: URL, allowedRedirect: URL? = nil, image: Bool = false) async throws -> Data {
        try Task.checkCancellation()
        var request = URLRequest(url: url)
        request.setValue("zh-CN,zh;q=0.9", forHTTPHeaderField: "Accept-Language")
        if image { request.setValue("https://movie.douban.com/", forHTTPHeaderField: "Referer") }
        let (bytes, response) = try await session.bytes(for: request, delegate: RejectTranslationRedirects())
        defer { bytes.task.cancel() }
        let limit = image ? 1_048_576 : 1_500_000
        guard let http = response as? HTTPURLResponse,
              http.statusCode == 200 || (http.statusCode == 302 && allowedRedirect != nil &&
                http.value(forHTTPHeaderField: "Location") == allowedRedirect?.absoluteString),
              response.expectedContentLength <= limit,
              !image || ["image/jpeg", "image/png", "image/webp"].contains(http.mimeType ?? "")
        else { throw URLError(.badServerResponse) }
        var data = Data()
        for try await byte in bytes {
            guard data.count < limit else { throw URLError(.dataLengthExceedsMaximum) }
            data.append(byte)
        }
        return data
    }

    static func suggestions(_ data: Data) throws -> [Movie] {
        guard let rows = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            throw URLError(.cannotParseResponse)
        }
        var movies: [Movie] = []
        for row in rows where row["type"] as? String == "movie" {
            let id = String(describing: row["id"] ?? "")
            guard id.range(of: "^[0-9]{1,12}$", options: .regularExpression) != nil,
                  !movies.contains(where: { $0.id == id }),
                  let title = row["title"] as? String, !title.isEmpty else { continue }
            movies.append(Movie(id: id, title: String(title.prefix(180)),
                                year: String(String(describing: row["year"] ?? "").prefix(12)),
                                poster: posterURL(row["img"] as? String)))
            if movies.count == 5 { break }
        }
        return movies
    }

    static func search(_ query: String) async throws -> [Movie] {
        guard !query.isEmpty, query.count <= 200,
              let encoded = query.addingPercentEncoding(withAllowedCharacters: .alphanumerics),
              let url = URL(string: "https://movie.douban.com/j/subject_suggest?q=" + encoded)
        else { throw URLError(.badURL) }
        return try suggestions(await read(url))
    }

    static func details(_ movie: Movie) async -> Movie {
        do {
            let url = URL(string: "https://m.douban.com/movie/subject/\(movie.id)/")!
            let data = try await read(url, allowedRedirect: movie.url)
            return try parse(String(decoding: data, as: UTF8.self), for: movie)
        } catch {
            var failed = movie
            failed.unavailable = true
            return failed
        }
    }

    static func parse(_ html: String, for movie: Movie) throws -> Movie {
        func matches(_ pattern: String, _ text: String) -> [[String]] {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive,.dotMatchesLineSeparators]) else { return [] }
            let source = text as NSString
            return regex.matches(in: text, range: NSRange(location: 0, length: source.length)).map { match in
                (0..<match.numberOfRanges).map { source.substring(with: match.range(at: $0)) }
            }
        }
        func plain(_ raw: String) -> String {
            raw.replacingOccurrences(of: #"(?is)<(script|style)\b[^>]*>.*?</\1>"#, with: "", options: .regularExpression)
                .replacingOccurrences(of: #"(?i)<br\s*/?>"#, with: "\n", options: .regularExpression)
                .replacingOccurrences(of: "<[^>]*>", with: "", options: .regularExpression)
                .replacingOccurrences(of: "&nbsp;", with: " ").replacingOccurrences(of: "&quot;", with: "\"")
                .replacingOccurrences(of: "&#39;", with: "'").replacingOccurrences(of: "&amp;", with: "&")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        var meta: [String: String] = [:]
        for tag in matches(#"<meta\b[^>]+>"#, html) {
            var attributes: [String:String] = [:]
            for pair in matches(#"([\w:-]+)\s*=\s*(["'])(.*?)\2"#, tag[0]) {
                attributes[pair[1].lowercased()] = pair[3]
            }
            if let key = attributes["itemprop"] ?? attributes["property"] ?? attributes["name"] {
                meta[key] = attributes["content"]
            }
        }
        func normalized(_ text: String) -> String { text.lowercased().filter { $0.isLetter || $0.isNumber } }
        let title = plain(meta["og:title"] ?? meta["name"] ?? "")
            .replacingOccurrences(of: #"\s*-\s*(电影|电视剧)$"#, with: "", options: .regularExpression)
        guard !title.isEmpty, normalized(title) == normalized(movie.title) else { throw URLError(.cannotParseResponse) }
        var result = movie
        if let number = Double(meta["ratingValue"] ?? ""), number > 0 && number <= 10 {
            result.rating = number
        } else if !["暂无评分","尚无评分","尚未上映","目前无人评价"].contains(where: html.contains) {
            result.unavailable = true
        }
        if let votes = Int(meta["reviewCount"] ?? meta["ratingCount"] ?? ""), votes >= 0 { result.votes = votes }
        if result.poster == nil { result.poster = posterURL(meta["og:image"] ?? meta["image"]) }
        let section = matches(#"<section\b[^>]*subject-intro[^>]*>(.*?)</section>"#, html).first?[1] ?? ""
        let paragraphs = matches(#"<p\b[^>]*>(.*?)</p>"#, section).map { plain($0[1]) }.joined(separator: "\n\n")
        let fallback = plain(meta["og:description"] ?? meta["description"] ?? "")
            .replacingOccurrences(of: #"^.*?豆瓣评分.*?简介[：:]\s*"#, with: "", options: .regularExpression)
        result.summary = String((paragraphs.isEmpty ? fallback : paragraphs).prefix(6000))
        return result
    }

    @MainActor private static let images: NSCache<NSURL, CGImage> = {
        let cache = NSCache<NSURL, CGImage>()
        cache.countLimit = 24
        return cache
    }()

    @MainActor static func poster(_ url: URL) async throws -> CGImage {
        guard posterURL(url.absoluteString) != nil else { throw URLError(.badURL) }
        if let cached = images.object(forKey: url as NSURL) { return cached }
        let data = try await read(url, image: true)
        let image = try await decode(data)
        images.setObject(image, forKey: url as NSURL)
        return image
    }

    private static func decode(_ data: Data) async throws -> CGImage {
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                       kCGImageSourceThumbnailMaxPixelSize: 600,
                       kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { throw URLError(.cannotDecodeContentData) }
        return image
    }
}
