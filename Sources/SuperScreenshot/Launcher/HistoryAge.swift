import SwiftUI

struct HistoryAge {
    let components: DateComponents
    let nextChange: Date

    init(copied: Date, now: Date) {
        let elapsed = max(0, Int(now.timeIntervalSince(copied)))
        let unit: Int
        switch elapsed {
        case 0..<60:
            unit = 1
            components = DateComponents(second: -elapsed)
        case 60..<3600:
            unit = 60
            components = DateComponents(minute: -(elapsed / unit))
        case 3600..<86400:
            unit = 3600
            components = DateComponents(hour: -(elapsed / unit))
        default:
            unit = 86400
            components = DateComponents(day: -(elapsed / unit))
        }
        nextChange = copied.addingTimeInterval(Double((elapsed / unit + 1) * unit))
    }
}

struct HistoryAgeLabel: View {
    let copied: Date
    @State private var now = Date()
    private static let formatter = RelativeDateTimeFormatter()

    var body: some View {
        let age = HistoryAge(copied: copied, now: now)
        Text(age.components.second == 0 ? L("刚刚") : Self.formatter.localizedString(from: age.components))
            .lineLimit(1)
            .task(id: copied) {
                while !Task.isCancelled {
                    let current = Date()
                    now = current
                    let next = HistoryAge(copied: copied, now: current).nextChange
                    let delay = min(86400, max(0.01, next.timeIntervalSinceNow))
                    do { try await Task.sleep(nanoseconds: UInt64(delay * 1e9)) }
                    catch { return }
                }
            }
    }
}
