import AppKit
import SwiftUI

@MainActor
final class ChatSession: ObservableObject {
    @Published var draft = ""
    @Published private(set) var turns: [ChatTurn] = []
    @Published private(set) var busy = false
    @Published private(set) var error: String?
    private var work: Task<Void, Never>?
    typealias Stream = @Sendable (String, [ChatTurn], @MainActor @Sendable (String) -> Void) async throws -> Void
    private let stream: Stream

    private let history: ChatHistory?
    private let id: UUID

    init(history: ChatHistory? = nil, record: ChatRecord? = nil, stream: @escaping Stream = DeepSeekChat.stream) {
        self.stream = stream
        self.history = history
        id = record?.id ?? UUID()
        turns = record?.turns ?? []
        error = record?.error
    }

    private func persist() {
        history?.save(ChatRecord(id: id, modified: Date(), turns: turns, error: error))
    }

    func send() {
        let question = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !busy, !question.isEmpty else { return }
        guard question.count <= 8000 else { error = L("问题最多 8000 字"); return }
        let past = turns
        let turn = ChatTurn(question: question)
        turns.append(turn)
        busy = true
        draft = ""
        error = nil
        work = Task { [weak self, stream] in
            do {
                try await stream(question, past) { [weak self] fragment in
                    guard let self, busy, turns.last?.id == turn.id else { return }
                    turns[turns.count - 1].answer += fragment
                }
                guard !Task.isCancelled, let self, turns.last?.id == turn.id else { return }
                turns[turns.count - 1].complete = true
                busy = false
                persist()
            } catch {
                guard !Task.isCancelled, let self, turns.last?.id == turn.id else { return }
                self.error = (error as? ChatFailure ?? .interrupted).message
                busy = false
                persist()
            }
        }
    }

    func stop() {
        work?.cancel()
        work = nil
        if busy { error = L("已停止"); persist() }
        busy = false
    }

    func reset() {
        stop()
        turns.removeAll()
        error = nil
        draft = ""
    }

    func retry() {
        guard !busy, let last = turns.last else { return }
        draft = last.question
        if !last.complete { turns.removeLast() }
        send()
    }
}

struct ChatOptionButtons: View {
    @AppStorage(ChatOptions.thinkingKey) private var thinking = false
    @AppStorage(ChatOptions.searchKey) private var search = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 8) {
            option(L("深度思考"), icon: "brain", enabled: $thinking)
            option(L("联网搜索"), icon: "globe", enabled: $search)
        }
    }

    private func option(_ title: String, icon: String, enabled: Binding<Bool>) -> some View {
        let active = enabled.wrappedValue
        let tint: Color = scheme == .dark ? .cyan : .blue
        return Button { enabled.wrappedValue.toggle() } label: {
            HStack(spacing: 5) {
                Image(systemName: icon)
                Text(title).lineLimit(1)
                if active { Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)) }
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundColor(active ? tint : .primary)
            .padding(.horizontal, 11).frame(height: 30)
            .background(Capsule().fill(active ? tint.opacity(0.14) : Color.primary.opacity(0.06)))
            .overlay(Capsule().stroke(active ? tint.opacity(0.6) : Color.primary.opacity(0.12)))
        }.buttonStyle(.plain).accessibilityAddTraits(active ? .isSelected : [])
    }
}

struct InlineChat: View {
    @ObservedObject var chat: ChatSession
    let history: () -> Void
    let newChat: () -> Void
    let configure: () -> Void
    @Environment(\.colorScheme) private var scheme

