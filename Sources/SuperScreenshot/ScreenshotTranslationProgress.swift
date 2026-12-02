import AppKit
import NaturalLanguage
import SwiftUI
import Translation

@MainActor
final class ScreenshotTranslationProgress {
    private let panel: NSPanel
    private var completion: ((Result<[String], Error>) -> Void)?

    init(
        screen: NSScreen, lines: [ScreenshotTranslationLine], preferences: ScreenshotTranslationPreferences,
        completion: @escaping (Result<[String], Error>) -> Void
    ) {
        self.completion = completion
        let frame = screen.visibleFrame
        panel = NSPanel(
            contentRect: CGRect(x: frame.midX - 170, y: frame.midY - 62, width: 340, height: 124),
            styleMask: [.titled, .utilityWindow],
            backing: .buffered,
            defer: false
        )
        panel.title = L("Translate")
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 4)
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false

        let progress = VStack(spacing: 16) {
            ProgressView(L("Translating screenshot…"))
            Button(L("Cancel")) { [weak self] in self?.finish(.failure(CancellationError())) }
                .keyboardShortcut(.cancelAction)
        }
        .padding(20)
        .frame(width: 340, height: 124)

        let receive: @MainActor (Result<[String], Error>) -> Void = { [weak self] result in
            self?.finish(result)
        }
        let content: AnyView
        if preferences.usesModel {
            content = AnyView(progress.task {
                do {
                    let translations = try await ScreenshotTranslation.translateWithModel(lines, preferences: preferences)
                    receive(.success(translations))
                } catch {
                    receive(.failure(error))
                }
            })
        } else if #available(macOS 15.0, *) {
            content = AnyView(progress.modifier(SystemScreenshotTranslation(
                lines: lines, preferences: preferences, receive: receive
            )))
        } else {
            content = AnyView(progress.task {
                receive(.failure(ScreenshotTranslationError.systemUnavailable))
            })
        }
        panel.contentView = NSHostingView(rootView: content)
    }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    func dismiss() {
        completion = nil
        panel.orderOut(nil)
        panel.contentView = nil
    }

    private func finish(_ result: Result<[String], Error>) {
        let callback = completion
        dismiss()
        callback?(result)
    }
}

@available(macOS 15.0, *)
private struct SystemScreenshotTranslation: ViewModifier {
    let lines: [ScreenshotTranslationLine]
    let preferences: ScreenshotTranslationPreferences
    let receive: @MainActor (Result<[String], Error>) -> Void

    func body(content: Content) -> some View {
        let targetCode = preferences.direction.target(custom: preferences.customTarget)
        let sourceCode = preferences.direction.source
            ?? NLLanguageRecognizer.dominantLanguage(for: lines.map(\.text).joined(separator: "\n"))?.rawValue
        let source = sourceCode.map { Locale.Language(identifier: $0) }
        let target = Locale.Language(identifier: targetCode)
        let lines = lines
        let receive = receive
        let translate: @Sendable (TranslationSession) async -> Void = { session in
            if let sourceCode, sourceCode == targetCode {
                await receive(.success(lines.map(\.text)))
                return
            }
            do {
                let requests = lines.map { TranslationSession.Request(sourceText: $0.text) }
                let translations = try await session.translations(from: requests).map(\.targetText)
                guard translations.count == lines.count, translations.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else {
                    throw ScreenshotTranslationError.invalidSystemResponse
                }
                await receive(.success(translations))
            } catch {
                await receive(.failure(error))
            }
        }
        return content.translationTask(source: source, target: target, action: translate)
    }
}
