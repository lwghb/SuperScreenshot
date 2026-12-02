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
        let size = ScreenshotTranslationProgressView.size
        panel = NSPanel(
            contentRect: CGRect(
                x: frame.midX - size.width / 2, y: frame.midY - size.height / 2, width: size.width, height: size.height
            ),
            styleMask: [.titled, .utilityWindow, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.title = L("Translate")
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 4)
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false

        let progress = ScreenshotTranslationProgressView(usesModel: preferences.usesModel, blockCount: lines.count) {
            [weak self] in self?.finish(.failure(CancellationError()))
        }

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

private struct ScreenshotTranslationProgressView: View {
    static let size = CGSize(width: 366, height: 196)

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hasAppeared = false
    let usesModel: Bool
    let blockCount: Int
    let cancel: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion)) { timeline in
                let seconds = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 12)
                signal(phase: reduceMotion ? 0 : seconds)
            }
            .frame(width: 64, height: 64)
            .accessibilityHidden(true)

            VStack(spacing: 4) {
                Text(L(usesModel ? "AI is refining the translation…" : "Translating screenshot…"))
                    .font(.system(size: 20, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Text(LF("%lld text blocks recognized", Int64(blockCount)))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color(red: 0.69, green: 0.77, blue: 0.91))
            }
            .accessibilityElement(children: .combine)

            Button(L("Cancel"), action: cancel)
                .keyboardShortcut(.cancelAction)
                .controlSize(.small)
                .buttonStyle(.bordered)
        }
        .foregroundStyle(.white)
        .opacity(reduceMotion || hasAppeared ? 1 : 0)
        .scaleEffect(reduceMotion || hasAppeared ? 1 : 0.94)
        .onAppear {
            withAnimation(reduceMotion ? nil : .spring(response: 0.38, dampingFraction: 0.78)) {
                hasAppeared = true
            }
        }
        .padding(.horizontal, 20)
        .frame(width: Self.size.width, height: Self.size.height)
        .background {
            ZStack {
                Color(red: 0.06, green: 0.08, blue: 0.14)
                RadialGradient(
                    colors: [Color(red: 0.21, green: 0.27, blue: 0.55), .clear],
                    center: UnitPoint(x: 0.5, y: 0.14), startRadius: 0, endRadius: 154
                )
            }
        }
        .environment(\.colorScheme, .dark)
    }

    private func signal(phase: Double) -> some View {
        let pulse = 0.5 + sin(phase * 2 * .pi / 3) * 0.5
        let cyan = Color(red: 0.40, green: 0.93, blue: 1)
        let violet = Color(red: 0.65, green: 0.56, blue: 1)

        return ZStack {
            Circle()
                .fill(violet.opacity(0.12 + pulse * 0.16))
                .blur(radius: 12)
                .scaleEffect(1.03 + 0.10 * pulse)
            Circle().strokeBorder(Color.white.opacity(0.16), lineWidth: 1)
            Circle().fill(
                LinearGradient(
                    colors: [violet.opacity(0.22), cyan.opacity(0.11)],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                )
            )
            .padding(5)
            Circle()
                .trim(from: 0.05, to: 0.78)
                .stroke(
                    AngularGradient(colors: [.clear, violet, cyan, .clear], center: .center),
                    style: StrokeStyle(lineWidth: 2.5, lineCap: .round)
                )
                .rotationEffect(.degrees(phase * 120))
                .shadow(color: cyan.opacity(0.65), radius: 6)
                .padding(1)
            Circle()
                .trim(from: 0.16, to: 0.43)
                .stroke(violet.opacity(0.72), style: StrokeStyle(lineWidth: 1, lineCap: .round))
                .rotationEffect(.degrees(32 - phase * 90))
                .padding(6)
            Circle()
                .fill(cyan)
                .frame(width: 4, height: 4)
                .shadow(color: cyan.opacity(0.8), radius: 4)
                .offset(y: -31)
                .rotationEffect(.degrees(38 + phase * 120))
            Image(systemName: usesModel ? "sparkles" : "text.bubble")
                .font(.system(size: 25, weight: .medium))
                .foregroundStyle(.white)
                .scaleEffect(0.95 + 0.10 * pulse)
        }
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
