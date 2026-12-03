import AppKit
import SwiftUI

@MainActor
final class ScreenshotTranslationSettingsController: NSWindowController {
    init() {
        let panel = ScreenshotTranslationSettingsPanel(
            contentRect: CGRect(x: 0, y: 0, width: ScreenshotTranslationSettingsView.width, height: 210),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        panel.title = L("Translation Settings…").replacingOccurrences(of: "…", with: "")
        panel.isReleasedWhenClosed = false
        super.init(window: panel)
        panel.center()
    }

    required init?(coder: NSCoder) { nil }

    override func showWindow(_ sender: Any?) {
        guard let window else { return }
        if !window.isVisible {
            let hosting = NSHostingView(rootView: ScreenshotTranslationSettingsView(
                close: { [weak window] in window?.close() },
                resize: { [weak self] height in self?.fitContent(height: height) }
            ))
            window.contentView = hosting
            fitContent(height: hosting.fittingSize.height)
        }
        super.showWindow(sender)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(sender)
    }

    private func fitContent(height: CGFloat) {
        guard let window, height > 0 else { return }
        let frame = window.frame
        let fittedHeight = window.frameRect(forContentRect: CGRect(
            x: 0, y: 0, width: ScreenshotTranslationSettingsView.width, height: ceil(height)
        )).height
        guard abs(fittedHeight - frame.height) >= 1 else { return }
        let bottom = max(frame.maxY - fittedHeight, window.screen?.visibleFrame.minY ?? -.infinity)
        window.setFrame(CGRect(x: frame.minX, y: bottom, width: frame.width, height: fittedHeight), display: true)
    }
}

private final class ScreenshotTranslationSettingsPanel: NSPanel {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
        if modifiers == .command, event.charactersIgnoringModifiers?.lowercased() == "v",
           let editor = firstResponder as? NSTextView, editor.isEditable {
            // Accessory apps may have no Edit menu to route Command-V.
            editor.paste(self)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

private struct SettingsHeight: PreferenceKey {
    static let defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private struct ScreenshotTranslationSettingsView: View {
    static let width: CGFloat = 440

    @State private var preferences = ScreenshotTranslationPreferences()
    @State private var provider: ScreenshotTranslationProvider?
    @State private var key = ""
    @State private var keyWasLoaded = false
    @State private var errorMessage: String?
    let close: () -> Void
    let resize: @MainActor (CGFloat) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                sectionTitle("Direction")
                Picker(L("Direction"), selection: $preferences.direction) {
                    Text(L("EN → ZH")).accessibilityLabel(Text(L("English → Chinese")))
                        .tag(ScreenshotTranslationDirection.englishToChinese)
                    Text(L("ZH → EN")).accessibilityLabel(Text(L("Chinese → English")))
                        .tag(ScreenshotTranslationDirection.chineseToEnglish)
                    Text(L("Auto-detect")).accessibilityLabel(Text(L("Detect source language")))
                        .tag(ScreenshotTranslationDirection.automatic)
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                if preferences.direction == .automatic {
                    field("Target language") {
                        Picker(L("Target language"), selection: $preferences.customTarget) {
                            ForEach(ScreenshotTranslationPreferences.supportedTargets, id: \.self) { code in
                                Text(Locale.current.localizedString(forIdentifier: code) ?? code).tag(code)
                            }
                        }
                        .labelsHidden()
                    }
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                sectionTitle("Translation engine")
                Picker(L("Translation engine"), selection: $preferences.usesModel) {
                    Text(L("System Translation")).tag(false)
                    Text(L("Custom Model")).tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                if preferences.usesModel {
                    field("API provider") {
                        Picker(L("API provider"), selection: providerSelection) {
                            Text(L("Custom endpoint")).tag(nil as ScreenshotTranslationProvider?)
                            ForEach(ScreenshotTranslationProvider.allCases, id: \.self) { provider in
                                Text(provider.name).tag(Optional(provider))
                            }
                        }
                        .labelsHidden()
                    }
                    field("API endpoint") {
                        TextField(L("API endpoint"), text: editableEndpoint,
                                  prompt: Text("https://example.com/v1/chat/completions"))
                    }
                    field("Model name") {
                        TextField(L("Model name"), text: $preferences.model)
                    }
                    if preferences.reasoningProvider != nil {
                        field("Deep Thinking") {
                            Toggle(L("Deep Thinking"), isOn: $preferences.deepThinking)
                                .toggleStyle(.switch)
                                .labelsHidden()
                        }
                    }
                    field("API key") {
                        SecureField(L("API key"), text: $key, prompt: Text(L("Optional")))
                    }
                }

                Text(engineDescription)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Divider()
            HStack {
                Spacer()
                Button(L("Cancel"), action: close)
                    .keyboardShortcut(.cancelAction)
                Button(L("Save"), action: save)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
        .frame(width: Self.width)
        .fixedSize()
        .background {
            GeometryReader { geometry in
                Color.clear.preference(key: SettingsHeight.self, value: geometry.size.height)
            }
        }
        .onPreferenceChange(SettingsHeight.self) { height in
            Task { @MainActor in resize(height) }
        }
        .task {
            provider = inferredProvider
            loadKey()
        }
        .onChange(of: preferences.usesModel) { _ in
            errorMessage = nil
            loadKey()
        }
    }

    private func sectionTitle(_ key: String) -> some View {
        Text(L(key)).font(.subheadline.weight(.semibold))
    }

    private func field<Content: View>(_ key: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 10) {
            Text(L(key)).frame(width: 110, alignment: .leading)
            content().frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var providerSelection: Binding<ScreenshotTranslationProvider?> {
        Binding(get: { provider }, set: { selection in
            provider = selection
            guard let selection else { return }
            let previousEndpoint = preferences.endpoint
            preferences.apply(selection)
            errorMessage = nil
            if preferences.endpoint != previousEndpoint {
                loadKey()
            }
        })
    }

    private var editableEndpoint: Binding<String> {
        Binding(get: { preferences.endpoint }, set: { endpoint in
            guard endpoint != preferences.endpoint else { return }
            preferences.endpoint = endpoint
            provider = inferredProvider
            loadKey()
        })
    }

    private var inferredProvider: ScreenshotTranslationProvider? {
        let endpoint = preferences.endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        return ScreenshotTranslationProvider.allCases.first { $0.configuration.endpoint == endpoint }
    }

    private func loadKey() {
        key = ""
        keyWasLoaded = false
        guard preferences.usesModel, let endpoint = try? preferences.modelURL() else { return }
        do {
            key = try ScreenshotTranslationKeyStore.applicationStore().readKey(for: endpoint)
            keyWasLoaded = true
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private var engineDescription: String {
        if preferences.usesModel {
            return L("Model translation sends recognized text to the configured endpoint. The key is saved locally on this Mac.")
        }
        return L("System translation runs on this Mac and requires macOS 15 or later. Some languages require a download.")
    }

    private func save() {
        do {
            preferences.endpoint = preferences.endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
            preferences.model = preferences.model.trimmingCharacters(in: .whitespacesAndNewlines)
            if preferences.usesModel {
                let endpoint = try preferences.modelURL()
                if keyWasLoaded || !key.isEmpty {
                    try ScreenshotTranslationKeyStore.applicationStore().saveKey(
                        key.trimmingCharacters(in: .whitespacesAndNewlines), for: endpoint
                    )
                }
            }
            preferences.save()
            close()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
