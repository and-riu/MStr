import CoreGraphics
import Foundation
import Vision

/// The game's map names (Resources/maps.txt from meowdb.com, via beanguri's overlay: "name<TAB>1" for towns).
/// A name read off the screen is snapped to the list's spelling when it's one clear match.
struct MapList {
    struct Entry { let name: String; let key: String; let town: Bool }
    let entries: [Entry]
    let byKey: [String: Entry]

    init(url: URL?) {
        var list: [Entry] = []
        if let url, let text = try? String(contentsOf: url, encoding: .utf8) {
            for line in text.split(separator: "\n") {
                let parts = line.split(separator: "\t", omittingEmptySubsequences: false)
                let name = String(parts[0]).trimmingCharacters(in: .whitespaces)
                guard name.count >= 3 else { continue }
                list.append(Entry(name: name, key: Self.key(name), town: parts.count > 1 && parts[1].trimmingCharacters(in: .whitespaces) == "1"))
            }
        }
        entries = list
        byKey = Dictionary(list.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
    }

    /// Only letters and digits, lower case: names that differ in punctuation are the same map.
    static func key(_ s: String) -> String {
        String(s.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) && $0.isASCII }.map(Character.init))
    }

    /// The list's entry for a name as read: the same letters, or one clear match a letter or two away.
    func find(_ read: String) -> Entry? {
        // Vision reads the game's "I" as "!" or "|" now and then ("The Burnt Land III" as "…!!!I"): dropped
        // as punctuation, that left "…I", another map.
        let k = Self.key(read.replacingOccurrences(of: "!", with: "I").replacingOccurrences(of: "|", with: "I"))
        guard k.count >= 3 else { return nil }
        if let e = byKey[k] { return e }
        var best: (Int, Entry)?, second = Int.max
        for e in entries where abs(e.key.count - k.count) <= 2 {
            let d = Self.distance(k, e.key)
            if best == nil || d < best!.0 { second = best?.0 ?? second; best = (d, e) }
            else if d < second { second = d }
        }
        let allowed = k.count >= 24 ? 2 : 1
        guard let b = best, b.0 <= allowed, second - b.0 >= 1 else { return nil }
        return b.1
    }

    static func distance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        var prev = Array(0...b.count)
        for i in 1...max(a.count, 1) where !a.isEmpty {
            var row = [i]
            for j in 1...max(b.count, 1) where !b.isEmpty {
                row.append(min(prev[j] + 1, row[j - 1] + 1, prev[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1)))
            }
            prev = row
        }
        return prev.last ?? 0
    }
}

/// Reads the map's name from the minimap (top left of the game): of the lines Vision reads there, the
/// lowest one that is a known map (the street name above it, like "Hidden Street", isn't one).
final class MapReader {
    let list: MapList
    private var lastLook = Date.distantPast

    init(listURL: URL?) { list = MapList(url: listURL) }

    /// nil when it's not time to look yet or no known map name is in sight.
    func read(_ img: CGImage, titleBar: Double, every seconds: TimeInterval = 3) -> MapList.Entry? {
        guard Date().timeIntervalSince(lastLook) >= seconds else { return nil }
        lastLook = Date()
        let top = Int(titleBar)
        let h = img.height - top
        let r = CGRect(x: 0, y: top, width: Int(Double(img.width) * 0.45), height: Int(Double(h) * 0.35))
        guard let crop = img.cropping(to: r) else { return nil }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        guard (try? VNImageRequestHandler(cgImage: crop, options: [:]).perform([request])) != nil else { return nil }
        let lines = (request.results ?? []).sorted { $0.boundingBox.midY > $1.boundingBox.midY }   // top first
        var found: MapList.Entry?
        for o in lines {
            for cand in o.topCandidates(3) {
                if let e = list.find(cand.string) { found = e; break }
            }
        }
        return found
    }
}
