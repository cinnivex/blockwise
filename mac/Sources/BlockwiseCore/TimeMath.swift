import Foundation

// Pure time helpers, matching the website's src/lib/time.ts and timeline.ts.

public enum TimeFormat {
    /// 754 s → "12:34", 3754 s → "1:02:34".
    public static func clock(_ interval: TimeInterval) -> String {
        let total = max(0, Int(interval.rounded(.down)))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        if h > 0 { return String(format: "%d:%02d:%02d", h, m, s) }
        return String(format: "%d:%02d", m, s)
    }

    /// 4500 s → "1h 15m", 2700 s → "45m", 20 s → "<1m", 0 → "0m".
    public static func hoursMinutes(_ interval: TimeInterval) -> String {
        let totalMin = Int(max(0, interval) / 60)
        if totalMin == 0 { return interval > 0 ? "<1m" : "0m" }
        let h = totalMin / 60, m = totalMin % 60
        if h == 0 { return "\(m)m" }
        return m == 0 ? "\(h)h" : "\(h)h \(m)m"
    }
}

public struct DayRange: Equatable, Sendable {
    public let start: Date
    public let end: Date

    /// The local calendar day containing `date` (23–25 hours on clock-change days).
    public static func containing(_ date: Date, calendar: Calendar = .current) -> DayRange {
        let start = calendar.startOfDay(for: date)
        let end = calendar.date(byAdding: .day, value: 1, to: start)!
        return DayRange(start: start, end: end)
    }

    public var hours: Double { end.timeIntervalSince(start) / 3600 }
}

/// One block of the day, clipped to the day and measured in hours from midnight.
public struct DayBlock: Identifiable, Equatable, Sendable {
    public let id: String
    public let categoryID: String
    public let name: String
    public let color: String
    public let startH: Double
    public let endH: Double
    public let running: Bool
    public var duration: TimeInterval { (endH - startH) * 3600 }
}

public struct CategoryTotal: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let color: String
    public let seconds: TimeInterval
}

public enum DaySummary {
    /// Blocks for `day`, with a running entry extending to `now`.
    public static func blocks(_ entries: [Entry], day: DayRange, now: Date) -> [DayBlock] {
        entries.compactMap { e in
            guard let start = e.start, let cat = e.category else { return nil }
            let rawEnd = e.end ?? min(now, day.end)
            let s = max(start, day.start), t = min(rawEnd, day.end)
            let startH = s.timeIntervalSince(day.start) / 3600
            let endH = max(startH, t.timeIntervalSince(day.start) / 3600)
            let running = e.endedAt == nil
            guard endH > startH || running else { return nil }
            return DayBlock(id: e.id, categoryID: cat.id, name: cat.name, color: cat.color,
                            startH: startH, endH: endH, running: running)
        }
    }

    /// Per-category totals, largest first.
    public static func totals(_ blocks: [DayBlock]) -> [CategoryTotal] {
        var byID: [String: CategoryTotal] = [:]
        var order: [String] = []
        for b in blocks {
            if let t = byID[b.categoryID] {
                byID[b.categoryID] = CategoryTotal(id: t.id, name: t.name, color: t.color, seconds: t.seconds + b.duration)
            } else {
                byID[b.categoryID] = CategoryTotal(id: b.categoryID, name: b.name, color: b.color, seconds: b.duration)
                order.append(b.categoryID)
            }
        }
        return order.compactMap { byID[$0] }.sorted { $0.seconds > $1.seconds }
    }

    /// Hours shown on the mini timeline: 7–22 by default, widened to fit every block and now.
    public static func visibleHours(_ blocks: [DayBlock], nowH: Double?, dayHours: Double) -> ClosedRange<Double> {
        var from = 7.0, to = 22.0
        for b in blocks {
            from = min(from, b.startH.rounded(.down))
            to = max(to, b.endH.rounded(.up))
        }
        if let n = nowH {
            from = min(from, n.rounded(.down))
            to = max(to, (n + 0.01).rounded(.up))
        }
        return max(0, from)...min(dayHours.rounded(.up), to)
    }
}

/// Parses "#a24f30" into RGB components 0–1.
public func hexRGB(_ hex: String) -> (r: Double, g: Double, b: Double)? {
    var s = hex.trimmingCharacters(in: .whitespaces)
    if s.hasPrefix("#") { s.removeFirst() }
    guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
    return (Double((v >> 16) & 0xff) / 255, Double((v >> 8) & 0xff) / 255, Double(v & 0xff) / 255)
}
