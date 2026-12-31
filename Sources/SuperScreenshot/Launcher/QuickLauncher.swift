import AppKit
import SwiftUI

@MainActor
final class QuickLauncher: NSObject, ObservableObject, NSWindowDelegate {
    @Published private(set) var presented = false
    // Keep provisional IME text out of the field binding.
    @Published var committedQuery = "" {
        didSet {
            if query != committedQuery { query = committedQuery }
            if presented && !settings, case let .movie(title) = command, !title.isEmpty,
               movies?.title != title { beginMovies(title, delayed: true) }
        }
    }
    @Published var query = "" {
        didSet {
            guard oldValue != query else { return }
            command = QuickCommand.parse(query, engines: engines)
            if case .movie(let text) = command, !text.isEmpty, movies != nil {
                movies?.stop()
                movies = nil
            } else { collapseDetails() }
            panel?.wheel.stop()
            cancelPreview()
            selection = 0
            refreshResults()
        }
    }
    @Published var selection = 0
    @Published private(set) var history: [HistoryEntry] = []
    @Published private(set) var results: [LaunchApplication] = []
    @Published private(set) var indexing = false
    @Published private(set) var recording = false
    @Published private(set) var enabled = false
    @Published private(set) var customKey: CaptureShortcut?
    @Published private(set) var recordingKey = false
    var captureShortcut: () -> CaptureShortcut = { .defaultShortcut }
    var suspendCaptureKey: ((Bool) -> Void)?
    private var hotKey: GlobalHotKeyManager?
    private var suspended = false
    @Published private(set) var listening = false
    @Published var settings = false
    @Published var editingEngines = false
    @Published private(set) var engines: [WebEngine] = []
    @Published private(set) var movies: MovieLookup?
    @Published private(set) var chat: ChatSession?
    private var compactFrame: CGRect?
    @Published var browsingChats = false
    let chatHistory: ChatHistory
    lazy var makeChat: () -> ChatSession = { [chatHistory] in ChatSession(history: chatHistory) }

    func showChatHistory() {
        cancelRecordingKey()
        collapseDetails()
        settings = true
        browsingChats = true
    }

    func resumeChat(_ id: UUID) {
        let token = session
        chatHistory.load(id) { [weak self] record in
            guard let self, session == token, browsingChats else { return }
            browsingChats = false
            settings = false
            committedQuery = "ds"
            chat = ChatSession(history: chatHistory, record: record)
            expandPanel()
        }
    }

    var configureDeepSeek: (() -> Void)?
    var openWeb: (URL) -> Bool = { NSWorkspace.shared.open($0) }
    private(set) var command: QuickCommand?

    func saveEngines(_ list: [WebEngine]) {
        guard let data = try? JSONEncoder().encode(list) else { return }
        preferences.set(data, forKey: "launcher.engines")
        engines = list
        command = QuickCommand.parse(query, engines: engines)
        selection = 0
        refreshResults()
    }

    func executeCommand(_ command: QuickCommand) {
        switch command {
        case .calculation(let calculation):
            guard case .value(let result) = calculation else { return }
            board.clearContents()
            guard board.setString(result, forType: .string) else {
                errorText = L("剪贴板历史操作失败")
                return
            }
            hide()
        case .web(let url):
            if openWeb(url) { hide() } else { errorText = L("无法打开网页") }
        case .movie(let title):
            beginMovies(title, delayed: false)
        case .chat(let question):
            guard chat == nil else { return }
            cancelPreview()
            panel?.wheel.stop()
            let conversation = makeChat()
            chat = conversation
            expandPanel()
            if !question.isEmpty {
                conversation.draft = question
                conversation.send()
            }
        }
    }

    private func beginMovies(_ title: String, delayed: Bool) {
        movies?.stop()
        let lookup = MovieLookup(title)
        movies = lookup
        expandPanel()
        lookup.run(delayed: delayed)
    }

    // The visible body meets the menu bar. Only the transparent glow extends above it.
    private static func panelArea(in visible: CGRect) -> CGRect {
        CGRect(x: visible.minX + 10, y: visible.minY + 10,
               width: visible.width - 20, height: visible.height - 10)
    }

