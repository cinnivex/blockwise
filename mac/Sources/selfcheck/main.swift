import BlockwiseCore
import Foundation

// `swift run selfcheck`: quick checks of the pure logic (no XCTest on this Mac).
var failures = 0
func check(_ condition: Bool, _ label: String) {
    if condition { print("  ok  \(label)") } else { print("  FAIL \(label)"); failures += 1 }
}

print("Formatting")
check(TimeFormat.clock(0) == "0:00", "clock 0")
check(TimeFormat.clock(5.9) == "0:05", "clock rounds down")
check(TimeFormat.clock(754) == "12:34", "clock 12:34")
check(TimeFormat.clock(3754) == "1:02:34", "clock 1:02:34")
check(TimeFormat.clock(-5) == "0:00", "clock never negative")
check(TimeFormat.hoursMinutes(0) == "0m", "hm 0")
check(TimeFormat.hoursMinutes(20) == "<1m", "hm <1m")
check(TimeFormat.hoursMinutes(2700) == "45m", "hm 45m")
check(TimeFormat.hoursMinutes(3600) == "1h", "hm 1h")
check(TimeFormat.hoursMinutes(4500) == "1h 15m", "hm 1h 15m")

print("Dates")
let pgDate = ISODate.parse("2026-12-14T15:02:03.123456+00:00")
check(pgDate != nil, "parses Postgres 6-digit fraction")
check(ISODate.parse("2026-12-14T15:02:03+00:00") != nil, "parses no fraction")
check(ISODate.parse("2026-12-14T15:02:03.5Z") != nil, "parses Z")
if let d = pgDate { check(abs(d.timeIntervalSince1970 - 1797260523.123) < 0.01, "Postgres date value") }

var la = Calendar(identifier: .gregorian)
la.timeZone = TimeZone(identifier: "America/Los_Angeles")!
let dstDay = DayRange.containing(ISODate.parse("2026-11-01T20:00:00Z")!, calendar: la)
check(abs(dstDay.hours - 25) < 0.001, "DST-end day is 25 hours")
let normalDay = DayRange.containing(ISODate.parse("2026-12-14T20:00:00Z")!, calendar: la)
check(abs(normalDay.hours - 24) < 0.001, "normal day is 24 hours")
check(ISODate.string(normalDay.start) == "2026-12-14T08:00:00.000Z", "LA midnight in UTC")

print("Day summary")
let day = normalDay
func at(_ h: Double) -> String { ISODate.string(day.start.addingTimeInterval(h * 3600)) }
let work = CategoryRef(id: "w", name: "Work", color: "#a2512f")
let read = CategoryRef(id: "r", name: "Reading", color: "#4f7a55")
let entries = [
    Entry(id: "1", startedAt: at(-1), endedAt: at(0.5), category: read),     // crosses midnight
    Entry(id: "2", startedAt: at(9), endedAt: at(10.5), category: work),
    Entry(id: "3", startedAt: at(11), endedAt: at(11.25), category: read),
    Entry(id: "4", startedAt: at(14), endedAt: nil, category: work),         // running
    Entry(id: "5", startedAt: at(25), endedAt: at(26), category: work),      // tomorrow
    Entry(id: "6", startedAt: at(12), endedAt: at(13), category: nil),       // no category: skipped
]
let now = day.start.addingTimeInterval(15 * 3600)
let blocks = DaySummary.blocks(entries, day: day, now: now)
check(blocks.map(\.id) == ["1", "2", "3", "4"], "keeps only today's blocks")
check(blocks.first.map { $0.startH == 0 && $0.endH == 0.5 } == true, "clips at midnight")
check(blocks.last.map { $0.running && abs($0.endH - 15) < 0.0001 } == true, "running block reaches now")
let totals = DaySummary.totals(blocks)
check(totals.map(\.id) == ["w", "r"], "totals sorted largest first")
check(abs((totals.first?.seconds ?? 0) - 2.5 * 3600) < 1, "Work total 2h30m")
check(abs((totals.last?.seconds ?? 0) - 0.75 * 3600) < 1, "Reading total 45m")
let range = DaySummary.visibleHours(blocks, nowH: 15, dayHours: 24)
check(range == 0...22, "visible range widens to midnight block")
check(DaySummary.visibleHours([], nowH: nil, dayHours: 24) == 7...22, "default range 7–22")
check(DaySummary.visibleHours([], nowH: 23.5, dayHours: 24) == 7...24, "range widens to late now")

print("Decoding")
let json = """
{"email":"a@b.c","serverNow":1797260523123,
 "running":{"entry":{"id":"e1","category_id":"w","started_at":"2026-12-14T15:00:00.000+00:00","ended_at":null,
   "mode":"countdown","planned_seconds":1500,"note":null,"created_at":"x","user_id":"u"},
   "category":{"id":"w","name":"Work","color":"#a2512f"}},
 "categories":[{"id":"w","name":"Work","color":"#a2512f","description":null}],
 "entries":[{"id":"e1","category_id":"w","started_at":"2026-12-14T15:00:00+00:00","ended_at":null,
   "mode":"countdown","planned_seconds":1500,"note":null,"category":{"id":"w","name":"Work","color":"#a2512f"}}]}
""".data(using: .utf8)!
do {
    let state = try JSON.decoder.decode(DayState.self, from: json)
    check(state.running?.entry.mode == .countdown, "decodes running countdown")
    check(state.running?.plannedEnd == ISODate.parse("2026-12-14T15:25:00Z"), "countdown planned end")
    check(state.categories.count == 1 && state.entries.first?.category?.name == "Work", "decodes lists")
} catch {
    check(false, "decode DayState: \(error)")
}

print("Colors")
check(hexRGB("#a24f30").map { abs($0.r - 162.0 / 255) < 0.001 } == true, "hex parse")
check(hexRGB("nope") == nil, "bad hex rejected")

print(failures == 0 ? "\nAll checks passed." : "\n\(failures) check(s) failed.")
exit(failures == 0 ? 0 : 1)
