import CoreGraphics
import Foundation
import Vision

struct ExpReading: Equatable {
    let level: Int
    let exp: Int64
    let pct: Double
    var total: Int64 { ExpTable.total(level: level, exp: exp) }
    var need: Int64 { ExpTable.need(level: level) ?? 0 }
}

/// Turns the text after "EXP" on the status bar into a reading.
/// Vision often reads the "[" before the percent as a digit ("50,357[36.32%]" -> "50.357136.32%"),
/// so every way of splitting the digits is tried and only splits that fit the EXP table are kept.
enum ExpParser {
    static func parse(_ text: String, preferLevel: Int? = nil) -> ExpReading? {
        func digits<S: Sequence>(_ s: S) -> [Character] where S.Element == Character {
            s.compactMap { ch in
                if ch.isASCII && ch.isNumber { return ch }
                switch ch {           // letters Vision mistakes for digits
                case "O", "o", "D": return "0"
                case "S", "s": return "5"
                case "B": return "8"
                default: break
                }
                return nil
            }
        }
        // Ways to find the percent's two decimals: right before "%", or right after the last
        // decimal point (when "%]" was misread as something else).
        var splits: [(rest: [Character], dec: Int)] = []
        if let p = text.lastIndex(of: "%") {
            let d = digits(text[..<p])
            if d.count >= 4, let dec = Int(String(d.suffix(2))) { splits.append((Array(d.dropLast(2)), dec)) }
        }
        if let s = text.lastIndex(where: { $0 == "." || $0 == "," }) {
            let after = text[text.index(after: s)...].prefix { $0.isASCII && $0.isNumber }
            let d = digits(text[..<s])
            if after.count >= 2, d.count >= 2, let dec = Int(String(after.prefix(2))) {
                splits.append((d, dec))
            }
        }
        var found: [(reading: ExpReading, exact: Bool)] = []
        for (rest, dec) in splits {
            found += candidates(rest: rest, dec: dec, preferLevel: preferLevel)
        }
        // An exact fit always beats a loose one, whatever level was being tracked.
        let exact = found.filter(\.exact).map(\.reading)
        let pool = exact.isEmpty ? found.map(\.reading) : exact
        if let p = preferLevel, let r = pool.first(where: { $0.level == p || $0.level == p + 1 }) { return r }
        return pool.first
    }

    private static func candidates(rest: [Character], dec: Int, preferLevel: Int?) -> [(reading: ExpReading, exact: Bool)] {
        var found: [(reading: ExpReading, exact: Bool)] = []
        // (percent digits before the decimal point, characters of junk between EXP and percent)
        for (k, j) in [(2, 0), (2, 1), (1, 0), (1, 1)] {
            guard rest.count >= k + j + 1 else { continue }
            let pDigits = rest.suffix(k)
            if k == 2 && pDigits.first == "0" { continue }
            guard let pInt = Int(String(pDigits)) else { continue }
            let pct = Double(pInt) + Double(dec) / 100
            guard pct < 100 else { continue }
            let expDigits = rest.dropLast(k + j)
            if expDigits.count > 1 && expDigits.first == "0" { continue }
            guard expDigits.count <= 12, let exp = Int64(String(expDigits)), exp > 0 else { continue }
            // Strict: the percent must be exp/need rounded to 2 decimals. The looser table check only
            // keeps a reading at the level already being tracked (in case a table value is slightly off).
            let exact = ExpTable.exactLevels(exp: exp, pct: pct)
            let level: Int?
            if let p = preferLevel, exact.contains(p) { level = p }
            else if let p = preferLevel, exact.contains(p + 1) { level = p + 1 }
            else if exact.count == 1 { level = exact[0] }
            else if let p = preferLevel, exact.isEmpty, ExpTable.levels(exp: exp, pct: pct).contains(p) { level = p }
            else { level = nil }
            if let level { found.append((ExpReading(level: level, exp: exp, pct: pct), !exact.isEmpty)) }
        }
        return found
    }
}

/// Reads the status bar with Apple's Vision text recognition.
final class ExpReader {
    /// Share of the window's height, from the bottom, that holds the status bar.
    static let stripFraction: CGFloat = 0.10

    struct Result {
        let reading: ExpReading?
        let seen: String   // what Vision read after "EXP" (for the status line and debugging)
        var job: String? = nil
    }

    /// Job names as the status bar shows them (old-style, as in Classic World; from beanguri's overlay).
    static let jobs = ["Beginner",
        "Swordman", "Fighter", "Crusader", "Hero", "Page", "White Knight", "Paladin",
        "Spearman", "Dragon Knight", "Dark Knight",
        "Magician", "Wizard (Fire,Poison)", "Mage (Fire,Poison)", "Arch Mage (Fire,Poison)",
        "Wizard (Ice,Lightning)", "Mage (Ice,Lightning)", "Arch Mage (Ice,Lightning)",
        "Cleric", "Priest", "Bishop",
        "Archer", "Hunter", "Ranger", "Bowmaster", "Crossbowman", "Sniper", "Marksman",
        "Rogue", "Assassin", "Hermit", "Night Lord", "Bandit", "Chief Bandit", "Shadower",
        "Pirate", "Brawler", "Marauder", "Buccaneer", "Gunslinger", "Outlaw", "Corsair",
        "Warrior", "Bowman", "Thief"]
    private static let jobKeys = jobs.map { (MapList.key($0), $0) }

