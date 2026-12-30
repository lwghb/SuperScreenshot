import Foundation

enum ChatTableExport {
    private static func field(_ value: String) -> String {
        // Spreadsheet apps may evaluate a quoted CSV field as a formula.
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefix = trimmed.first.map { "=+-@＝＋－＠".contains($0) } ?? false
        let safe = prefix && Double(trimmed) == nil ? "'" + value : value
        return "\"" + safe.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    static func save(_ rows: [[String]], in directory: URL? = nil, date: Date = Date()) throws -> URL {
        let folder = try directory ?? FileManager.default.url(for: .downloadsDirectory, in: .userDomainMask,
                                                              appropriateFor: nil, create: true)
        let csv = rows.map { $0.map(field).joined(separator: ",") }.joined(separator: "\r\n")
        let data = Data(("\u{FEFF}" + csv + "\r\n").utf8)
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyyMMdd-HHmmss"
        let stem = "DeepSeek-" + format.string(from: date)
        var index = 1
        while true {
            let filename = stem + (index == 1 ? "" : "-\(index)") + ".csv"
            let url = folder.appendingPathComponent(filename)
            do {
                try data.write(to: url, options: .withoutOverwriting)
                return url
            } catch CocoaError.fileWriteFileExists {
                index += 1
            }
        }
    }
}
