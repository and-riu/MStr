import Carbon
import AppKit
import SwiftUI

/// A panel that floats over the game without taking focus away from it.
/// Dragging anywhere on it moves it (SwiftUI content swallows the usual "move by background"),
/// and it may go anywhere, over the menu bar or partly off screen included.
final class OverlayPanel: NSPanel {
    override var canBecomeKey: Bool { true }

    private var dragStartMouse: NSPoint?
    private var dragStartOrigin: NSPoint = .zero
    private var dragging = false

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            dragStartMouse = NSEvent.mouseLocation
            dragStartOrigin = frame.origin
            dragging = false
        case .leftMouseDragged:
            if let start = dragStartMouse {
                let now = NSEvent.mouseLocation
                if !dragging && hypot(now.x - start.x, now.y - start.y) > 3 { dragging = true }
                if dragging {
                    setFrameOrigin(NSPoint(x: dragStartOrigin.x + now.x - start.x, y: dragStartOrigin.y + now.y - start.y))
                    return
                }
            }
        case .leftMouseUp:
            dragStartMouse = nil
            if dragging {
                dragging = false
                // Let a button under the pointer see the release away from itself, so a drag never clicks it.
                if let up = NSEvent.mouseEvent(with: .leftMouseUp, location: NSPoint(x: -10_000, y: -10_000),
                                               modifierFlags: event.modifierFlags, timestamp: event.timestamp,
                                               windowNumber: windowNumber, context: nil,
                                               eventNumber: event.eventNumber, clickCount: event.clickCount, pressure: 0) {
                    super.sendEvent(up)
                }
                saveFrame(usingName: "MapleEXPPanel")
                return
            }
        default:
            break
        }
        super.sendEvent(event)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let tracker = Tracker()
    let capture = GameCapture()
    let reader = ExpReader()
    let mesosReader = MesosReader()
    lazy var potionReader = PotionReader(tableURL: Bundle.main.url(forResource: "potion_table", withExtension: "json"))
    let partyReader = PartyReader()
    var partyTick = 0
    lazy var mapReader = MapReader(listURL: Bundle.main.url(forResource: "maps", withExtension: "txt"))
    var logWindow: NSWindow?
    var panel: OverlayPanel!
    var statusItem: NSStatusItem?
    var popover: NSPopover?

    /// Menu bar mode: no floating window, the numbers sit in the menu bar and the panel drops down from there.
    var menuBarMode: Bool {
        get { UserDefaults.standard.bool(forKey: "menuBarMode") }
        set { UserDefaults.standard.set(newValue, forKey: "menuBarMode"); applyMode() }
    }

    func makeView(inMenuBar: Bool) -> OverlayView {
        OverlayView(tracker: tracker, inMenuBar: inMenuBar,
                    onQuit: { NSApp.terminate(nil) },
                    onToggleMenuBar: { [weak self] in self?.menuBarMode.toggle() },
                    onShowLog: { [weak self] in self?.showLog() })
    }

    func applicationDidFinishLaunching(_ note: Notification) {
        if !CGPreflightScreenCaptureAccess() { CGRequestScreenCaptureAccess() }
        tracker.onRunFinished = { RunLog.shared.add($0) }
        // ⌥1 Start/Pause, ⌥2 Reset, ⌥3 details (kVK_ANSI_1/2/3)
        HotKeys.shared.register(keyCode: 18, modifiers: optionKey) { [weak self] in MainActor.assumeIsolated { self?.tracker.toggle() } }
        HotKeys.shared.register(keyCode: 19, modifiers: optionKey) { [weak self] in MainActor.assumeIsolated { self?.tracker.reset() } }
        HotKeys.shared.register(keyCode: 20, modifiers: optionKey) {
            MainActor.assumeIsolated { UserDefaults.standard.set(!UserDefaults.standard.bool(forKey: "showDetails"), forKey: "showDetails") }
        }

        let host = NSHostingView(rootView: makeView(inMenuBar: false))
        panel = OverlayPanel(contentRect: NSRect(x: 0, y: 0, width: 230, height: 300),
                             styleMask: [.borderless, .nonactivatingPanel],
                             backing: .buffered, defer: false)
        panel.contentView = host
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.setContentSize(host.fittingSize)
        if !panel.setFrameUsingName("MapleEXPPanel") {
            if let s = NSScreen.main?.visibleFrame {
                panel.setFrameTopLeftPoint(NSPoint(x: s.maxX - panel.frame.width - 20, y: s.maxY - 20))
            }
        }
        panel.setFrameAutosaveName("MapleEXPPanel")
        applyMode()
        // "Details" opened or closed: fit the panel right away (not at the next reading).
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.fitPanel() }
        }

        Task { await loop() }
    }

    func applyMode() {
        if menuBarMode {
            panel.orderOut(nil)
            if statusItem == nil {
                let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
                item.autosaveName = "MapleEXPStatusItem"   // macOS remembers where it was dragged (⌘-drag)
                item.button?.target = self
                item.button?.action = #selector(statusClicked(_:))
                item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
                item.button?.font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .medium)
                statusItem = item
            }
            updateStatusItem()
        } else {
            popover?.performClose(nil)
            if let item = statusItem { NSStatusBar.system.removeStatusItem(item) }
            statusItem = nil
            fitPanel()
            panel.orderFrontRegardless()
        }
    }

    func updateStatusItem() {
        guard let button = statusItem?.button else { return }
        let text = OverlayView.menuBarText(tracker)
        if button.title != text { button.title = text }
    }

    @objc func statusClicked(_ sender: NSStatusBarButton) {
        if NSApp.currentEvent?.type == .rightMouseUp {
            let menu = NSMenu()
            menu.addItem(withTitle: "Show as Floating Window", action: #selector(leaveMenuBar), keyEquivalent: "").target = self
            menu.addItem(.separator())
            menu.addItem(withTitle: "Quit MStr", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
            statusItem?.menu = menu
            sender.performClick(nil)
            statusItem?.menu = nil
            return
        }
        if popover == nil {
            let p = NSPopover()
            p.behavior = .transient
            let host = NSHostingController(rootView: makeView(inMenuBar: true))
            host.sizingOptions = .preferredContentSize
            p.contentViewController = host
            popover = p
        }
        guard let p = popover else { return }
        if p.isShown {
            p.performClose(nil)
        } else {
            NSApp.activate(ignoringOtherApps: true)   // so a click anywhere else closes it
            p.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
        }
    }

    @objc func leaveMenuBar() { menuBarMode = false }

    func showLog() {
        if logWindow == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: LogView(log: RunLog.shared)))
            w.title = "MStr Log"
            w.setContentSize(NSSize(width: 820, height: 420))
            w.setFrameAutosaveName("MapleEXPLog")
            w.isReleasedWhenClosed = false
            logWindow = w
        }
        NSApp.activate(ignoringOtherApps: true)
        logWindow?.makeKeyAndOrderFront(nil)
    }

    func applicationWillTerminate(_ notification: Notification) {
        tracker.finishRun()      // log the run in progress
    }

    /// Keeps the floating panel's height snug as rows appear, its top edge where it is.
    func fitPanel() {
        guard !menuBarMode, let host = panel.contentView else { return }
        let size = host.fittingSize
        if abs(size.height - panel.frame.height) > 1 || abs(size.width - panel.frame.width) > 1 {
            var f = panel.frame
            f.origin.y += f.height - size.height
            f.size = size
            panel.setFrame(f, display: true)
        }
    }

    func loop() async {
        while true {
            await step()
            fitPanel()
            updateStatusItem()
            try? await Task.sleep(nanoseconds: 1_000_000_000)
        }
    }

    func step() async {
        // Without Screen Recording, every ScreenCaptureKit call shows macOS's permission prompt again:
        // once a second from this loop. Launch already asked once; leave ScreenCaptureKit alone until it's allowed.
        // (Happens when the allowed copy and the running copy are signed differently, e.g. an old build.)
        guard CGPreflightScreenCaptureAccess() else {
            tracker.noGame(permission: false)
            return
        }
        do {
            let (img, titleBar) = try await capture.captureWindow()
            let prefer = tracker.last?.level
            let reader = self.reader, mesosReader = self.mesosReader, potionReader = self.potionReader, mapReader = self.mapReader
            let partyReader = self.partyReader
            partyTick += 1
            let lookForParty = partyTick % 4 == 1          // the whole window every 4 s
            let (result, mesos, slots, map, party) = await Task.detached { () -> (ExpReader.Result, Int64?, [PotionReader.Slot]?, MapList.Entry?, PartyReader.Look?) in
                let exp = ExpReader.strip(fromWindow: img).map { reader.read(strip: $0, preferLevel: prefer) }
                    ?? ExpReader.Result(reading: nil, seen: "")
                let mesos = mesosReader.read(img)
                var slots: [PotionReader.Slot]?
                var party: PartyReader.Look?
                if let px = Pixels(img) {
                    let layout = GameLayout(width: Double(px.width), height: Double(px.height) - titleBar, top: titleBar)
                    slots = potionReader.read(px, layout: layout)
                    if lookForParty { party = partyReader.read(px, layout: layout) }
                }
                let map = mapReader.read(img, titleBar: titleBar)
                return (exp, mesos, slots, map, party)
            }.value
            tracker.update(result.reading, seen: result.seen)
            tracker.updateJob(result.job)
            tracker.updateParty(party)
            tracker.updateMap(map)
            tracker.updateMesos(mesos)
            tracker.updatePotions(slots)
        } catch GameCapture.Failure.noPermission {
            tracker.noGame(permission: false)
        } catch {
            tracker.noGame(permission: true)
        }
    }
}

