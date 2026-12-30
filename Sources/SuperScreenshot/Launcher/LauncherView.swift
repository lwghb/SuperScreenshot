import SwiftUI
import AppKit

struct LauncherView: View {
    @ObservedObject var model: QuickLauncher
    @FocusState private var focused: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Group {
            if model.settings { LauncherSettings(model: model) }
            else { home }
        }
        .buttonStyle(.plain)
        .background(scheme == .dark ? Color(red: 0.125, green: 0.142, blue: 0.19) : Color(red: 0.95, green: 0.965, blue: 0.992))
        .clipShape(RoundedRectangle(cornerRadius: 21, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 21, style: .continuous).stroke(Color.primary.opacity(0.11)))
        .onAppear { if !model.settings { DispatchQueue.main.async { focused = true } } }
        .onChange(of: model.presented) { shown in if shown && !model.settings { focused = true } }
        .onChange(of: model.settings) { if !$0 { focused = true } }
    }

    private var home: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Image(systemName: "magnifyingglass").foregroundColor(.secondary).font(.system(size: 22))
                TextField(L("搜索应用…"), text: $model.committedQuery)
                    .textFieldStyle(.plain).font(.system(size: 21)).focused($focused)
                Button {
                    model.cancelPreview()
                    model.settings = true
                } label: {
                    Image(systemName: "gearshape").font(.system(size: 17))
                }.help(L("快捷启动设置"))
                Button("esc") { model.hide() }.keyBadge()
            }.padding(.horizontal, 22).frame(height: 68)
            Divider()
            Group {
                if model.searching { results }
                else { clipboard }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            HStack(spacing: 6) {
                if let error = model.errorText {
                    Button { model.errorText = nil } label: { Label(error, systemImage: "xmark.circle") }.foregroundColor(.red)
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
                    Text(model.searching ? "↑" : "←").keyBadge()
                    Text(model.searching ? "↓" : "→").keyBadge()
                    Text(L("选择")).padding(.trailing, 10)
                    Text("↵").keyBadge()
                    Text(model.searching ? L("打开") : L("复制并收起"))
                }
            }.font(.system(size: 12)).foregroundColor(.secondary).padding(.horizontal, 22).frame(height: 44)
        }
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
                        LazyHStack(spacing: 12) {
                            ForEach(Array(model.history.enumerated()), id: \.element.id) { index, item in
                                HistoryCard(item: item, selected: index == model.selection, model: model)
                                    .id(item.id)
                            }
                        }.padding(.horizontal, 24)
                    }.onChange(of: model.selection) { index in
                        if model.history.indices.contains(index) { scroll.scrollTo(model.history[index].id) }
                    }.onChange(of: model.presented) { shown in
                        if shown, let first = model.history.first { scroll.scrollTo(first.id, anchor: .leading) }
                    }.onChange(of: model.history.first) { first in
                        if let first { scroll.scrollTo(first.id, anchor: .leading) }
                    }
                }
            }
        }.padding(.bottom, 16)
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
                                }.id(index)
                            }
                        }.padding(10)
                    }.onChange(of: model.selection) { scroll.scrollTo($0) }
                    .onChange(of: model.query) { _ in scroll.scrollTo(0, anchor: .top) }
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
            let base = dark
                ? [Color(red: 0.07, green: 0.37, blue: 0.60), Color(red: 0.17, green: 0.23, blue: 0.53), Color(red: 0.39, green: 0.17, blue: 0.57)]
                : [Color(red: 0.72, green: 0.95, blue: 1), Color(red: 0.78, green: 0.86, blue: 1), Color(red: 0.92, green: 0.79, blue: 1)]
            shape.fill(LinearGradient(colors: base, startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(shape.stroke(LinearGradient(colors: [.cyan, .blue, .purple, .pink],
                    startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 2))
                .shadow(color: Color.cyan.opacity(dark ? 0.55 : 0.32), radius: 4, x: -2, y: -1)
                .shadow(color: Color.purple.opacity(dark ? 0.65 : 0.35), radius: 4, x: 2, y: 1)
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
