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
    var panel: OverlayPanel!

    func applicationDidFinishLaunching(_ note: Notification) {
        if !CGPreflightScreenCaptureAccess() { CGRequestScreenCaptureAccess() }

        let host = NSHostingView(rootView: OverlayView(tracker: tracker, onQuit: { NSApp.terminate(nil) }))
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
        panel.orderFrontRegardless()

        Task { await loop() }
    }

    func loop() async {
        while true {
            await step()
            // Keep the panel's height snug as rows appear.
            if let host = panel.contentView {
                let size = host.fittingSize
                if abs(size.height - panel.frame.height) > 1 {
                    var f = panel.frame
                    f.origin.y += f.height - size.height
                    f.size = size
                    panel.setFrame(f, display: true)
                }
            }
            try? await Task.sleep(nanoseconds: 1_000_000_000)
        }
    }

    func step() async {
        do {
            let strip = try await capture.captureStrip()
            let prefer = tracker.last?.level
            let reader = self.reader
            let result = await Task.detached { reader.read(strip: strip, preferLevel: prefer) }.value
            tracker.update(result.reading, seen: result.seen)
        } catch GameCapture.Failure.noPermission {
            tracker.noGame(permission: false)
        } catch {
            tracker.noGame(permission: true)
        }
    }
}

if CommandLine.arguments.contains("--selftest") {
    exit(SelfTest.run(images: Array(CommandLine.arguments.drop { $0 != "--selftest" }.dropFirst())) ? 0 : 1)
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
