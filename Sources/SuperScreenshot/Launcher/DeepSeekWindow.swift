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

    init(stream: @escaping Stream = DeepSeekChat.stream) {
        self.stream = stream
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
            } catch {
                guard !Task.isCancelled, let self, turns.last?.id == turn.id else { return }
                self.error = (error as? ChatFailure ?? .interrupted).message
                busy = false
            }
        }
    }

    func stop() {
        work?.cancel()
        work = nil
        if busy { error = L("已停止") }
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

@MainActor
final class DeepSeekWindow: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private var session: ChatSession?
    var configure: (() -> Void)?

    func show(_ question: String) {
        if !question.isEmpty { window?.close() }
        if window == nil {
            let chat = ChatSession()
            let panel = ChatPanel(contentRect: CGRect(x: 0, y: 0, width: 620, height: 500),
                                 styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
            panel.isReleasedWhenClosed = false
            panel.title = "DeepSeek"
            panel.contentView = NSHostingView(rootView: ChatView(chat: chat, configure: { [weak self] in
                self?.configure?()
            }))
            panel.minSize = CGSize(width: 480, height: 340)
            panel.center()
            panel.delegate = self
            session = chat
            window = panel
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        if !question.isEmpty {
            session?.draft = question
            session?.send()
        }
    }

    func windowWillClose(_ notification: Notification) {
        session?.reset()
        session = nil
        window = nil
    }
}

private final class ChatPanel: NSWindow {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        handleTextShortcut(event) || super.performKeyEquivalent(with: event)
    }
}

private struct ChatView: View {
    @ObservedObject var chat: ChatSession
    let configure: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Label("DeepSeek", systemImage: "bubble.left.and.bubble.right.fill").font(.headline)
                Spacer()
                Button(L("Translation Settings…"), action: configure)
                Button(L("新对话")) { chat.reset(); focused = true }
            }.padding(16)
            Divider()
            if chat.turns.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "text.bubble").font(.system(size: 34)).foregroundColor(.blue)
                    Text(L("输入问题，按回车发送给 DeepSeek")).foregroundColor(.secondary)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                transcript
            }
            if let error = chat.error {
                HStack {
                    Text(error).foregroundColor(.red)
                    Spacer()
                    if !chat.turns.isEmpty && chat.draft.isEmpty { Button(L("重试")) { chat.retry() } }
                }.padding(.horizontal, 16).padding(.bottom, 10)
            }
            Divider()
            HStack(spacing: 12) {
                TextField(L("输入问题…"), text: $chat.draft).textFieldStyle(.roundedBorder)
                    .focused($focused).onSubmit { chat.send() }
                if chat.busy {
                    Button(L("停止")) { chat.stop() }
                } else {
                    Button(L("发送")) { chat.send(); focused = true }
                        .disabled(chat.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .buttonStyle(.borderedProminent)
                }
            }.padding(16)
        }.onAppear { focused = true }
    }

    private var transcript: some View {
        ScrollViewReader { scroll in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    ForEach(chat.turns) { turn in
                        Text(verbatim: turn.question).textSelection(.enabled).padding(12)
                            .background(RoundedRectangle(cornerRadius: 12).fill(Color.blue.opacity(0.14)))
                            .frame(maxWidth: .infinity, alignment: .trailing)
                        if !turn.answer.isEmpty {
                            Text(verbatim: turn.answer).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                            Button(L("复制")) {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(turn.answer, forType: .string)
                            }.buttonStyle(.link)
                        }
                    }
                    if chat.busy { ProgressView().controlSize(.small) }
                    Color.clear.frame(height: 1).id("bottom")
                }.padding(18)
            }.onChange(of: chat.turns.last?.answer) { _ in scroll.scrollTo("bottom", anchor: .bottom) }
        }
    }
}
