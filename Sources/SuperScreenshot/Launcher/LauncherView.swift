import SwiftUI
import AppKit

struct LauncherView: View {
    @ObservedObject var model: QuickLauncher
    @FocusState private var focused: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Group {
            if model.browsingChats { ChatHistoryView(store: model.chatHistory, model: model) }
            else if model.editingEngines { WebEngineSettings(model: model) }
            else if model.settings { LauncherSettings(model: model) }
            else { home }
        }
        .buttonStyle(.plain)
        .background(scheme == .dark ? Color(red: 0.125, green: 0.142, blue: 0.19) : Color(red: 0.95, green: 0.965, blue: 0.992))
        .clipShape(RoundedRectangle(cornerRadius: 21, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 21, style: .continuous).stroke(Color.primary.opacity(0.11)))
        .onAppear { DispatchQueue.main.async { if !model.settings && model.chat == nil { focused = true } } }
        .onChange(of: model.presented) { shown in if shown && !model.settings && model.chat == nil { focused = true } }
        .onChange(of: model.settings) { if !$0 && model.chat == nil { focused = true } }
    }

    private var home: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Image(systemName: "magnifyingglass").foregroundColor(.secondary).font(.system(size: 22))
                    .overlay(LauncherDragArea().padding(-10))
                TextField("", text: $model.committedQuery).accessibilityLabel(L("搜索应用…"))
                    .textFieldStyle(.plain).font(.system(size: 21)).focused($focused)
                Button {
                    model.collapseDetails()
                    model.cancelPreview()
                    model.settings = true
                } label: {
                    Image(systemName: "gearshape").font(.system(size: 17))
                }.help(L("快捷启动设置"))
                Button("esc") { model.hide() }.keyBadge()
            }.padding(.horizontal, 22).frame(height: 68)
                .overlay(alignment: .top) { LauncherDragArea().frame(height: 16) }
                .overlay(alignment: .bottom) { LauncherDragArea().frame(height: 16) }
            Divider()
            if let movies = model.movies {
                MovieResults(lookup: movies) { model.executeCommand(.web($0)) }
            } else if let chat = model.chat {
                InlineChat(chat: chat, fit: { model.fitAnswer($0, for: chat) }, history: { model.showChatHistory() }, newChat: {
                    model.collapseDetails()
                    model.committedQuery = "ds "
                    DispatchQueue.main.async { focused = true }
                }, configure: {
                    model.hide()
                    model.configureDeepSeek?()
                })
            } else {
                standardContent
            }
        }
    }

    @ViewBuilder private var standardContent: some View {
        Group {
            if let command = model.command {
                HStack(spacing: 0) {
                    Button { model.executeCommand(command) } label: {
                        Label {
                            Text(command.title).lineLimit(2).minimumScaleFactor(0.7)
                        } icon: { command.icon }
                            .font(.system(size: 16, weight: .medium))
                            .padding(.horizontal, 20).frame(maxWidth: .infinity, alignment: .leading)
                            .frame(height: 54).contentShape(Rectangle())
                    }.disabled(!command.actionable)
                    if case .chat = command { ChatOptionButtons().padding(.trailing, 14) }
                }
                .background(RoundedRectangle(cornerRadius: 11).fill(Color.accentColor.opacity(0.18)))
                .padding(12).frame(maxHeight: .infinity, alignment: .top)
            } else if model.searching { results }
            else { clipboard }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
        Divider()
        HStack(spacing: 6) {
            if let error = model.errorText {
                Button { model.errorText = nil } label: { Label(error, systemImage: "xmark.circle") }.foregroundColor(.red)
            } else if let command = model.command {
                Text(command.keywordHint)
            } else if model.searching {
                Text(LF("%ld 个结果", model.results.count))
            } else {
                Button { model.setRecording(!model.recording) } label: {
                    Label(model.recording ? L("剪贴板记录中") : L("启用剪贴板历史"),
                          systemImage: model.recording ? "pause.circle" : "play.circle")
                }.help(model.recording ? L("暂停记录") : L("启用剪贴板历史"))
            }
            Spacer()
            Group {
                if model.command == nil {
                    Text(model.searching ? "↑" : "←").keyBadge()
                    Text(model.searching ? "↓" : "→").keyBadge()
                    Text(L("选择")).padding(.trailing, 10)
                }
                if model.command?.actionable != false {
                    Text("↵").keyBadge()
                    Text(model.command?.action ?? (model.searching ? L("打开") : L("复制并收起")))
                }
            }
        }.font(.system(size: 12)).foregroundColor(.secondary).padding(.horizontal, 22).frame(height: 44)
    }

    private var clipboard: some View {
        VStack(spacing: 0) {
            HStack {
                Text(L("最近复制")).font(.system(size: 14, weight: .semibold))
                Spacer()
                if !model.history.isEmpty {
                    Button(L("清空")) { model.remove() }.foregroundColor(.secondary)
                }
            }.padding(.horizontal, 24).frame(height: 43)
            if model.history.isEmpty {
                Button { if !model.recording { model.settings = true } } label: {
                    Label(model.recording ? L("暂无复制记录") : L("启用剪贴板历史"), systemImage: "doc.on.clipboard")
                }.foregroundColor(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { scroll in
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 0) {
                            ForEach(Array(model.history.enumerated()), id: \.element.id) { index, item in
                                HistoryCard(item: item, selected: index == model.selection, model: model)
                                    // Include the gutters in scrollTo's target, including on reopen.
                                    .padding(.leading, index == 0 ? 24 : 6)
                                    .padding(.trailing, index == model.history.count - 1 ? 24 : 6)
                                    .id(item.id)
                            }
                        }.padding(.vertical, 7)
                    }.onChange(of: model.selection) { index in
                        if model.history.indices.contains(index) { scroll.scrollTo(model.history[index].id, anchor: index == 0 ? .leading : nil) }
                    }.onChange(of: model.presented) { shown in
                        if shown, let first = model.history.first { scroll.scrollTo(first.id, anchor: .leading) }
                    }.onChange(of: model.history.first) { first in
                        if let first { scroll.scrollTo(first.id, anchor: .leading) }
                    }
                }
            }
        }.padding(.bottom, 8)
    }

    private var results: some View {
        VStack(spacing: 0) {
            if model.results.isEmpty {
                Text(model.indexing ? L("正在索引应用…") : L("未找到应用")).foregroundColor(.secondary)
            } else {
                ScrollViewReader { scroll in
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(Array(model.results.enumerated()), id: \.element.url) { index, app in
                                Button { model.open(app) } label: {
                                    HStack(spacing: 12) {
                                        Image(nsImage: NSWorkspace.shared.icon(forFile: app.url.path)).resizable().frame(width: 36, height: 36)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(app.title).font(.system(size: 15, weight: .medium)).lineLimit(1)
                                            Text(app.url.lastPathComponent).font(.system(size: 12)).foregroundColor(.secondary).lineLimit(1)
                                        }
                                        Spacer()
                                        if index == model.selection { Image(systemName: "return").foregroundColor(.secondary) }
                                    }.padding(.horizontal, 16).frame(height: 52).contentShape(Rectangle())
                                    .background(RoundedRectangle(cornerRadius: 11).fill(index == model.selection ? Color.accentColor.opacity(0.22) : Color.clear))
                                }
                            }
                        }.padding(10)
                    }.onChange(of: model.selection) { index in
                        // Use ForEach's URL identity for scrolling too. An index can
                        // refer to an entirely different app on the next keystroke.
                        if model.results.indices.contains(index) { scroll.scrollTo(model.results[index].url) }
                    }
                    .onChange(of: model.query) { _ in
                        if let first = model.results.first { scroll.scrollTo(first.url, anchor: .top) }
                    }
                }
            }
        }
    }
}

