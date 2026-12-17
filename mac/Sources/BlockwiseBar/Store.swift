import AppKit
import BlockwiseCore
import Combine
import ServiceManagement
import SwiftUI

/// A paused session. Its time is already saved; resuming starts a new entry.
struct Paused: Equatable {
    let category: CategoryRef
    let mode: TimerMode
    /// Stopwatch: total time so far. Countdown: time left.
    let seconds: TimeInterval
    /// Countdown: the original full length, for the progress bar.
    let totalSeconds: TimeInterval?
}

/// Everything the menu bar and popover show, plus the actions they trigger.
/// Mirrors the website's TimerProvider so both behave the same way.
@MainActor
final class Store: ObservableObject {
    enum Phase { case loading, signedOut, signedIn }

    @Published var phase: Phase = .loading
    @Published var email: String?
    @Published var categories: [BlockwiseCore.Category] = []
    @Published var entries: [Entry] = []
    @Published var running: Running?
    @Published var paused: Paused?
    @Published var error: String?
    @Published var busy = false
    @Published var now = Date()
    /// Set when a countdown finishes, so the menu bar can get the user's attention.
    @Published var attention = false

    // Form state
    @Published var signInEmail = ""
    @Published var signInPassword = ""
    @Published var selectedCategoryID: String?
    @Published var mode: TimerMode = .stopwatch
    @Published var presetMinutes = 25
    @Published var useCustomMinutes = false
    @Published var customMinutes = 30

    /// Stopwatch time carried over from before a pause.
    @Published private(set) var carrySeconds: TimeInterval = 0
    /// Countdown's original length, kept across pause/resume for the progress bar.
    @Published private(set) var countdownTotal: TimeInterval?

    let client: BlockwiseClient
    let site: URL
    private let mock: String?
    private var serverOffset: TimeInterval = 0
    private var ticker: Timer?
    private var finishing = false
    private var lastRefresh = Date.distantPast
    private static let lastCategoryKey = "lastCategoryID"

    init() {
        let env = ProcessInfo.processInfo.environment
        site = env["BLOCKWISE_SITE"].flatMap(URL.init(string:)) ?? BlockwiseClient.defaultSite
        client = BlockwiseClient(site: site)
        mock = env["BLOCKWISE_MOCK"]
    }

    // MARK: - Lifecycle

    func start() {
        ticker = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(ticker!, forMode: .common) // keeps ticking while menus are open
        if let mock { loadMock(mock); return }
        Task {
            if await client.isSignedIn {
                email = await client.email
                phase = .signedIn
                await refresh()
            } else {
                phase = .signedOut
            }
        }
    }

    private func tick() {
        now = Date()
        // Countdown reached zero: chime, flag it, and save the session.
        if let r = running, let end = r.plannedEnd, serverNow >= end, !finishing {
            finishing = true
            NSSound(named: "Glass")?.play()
            attention = true
            Task { await stop() }
        }
        // Stay in sync with the website (a timer started there shows up here).
        if phase == .signedIn, mock == nil, now.timeIntervalSince(lastRefresh) > 60 {
            Task { await refresh() }
        }
    }

    // MARK: - Derived values

    var serverNow: Date { now.addingTimeInterval(serverOffset) }
    var today: DayRange { DayRange.containing(now) }

    /// Stopwatch: time so far. Countdown: time left.
    var displaySeconds: TimeInterval {
        if let r = running, let start = r.entry.start {
            let elapsed = max(0, serverNow.timeIntervalSince(start))
            if let planned = r.entry.plannedSeconds, r.entry.mode == .countdown {
                return max(0, TimeInterval(planned) - elapsed)
            }
            return carrySeconds + elapsed
        }
        return paused?.seconds ?? 0
    }

