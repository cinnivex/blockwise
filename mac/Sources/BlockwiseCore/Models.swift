import Foundation

// Shapes returned by the website's /api/v1 endpoints (see src/app/api/v1).
// Decoded with .convertFromSnakeCase, so `started_at` becomes `startedAt`.

public struct Category: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let color: String
    public let description: String?

    public init(id: String, name: String, color: String, description: String? = nil) {
        self.id = id; self.name = name; self.color = color; self.description = description
    }
}

/// The small category summary attached to entries and the running timer.
public struct CategoryRef: Codable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let color: String

    public init(id: String, name: String, color: String) {
        self.id = id; self.name = name; self.color = color
    }
}

public enum TimerMode: String, Codable, Sendable {
    case stopwatch, countdown
}

public struct Entry: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let startedAt: String
    public let endedAt: String?
    public let mode: TimerMode
    public let plannedSeconds: Int?
    public let note: String?
    public let category: CategoryRef?

    public init(id: String, startedAt: String, endedAt: String?, mode: TimerMode = .stopwatch,
                plannedSeconds: Int? = nil, note: String? = nil, category: CategoryRef?) {
        self.id = id; self.startedAt = startedAt; self.endedAt = endedAt; self.mode = mode
        self.plannedSeconds = plannedSeconds; self.note = note; self.category = category
    }

    public var start: Date? { ISODate.parse(startedAt) }
    public var end: Date? { endedAt.flatMap(ISODate.parse) }
}

public struct Running: Codable, Hashable, Sendable {
    public let entry: Entry
    public let category: CategoryRef

    public init(entry: Entry, category: CategoryRef) {
        self.entry = entry; self.category = category
    }

    /// When a countdown should end, or nil for a stopwatch.
    public var plannedEnd: Date? {
        guard entry.mode == .countdown, let s = entry.plannedSeconds, let start = entry.start else { return nil }
        return start.addingTimeInterval(TimeInterval(s))
    }
}

public struct DayState: Codable, Sendable {
    public let email: String?
    /// Server clock in milliseconds since 1970, to correct for a wrong Mac clock.
    public let serverNow: Double
    public let running: Running?
    public let categories: [Category]
    public let entries: [Entry]

    public init(email: String?, serverNow: Double, running: Running?, categories: [Category], entries: [Entry]) {
        self.email = email; self.serverNow = serverNow; self.running = running
        self.categories = categories; self.entries = entries
    }
}

public struct TimerResult: Codable, Sendable {
    public let ok: Bool
    public let running: Running?
    public let serverNow: Double
}

public struct SiteConfig: Codable, Sendable {
    public let supabaseUrl: String
    public let supabaseKey: String
    public let apiVersion: Int
}

public enum ISODate {
    nonisolated(unsafe) private static let withFraction: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    nonisolated(unsafe) private static let plain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    /// Parses Postgres timestamps like "2026-12-14T15:02:03.123456+00:00".
    public static func parse(_ s: String) -> Date? {
        if let d = withFraction.date(from: s) ?? plain.date(from: s) { return d }
        // Postgres can send 6 fractional digits; trim to 3 and retry.
        if let dot = s.firstIndex(of: "."),
           let zone = s[dot...].firstIndex(where: { $0 == "+" || $0 == "-" || $0 == "Z" }) {
            let digits = s[s.index(after: dot)..<zone]
            let trimmed = s[..<dot] + "." + digits.prefix(3) + s[zone...]
            return withFraction.date(from: String(trimmed))
        }
        return nil
    }

    public static func string(_ d: Date) -> String { withFraction.string(from: d) }
}

public enum JSON {
    public static var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        return d
    }
}
