import SwiftUI

struct LauncherSettings: View {
    @ObservedObject var model: QuickLauncher
    @Environment(\.colorScheme) private var scheme

    private var needsPermission: Bool {
        model.enabled && model.customKey == nil && !model.listening && !model.recordingKey
    }

    private var surface: some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(scheme == .dark ? Color.white.opacity(0.066) : Color.white.opacity(0.94))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.primary.opacity(0.075)))
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button { model.returnToSearch() } label: {
                    Image(systemName: "chevron.backward").font(.system(size: 13, weight: .semibold))
                        .frame(width: 27, height: 27).background(Circle().fill(Color.secondary.opacity(0.12)))
                }.help(L("返回搜索"))
                Text(L("快捷启动设置")).font(.system(size: 18, weight: .semibold))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .overlay(LauncherDragArea())
                if let error = model.errorText {
                    Button { model.errorText = nil } label: {
                        Label(error, systemImage: "exclamationmark.circle").foregroundColor(.red)
                            .font(.system(size: 12)).lineLimit(2)
                    }
                }
                Button { model.showChatHistory() } label: {
                    Label(L("问答历史"), systemImage: "clock.arrow.circlepath").font(.system(size: 13)).foregroundColor(.blue)
                }
                Button {
                    model.cancelRecordingKey()
                    model.editingEngines = true
                } label: {
                    Label(L("网页搜索"), systemImage: "globe").font(.system(size: 13)).foregroundColor(.blue)
                }
                Button { model.hide() } label: {
                    Text(L("完成")).font(.system(size: 13, weight: .medium)).foregroundColor(.white)
                        .padding(.horizontal, 16).frame(height: 28)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.blue))
                }
            }.frame(height: 56)
            VStack(spacing: 0) {
                settingRow(icon: "bolt.fill", color: .blue, name: L("快捷启动"),
                           detail: L("在任意应用中唤起搜索和剪贴板"),
                           value: Binding(get: { model.enabled }, set: { model.setEnabled($0) }))
                Divider().padding(.leading, 62)
                HStack(spacing: 12) {
                    Image(systemName: "keyboard").font(.system(size: 16)).foregroundColor(.secondary).frame(width: 34)
                    Text(L("唤起快捷键")).font(.system(size: 13, weight: .medium))
                    Spacer(minLength: 2)
                    if needsPermission {
                        Button(L("允许输入监控")) { model.requestMonitoring() }
                            .foregroundColor(.blue).font(.system(size: 12, weight: .medium))
                    }
                    HStack(spacing: 2) {
                        choice(L("双击 ⌘"), selected: model.customKey == nil && !model.recordingKey) {
                            model.chooseKey(nil)
                        }.help(L("双击 Command 打开快捷面板"))
                        choice(model.recordingKey ? L("请按下新的快捷键组合") : model.customKey?.title ?? L("自定义…"),
                               selected: model.customKey != nil || model.recordingKey) {
                            if model.recordingKey { model.cancelRecordingKey() } else { model.beginRecordingKey() }
                        }
                    }.padding(3).background(RoundedRectangle(cornerRadius: 9).fill(Color.secondary.opacity(0.13)))
                }.padding(.horizontal, 16).frame(height: 48)
            }.background(surface)
            Spacer().frame(height: 12)
            settingRow(icon: "doc.on.clipboard.fill", color: Color(red: 0.02, green: 0.63, blue: 0.57),
                       name: L("剪贴板历史"), detail: L("仅本机保存 · 最近 60 条 · 最长 7 天 · 上限 100 MB"),
                       value: Binding(get: { model.recording }, set: { model.setRecording($0) }))
                .background(surface)
            HStack(spacing: 16) {
                ForEach(["bd", "gg", "ds", "db", "="], id: \.self) { key in
                    HStack(spacing: 6) {
                        Text(verbatim: key).font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(0.08)))
                        Text(verbatim: ["bd": L("百度"), "gg": "Google", "ds": "DeepSeek", "db": L("豆瓣评分"), "=": L("计算器")][key] ?? "")
                    }
                }
            }.font(.system(size: 12)).foregroundColor(.secondary).frame(height: 42)
        }.padding(.horizontal, 22).padding(.bottom, 8).frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func settingRow(icon: String, color: Color, name: String, detail: String, value: Binding<Bool>) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 17, weight: .medium)).foregroundColor(.white)
                .frame(width: 34, height: 34)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(LinearGradient(colors: [color.opacity(0.78), color], startPoint: .top, endPoint: .bottom)))
            VStack(alignment: .leading, spacing: 4) {
                Text(name).font(.system(size: 14, weight: .semibold))
                Text(detail).font(.system(size: 12)).foregroundColor(.secondary).lineLimit(2)
            }
            Spacer()
            Toggle(name, isOn: value).toggleStyle(LauncherSwitch())
        }.padding(.horizontal, 16).frame(height: 64)
    }

    private func choice(_ label: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label).font(.system(size: 12, weight: selected ? .semibold : .regular))
                .foregroundColor(selected ? .primary : .secondary)
                .padding(.horizontal, 9).frame(minWidth: 83, minHeight: 26)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(selected ? (scheme == .dark ? Color.white.opacity(0.18) : Color.white) : Color.clear)
                    .shadow(color: .black.opacity(selected ? 0.12 : 0), radius: 2, y: 1))
                .contentShape(Rectangle())
        }
    }
}

