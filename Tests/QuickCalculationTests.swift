import AppKit
import Testing
@testable import SuperScreenshot

struct QuickCalculationTests {
    @Test func arithmetic() {
        let cases = ["２５×４＝": "100", "123 × (4 + 5)": "1107", "2+3*4": "14", "1-3-2": "-4", "0.1+0.2": "0.3",
                     "（120＋80）×15％": "30", "=.5 + 2.5": "3", "5÷2=": "2.5",
                     "-2^2": "-4", "2^3^2": "512", "2^-3": "0.125", "9^0.5": "3",
                     "3*-(2-5)": "9", "100/4/2": "12.5", "1/3": "0.33333333333333",
                     "9007199254740992+1": "9007199254740993", "1/1000000000000000":"0.000000000000001"]
        for (input, result) in cases {
            #expect(QuickCommand.parse(input, engines: []) == .calculation(.value(result)), "input: \(input)")
        }
    }

    @Test func invalidAndUnrelated() {
        for input in ["1+", "=(1", "1..2+1", "2 3+1", "(-1)^.5", "10^9999", "=foo",
                      String(repeating: "-", count: 100) + "3", String(repeating: "1+", count: 550)] {
            #expect(QuickCalculation.parse(input) == .invalid, "input: \(input.prefix(12))")
        }
        #expect(QuickCalculation.parse("10/(2-2)") == .divisionByZero)
        for input in ["123", "1Password", "super", "C++", "bd 1+2", "gg 5*2", "db 2012", "ds 1+2"] {
            #expect(QuickCalculation.parse(input) == nil)
        }
    }

    @MainActor @Test func returnCopiesOnlyValidResult() throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.setString("keep", forType: .string)
        let model = QuickLauncher(board: board)
        defer { model.stop() }
        _ = model.prepareForPresentation(in: CGRect(x: 0, y: 0, width: 1440, height: 900))
        let enter = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
            timestamp: 0, windowNumber: 0, context: nil, characters: "\r", charactersIgnoringModifiers: "\r",
            isARepeat: false, keyCode: 36))
        model.committedQuery = "2/0"
        #expect(model.handleKey(enter))
        #expect(model.presented && board.string(forType: .string) == "keep")
        model.committedQuery = "2+3*4"
        #expect(board.string(forType: .string) == "keep")
        #expect(model.handleKey(enter))
        #expect(!model.presented && board.string(forType: .string) == "14")
    }
}
