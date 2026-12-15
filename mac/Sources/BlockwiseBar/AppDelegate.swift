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

    private func updateStatusItem() {
        guard let button = statusItem.button else { return }
        let font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)

        if let r = store.running {
            // "● 12:34  Studying", with the dot in the category's color.
            let title = NSMutableAttributedString(
                string: "●",
                attributes: [.foregroundColor: Theme.nsColor(hex: r.category.color), .font: font]
            )
            let name = r.category.name.count > 16 ? String(r.category.name.prefix(15)) + "…" : r.category.name
            title.append(NSAttributedString(
                string: " \(TimeFormat.clock(store.displaySeconds))  \(name)",
                attributes: [.font: font]
            ))
            button.image = nil
            button.attributedTitle = title
            button.setAccessibilityLabel("Blockwise: \(r.category.name), \(TimeFormat.clock(store.displaySeconds))")
        } else if let p = store.paused {
            button.image = nil
            button.attributedTitle = NSAttributedString(
                string: "❚❚ \(TimeFormat.clock(p.seconds))",
                attributes: [.font: font, .foregroundColor: NSColor.secondaryLabelColor]
            )
            button.setAccessibilityLabel("Blockwise: paused, \(p.category.name)")
        } else {
            button.image = Theme.menuBarMark()
            button.attributedTitle = NSAttributedString(string: "")
            button.setAccessibilityLabel("Blockwise")
        }

        if store.attention && flashTimer == nil { startFlashing() }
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
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
        store.attention = false
        Task { await store.refresh() }
    }

    func popoverDidClose(_ notification: Notification) {
        popoverClosedAt = Date()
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