private extension View {
    func keyBadge() -> some View {
        font(.system(size: 12)).foregroundColor(.secondary).padding(.horizontal, 6).frame(height: 20)
            .background(RoundedRectangle(cornerRadius: 5).fill(Color.secondary.opacity(0.08)))
            .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color.secondary.opacity(0.2)))
    }
}

private struct HistoryCard: View {
    let item: HistoryEntry
    let selected: Bool
    let model: QuickLauncher
    @State private var thumbnail: CGImage?
    @State private var over = false
    @Environment(\.colorScheme) private var scheme
    @ViewBuilder private var cardBackground: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        if selected {
            let dark = scheme == .dark
            let base = dark ? Color(red: 0.20, green: 0.26, blue: 0.35)
                            : Color(red: 0.88, green: 0.93, blue: 1)
            shape.fill(base)
                .overlay(shape.stroke(Color.blue.opacity(0.85), lineWidth: 1.4))
                .shadow(color: Color.blue.opacity(dark ? 0.28 : 0.18), radius: 3)
        } else {
            shape.fill(scheme == .dark ? Color.white.opacity(0.08) : Color.white)
                .overlay(shape.stroke(over ? Color.accentColor : Color.secondary.opacity(0.2), lineWidth: 1.2))
        }
    }

    var body: some View {
        Button { model.restore(item) } label: {
            VStack(alignment: .leading, spacing: 6) {
                Group {
                    if let text = item.excerpt {
                        Text(text).font(.system(size: 13)).lineLimit(4).multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(4)
                    } else if let thumbnail {
                        Image(decorative: thumbnail, scale: 1).resizable().scaledToFit().frame(maxWidth: .infinity)
                    } else {
                        Image(systemName: "photo").foregroundColor(.secondary).frame(maxWidth: .infinity)
                    }
                }.frame(height: 76).clipShape(RoundedRectangle(cornerRadius: 8))
                HStack(spacing: 6) {
                    Image(systemName: item.isImage ? "photo" : "text.alignleft")
                    if model.presented { HistoryAgeLabel(copied: item.date) }
                    Spacer()
                    if selected { Image(systemName: "return").foregroundColor(scheme == .dark ? .white : .blue) }
                }.font(.system(size: 11)).foregroundColor(.secondary).padding(.horizontal, 4)
            }.padding(8).frame(width: 155, height: 120)
            .background(cardBackground)
            .contentShape(Rectangle())
        }
        .overlay(alignment: .topTrailing) {
            if over {
                Button { model.remove(item.id) } label: {
                    Image(systemName: "xmark.circle.fill").symbolRenderingMode(.palette).foregroundStyle(.white, .black.opacity(0.65))
                        .font(.system(size: 17))
                }.padding(5).help(L("删除"))
            }
        }
        .onHover { inside in
            over = inside
            model.hover(item, inside: inside)
        }
        .contextMenu { Button(L("删除")) { model.remove(item.id) } }
        .task(id: item.id) {
            guard item.isImage else { return }
            thumbnail = try? await model.archive.image(item.id, thumbnail: true)
        }
    }
}