    private func expandPanel() {
        guard compactFrame == nil else { return }
        if let panel, let screen = panel.screen ?? NSScreen.main {
            let area = Self.panelArea(in: screen.visibleFrame)
            let body = panel.bodyFrame
            compactFrame = body
            let height = min(530, area.height)
            let y = max(area.minY, min(body.maxY - height, area.maxY - height))
            panel.resizeBody(CGRect(x: body.minX, y: y, width: body.width, height: height), animated: chat != nil)
        }
    }

    static func fittedChatFrame(_ body: CGRect, content: CGSize, visible: CGRect) -> CGRect {
        let area = Self.panelArea(in: visible)
        // Grow in steps so streaming a row doesn't move the panel for each token.
        func extent(_ needed: CGFloat, _ current: CGFloat, _ limit: CGFloat) -> CGFloat {
            let extra = max(0, needed - current)
            return min(limit, current + ceil(extra / 64) * 64)
        }
        let w = extent(content.width + 60, body.width, area.width)
        let h = extent(content.height + 228, body.height, area.height)
        let x = min(max(area.minX, floor(body.midX - w/2)), area.maxX - w)
        let y = min(max(area.minY, body.maxY - h), area.maxY - h)
        return CGRect(x: x, y: y, width: w, height: h)
    }

    func fitAnswer(_ size: CGSize, for conversation: ChatSession) {
        guard chat === conversation, !conversation.turns.isEmpty, let panel,
              let screen = panel.screen ?? NSScreen.main else { return }
        let base = panel.resizeTarget ?? panel.bodyFrame
        let target = Self.fittedChatFrame(base, content: size, visible: screen.visibleFrame)
        if target != base { panel.resizeBody(target, animated: true) }
    }

    func collapseDetails() {
        guard chat != nil || movies != nil || compactFrame != nil else { return }
        movies?.stop()
        movies = nil
        chat?.reset()
        chat = nil
        if let panel, let original = compactFrame {
            var target = original
            if panel.dragOrigin != nil {
                target.origin = CGPoint(x: panel.bodyFrame.minX, y: panel.bodyFrame.maxY - original.height)
            }
            panel.resizeBody(target)
        }
        compactFrame = nil
    }
    @Published var errorText: String?
    var canShow: () -> Bool = { true }
    private let preferences: UserDefaults
    private let board: NSPasteboard
    let archive: ClipboardArchive
    private var apps: [LaunchApplication] = []
    private var lastScan = Date.distantPast
    private var listener: GlobalCommandListener?
    private var timer: Timer?
    private var expiryTimer: Timer?
    private var lastChange = 0
    private var panel: LauncherPanel?
    private var draggedPositions: [NSValue: CGPoint] = [:]
    private var preview: NSPanel?
    private var previewTask: Task<Void, Never>?
    private var leaveTask: Task<Void, Never>?
    private var hovered: String?
    private var confirming = false
    private var session = 0
    private static let enabledKey = "launcher.enabled"
    private static let customKeyName = "launcher.customShortcut"
    private static let historyKey = "launcher.history"

    init(preferences: UserDefaults = .standard, board: NSPasteboard = .general,
         archive: ClipboardArchive = ClipboardArchive(), chatHistory: ChatHistory = ChatHistory()) {
        self.chatHistory = chatHistory
        self.preferences = preferences
        self.board = board
        self.archive = archive
        if let data = preferences.data(forKey: "launcher.engines"),
           let saved = try? JSONDecoder().decode([WebEngine].self, from: data) {
            engines = saved.filter { $0.valid(among: []) }
        }
        super.init()
    }

