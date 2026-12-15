import BlockwiseCore
import SwiftUI

/// Today's total, a mini color-coded timeline, and the top categories.
struct TodaySection: View {
    @EnvironmentObject var store: Store

    var body: some View {
        let blocks = store.blocks
        let totals = DaySummary.totals(blocks)
        let total = totals.reduce(0) { $0 + $1.seconds }
        let day = store.today
        let nowH = store.serverNow.timeIntervalSince(day.start) / 3600
        let range = DaySummary.visibleHours(blocks, nowH: nowH, dayHours: day.hours)

        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Today")
                    .font(.system(size: 15, weight: .medium, design: .serif))
                Spacer()
                Text(TimeFormat.hoursMinutes(total))
                    .font(.system(size: 15, weight: .semibold))
                    .monospacedDigit()
            }

            MiniTimeline(blocks: blocks, range: range, nowH: nowH, dayStart: day.start)

            if totals.isEmpty {
                Text("Nothing tracked yet today. Your blocks will show up here.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(spacing: 6) {
                    ForEach(totals.prefix(3)) { t in
                        HStack(spacing: 8) {
                            RoundedRectangle(cornerRadius: 2)
                                .fill(Theme.color(hex: t.color))
                                .frame(width: 10, height: 10)
                            Text(t.name).font(.callout).lineLimit(1)
                            Spacer()
                            Text("\(TimeFormat.hoursMinutes(t.seconds)) · \(Int((t.seconds / max(total, 1) * 100).rounded()))%")
                                .font(.callout)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            Button {
                store.openSite("timeline")
            } label: {
                HStack(spacing: 4) {
                    Text("Open full timeline")
                    Image(systemName: "arrow.up.right")
                }
                .font(.callout.weight(.medium))
                .foregroundStyle(Theme.accent)
            }
            .buttonStyle(.plain)
        }
        .padding(16)
    }
}

/// A horizontal strip of the day: each session is a block placed by time.
struct MiniTimeline: View {
    let blocks: [DayBlock]
    let range: ClosedRange<Double>
    let nowH: Double
    let dayStart: Date

    var body: some View {
        VStack(spacing: 4) {
            GeometryReader { geo in
                let span = max(range.upperBound - range.lowerBound, 1)
                let x = { (h: Double) in CGFloat((h - range.lowerBound) / span) * geo.size.width }
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 6).fill(Theme.subtleFill)
                    ForEach(blocks) { b in
                        RoundedRectangle(cornerRadius: 4)
                            .fill(Theme.color(hex: b.color))
                            .opacity(b.running ? 0.85 : 1)
                            .frame(width: max(2, x(b.endH) - x(b.startH)))
                            .offset(x: x(b.startH))
                            .help("\(b.name) · \(TimeFormat.hoursMinutes(b.duration))")
                    }
                    if nowH >= range.lowerBound && nowH <= range.upperBound {
                        Rectangle()
                            .fill(Color.red.opacity(0.8))
                            .frame(width: 1.5)
                            .offset(x: x(nowH))
                    }
                }
            }
            .frame(height: 22)
            .accessibilityElement()
            .accessibilityLabel("Today's timeline, \(blocks.count) block\(blocks.count == 1 ? "" : "s")")

            HStack {
                Text(label(range.lowerBound))
                Spacer()
                Text(label((range.lowerBound + range.upperBound) / 2))
                Spacer()
                Text(label(range.upperBound))
            }
            .font(.system(size: 10))
            .foregroundStyle(.secondary)
        }
    }

    private func label(_ h: Double) -> String {
        let date = dayStart.addingTimeInterval(h.rounded() * 3600)
        let f = DateFormatter()
        f.setLocalizedDateFormatFromTemplate("j")
        return f.string(from: date)
    }
}