    private var dark: Bool { scheme == .dark }
    private var accent: LinearGradient {
        LinearGradient(colors: [.cyan, .blue, .indigo, .purple], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                DeepSeekIcon(size: 36)
                Text("DeepSeek").font(.system(size: 16, weight: .semibold, design: .rounded))
                if chat.busy { ProgressView().controlSize(.small) }
                Spacer()
                ChatOptionButtons().disabled(chat.busy)
                Button(action: history) {
                    Image(systemName: "clock.arrow.circlepath").padding(6)
                }.help(L("问答历史"))
                Button(action: newChat) {
                    Label(L("新对话"), systemImage: "square.and.pencil").font(.system(size: 12, weight: .medium))
                        .padding(.horizontal, 11).padding(.vertical, 7)
                        .background(Capsule().fill(Color.primary.opacity(0.07)))
                }
            }.padding(.horizontal, 22).frame(height: 56)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if chat.turns.isEmpty {
                            DeepSeekIcon(size: 60)
                                .frame(maxWidth: .infinity).padding(.top, 38)
                            Text(L("输入问题，按回车发送给 DeepSeek")).foregroundColor(.secondary)
                                .frame(maxWidth: .infinity)
                        }
                        ForEach(chat.turns) { turn in
                            turnView(turn)
                        }
                        Color.clear.frame(height: 1).id("bottom")
                    }.padding(.horizontal, 22).padding(.top, 4)
                }
                .onChange(of: chat.turns.last?.answer) { _ in proxy.scrollTo("bottom", anchor: .bottom) }
            }
            if let error = chat.error {
                HStack {
                    Text(error).foregroundColor(.red)
                    Spacer()
                    Button(L("Translation Settings…"), action: configure)
                    if !chat.turns.isEmpty && chat.draft.isEmpty { Button(L("重试")) { chat.retry() } }
                }.font(.system(size: 12)).padding(.horizontal, 22).padding(.vertical, 6)
            }
            composer
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(LinearGradient(colors: [Color.blue.opacity(dark ? 0.09 : 0.04), .clear, Color.purple.opacity(0.07)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing))
    }

    private func turnView(_ turn: ChatTurn) -> some View {
        VStack(alignment: .leading, spacing: 13) {
            Text(verbatim: turn.question).textSelection(.enabled)
                .font(.system(size: 14, weight: .medium)).lineSpacing(4)
                .padding(.horizontal, 15).padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 15).fill(Color.blue.opacity(dark ? 0.22 : 0.11)))
                .overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(accent.opacity(0.4)))
                .frame(maxWidth: .infinity, alignment: .trailing).padding(.leading, 40)
            if !turn.answer.isEmpty {
                Text(verbatim: turn.answer).font(.system(size: 15)).lineSpacing(6)
                    .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(turn.answer, forType: .string)
                } label: {
                    Label(L("复制"), systemImage: "doc.on.doc").font(.system(size: 12)).foregroundColor(.secondary)
                }
            }
        }
    }

    private var composer: some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return HStack(alignment: .center, spacing: 12) {
            ZStack(alignment: .topLeading) {
                if chat.draft.isEmpty {
                    Text(chat.turns.isEmpty ? L("输入问题…") : L("继续追问…"))
                        .font(.system(size: 14)).foregroundColor(.secondary).padding(.leading, 5).allowsHitTesting(false)
                }
                FollowUpEditor(chat: chat).frame(height: 42)
            }
            Button {
                if chat.busy { chat.stop() } else { chat.send() }
            } label: {
                Image(systemName: chat.busy ? "stop.fill" : "arrow.up")
                    .font(.system(size: 16, weight: .bold)).foregroundColor(.white)
                    .frame(width: 35, height: 35).background(Circle().fill(accent))
                    .shadow(color: .blue.opacity(0.32), radius: 6)
            }.help(chat.busy ? L("停止") : L("发送")).accessibilityLabel(chat.busy ? L("停止") : L("发送"))
        }
        .padding(13)
        .background(shape.fill(dark ? Color.black.opacity(0.22) : Color.white))
        .overlay(shape.strokeBorder(accent.opacity(0.8), lineWidth: 1.3))
        .shadow(color: Color.indigo.opacity(0.11), radius: 10)
        .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 18)
    }
}

private struct FollowUpEditor: NSViewRepresentable {
    @ObservedObject var chat: ChatSession
    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        let editor = FollowUpTextView()
        editor.chat = chat
        editor.isRichText = false
        editor.drawsBackground = false
        editor.font = .systemFont(ofSize: 14)
        editor.textColor = .labelColor
        editor.insertionPointColor = .labelColor
        editor.isVerticallyResizable = true
        editor.autoresizingMask = [.width]
        editor.textContainer?.widthTracksTextView = true
        editor.textContainer?.containerSize = CGSize(width: 1, height: CGFloat.greatestFiniteMagnitude)
        scroll.documentView = editor
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let editor = scroll.documentView as? FollowUpTextView,
              !editor.hasMarkedText(), editor.string != chat.draft else { return }
        editor.string = chat.draft
    }
}

final class FollowUpTextView: NSTextView {
    weak var chat: ChatSession?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, let window, chat != nil else { return }
            _ = window.makeFirstResponder(self)
        }
    }

    override func didChangeText() {
        super.didChangeText()
        if !hasMarkedText() { chat?.draft = string }
    }

    override func keyDown(with event: NSEvent) {
        if (event.keyCode == 36 || event.keyCode == 76), !hasMarkedText() {
            if event.modifierFlags.contains(.shift) { insertNewline(nil) }
            else if !event.isARepeat {
                chat?.draft = string
                chat?.send()
            }
            return
        }
        super.keyDown(with: event)
    }
}

/// Shared original-color artwork from the reference launcher's deepseek.png.
struct DeepSeekIcon: View {
    let size: CGFloat

    static let artwork: NSImage? = {
        var url = Bundle.main.url(forResource: "DeepSeek", withExtension: "png")
        #if DEBUG
        // SwiftPM tests and swift run do not use the packaged .app layout.
        if url == nil {
            let source = URL(fileURLWithPath: #filePath)
            let root = (0..<4).reduce(source) { path, _ in path.deletingLastPathComponent() }
            url = root.appendingPathComponent("AppBundle/Assets/DeepSeek.png")
        }
        #endif
        return url.flatMap { NSImage(contentsOf: $0) }
    }()

    var body: some View {
        Group {
            if let image = Self.artwork {
                Image(nsImage: image).renderingMode(.original).resizable().scaledToFit()
            } else {
                Image(systemName: "bubble.left.and.bubble.right")
            }
        }.frame(width: size, height: size).accessibilityHidden(true)
    }
}