    func start() {
        if let data = preferences.data(forKey: Self.customKeyName) {
            customKey = try? JSONDecoder().decode(CaptureShortcut.self, from: data)
        }
        enabled = preferences.bool(forKey: Self.enabledKey)
        bindShortcut()
        if enabled {
            scanIfNeeded()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                guard let self, enabled, !suspended, panel == nil, canShow(), let screen = NSScreen.main else { return }
                _ = preparedPanel(in: screen.visibleFrame)
            }
        }
        if preferences.bool(forKey: Self.historyKey) { setRecording(true) }
        if preferences.bool(forKey: "launcher.historyUsed") { reload() }
    }

    func stop() {
        timer?.invalidate()
        expiryTimer?.invalidate()
        suspended = true
        hide()
        unbindShortcut()
    }

    private func unbindShortcut() {
        listener?.stop()
        listener = nil
        hotKey?.invalidate()
        hotKey = nil
        listening = false
    }

    func setEnabled(_ value: Bool) {
        enabled = value
        preferences.set(value, forKey: Self.enabledKey)
        if recordingKey { cancelRecordingKey() } else { bindShortcut() }
        if enabled { scanIfNeeded() }
    }

    func suspendShortcut(_ value: Bool) {
        suspended = value
        bindShortcut()
    }

    private func bindShortcut() {
        unbindShortcut()
        guard enabled, !suspended, !recordingKey else { return }
        if let key = customKey {
            let manager = GlobalHotKeyManager(identifier: 3)
            guard !key.conflicts(with: captureShortcut()), manager.register(key) else {
                manager.invalidate()
                errorText = L("快捷键已占用，请换一个")
                return
            }
            manager.onPressed = { [weak self] in self?.toggle() }
            hotKey = manager
            listening = true
        } else {
            let service = GlobalCommandListener(enabled: true, interval: 0.5, onTrigger: { [weak self] in
                self?.toggle()
            }, onStatus: { [weak self] _, active in self?.listening = active })
            listener = service
            service.start()
        }
    }

    func requestMonitoring() {
        if !CGRequestListenEventAccess(),
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") {
            NSWorkspace.shared.open(url)
        }
        listener?.refresh()
    }

    func beginRecordingKey() {
        guard !recordingKey else { return }
        errorText = nil
        unbindShortcut()
        recordingKey = true
        suspendCaptureKey?(true)
    }

    func cancelRecordingKey() {
        guard recordingKey else { return }
        recordingKey = false
        suspendCaptureKey?(false)
        bindShortcut()
    }

    func chooseKey(_ key: CaptureShortcut?) {
        if let key, key.conflicts(with: captureShortcut()) || key.modifiersRaw == 0 {
            errorText = L("快捷键已占用，请换一个")
            return
        }
        errorText = nil
        let previous = customKey
        customKey = key
        if recordingKey { cancelRecordingKey() } else { bindShortcut() }
        if enabled && key != nil && !listening {
            customKey = previous
            bindShortcut()
            return
        }
        if let key { preferences.set(try? JSONEncoder().encode(key), forKey: Self.customKeyName) }
        else { preferences.removeObject(forKey: Self.customKeyName) }
    }

    func setRecording(_ enabled: Bool) {
        timer?.invalidate()
        timer = nil
        recording = enabled
        preferences.set(enabled, forKey: Self.historyKey)
        guard enabled else { return }
        preferences.set(true, forKey: "launcher.historyUsed")
        lastChange = board.changeCount
        timer = Timer.scheduledTimer(withTimeInterval: 0.8, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        timer?.tolerance = 0.15
    }

    func poll() {
        guard recording, lastChange != board.changeCount else { return }
        lastChange = board.changeCount
        guard let payload = ClipboardPolicy.read(board), lastChange == board.changeCount else { return }
        enqueue(payload)
    }

    func didCopyScreenshot(_ image: CGImage) {
        guard recording else { return }
        lastChange = board.changeCount
        enqueue(.screenshot(image))
    }

    // Preserve user action order even when an earlier image is still being encoded.
    private var historyWork: Task<Void, Never>?

    private func changeHistory(_ action: @escaping @Sendable (ClipboardArchive) async throws -> [HistoryEntry]) {
        let previous = historyWork
        historyWork = Task(priority: .utility) { [weak self, archive] in
            await previous?.value
            do {
                let entries = try await action(archive)
                self?.update(entries)
            } catch { self?.errorText = L("剪贴板历史操作失败") }
        }
    }

    private func enqueue(_ payload: ClipPayload) {
        changeHistory { try await $0.record(payload) }
    }

    private func reload() {
        changeHistory { try await $0.list() }
    }

    private func update(_ items: [HistoryEntry]) {
        if items != history {
            panel?.wheel.stop()
            cancelPreview()
            if !searching { selection = 0 }
            history = items
        }
        expiryTimer?.invalidate()
        if let oldest = items.last {
            let delay = max(1, oldest.date.addingTimeInterval(ClipboardArchive.lifetime).timeIntervalSinceNow)
            expiryTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.reload() }
            }
        }
    }

    func remove(_ id: String? = nil) {
        cancelPreview()
        if id == nil {
            confirming = true
            defer { confirming = false }
            let alert = NSAlert()
            alert.messageText = L("清空剪贴板历史？")
            alert.informativeText = L("不会更改当前系统剪贴板。")
            alert.addButton(withTitle: L("取消"))
            alert.addButton(withTitle: L("清空"))
            guard alert.runModal() == .alertSecondButtonReturn else { return }
        }
        changeHistory { try await $0.delete(id) }
    }

    func restore(_ item: HistoryEntry) {
        let token = session
        Task {
            do {
                let bytes = try await archive.data(item.id)
                guard token == session else { return }
                let object: NSPasteboardWriting
                if item.isImage {
                    guard let image = NSImage(data: bytes) else { throw CocoaError(.fileReadCorruptFile) }
                    object = image
                } else {
                    object = String(decoding: bytes, as: UTF8.self) as NSString
                }
                board.clearContents()
                guard board.writeObjects([object]) else { throw CocoaError(.fileWriteUnknown) }
                lastChange = board.changeCount
                hide()
                if recording {
                    enqueue(item.isImage ? .encoded(bytes) : .text(String(decoding: bytes, as: UTF8.self)))
                }
            } catch { errorText = L("剪贴板历史操作失败") }
        }
    }

    var searching: Bool { !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private func refreshResults(preserveSelection: Bool = false) {
        let previous = preserveSelection && selection > 0 && results.indices.contains(selection)
            ? results[selection].url : nil
        results = searching && command == nil ? AppCatalog.matches(query, in: apps) : []
        if preserveSelection {
            selection = previous.flatMap { url in results.firstIndex { $0.url == url } } ?? 0
        }
    }

    func applyCatalog(_ list: [LaunchApplication]) {
        apps = list
        if searching { refreshResults(preserveSelection: true) }
    }

    private func scanIfNeeded() {
        guard !indexing, Date().timeIntervalSince(lastScan) > 30 else { return }
        indexing = true
        Task {
            let initial = apps.isEmpty
            let list = await Task.detached(priority: .utility) { [weak self] in
                AppCatalog.scan { partial in
                    guard initial else { return }
                    DispatchQueue.main.async { [weak self] in
                        guard let self, indexing, apps.count < partial.count else { return }
                        applyCatalog(partial)
                    }
                }
            }.value
            applyCatalog(list)
            lastScan = Date()
            indexing = false
        }
    }

    func open(_ app: LaunchApplication) {
        NSWorkspace.shared.openApplication(at: app.url, configuration: .init()) { [weak self] _, error in
            if error != nil { Task { @MainActor in self?.errorText = L("无法打开应用") } }
        }
        hide()
    }

    func returnToSearch() {
        cancelRecordingKey()
        settings = false
        scanIfNeeded()
    }

    func toggle() {
        if panel?.isVisible == true { hide(); return }
        guard canShow(), NSApp.modalWindow == nil else { return }
        if selection != 0 { selection = 0 }
        if settings == enabled { settings = !enabled }
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return }
        let p = prepareForPresentation(in: visible)
        p.makeKeyAndOrderFront(nil)
        if enabled { p.focusSearch() }
        if enabled { scanIfNeeded() }
        let token = session
        DispatchQueue.main.async { [weak self] in
            guard let self, session == token, panel?.isVisible == true else { return }
            poll()
            if preferences.bool(forKey: "launcher.historyUsed") { reload() }
        }
    }

    func prepareForPresentation(in visible: CGRect) -> LauncherPanel {
        presented = true
        let p = preparedPanel(in: visible)
        p.delegate = self
        (p.contentView as? LauncherSurface)?.setActive(true)
        return p
    }

    func preparedPanel(in visible: CGRect) -> LauncherPanel {
        let area = Self.panelArea(in: visible)
        let w = min(704, area.width)
        let h = min(300, area.height)
        let origin = draggedPositions[NSValue(rect: visible)] ?? CGPoint(
            x: (area.midX - w/2).rounded(), y: area.maxY - h)
        let frame = CGRect(origin: origin, size: CGSize(width: w, height: h))
            .insetBy(dx: -LauncherSurface.inset, dy: -LauncherSurface.inset)
        if let panel, panel.frame.size == frame.size {
            if panel.frame.origin != frame.origin { panel.setFrameOrigin(frame.origin) }
            return panel
        }
        panel?.contentView = nil
        let p = LauncherPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isMovable = true
        p.level = .floating
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.animationBehavior = .none
        p.hidesOnDeactivate = false
        p.sharingType = .readOnly
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.delegate = self
        p.launcher = self
        p.acceptsMouseMovedEvents = true
        let hosted = NSHostingView(rootView: LauncherView(model: self).frame(maxWidth: .infinity, maxHeight: .infinity))
        p.contentView = LauncherSurface(content: hosted, size: frame.size)
        panel = p
        p.contentView?.layoutSubtreeIfNeeded()
        return p
    }

    var captureRequested: (() -> Void)?

    func prepareForSnapshot() -> [WindowCandidate] {
        Self.snapshotCandidates([preview, panel].compactMap { $0 }.filter { $0.isVisible })
    }

    static func snapshotCandidates(_ windows: [NSWindow]) -> [WindowCandidate] {
        windows.filter { $0.sharingType != .none }.map { WindowCandidate(frame: ($0 as? LauncherPanel)?.bodyFrame ?? $0.frame) }
    }

    func hide() {
        endPresentation()
        if !enabled || suspended {
            panel?.contentView = nil
            panel = nil
        }
    }

    func rememberDrag(_ panel: LauncherPanel, in visible: CGRect) {
        defer { panel.dragOrigin = nil }
        let body = panel.bodyFrame
        guard let start = panel.dragOrigin, start != body.origin else { return }
        let area = Self.panelArea(in: visible)
        draggedPositions[NSValue(rect: visible)] = CGPoint(
            x: max(area.minX, min(body.minX, area.maxX - body.width)),
            y: max(area.minY, min(body.minY, area.maxY - body.height)))
    }

    func endPresentation() {
        collapseDetails()
        if let panel, let screen = panel.screen { rememberDrag(panel, in: screen.visibleFrame) }
        if presented { presented = false }
        session += 1
        cancelRecordingKey()
        cancelPreview()
        panel?.delegate = nil
        panel?.wheel.stop()
        (panel?.contentView as? LauncherSurface)?.setActive(false)
        panel?.orderOut(nil)
        panel?.endEditing(for: nil)
        if !committedQuery.isEmpty { committedQuery = "" }
        if !query.isEmpty { query = "" }
        if browsingChats { browsingChats = false }
        if editingEngines { editingEngines = false }
        if settings { settings = false }
    }

    func windowDidResignKey(_ notification: Notification) {
        if !confirming && notification.object as? NSPanel === panel { hide() }
    }

    func handleCaptureKey(_ event: NSEvent) -> Bool {
        guard !recordingKey, !suspended, captureShortcut().matches(event), let captureRequested else { return false }
        if !event.isARepeat { captureRequested() }
        return true
    }

    func handleKey(_ event: NSEvent) -> Bool {
        if recordingKey {
            if event.keyCode == 53 { cancelRecordingKey(); return true }
            let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
            guard !flags.isEmpty else {
                errorText = L("快捷键至少需要一个修饰键（⌘、⌃、⌥ 或 ⇧）")
                return true
            }
            chooseKey(CaptureShortcut(keyCode: event.keyCode, modifiersRaw: flags.rawValue,
                                      keyLabel: ShortcutRecorderController.label(for: event)))
            return true
        }
        if event.keyCode == 53 {
            if movies?.preview != nil { movies?.showPoster(nil); return true }
            if browsingChats { browsingChats = false; return true }
            if editingEngines { editingEngines = false; return true }
            if settings && enabled { returnToSearch() } else { hide() }
            return true
        }
        guard chat == nil, !settings, event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty else { return false }
        if (event.keyCode == 36 || event.keyCode == 76), let command {
            if !event.isARepeat { executeCommand(command) }
            return true
        }
        let count = searching ? results.count : history.count
        guard count > 0 else { return false }
        switch event.keyCode {
        case 36, 76:
            if searching { open(results[selection]) } else { restore(history[selection]) }
        case 123, 124, 125, 126:
            guard searching ? event.keyCode >= 125 : event.keyCode < 125 else { return false }
            panel?.wheel.stop()
            let delta = event.keyCode == 123 || event.keyCode == 126 ? -1 : 1
            selection = min(count - 1, max(0, selection + delta))
            cancelPreview()
        default: return false
        }
        return true
    }

    func hover(_ entry: HistoryEntry, inside: Bool) {
        guard inside else {
            guard hovered == entry.id else { return }
            hovered = nil
            previewTask?.cancel()
            deferDismissal()
            return
        }
        cancelPreview()
        guard entry.isImage else { return }
        hovered = entry.id
        previewTask = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: 200_000_000)
                guard let self, self.hovered == entry.id else { return }
                let image = try await self.archive.image(entry.id, thumbnail: false)
                guard !Task.isCancelled, self.hovered == entry.id, let panel = self.panel,
                      let screen = panel.screen else { return }
                let frame = PreviewPlacement.frame(image: CGSize(width: image.width, height: image.height),
                    scale: screen.backingScaleFactor, panel: panel.bodyFrame, visible: screen.visibleFrame)
                let pop = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
                pop.level = .floating
                pop.isOpaque = false
                pop.backgroundColor = .clear
                pop.hasShadow = true
                pop.sharingType = .readOnly
                pop.hidesOnDeactivate = false
                pop.acceptsMouseMovedEvents = true
                pop.contentView = NSHostingView(rootView: ImagePreview(image: image, size: frame.size,
                    hover: { [weak self] over in
                        if over { self?.leaveTask?.cancel() } else { self?.deferDismissal() }
                    }, copy: { [weak self] in self?.restore(entry) }))
                self.preview = pop
                panel.addChildWindow(pop, ordered: .above)
                pop.orderFrontRegardless()
            } catch {
                if !Task.isCancelled { self?.errorText = L("剪贴板历史操作失败") }
            }
        }
    }

    private func deferDismissal() {
        leaveTask?.cancel()
        guard preview != nil else { return }
        leaveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard !Task.isCancelled, let self, self.preview?.frame.contains(NSEvent.mouseLocation) != true else { return }
            self.cancelPreview()
        }
    }

    func cancelPreview() {
        hovered = nil
        previewTask?.cancel()
        leaveTask?.cancel()
        if let preview {
            panel?.removeChildWindow(preview)
            preview.orderOut(nil)
        }
        preview = nil
    }
}