struct ImagePreview: View {
    let image: CGImage
    let size: CGSize
    let hover: (Bool) -> Void
    let copy: () -> Void

    var body: some View {
        Button(action: copy) {
            Image(decorative: image, scale: 1).resizable().scaledToFit()
                .frame(width: max(1, size.width - 16), height: max(1, size.height - 16))
                .background(Color.secondary.opacity(0.1))
                .overlay(alignment: .topLeading) {
                    Text("\(image.width) × \(image.height)").font(.system(size: 12, weight: .medium))
                        .foregroundColor(.white).padding(6).background(.black.opacity(0.65)).cornerRadius(6).padding(6)
                }.clipped().cornerRadius(9).padding(8)
        }.buttonStyle(.plain).background(.regularMaterial).cornerRadius(16).onHover(perform: hover)
    }
}

/// Limit native window dragging to explicit header regions, outside the editor and buttons.
struct LauncherDragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> DragView { DragView() }
    func updateNSView(_ view: DragView, context: Context) {}

    final class DragView: NSView {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func resetCursorRects() {
            addCursorRect(bounds, cursor: .openHand)
        }

        override func mouseDown(with event: NSEvent) {
            guard let panel = window as? LauncherPanel else { return }
            panel.launcher?.cancelPreview()
            panel.launcher?.movies?.showPoster(nil)
            panel.wheel.stop()
            panel.cancelResize()
            panel.dragOrigin = panel.bodyFrame.origin
            panel.performDrag(with: event)
        }
    }
}

private extension QuickCommand {
    var title: String {
        switch self {
        case .calculation(.value(let value)): value
        case .calculation(.invalid): L("请输入完整有效的算式")
        case .calculation(.divisionByZero): L("不能除以零")
        case .movie: L("豆瓣评分")
        case .chat(let prompt): prompt.isEmpty ? L("打开 DeepSeek 问答") : L("发送给 DeepSeek")
        case .web(let url): LF("在浏览器打开 %@", url.host ?? "")
        }
    }
    var actionable: Bool {
        if case .calculation(.value) = self { return true }
        if case .calculation = self { return false }
        return true
    }
    var keywordHint: String {
        switch self {
        case .calculation: L("计算器")
        case .web: L("网页搜索")
        case .movie: L("豆瓣评分")
        case .chat: "DeepSeek"
        }
    }
    var action: String {
        if case .calculation = self { return L("复制并收起") }
        if case .chat(let prompt) = self, !prompt.isEmpty { return L("发送") }
        return L("打开")
    }
    @ViewBuilder var icon: some View {
        switch self {
        case .calculation:
            Image(systemName: actionable ? "equal.circle.fill" : "exclamationmark.circle")
                .font(.system(size: 23)).foregroundColor(actionable ? .accentColor : .orange)
        case .movie: LauncherIcon(brand: .douban, size: 26)
        case .chat: LauncherIcon(brand: .deepSeek, size: 32)
        case .web(let url):
            switch url.host {
            case "www.baidu.com": LauncherIcon(brand: .baidu, size: 26)
            case "www.google.com": LauncherIcon(brand: .google, size: 26)
            default: Image(systemName: "globe")
            }
        }
    }
}
