import AppKit
import SwiftUI

/// A panel that floats over the game without taking focus away from it.
final class OverlayPanel: NSPanel {
    override var canBecomeKey: Bool { true }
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