if CommandLine.arguments.contains("--maps") {
    let reader = MapReader(listURL: SelfTest.resourceURL("maps", "txt"))
    for path in CommandLine.arguments.drop(while: { $0 != "--maps" }).dropFirst() {
        guard let img = NSImage(contentsOfFile: path)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { continue }
        let t0 = Date()
        let e = reader.read(img, titleBar: 56, every: 0)
        print((path as NSString).lastPathComponent, e.map { "\($0.name)\($0.town ? " (town)" : "")" } ?? "nil", "[\(Int(Date().timeIntervalSince(t0) * 1000)) ms]")
    }
    exit(0)
}

if CommandLine.arguments.contains("--potions") {
    let reader = PotionReader(tableURL: SelfTest.potionTableURL)
    for path in CommandLine.arguments.drop(while: { $0 != "--potions" }).dropFirst() {
        guard let img = NSImage(contentsOfFile: path)?.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let px = Pixels(img) else { print("\(path): can't open"); continue }
        let t0 = Date()
        let slots = reader.read(px, layout: SelfTest.layout(for: px))
        print((path as NSString).lastPathComponent, SelfTest.describe(slots), "[\(Int(Date().timeIntervalSince(t0) * 1000)) ms]")
    }
    exit(0)
}

if CommandLine.arguments.contains("--party") {
    PartyReader.debug = true
    for path in CommandLine.arguments.drop(while: { $0 != "--party" }).dropFirst() {
        guard let img = NSImage(contentsOfFile: path)?.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let px = Pixels(img) else { print("\(path): can't open"); continue }
        let t0 = Date()
        let (answer, scale) = PartyReader.look(px, scales: SelfTest.layout(for: px).candidateScales)
        print((path as NSString).lastPathComponent, answer, scale ?? 0, "[\(Int(Date().timeIntervalSince(t0) * 1000)) ms]")
    }
    exit(0)
}

if CommandLine.arguments.contains("--selftest") {
    exit(SelfTest.run(images: Array(CommandLine.arguments.drop { $0 != "--selftest" }.dropFirst())) ? 0 : 1)
}

MainActor.assumeIsolated {
    Migration.run()             // before anything reads the settings or the run log
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
