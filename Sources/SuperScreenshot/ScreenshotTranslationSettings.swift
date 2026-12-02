import AppKit
import SwiftUI

@MainActor
final class ScreenshotTranslationSettingsController: NSWindowController {
    init() {
        let panel = NSPanel(
            contentRect: CGRect(x: 0, y: 0, width: 530, height: 320),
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
            window.contentView = NSHostingView(rootView: ScreenshotTranslationSettingsView(
                close: { [weak window] in window?.close() }
            ))
        }
        super.showWindow(sender)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(sender)
    }
}

private struct ScreenshotTranslationSettingsView: View {
    @State private var preferences = ScreenshotTranslationPreferences()
    @State private var key = ""
    @State private var keyWasLoaded = false
    @State private var errorMessage: String?
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    Text(L("Direction")).frame(width: 135, alignment: .leading)
                    HStack {
                        Picker("", selection: $preferences.direction) {
                            Text(L("English → Chinese")).tag(ScreenshotTranslationDirection.englishToChinese)
                            Text(L("Chinese → English")).tag(ScreenshotTranslationDirection.chineseToEnglish)
                            Text(L("Detect source language")).tag(ScreenshotTranslationDirection.automatic)
                        }
                        .labelsHidden()
                        Button {
                            preferences.direction = preferences.direction == .englishToChinese
                                ? .chineseToEnglish : .englishToChinese
                        } label: {
                            Image(systemName: "arrow.left.arrow.right")
                        }
                        .help(L("Swap English and Chinese"))
                        .disabled(preferences.direction == .automatic)
                    }
                }
                if preferences.direction == .automatic {
                    HStack(spacing: 12) {
                        Text(L("Target language")).frame(width: 135, alignment: .leading)
                        Picker("", selection: $preferences.customTarget) {
                            ForEach(ScreenshotTranslationPreferences.supportedTargets, id: \.self) { code in
                                Text(Locale.current.localizedString(forIdentifier: code) ?? code).tag(code)
                            }
                        }
                        .labelsHidden()
                    }
                }
                HStack(spacing: 12) {
                    Text(L("Translation engine")).frame(width: 135, alignment: .leading)
                    Picker("", selection: $preferences.usesModel) {
                        Text(L("System Translation")).tag(false)
                        Text(L("Custom Model")).tag(true)
                    }
                    .labelsHidden()
                }
                if preferences.usesModel {
                    HStack(spacing: 12) {
                        Text(L("API endpoint")).frame(width: 135, alignment: .leading)
                        TextField("https://example.com/v1/chat/completions", text: $preferences.endpoint)
                    }
                    HStack(spacing: 12) {
                        Text(L("Model name")).frame(width: 135, alignment: .leading)
                        TextField(L("Model name"), text: $preferences.model)
                    }
                    HStack(spacing: 12) {
                        Text(L("API key")).frame(width: 135, alignment: .leading)
                        SecureField(L("Optional"), text: $key)
                    }
                }
            }
            Text(engineDescription)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if let errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                Spacer()
                Button(L("Cancel"), action: close)
                    .keyboardShortcut(.cancelAction)
                Button(L("Save"), action: save)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 530)
        .frame(minHeight: 315, alignment: .topLeading)
        .task { loadKey() }
        .onChange(of: preferences.endpoint) { _ in loadKey() }
        .onChange(of: preferences.usesModel) { _ in loadKey() }
    }

    private func loadKey() {
        key = ""
        keyWasLoaded = false
        guard preferences.usesModel, let endpoint = try? preferences.modelURL() else { return }
        do {
            key = try ScreenshotTranslationPreferences.readKey(for: endpoint)
            keyWasLoaded = true
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private var engineDescription: String {
        if preferences.usesModel {
            return L("Model translation sends recognized text to the configured endpoint. The key is stored in Keychain.")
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
                    try ScreenshotTranslationPreferences.saveKey(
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
