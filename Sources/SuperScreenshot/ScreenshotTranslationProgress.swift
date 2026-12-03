import AppKit
import NaturalLanguage
import SwiftUI
import Translation

@MainActor
final class ScreenshotTranslationProgress {
    private weak var host: NSHostingView<AnyView>?
    private let cancel: () -> Void

    init(canvas: NSView, cancel: @escaping () -> Void) {
        self.cancel = cancel
        let view = NSHostingView(rootView: AnyView(ScreenshotTranslationProgressView(stage: .recognizing, cancel: cancel)))
        view.frame = canvas.bounds
        view.autoresizingMask = [.width, .height]
        canvas.addSubview(view)
        host = view
    }

    func translate(
        lines: [ScreenshotTranslationLine], preferences: ScreenshotTranslationPreferences,
        receive: @escaping @MainActor (Result<[String], Error>) -> Void
    ) {
        let counter = TranslationParagraphProgress(total: lines.count)
        let progress = ScreenshotTranslationProgressView(
            stage: .translating(usesModel: preferences.usesModel, counter: counter), cancel: cancel
        )
        if preferences.usesModel {
            host?.rootView = AnyView(progress.task {
                do {
                    let translations = try await ScreenshotTranslation.translateWithModel(
                        lines, preferences: preferences, report: counter.update
                    )
                    try Task.checkCancellation()
                    receive(.success(translations))
                } catch {
                    if !Task.isCancelled { receive(.failure(error)) }
                }
            })
        } else if #available(macOS 15.0, *) {
            host?.rootView = AnyView(progress.modifier(SystemScreenshotTranslation(
                lines: lines, preferences: preferences, report: counter.update, receive: receive
            )))
        }
    }

    func showComposition() {
        host?.rootView = AnyView(ScreenshotTranslationProgressView(stage: .composing, cancel: cancel))
    }

    func dismiss() {
        host?.removeFromSuperview()
        host = nil
    }
}

@MainActor
private final class TranslationParagraphProgress: ObservableObject {
    @Published private(set) var completed = 0
    let total: Int

    init(total: Int) { self.total = total }

    func update(_ count: Int) {
        let bounded = min(total, count)
        if bounded > completed { completed = bounded }
    }
}

private struct TranslationParagraphProgressView: View {
    @ObservedObject var progress: TranslationParagraphProgress
    let showsDetail: Bool

    var body: some View {
        let count = LF("Translated %lld / %lld paragraphs", Int64(progress.completed), Int64(progress.total))
        VStack(spacing: showsDetail ? 5 : 2) {
            if showsDetail && progress.completed == 0 {
                Text(L("Waiting for the first paragraph…"))
            }
            Text(count)
                .monospacedDigit()
            ProgressView(value: Double(progress.completed), total: Double(max(1, progress.total)))
                .progressViewStyle(.linear)
                .tint(Color(red: 0.51, green: 0.83, blue: 1))
                .accessibilityLabel(Text(count))
                .frame(maxWidth: 180)
        }
        .font(.system(size: showsDetail ? 12 : 10, weight: .medium))
        .foregroundStyle(Color(red: 0.77, green: 0.82, blue: 0.91))
        .lineLimit(1)
        .minimumScaleFactor(0.72)
    }
}

private enum TranslationStage {
    case recognizing
    case translating(usesModel: Bool, counter: TranslationParagraphProgress)
    case composing

    var title: String {
        switch self {
        case .recognizing: L("Recognizing text…")
        case .translating(let usesModel, _):
            L(usesModel ? "AI is refining the translation…" : "Translating screenshot…")
        case .composing: L("Laying out the translation…")
        }
    }

    var symbol: String {
        switch self {
        case .recognizing: "text.viewfinder"
        case .translating(let usesModel, _): usesModel ? "sparkles" : "text.bubble"
        case .composing: "text.alignleft"
        }
    }

    var step: Int {
        switch self {
        case .recognizing: 1
        case .translating: 2
        case .composing: 3
        }
    }

    var detail: String? {
        switch self {
        case .recognizing: L("Finding text in the selected area")
        case .translating: nil
        case .composing: L("Restoring text positions and colors")
        }
    }
}

private struct ScreenshotTranslationProgressView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let stage: TranslationStage
    let cancel: () -> Void

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let spacious = size.width >= 215 && size.height >= 205
            let showsTitle = size.width >= 115 && size.height >= 66
            ZStack {
                Color.black.opacity(0.76)
                VStack(spacing: spacious ? 10 : 4) {
                    if spacious {
                        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion)) { timeline in
                            let seconds = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 12)
                            signal(phase: reduceMotion ? 0 : seconds)
                        }
                        .frame(width: 58, height: 58)
                        .accessibilityHidden(true)
                    }
                    if showsTitle {
                        Text(stage.title)
                            .font(.system(size: spacious ? 19 : 13, weight: .semibold, design: .rounded))
                            .lineLimit(1)
                            .minimumScaleFactor(0.72)
                    }
                    if spacious {
                        Text(LF("Step %lld / 3", Int64(stage.step)))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.white.opacity(0.68))
                    }
                    if case .translating(_, let counter) = stage, size.width >= 70 && size.height >= 57 {
                        TranslationParagraphProgressView(progress: counter, showsDetail: spacious)
                    } else if spacious, let detail = stage.detail {
                        Text(detail)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.white.opacity(0.78))
                    }
                    Button(action: cancel) {
                        if size.width >= 70 {
                            Text(L("Cancel"))
                        } else {
                            Image(systemName: "xmark")
                        }
                    }
                    .accessibilityLabel(Text(L("Cancel")))
                    .help(L("Cancel"))
                    .keyboardShortcut(.cancelAction)
                    .controlSize(.small)
                    .buttonStyle(.bordered)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, size.width >= 115 ? 10 : 0)
            }
            .clipped()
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
                .offset(y: -28)
                .rotationEffect(.degrees(38 + phase * 120))
            Image(systemName: stage.symbol)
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
    let report: @MainActor @Sendable (Int) -> Void
    let receive: @MainActor (Result<[String], Error>) -> Void

    func body(content: Content) -> some View {
        let targetCode = preferences.direction.target(custom: preferences.customTarget)
        let sourceCode = preferences.direction.source
            ?? NLLanguageRecognizer.dominantLanguage(for: lines.map(\.text).joined(separator: "\n"))?.rawValue
        let source = sourceCode.map { Locale.Language(identifier: $0) }
        let target = Locale.Language(identifier: targetCode)
        let lines = lines
        let receive = receive
        let report = report
        let translate: @Sendable (TranslationSession) async -> Void = { session in
            if let sourceCode, sourceCode == targetCode {
                await report(lines.count)
                await receive(.success(lines.map(\.text)))
                return
            }
            do {
                let requests = lines.enumerated().map { index, line in
                    TranslationSession.Request(sourceText: line.text, clientIdentifier: String(index))
                }
                var ordered = [String?](repeating: nil, count: lines.count)
                var completed = 0
                for try await response in session.translate(batch: requests) {
                    try Task.checkCancellation()
                    guard let identifier = response.clientIdentifier, let index = Int(identifier),
                          ordered.indices.contains(index), ordered[index] == nil,
                          !response.targetText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                        throw ScreenshotTranslationError.invalidSystemResponse
                    }
                    ordered[index] = response.targetText
                    completed += 1
                    await report(completed)
                }
                guard completed == lines.count else { throw ScreenshotTranslationError.invalidSystemResponse }
                await receive(.success(ordered.compactMap { $0 }))
            } catch {
                await receive(.failure(error))
            }
        }
        return content.translationTask(source: source, target: target, action: translate)
    }
}
