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

    /// What picking the game needs to know about a window.
    struct Candidate {
        var title: String
        var app: String
        var width: Double
        var height: Double
    }

    /// The game's own app (Nexon's Mac client), or a window titled just "MapleStory" (the game under another
    /// Wine wrapper). Not any window that mentions it: a browser tab about the game has it in its title too.
    static func isGame(_ c: Candidate) -> Bool {
        let title = c.title.trimmingCharacters(in: .whitespaces)
        let ownApp = c.app.localizedCaseInsensitiveContains("MapleStory")
        return title.localizedCaseInsensitiveContains("MapleStory")
            && (ownApp || title.caseInsensitiveCompare("MapleStory") == .orderedSame)
            && !c.title.localizedCaseInsensitiveContains("Launcher")
            && !c.app.localizedCaseInsensitiveContains("Launcher")
            && c.width >= 400 && c.height >= 300
    }

    /// The index of the game's window among `windows`, the biggest if there are several.
    static func pick(_ windows: [Candidate]) -> Int? {
        windows.indices.filter { isGame(windows[$0]) }.max { windows[$0].width * windows[$0].height < windows[$1].width * windows[$1].height }
    }

    private func lookup() async throws -> SCWindow? {
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
            let others = content.windows.filter { $0.owningApplication?.processID != getpid() }
            let candidates = others.map {
                Candidate(title: $0.title ?? "", app: $0.owningApplication?.applicationName ?? "",
                          width: $0.frame.width, height: $0.frame.height)
            }
            return Self.pick(candidates).map { others[$0] }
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
