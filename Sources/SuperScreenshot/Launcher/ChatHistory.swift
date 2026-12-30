import SwiftUI

struct ChatRecord: Codable, Identifiable, Sendable {
    let id: UUID
    let modified: Date
    let turns: [ChatTurn]
    let error: String?
}

@MainActor
final class ChatHistory: ObservableObject {
    struct Summary: Identifiable {
        let id: UUID
        let date: Date
        let title: String
    }
    @Published private(set) var entries: [Summary] = []
    @Published var failed = false
    private let directory: URL
    private let queue = DispatchQueue(label: "SuperScreenshot.chat-history", qos: .utility)

    init(directory: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("SuperScreenshot/DeepSeekHistory", isDirectory: true)) {
        self.directory = directory
    }

    private func perform(_ action: @escaping @Sendable (URL) throws -> Void) {
        queue.async { [weak self, directory] in
            do { try action(directory) }
            catch { DispatchQueue.main.async { [weak self] in self?.failed = true } }
        }
    }

    func save(_ record: ChatRecord) {
        guard !record.turns.isEmpty else { return }
        perform { root in
            let manager = FileManager.default
            try manager.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            var folder = root
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try folder.setResourceValues(values)
            let file = root.appendingPathComponent(record.id.uuidString + ".json")
            try JSONEncoder().encode(record).write(to: file, options: .atomic)
            try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        }
    }

    nonisolated private static func files(_ root: URL) throws -> [URL] {
        guard FileManager.default.fileExists(atPath: root.path) else { return [] }
        return try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil).filter {
            $0.pathExtension == "json" && UUID(uuidString: $0.deletingPathExtension().lastPathComponent) != nil
        }
    }

    func refresh() {
        failed = false
        perform { [weak self] root in
            var rows: [Summary] = []
            var corrupt = false
            for url in try Self.files(root) {
                guard let record = try? JSONDecoder().decode(ChatRecord.self, from: Data(contentsOf: url)),
                      record.id.uuidString == url.deletingPathExtension().lastPathComponent,
                      let first = record.turns.first else { corrupt = true; continue }
                rows.append(Summary(id: record.id, date: record.modified, title: String(first.question.prefix(100))))
            }
            let sorted = rows.sorted { $0.date > $1.date }
            let hadErrors = corrupt
            DispatchQueue.main.async { [weak self] in
                self?.entries = sorted
                if hadErrors { self?.failed = true }
            }
        }
    }

    func load(_ id: UUID, completion: @escaping @MainActor @Sendable (ChatRecord) -> Void) {
        perform { root in
            let data = try Data(contentsOf: root.appendingPathComponent(id.uuidString + ".json"))
            let record = try JSONDecoder().decode(ChatRecord.self, from: data)
            guard record.id == id else { throw CocoaError(.fileReadCorruptFile) }
            DispatchQueue.main.async { completion(record) }
        }
    }

    func delete(_ id: UUID?) {
        perform { root in
            for url in try Self.files(root) where id == nil || id?.uuidString == url.deletingPathExtension().lastPathComponent {
                try FileManager.default.removeItem(at: url)
            }
        }
        refresh()
    }
}

struct ChatHistoryView: View {
    @ObservedObject var store: ChatHistory
    @ObservedObject var model: QuickLauncher
    @State private var clearing = false

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                Button { model.browsingChats = false } label: { Image(systemName: "chevron.backward").padding(7) }
                Text(L("问答历史")).font(.headline)
                HStack(spacing: 4) { LauncherIcon(brand: .deepSeek, size: 24); Text("DeepSeek").foregroundColor(.secondary) }
                Spacer().overlay(LauncherDragArea())
                if !store.entries.isEmpty {
                    Button(clearing ? L("取消") : L("清空")) { clearing.toggle() }
                    if clearing {
                        Button(L("确认清空")) { store.delete(nil); clearing = false }.foregroundColor(.red)
                    }
                }
            }
            if store.failed { Text(L("问答历史操作失败")).foregroundColor(.red) }
            if store.entries.isEmpty {
                Text(L("暂无问答记录")).foregroundColor(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 7) {
                        ForEach(store.entries) { entry in
                            HStack {
                                Button { model.resumeChat(entry.id) } label: {
                                    HStack(spacing: 12) {
                                        Image(systemName: "bubble.left").foregroundColor(.blue)
                                        Text(verbatim: entry.title).lineLimit(1)
                                        Spacer()
                                        Text(entry.date.formatted(date: .abbreviated, time: .shortened))
                                            .font(.caption).foregroundColor(.secondary)
                                    }.contentShape(Rectangle())
                                }
                                Button { store.delete(entry.id) } label: {
                                    Image(systemName: "trash").padding(6)
                                }.help(L("删除"))
                            }.padding(.horizontal, 12).frame(height: 42)
                                .background(RoundedRectangle(cornerRadius: 9).fill(Color.primary.opacity(0.06)))
                        }
                    }
                }
            }
        }.padding(22).onAppear { store.refresh() }
    }
}