    /// Countdown progress 0–1, or nil.
    var progress: Double? {
        if let r = running, r.entry.mode == .countdown, let planned = r.entry.plannedSeconds {
            let total = countdownTotal ?? TimeInterval(planned)
            return min(1, max(0, (total - displaySeconds) / total))
        }
        if let p = paused, let total = p.totalSeconds, total > 0 {
            return (total - p.seconds) / total
        }
        return nil
    }

    var blocks: [DayBlock] { DaySummary.blocks(entries, day: today, now: serverNow) }

    var shownCategory: CategoryRef? { running?.category ?? paused?.category }

    // MARK: - Sign in / out

    func signIn() async {
        let email = signInEmail.trimmingCharacters(in: .whitespaces)
        guard !email.isEmpty, !signInPassword.isEmpty else {
            error = "Enter your email and password."
            return
        }
        busy = true
        defer { busy = false }
        do {
            try await client.signIn(email: email, password: signInPassword)
            signInPassword = ""
            error = nil
            self.email = await client.email ?? email
            phase = .signedIn
            await refresh()
        } catch {
            self.error = error.localizedDescription
        }
    }

    func signOut() async {
        await client.signOut()
        running = nil; paused = nil; entries = []; categories = []
        email = nil; error = nil
        phase = .signedOut
    }

    // MARK: - Timer actions

    func refresh() async {
        guard phase == .signedIn, mock == nil else { return }
        lastRefresh = Date()
        do {
            let state = try await client.dayState(for: today)
            apply(state)
            error = nil
        } catch {
            handle(error)
        }
    }

    func startSelected() async {
        guard let id = selectedCategoryID else { return }
        let minutes = useCustomMinutes ? customMinutes : presetMinutes
        let planned = mode == .countdown ? minutes * 60 : nil
        UserDefaults.standard.set(id, forKey: Self.lastCategoryKey)
        carrySeconds = 0
        countdownTotal = planned.map(TimeInterval.init)
        paused = nil
        expectingOwnStart = true
        defer { expectingOwnStart = false }
        await run { try await self.client.start(categoryID: id, mode: self.mode, plannedSeconds: planned) }
    }

    func pause() async {
        guard let r = running else { return }
        let snapshot = Paused(
            category: r.category,
            mode: r.entry.mode,
            seconds: displaySeconds,
            totalSeconds: r.entry.mode == .countdown
                ? (countdownTotal ?? r.entry.plannedSeconds.map(TimeInterval.init)) : nil
        )
        if await run({ try await self.client.stop() }) { paused = snapshot }
    }

    func resume() async {
        guard let p = paused else { return }
        let planned = p.mode == .countdown ? max(1, Int(p.seconds.rounded())) : nil
        let ok = await run {
            try await self.client.start(categoryID: p.category.id, mode: p.mode, plannedSeconds: planned)
        }
        if ok {
            carrySeconds = p.mode == .stopwatch ? p.seconds : 0
            countdownTotal = p.totalSeconds
            paused = nil
        }
    }

    func stop() async {
        if await run({ try await self.client.stop() }) {
            carrySeconds = 0
            countdownTotal = nil
            paused = nil
        }
    }

    func dismissPaused() {
        carrySeconds = 0
        countdownTotal = nil
        paused = nil
    }

    /// Runs a timer call, applies its result, then reloads the day. Returns success.
    @discardableResult
    private func run(_ call: @escaping () async throws -> TimerResult) async -> Bool {
        if mock != nil { return mockAction(call) }
        busy = true
        defer { busy = false }
        do {
            let result = try await call()
            serverOffset = result.serverNow / 1000 - Date().timeIntervalSince1970
            setRunning(result.running)
            error = nil
            await refresh()
            return true
        } catch {
            handle(error)
            return false
        }
    }