private struct LauncherSwitch: ToggleStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            Capsule()
                .fill(configuration.isOn ? Color.blue : Color.secondary.opacity(0.28))
                .frame(width: 40, height: 24)
                .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                    Circle().fill(Color.white).shadow(color: .black.opacity(0.18), radius: 1, y: 1)
                        .frame(width: 20, height: 20).padding(2)
                }
                .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: configuration.isOn)
        }
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.switch)
        }
    }
}

struct WebEngineSettings: View {
    @ObservedObject var model: QuickLauncher
    @State private var keyword = ""
    @State private var template = ""
    @State private var invalid = false

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Button { model.editingEngines = false } label: { Image(systemName: "chevron.backward").padding(6) }
                Text(L("网页搜索")).font(.headline).frame(maxWidth: .infinity, alignment: .leading)
                    .overlay(LauncherDragArea())
                Text("ds · DeepSeek").foregroundColor(.secondary)
            }
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(WebEngine.builtins + model.engines) { engine in
                        HStack {
                            Text(engine.keyword).bold().frame(width: 80, alignment: .leading)
                            Text(engine.template).lineLimit(1).foregroundColor(.secondary)
                            Spacer()
                            if !WebEngine.builtins.contains(engine) {
                                Button(L("删除")) { model.saveEngines(model.engines.filter { $0 != engine }) }
                                    .foregroundColor(.red)
                            }
                        }.padding(9).background(RoundedRectangle(cornerRadius: 8).fill(Color.secondary.opacity(0.09)))
                    }
                }
            }
            HStack {
                TextField(L("关键词"), text: $keyword).frame(width: 96)
                TextField("https://example.com/search?q={query}", text: $template).onSubmit(add)
                Button(L("添加"), action: add).foregroundColor(.blue)
            }.textFieldStyle(.roundedBorder)
            Text(invalid ? L("关键词重复或格式错误，请检查网址") : L("用 {query} 表示搜索内容，仅支持 HTTPS"))
                .font(.caption).foregroundColor(invalid ? .red : .secondary)
        }.padding(22)
    }

    private func add() {
        let engine = WebEngine(keyword: keyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
                               template: template.trimmingCharacters(in: .whitespacesAndNewlines))
        guard engine.valid(among: model.engines) else { invalid = true; return }
        model.saveEngines(model.engines + [engine])
        keyword = ""
        template = ""
        invalid = false
    }
}
