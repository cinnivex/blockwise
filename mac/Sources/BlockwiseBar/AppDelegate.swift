import AppKit
import BlockwiseCore
import Carbon
import Combine
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private var statusItem: NSStatusItem!
    private let popover = NSPopover()
    private var hotKey: HotKey?
    private var changes: AnyCancellable?
    private var outsideClickMonitor: Any?
    private var flashTimer: Timer?
    /// When the popover last closed, so the click that closed it doesn't reopen it.
    private var popoverClosedAt = Date.distantPast
    let store = Store()

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.image = Theme.menuBarMark()
            button.imagePosition = .imageLeading
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        let host = NSHostingController(rootView: RootView().environmentObject(store))
        host.sizingOptions = .preferredContentSize // popover height follows its content
        popover.contentViewController = host
        popover.behavior = ProcessInfo.processInfo.environment["BLOCKWISE_NO_AUTOCLOSE"] == "1"
            ? .applicationDefined : .transient
        popover.animates = false
        popover.delegate = self

        // ⌃⌥B opens Blockwise from anywhere (no Accessibility permission needed).
        hotKey = HotKey(keyCode: kVK_ANSI_B, modifiers: controlKey | optionKey) { [weak self] in
            self?.togglePopover()
        }

        // Clicking in another app hides the popover.
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.popover.isShown,
                      ProcessInfo.processInfo.environment["BLOCKWISE_NO_AUTOCLOSE"] != "1" else { return }
                self.popover.performClose(nil)
            }
        }

        // Catch up after sleep (a timer may have been started or stopped elsewhere).
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in await self?.store.refresh() }
        }

        // Redraw the menu bar title whenever the store changes (it ticks every second).
        changes = store.objectWillChange.sink { [weak self] _ in
            DispatchQueue.main.async { self?.updateStatusItem() }
        }

        store.start()
        updateStatusItem()

        let env = ProcessInfo.processInfo.environment
        // `BLOCKWISE_APPEARANCE=light|dark` forces an appearance (for screenshots).
        if let a = env["BLOCKWISE_APPEARANCE"] {
            NSApp.appearance = NSAppearance(named: a == "dark" ? .darkAqua : .aqua)
            popover.appearance = NSApp.appearance
        }
        // `BLOCKWISE_OPEN=1` opens the popover at launch (screenshots, debugging).
        if env["BLOCKWISE_OPEN"] == "1" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self.showPopover() }
        }
        // `BLOCKWISE_STATUS_TEST=1` (with BLOCKWISE_MOCK=idle) logs where the menu bar item
        // and the popover's arrow are as the timer starts, ticks past 9:59 and stops while
        // the popover is open. The arrow must stay centered on the item throughout.
        if env["BLOCKWISE_STATUS_TEST"] == "1" { runStatusTest() }
        // `BLOCKWISE_SNAPSHOT=/path.png` writes the popover to a PNG, logs the menu bar
        // title, then quits. Used to check the UI without screen-recording permission.
        if let path = env["BLOCKWISE_SNAPSHOT"] {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self.showPopover() }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                self.snapshot(to: path)
                let title = self.statusItem.button?.attributedTitle.string ?? ""
                FileHandle.standardError.write("menu bar title: '\(title)'\n".data(using: .utf8)!)
                NSApp.terminate(nil)
            }
        }
    }

    // MARK: - Menu bar item

    private enum ItemKind { case icon, running, paused }
    /// What the menu bar item currently shows.
    private var shownKind: ItemKind = .icon
    /// While the popover is open the item keeps its form and width, so the popover's
    /// arrow stays lined up with it. Changes (icon ↔ timer) apply when it closes.
    private var frozen = false
    private let itemFont = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)

    private var currentKind: ItemKind {
        store.running != nil ? .running : store.paused != nil ? .paused : .icon
    }

    private func updateStatusItem() {
        if store.attention && flashTimer == nil { startFlashing() }
        let kind = currentKind
        if frozen && kind != shownKind { return } // apply once the popover closes
        guard let button = statusItem.button else { return }
        if frozen, kind == .running, let r = store.running,
           runningTitle(r, clock: TimeFormat.clock(store.displaySeconds)).size().width > pinnedTitleWidth + 0.5 {
            return // e.g. 9:59 → 10:00 is wider: hold until the popover closes
        }

        switch kind {
        case .running:
            let r = store.running!
            button.image = nil
            button.attributedTitle = runningTitle(r, clock: TimeFormat.clock(store.displaySeconds))
            button.setAccessibilityLabel("Blockwise: \(r.category.name), \(TimeFormat.clock(store.displaySeconds))")
        case .paused:
            let p = store.paused!
            button.image = nil
            button.attributedTitle = pausedTitle(clock: TimeFormat.clock(p.seconds))
            button.setAccessibilityLabel("Blockwise: paused, \(p.category.name)")
        case .icon:
            button.image = Theme.menuBarMark()
            button.attributedTitle = NSAttributedString(string: "")
            button.setAccessibilityLabel("Blockwise")
        }
        shownKind = kind
    }

    /// "● 12:34  Studying", with the dot in the category's color.
    private func runningTitle(_ r: Running, clock: String) -> NSAttributedString {
        let title = NSMutableAttributedString(
            string: "●",
            attributes: [.foregroundColor: Theme.nsColor(hex: r.category.color), .font: itemFont]
        )
        let name = r.category.name.count > 16 ? String(r.category.name.prefix(15)) + "…" : r.category.name
        title.append(NSAttributedString(string: " \(clock)  \(name)", attributes: [.font: itemFont]))
        return title
    }

    private func pausedTitle(clock: String) -> NSAttributedString {
        NSAttributedString(string: "❚❚ \(clock)",
                           attributes: [.font: itemFont, .foregroundColor: NSColor.secondaryLabelColor])
    }

    /// Title width when the popover opened; while open, updates that would be wider wait.
    private var pinnedTitleWidth: CGFloat = 0

    /// Fix the item at exactly its current width before the popover opens, so opening
    /// it never moves anything.
    private func pinItemWidth() {
        guard let button = statusItem.button, let slot = button.window?.frame.width, slot > 0 else { return }
        pinnedTitleWidth = button.attributedTitle.size().width
        // The menu bar adds its own padding around `length`; measure it and compensate.
        statusItem.length = slot
        button.window?.layoutIfNeeded()
        if let after = button.window?.frame.width, abs(after - slot) > 0.5 {
            statusItem.length = max(1, slot - (after - slot))
        }
    }

    private func unpinItemWidth() {
        frozen = false
        statusItem.length = NSStatusItem.variableLength
        updateStatusItem()
    }

    /// A countdown finished: blink the menu bar item until the popover is opened.
    private func startFlashing() {
        var visible = true
        var flips = 0
        flashTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else { timer.invalidate(); return }
                visible.toggle()
                flips += 1
                self.statusItem.button?.alphaValue = visible ? 1 : 0.25
                if !self.store.attention || flips > 40 {
                    self.statusItem.button?.alphaValue = 1
                    timer.invalidate()
                    self.flashTimer = nil
                }
            }
        }
    }

    // MARK: - Popover

    @objc private func statusItemClicked(_ sender: Any?) {
        if NSApp.currentEvent?.type == .rightMouseUp {
            showContextMenu()
            return
        }
        // A click on the icon while open has already closed the (transient) popover.
        guard Date().timeIntervalSince(popoverClosedAt) > 0.3 else { return }
        togglePopover()
    }

    func togglePopover() {
        if popover.isShown { popover.performClose(nil) } else { showPopover() }
    }

    func showPopover() {
        guard let button = statusItem.button else { return }
        updateStatusItem()
        // Pin before showing, so the popover anchors to the item's final position.
        pinItemWidth()
        frozen = true
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
        store.attention = false
        Task { await store.refresh() }
    }

    func popoverDidClose(_ notification: Notification) {
        popoverClosedAt = Date()
        unpinItemWidth()
    }

    private func showContextMenu() {
        let menu = NSMenu()
        if store.phase == .signedIn {
            menu.addItem(withTitle: "Open full timeline", action: #selector(openTimeline), keyEquivalent: "").target = self
            menu.addItem(.separator())
        }
        menu.addItem(withTitle: "Quit Blockwise", action: #selector(quit), keyEquivalent: "q").target = self
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil // so left clicks open the popover again
    }

    @objc private func openTimeline() { store.openSite("timeline") }
    @objc private func quit() { NSApp.terminate(nil) }

    // MARK: - Position test (BLOCKWISE_STATUS_TEST)

    private func logPositions(_ label: String) {
        let item = statusItem.button?.window?.frame ?? .zero
        let pop = popover.contentViewController?.view.window?.frame
        let offset = popover.isShown ? (pop.map { String(format: "%+.1f", $0.midX - item.midX) } ?? "?") : "closed"
        let line = String(format: "%-34@ itemX=%.1f width=%.1f arrowOffset=%@ title='%@'\n",
                          label as NSString, item.minX, item.width, offset as NSString,
                          (statusItem.button?.attributedTitle.string ?? "") as NSString)
        FileHandle.standardError.write(line.data(using: .utf8)!)
    }

    private func runStatusTest() {
        let steps: [(TimeInterval, String, () -> Void)] = [
            (1.0, "idle, closed", {}),
            (1.5, "idle, opened", { self.showPopover() }),
            (2.5, "started 9:58 while open", { self.store.mockStart(secondsAgo: 598) }),
            (5.5, "ticked past 10:00 while open", {}),
            (6.5, "closed (timer shows now)", { self.popover.performClose(nil) }),
            (7.5, "reopened while running", { self.showPopover() }),
            (8.5, "stopped while open", { self.store.mockStop() }),
            (9.5, "closed (icon again)", { self.popover.performClose(nil) }),
        ]
        for (delay, label, action) in steps {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                action()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.logPositions(label) }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 10.5) { NSApp.terminate(nil) }
    }

    // MARK: - Snapshot (BLOCKWISE_SNAPSHOT)

    private func snapshot(to path: String) {
        guard let view = popover.contentViewController?.view, let layer = view.layer else { return }
        let scale = view.window?.backingScaleFactor ?? 2
        let w = Int(view.bounds.width * scale), h = Int(view.bounds.height * scale)
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        ctx.cgContext.scaleBy(x: scale, y: scale)
        view.effectiveAppearance.performAsCurrentDrawingAppearance {
            NSColor.windowBackgroundColor.setFill()
            view.bounds.fill()
        }
        // Layer coordinates are flipped relative to the bitmap context.
        ctx.cgContext.translateBy(x: 0, y: view.bounds.height)
        ctx.cgContext.scaleBy(x: 1, y: -1)
        layer.render(in: ctx.cgContext)
        NSGraphicsContext.restoreGraphicsState()
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}
