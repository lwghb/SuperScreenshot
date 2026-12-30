import AppKit
import Testing
@testable import SuperScreenshot

struct ChatAnswerTests {
    @Test func markdownTables() {
        let answer = "before\n|Name|Value|\n|:---|---:|\n|a\\|b|12|\n|c|\n\nafter"
        #expect(AnswerBlock.parse(answer) == [
            .text("before"), .table([["Name", "Value"], ["a|b", "12"], ["c", ""]], [":---","---:"]), .text("after")
        ])
        let code = "```\na|b\n---|---\n1|2\n```"
        #expect(AnswerBlock.parse(code) == [.text(code)])
        #expect(AnswerBlock.parse("a|b\n---|") == [.text("a|b\n---|")])
    }

    @MainActor @Test func growthOnSecondaryScreen() {
        let visible = CGRect(x: -1280, y: 20, width: 1280, height: 780)
        let frame = CGRect(x: -730, y: 50, width: 704, height: 530)
        let wide = QuickLauncher.fittedChatFrame(frame, content: CGSize(width: 865, height: 100), visible: visible)
        #expect(wide.width >= 925 && wide.height == frame.height && visible.contains(wide))
        let maxed = QuickLauncher.fittedChatFrame(wide, content: CGSize(width: 4000, height: 2500), visible: visible)
        #expect(maxed == CGRect(x: -1270, y: 30, width: 1260, height: 770))
        let pinned = CGRect(x: -992, y: visible.maxY - 530, width: 704, height: 530)
        let taller = QuickLauncher.fittedChatFrame(pinned, content: CGSize(width: 800, height: 450), visible: visible)
        #expect(taller.maxY == visible.maxY && taller.height > pinned.height)
        #expect(QuickLauncher.fittedChatFrame(maxed, content: .zero, visible: visible) == maxed)
    }

    @MainActor @Test func cancelGrowthAndRestore() async throws {
        _ = NSApplication.shared
        let model = QuickLauncher()
        defer { model.stop() }
        let panel = model.prepareForPresentation(in: CGRect(x: 0, y: 0, width: 1280, height: 800))
        let original = panel.bodyFrame
        model.committedQuery = "ds"
        model.executeCommand(.chat(""))
        try await Task.sleep(nanoseconds: 70_000_000)
        #expect(panel.bodyFrame.height > original.height)
        model.committedQuery = ""
        try await Task.sleep(nanoseconds: 250_000_000)
        #expect(panel.resizeTarget == nil && panel.bodyFrame == original)
    }

    @MainActor @Test func bundledBrands() throws {
        for brand in LauncherBrand.allCases {
            let image = try #require(brand.artwork)
            #expect(!image.isTemplate && image.size.width > 0)
        }
        #expect(QuickCommand.parse("gg", engines: []) == .web(URL(string: "https://www.google.com")!))
    }
}

extension ChatAnswerTests {
    @Test func downloadCSV() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let date = Date()
        let rows = [["方案","价格","备注"], ["A,\"B\"", "-10", " =2+2"]]
        let first = try ChatTableExport.save(rows, in: directory, date: date)
        let second = try ChatTableExport.save([["other"]], in: directory, date: date)
        #expect(first != second && first.pathExtension == "csv")
        let csv = String(decoding: try Data(contentsOf: first), as: UTF8.self)
        #expect(csv == "\u{FEFF}\"方案\",\"价格\",\"备注\"\r\n\"A,\"\"B\"\"\",\"-10\",\"' =2+2\"\r\n")
    }
}
