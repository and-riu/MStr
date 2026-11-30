import AppKit
import CoreGraphics
import Foundation
import ScreenCaptureKit

/// Finds the MapleStory window and captures it.
/// Captures only that window, so other windows on top of it (this overlay too) don't matter.
final class GameCapture {
    enum Failure: Error { case noPermission, noWindow }

    private var window: SCWindow?
    private var lastLookup = Date.distantPast

    private func isGame(_ w: SCWindow) -> Bool {
        let title = w.title ?? ""
        let app = w.owningApplication?.applicationName ?? ""
        return title.localizedCaseInsensitiveContains("MapleStory")
            && !title.localizedCaseInsensitiveContains("Launcher")
            && !app.localizedCaseInsensitiveContains("Launcher")
            && w.owningApplication?.processID != getpid()
            && w.frame.width >= 400 && w.frame.height >= 300
    }

    private func lookup() async throws -> SCWindow? {
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
            return content.windows.filter(isGame).max { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }
        } catch {
            if !CGPreflightScreenCaptureAccess() { throw Failure.noPermission }
            throw error
        }
    }

    /// The whole window, and the height of its title bar in pixels (0 in fullscreen).
    func captureWindow() async throws -> (image: CGImage, titleBar: Double) {
        // Look the window up again every few seconds: it may have moved, resized or closed.
        if window == nil || Date().timeIntervalSince(lastLookup) > 5 {
            window = try await lookup()
            lastLookup = Date()
        }
        guard let w = window else { throw Failure.noWindow }
        let filter = SCContentFilter(desktopIndependentWindow: w)
        let scale = CGFloat(filter.pointPixelScale)
        let cfg = SCStreamConfiguration()
        cfg.width = Int(w.frame.width * scale)
        cfg.height = Int(w.frame.height * scale)
        cfg.showsCursor = false
        cfg.ignoreShadowsSingleWindow = true
        // A window as big as a screen is fullscreen: no title bar. Otherwise macOS's is 28 points.
        let fullscreen = NSScreen.screens.contains { $0.frame.size == w.frame.size }
        do {
            let img = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: cfg)
            return (img, fullscreen ? 0 : 28 * Double(scale))
        } catch {
            window = nil   // closed or minimized: find it again next time
            if !CGPreflightScreenCaptureAccess() { throw Failure.noPermission }
            throw Failure.noWindow
        }
    }
}
