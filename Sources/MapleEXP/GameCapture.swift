import CoreGraphics
import Foundation
import ScreenCaptureKit

/// Finds the MapleStory window and captures the bottom strip of it (the status bar).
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

    func captureStrip() async throws -> CGImage {
        // Look the window up again every few seconds: it may have moved, resized or closed.
        if window == nil || Date().timeIntervalSince(lastLookup) > 5 {
            window = try await lookup()
            lastLookup = Date()
        }
        guard let w = window else { throw Failure.noWindow }
        let filter = SCContentFilter(desktopIndependentWindow: w)
        let scale = CGFloat(filter.pointPixelScale)
        let frac = ExpReader.stripFraction
        let cfg = SCStreamConfiguration()
        cfg.sourceRect = CGRect(x: 0, y: w.frame.height * (1 - frac), width: w.frame.width, height: w.frame.height * frac)
        cfg.width = Int(w.frame.width * scale)
        cfg.height = Int(w.frame.height * frac * scale)
        cfg.showsCursor = false
        cfg.ignoreShadowsSingleWindow = true
        do {
            return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: cfg)
        } catch {
            window = nil   // closed or minimized: find it again next time
            if !CGPreflightScreenCaptureAccess() { throw Failure.noPermission }
            throw Failure.noWindow
        }
    }
}