    private func apply(_ state: DayState) {
        serverOffset = state.serverNow / 1000 - Date().timeIntervalSince1970
        email = state.email ?? email
        categories = state.categories
        entries = state.entries
        setRunning(state.running)
        // Keep a valid category selected: last used, else the first.
        if selectedCategoryID == nil || !categories.contains(where: { $0.id == selectedCategoryID }) {
            let last = UserDefaults.standard.string(forKey: Self.lastCategoryKey)
            selectedCategoryID = categories.first(where: { $0.id == last })?.id ?? categories.first?.id
        }
    }

    /// True while this app is starting or resuming a timer, so its carry-over is kept.
    private var expectingOwnStart = false

    private func setRunning(_ r: Running?) {
        if r?.entry.id != running?.entry.id {
            finishing = false
            if r == nil || !expectingOwnStart {
                // Ended, or started somewhere else (e.g. the website): nothing carries over.
                carrySeconds = 0
                countdownTotal = nil
            }
            if r != nil { paused = nil }
        }
        running = r
    }

    private func handle(_ error: Error) {
        if let e = error as? BlockwiseError, e.needsSignIn {
            phase = .signedOut
            running = nil; paused = nil
        }
        self.error = error.localizedDescription
    }

    // MARK: - Settings

    var openAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                self.error = "Couldn't change Open at Login: \(error.localizedDescription)"
            }
            objectWillChange.send()
        }
    }

    func openSite(_ path: String) {
        NSWorkspace.shared.open(site.appendingPathComponent(path))
    }

    // MARK: - Mock data (BLOCKWISE_MOCK=signedOut|idle|running|countdown|paused), for screenshots

    private func loadMock(_ kind: String) {
        let day = today
        func at(_ h: Double) -> String { ISODate.string(day.start.addingTimeInterval(h * 3600)) }
        let read = CategoryRef(id: "r", name: "Reading", color: "#4f7a55")
        let work = CategoryRef(id: "w", name: "Work", color: "#a2512f")
        let study = CategoryRef(id: "s", name: "Studying", color: "#6c5d9c")
        categories = [read, work, study, CategoryRef(id: "p", name: "Side project", color: "#3b6c8c")]
            .map { BlockwiseCore.Category(id: $0.id, name: $0.name, color: $0.color) }
        selectedCategoryID = "r"
        email = "ben@example.com"
        let nowH = now.timeIntervalSince(day.start) / 3600
        var list = [
            Entry(id: "1", startedAt: at(8.5), endedAt: at(10.25), category: read),
            Entry(id: "2", startedAt: at(10.5), endedAt: at(10.9), category: work),
            Entry(id: "3", startedAt: at(11), endedAt: at(12.25), category: study),
        ]
        switch kind {
        case "signedOut":
            phase = .signedOut
            return
        case "running":
            let e = Entry(id: "4", startedAt: at(nowH - 0.42), endedAt: nil, category: work)
            list.append(e)
            running = Running(entry: e, category: work)
        case "countdown":
            let e = Entry(id: "4", startedAt: at(nowH - 0.15), endedAt: nil, mode: .countdown,
                          plannedSeconds: 25 * 60, category: study)
            list.append(e)
            running = Running(entry: e, category: study)
            mode = .countdown
        case "paused":
            paused = Paused(category: work, mode: .stopwatch, seconds: 1234, totalSeconds: nil)
        default:
            break
        }
        entries = list
        phase = .signedIn
    }

    private func mockAction(_ call: @escaping () async throws -> TimerResult) -> Bool { true }

    /// Test hooks (mock mode only): start a timer that began `secondsAgo`, or stop it.
    func mockStart(secondsAgo: TimeInterval) {
        guard mock != nil, let c = categories.first else { return }
        let ref = CategoryRef(id: c.id, name: c.name, color: c.color)
        let e = Entry(id: "mock-\(Int(Date().timeIntervalSince1970))",
                      startedAt: ISODate.string(Date().addingTimeInterval(-secondsAgo)), endedAt: nil, category: ref)
        running = Running(entry: e, category: ref)
    }

    func mockStop() {
        guard mock != nil else { return }
        running = nil
    }
}