final class LauncherPanel: NSPanel {
    weak var launcher: QuickLauncher?
    private(set) var resizeTarget: CGRect?
    private var resizing: Task<Void, Never>?

    func cancelResize() {
        resizing?.cancel()
        resizing = nil
        resizeTarget = nil
    }

    func resizeBody(_ rect: CGRect, animated: Bool = false) {
        cancelResize()
        let end = rect.insetBy(dx: -LauncherSurface.inset, dy: -LauncherSurface.inset)
        guard animated, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            setFrame(end, display: true)
            return
        }
        resizeTarget = rect
        let start = frame
        let began = CACurrentMediaTime()
        resizing = Task { [weak self] in
            while !Task.isCancelled, let self {
                let t = min(1, (CACurrentMediaTime() - began) / 0.20)
                if t >= 1 {
                    resizeTarget = nil
                    resizing = nil
                    setFrame(end, display: true)
                    return
                }
                let progress = 1 - pow(1 - t, 3)
                func mix(_ a: CGFloat, _ b: CGFloat) -> CGFloat { (a + (b - a) * progress).rounded() }
                let next = CGRect(x: mix(start.minX, end.minX), y: mix(start.minY, end.minY),
                                  width: mix(start.width, end.width), height: mix(start.height, end.height))
                if next != frame { setFrame(next, display: true) }
                try? await Task.sleep(nanoseconds: 16_000_000)
            }
        }
    }

    var dragOrigin: CGPoint?
    var bodyFrame: CGRect {
        frame.insetBy(dx: LauncherSurface.inset, dy: LauncherSurface.inset)
    }

    let wheel = HistoryWheel()
    private weak var observedStorage: NSTextStorage?

    func focusSearch() {
        guard !(firstResponder is NSTextView), let contentView else { return }
        func field(in view: NSView) -> NSTextField? {
            if let input = view as? NSTextField, input.isEditable { return input }
            for child in view.subviews {
                if let input = field(in: child) { return input }
            }
            return nil
        }
        if let input = field(in: contentView) { _ = makeFirstResponder(input) }
    }

    override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
        let result = super.makeFirstResponder(responder)
        let storage = (firstResponder as? NSTextView)?.textStorage
        if observedStorage !== storage {
            let center = NotificationCenter.default
            let name = NSTextStorage.didProcessEditingNotification
            if let old = observedStorage { center.removeObserver(self, name: name, object: old) }
            observedStorage = storage
            if let storage {
                center.addObserver(self, selector: #selector(searchTextChanged(_:)), name: name, object: storage)
            }
        }
        return result
    }

    @objc private func searchTextChanged(_ notification: Notification) {
        guard observedStorage?.editedMask.contains(.editedCharacters) == true else { return }
        // Read after the IME finishes updating its marked range. Never replace
        // the field editor or write the provisional string into its binding.
        DispatchQueue.main.async { [weak self] in
            guard let self, let editor = firstResponder as? NSTextView,
                  editor.isFieldEditor, let launcher, !launcher.settings, launcher.query != editor.string else { return }
            launcher.query = editor.string
        }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if launcher?.recordingKey != true, handleTextShortcut(event) { return true }
        return super.performKeyEquivalent(with: event)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func sendEvent(_ event: NSEvent) {
        if [.leftMouseDown, .rightMouseDown, .otherMouseDown].contains(event.type),
           !bodyFrame.contains(convertPoint(toScreen: event.locationInWindow)) {
            launcher?.hide()
            return
        }
        if event.type == .scrollWheel, let launcher {
            launcher.cancelPreview()
            launcher.movies?.showPoster(nil)
            if launcher.chat == nil, !launcher.settings, !launcher.searching, !launcher.history.isEmpty,
               let hit = contentView?.hitTest(event.locationInWindow),
               let view = (hit as? NSScrollView) ?? hit.enclosingScrollView,
               wheel.move(view, x: event.scrollingDeltaX, y: event.scrollingDeltaY,
                          precise: event.hasPreciseScrollingDeltas) { return }
        }
        if event.type == .keyDown, launcher?.handleCaptureKey(event) == true { return }
        if event.type == .keyDown, (firstResponder as? NSTextView)?.hasMarkedText() != true,
           launcher?.handleKey(event) == true { return }
        super.sendEvent(event)
    }
}

