import CoreGraphics
import Foundation
import Vision

/// Reads the mesos shown at the bottom of the inventory (only while it's open), with Vision:
/// the number is the text just left of the "MESOS" label.
final class MesosReader {
    /// Where the number and label were last found, in picture pixels (top-left origin): read there first.
    private var lastBox: CGRect?
    private var lastFullLook = Date.distantPast

    /// The mesos shown, or nil when the inventory isn't open (or the number isn't clear).
    func read(_ img: CGImage) -> Int64? {
        if let box = lastBox {
            let pad = box.height * 1.5
            let r = box.insetBy(dx: -pad, dy: -pad).intersection(CGRect(x: 0, y: 0, width: img.width, height: img.height)).integral
            if let crop = img.cropping(to: r), let (value, found) = look(crop, scale: 2) {
                lastBox = CGRect(x: r.minX + found.minX, y: r.minY + found.minY, width: found.width, height: found.height)
                return value
            }
        }
        // The whole window costs ~200 ms: not more than every 3 seconds.
        guard Date().timeIntervalSince(lastFullLook) >= 3 else { return nil }
        lastFullLook = Date()
        guard let (value, found) = look(img, scale: 1) else { return nil }
        lastBox = found
        return value
    }

    /// -> (mesos, box around the number and label in `img` pixels)
    private func look(_ img: CGImage, scale: Int) -> (Int64, CGRect)? {
        let src = scale > 1 ? (ExpReader.upscale(img, by: scale) ?? img) : img
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        guard (try? VNImageRequestHandler(cgImage: src, options: [:]).perform([request])) != nil else { return nil }
        let obs = request.results ?? []
        guard let label = obs.first(where: { $0.topCandidates(1).first?.string.uppercased().contains("MESO") == true }) else { return nil }
        let lb = label.boundingBox
        // The number: on the label's line, ending left of it.
        let candidates = obs.filter { o in
            let b = o.boundingBox
            return b.maxX <= lb.minX + lb.width * 0.3 && abs(b.midY - lb.midY) < max(b.height, lb.height) && lb.minX - b.maxX < lb.width * 2
        }.sorted { $0.boundingBox.maxX > $1.boundingBox.maxX }
        guard let num = candidates.first else { return nil }
        for cand in num.topCandidates(3) {
            if let v = Self.parse(cand.string) {
                let u = num.boundingBox.union(lb)
                let w = CGFloat(img.width), h = CGFloat(img.height)
                return (v, CGRect(x: u.minX * w, y: (1 - u.maxY) * h, width: u.width * w, height: u.height * h))
            }
        }
        return nil
    }

    /// "32,914" -> 32914. Groups of three after the first, as the game writes it ("." accepted for ",").
    static func parse(_ text: String) -> Int64? {
        let t = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ".", with: ",")
        guard t.range(of: #"^\d{1,3}(,\d{3})*$"#, options: .regularExpression) != nil else { return nil }
        return Int64(t.replacingOccurrences(of: ",", with: ""))
    }
}