    static func job(in text: String) -> String? {
        let k = MapList.key(text)
        guard k.count >= 4 else { return nil }
        if let hit = jobKeys.first(where: { $0.0 == k }) { return hit.1 }
        let near = jobKeys.filter { abs($0.0.count - k.count) <= 1 && MapList.distance($0.0, k) <= 1 }
        return near.count == 1 ? near[0].1 : nil
    }

    /// Where the EXP text was last found, in the strip (Vision's normalized coordinates, origin bottom-left).
    private var expBox: CGRect?
    private var lastJob: String?
    private var lastJobLook = Date.distantPast

    /// `strip` is the bottom of the game window (see stripFraction). Vision misses the bar now and then
    /// when the strip is busy (chat, background), so it tries a tight crop around where EXP was last
    /// found, then the bottom 70%, 50% and all of the strip.
    func read(strip: CGImage, preferLevel: Int?) -> Result {
        var crops: [CGRect] = []
        if let b = expBox {
            let x0 = max(0, b.minX - 0.02), x1 = min(1, b.maxX + 0.05)
            let y0 = max(0, b.minY - b.height * 0.8), y1 = min(1, b.maxY + b.height * 0.8)
            crops.append(CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0))
        }
        crops += [0.7, 0.5, 1.0].map { CGRect(x: 0, y: 0, width: 1, height: $0) }
        var seen = ""
        for crop in crops {
            let px = CGRect(x: crop.minX * CGFloat(strip.width), y: (1 - crop.maxY) * CGFloat(strip.height),
                            width: crop.width * CGFloat(strip.width), height: crop.height * CGFloat(strip.height)).integral
            guard let part = strip.cropping(to: px) else { continue }
            let (reading, text, box, job) = readOnce(part, preferLevel: preferLevel)
            if seen.isEmpty { seen = text }
            if let reading, let box {
                expBox = CGRect(x: crop.minX + box.minX * crop.width, y: crop.minY + box.minY * crop.height,
                                width: box.width * crop.width, height: box.height * crop.height)
                // The tight crop around EXP doesn't hold the job: look it up now and then on the whole strip.
                if job != nil { lastJob = job }
                else if Date().timeIntervalSince(lastJobLook) > 30 {
                    lastJobLook = Date()
                    if let j = readOnce(strip, preferLevel: preferLevel).3 { lastJob = j }
                }
                return Result(reading: reading, seen: text, job: lastJob)
            }
        }
        return Result(reading: nil, seen: seen)
    }

    private func readOnce(_ img: CGImage, preferLevel: Int?) -> (ExpReading?, String, CGRect?, String?) {
        let big = Self.upscale(img, by: 2) ?? img
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        do {
            try VNImageRequestHandler(cgImage: big, options: [:]).perform([request])
        } catch {
            return (nil, "", nil, nil)
        }
        let obs = (request.results ?? []).sorted { $0.boundingBox.minX < $1.boundingBox.minX }
        let job = obs.lazy.compactMap { $0.topCandidates(1).first.flatMap { Self.job(in: $0.string) } }.first
        var seen = ""
        for (i, o) in obs.enumerated() {
            for cand in o.topCandidates(3) {
                guard let r = cand.string.range(of: "[EF][XK][PF]", options: [.regularExpression, .caseInsensitive]) else { continue }
                var tail = String(cand.string[r.upperBound...])
                var box = o.boundingBox
                // Vision may split "EXP" and its numbers into two boxes: add the next box on the same line.
                if !tail.contains("%"), i + 1 < obs.count {
                    let n = obs[i + 1]
                    if abs(n.boundingBox.midY - o.boundingBox.midY) < o.boundingBox.height * 0.6 {
                        tail += n.topCandidates(1).first?.string ?? ""
                        box = box.union(n.boundingBox)
                    }
                }
                let text = tail.trimmingCharacters(in: .whitespaces)
                if seen.isEmpty { seen = text }
                if let reading = ExpParser.parse(tail, preferLevel: preferLevel) {
                    return (reading, text, box, job)
                }
            }
        }
        return (nil, seen, nil, job)
    }

    /// Crops the status-bar strip off a whole-window image (for tests with screenshots).
    static func strip(fromWindow img: CGImage) -> CGImage? {
        let h = CGFloat(img.height)
        let top = Int(h * (1 - stripFraction))
        return img.cropping(to: CGRect(x: 0, y: top, width: img.width, height: img.height - top))
    }

    static func upscale(_ img: CGImage, by f: Int) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: img.width * f, height: img.height * f,
                                  bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .none
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: ctx.width, height: ctx.height))
        return ctx.makeImage()
    }
}