enum PreviewPlacement {
    static func frame(image: CGSize, scale: CGFloat, panel: CGRect, visible: CGRect) -> CGRect {
        let area = visible.insetBy(dx: 10, dy: 10)
        let below = panel.minY - area.minY - 10
        let above = area.maxY - panel.maxY - 10
        let natural = CGSize(width: image.width / scale, height: image.height / scale)
        let ratio = min(1, (area.width - 16) / natural.width, max(1, max(below, above) - 16) / natural.height)
        let w = floor(natural.width * ratio) + 16, h = floor(natural.height * ratio) + 16
        let x = min(max(panel.midX - w/2, area.minX), area.maxX - w)
        return CGRect(x: floor(x), y: below >= above ? panel.minY - h - 10 : panel.maxY + 10, width: w, height: h)
    }
}

// Accessory applications may not have an Edit menu to route standard shortcuts.
extension NSWindow {
    func handleTextShortcut(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.intersection([.command, .control, .option, .shift]) == .command,
              let editor = firstResponder as? NSTextView else { return false }
        switch event.charactersIgnoringModifiers?.lowercased() {
        case "v" where editor.isEditable: editor.paste(nil)
        case "x" where editor.isEditable: editor.cut(nil)
        case "c": editor.copy(nil)
        case "a": editor.selectAll(nil)
        default: return false
        }
        return true
    }
}
