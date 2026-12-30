import AppKit
import SwiftUI

enum AnswerBlock: Equatable {
    case text(String)
    case table([[String]], [String])

    static func parse(_ answer: String) -> [AnswerBlock] {
        guard answer.contains("|"), answer.contains("-") else { return [.text(answer)] }
        let lines = answer.components(separatedBy: "\n")
        var blocks: [AnswerBlock] = []
        var start = 0, i = 0
        var fence: String?
        func flush() {
            let text = lines[start..<i].joined(separator: "\n").trimmingCharacters(in: .newlines)
            if !text.isEmpty { blocks.append(.text(text)) }
        }
        while i + 1 < lines.count {
            let line = lines[i].trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("```") || line.hasPrefix("~~~") {
                let marker = String(line.prefix(3))
                if fence == nil { fence = marker } else if fence == marker { fence = nil }
                i += 1
                continue
            }
            guard fence == nil, line.contains("|"), lines[i+1].contains("-"),
                  lines[i+1].contains("|") else { i += 1; continue }
            let rule = cells(lines[i+1])
            guard (1...32).contains(rule.count), rule.allSatisfy({
                let core = $0.trimmingCharacters(in: CharacterSet(charactersIn: ":"))
                return !core.isEmpty && core.allSatisfy { $0 == "-" }
            }) else { i += 1; continue }
            let header = cells(line)
            guard header.count == rule.count else { i += 1; continue }
            flush()
            var rows = [header]
            i += 2
            while i < lines.count, lines[i].contains("|"), rows.count * rule.count < 2000 {
                let row = cells(lines[i])
                guard row.count <= rule.count else { break }
                rows.append(row + Array(repeating: "", count: rule.count - row.count))
                i += 1
            }
            blocks.append(.table(rows, rule))
            start = i
        }
        i = lines.count
        flush()
        return blocks
    }

    private static func cells(_ line: String) -> [String] {
        var values = [""]
        var escaped = false
        for c in line.trimmingCharacters(in: .whitespacesAndNewlines) {
            if escaped {
                if c != "|" { values[values.count-1].append("\\") }
                values[values.count-1].append(c)
                escaped = false
            } else if c == "\\" { escaped = true }
            else if c == "|" { values.append("") }
            else { values[values.count-1].append(c) }
        }
        if escaped { values[values.count-1].append("\\") }
        if values.last == "" { values.removeLast() }
        if values.first == "" { values.removeFirst() }
        return values.map { $0.trimmingCharacters(in: .whitespaces) }
    }
}

struct AnswerExtent: PreferenceKey {
    static let defaultValue = CGSize.zero
    static func reduce(value: inout CGSize, nextValue: () -> CGSize) {
        let next = nextValue()
        value.width = max(value.width, next.width)
        value.height = max(value.height, next.height)
    }
}

struct ChatAnswer: View {
    let answer: String

    var body: some View {
        let blocks = AnswerBlock.parse(answer)
        ForEach(blocks.indices, id: \.self) { index in
            switch blocks[index] {
            case .text(let text):
                Text(verbatim: text).font(.system(size: 15)).lineSpacing(6)
                    .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            case .table(let rows, let rules):
                AnswerTable(rows: rows, rules: rules)
            }
        }
    }
}

private struct AnswerTable: View {
    let rows: [[String]]
    let rules: [String]
    @Environment(\.colorScheme) private var scheme

    @State private var hovered = false
    @State private var saving = false
    @State private var result: Result<URL, Error>?

    private var downloadButton: some View {
        let icon: String
        let hint: String
        switch result {
        case .success(let url):
            icon = "checkmark"
            hint = url.path
        case .failure(let error):
            icon = "exclamationmark.triangle"
            hint = error.localizedDescription
        case nil:
            icon = "arrow.down.to.line"
            hint = L("下载表格 (CSV)")
        }
        return Button {
            saving = true
            Task { @MainActor [rows] in
                result = await Task.detached(priority: .userInitiated) {
                    try ChatTableExport.save(rows)
                }.result
                saving = false
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                result = nil
            }
        } label: {
            Image(systemName: icon).font(.system(size: 14, weight: .semibold))
                .foregroundColor(scheme == .dark ? .cyan : .blue)
                .frame(width: 29, height: 29)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.blue.opacity(0.14)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(saving || result != nil)
        .help(hint).accessibilityLabel(Text(hint))
    }

    private func alignment(_ column: Int) -> Alignment {
        guard rules[column].hasSuffix(":") else { return .leading }
        return rules[column].hasPrefix(":") ? .center : .trailing
    }

    var body: some View {
        let font = NSFont.systemFont(ofSize: 14, weight: .medium)
        let widths = rules.indices.map { col in
            rows.prefix(40).reduce(CGFloat(90)) { width, row in
                let sample = String(row[col].prefix(48)) as NSString
                return min(320, max(width, ceil(sample.size(withAttributes: [.font: font]).width) + 30))
            }
        }
        let total = widths.reduce(0,+)
        ScrollView(.horizontal) {
            VStack(spacing: 0) {
                ForEach(rows.indices, id: \.self) { r in
                    HStack(alignment: .top, spacing: 0) {
                        ForEach(rules.indices, id: \.self) { c in
                            Text(verbatim: rows[r][c])
                                .font(.system(size: 14, weight: r == 0 ? .semibold : .regular))
                                .monospacedDigit().lineSpacing(3).textSelection(.enabled)
                                .padding(.horizontal, 12).padding(.vertical, 10)
                                .frame(width: widths[c], alignment: alignment(c))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .background(r == 0 ? Color.blue.opacity(scheme == .dark ? 0.23 : 0.13)
                                : Color.primary.opacity(r.isMultiple(of: 2) ? 0.055 : 0.015))
                    .overlay(alignment: .bottom) { Divider() }
                }
            }
            .overlay {
                // Draw once across the entire table, including wrapped rows.
                HStack(spacing: 0) {
                    ForEach(widths.indices, id: \.self) { column in
                        Color.clear.frame(width: widths[column])
                            .overlay(alignment: .trailing) {
                                if column < widths.count - 1 {
                                    Rectangle().fill(Color.primary.opacity(0.19)).frame(width: 1)
                                }
                            }
                    }
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(0.14)))
            .padding(.bottom, 8)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: total, alignment: .leading)
        .padding(.top, 35)
        .overlay(alignment: .topTrailing) {
            downloadButton
                .opacity(hovered || saving || result != nil ? 1 : 0)
                .allowsHitTesting(hovered)
        }
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
        .preference(key: AnswerExtent.self, value: CGSize(width: total, height: 0))
    }
}
