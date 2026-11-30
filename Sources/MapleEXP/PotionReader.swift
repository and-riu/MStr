import Foundation

/// Reads the keyboard quick-slot bar: which item each slot holds (icon fingerprint, with its NPC price)
/// and the count drawn on it (the game's own pixel font). Ported from beanguri/Maple-Classic-Exp-Overlay
/// (potion_bar.py, potions.py, glyphs.py, assets/potion_table.json; MIT).
final class PotionReader {
    struct Slot: Equatable {
        let index: Int          // 0..7: Q W E R / A S D F (the 2-row bar)
        let item: String?
        let price: Int?
        let count: Int?
    }

    // MARK: bar geometry (design pixels from the bottom centre; potion_bar.KB_*)

    static let kbX0 = 257.0, kbY0 = -172.6, kbPX = 34.93, kbPY = 34.13, kbW = 32.2, kbH = 30.9
    static let keys = ["Q", "W", "E", "R", "A", "S", "D", "F"]

    /// The 8 slots of the 2-row bar (rows 1-2 of the 3-row grid), in picture pixels.
    static func slotRects(_ L: GameLayout, scale s: Double) -> [(x: Double, y: Double, w: Double, h: Double)] {
        var out: [(Double, Double, Double, Double)] = []
        for row in 1...2 {
            for col in 0..<4 {
                let (x, y) = L.point(dx: kbX0 + kbPX * Double(col), dy: kbY0 + kbPY * Double(row), scale: s)
                out.append((x.rounded(), y.rounded(), (kbW * s).rounded(), (kbH * s).rounded()))
            }
        }
        return out
    }

    private let table: PotionTable?
    private var scale: Double?
    private var hints: [Int: (Double, Double)] = [:]   // per slot: the sub-pixel offset that read last time

    init(tableURL: URL?) {
        table = tableURL.flatMap { PotionTable(url: $0) }
    }

    var hasTable: Bool { table != nil }

    /// Reads all 8 slots, or nil when the bar isn't in sight (covered, hidden, other layout).
    func read(_ px: Pixels, layout L: GameLayout) -> [Slot]? {
        let scales = scale.map { last in [last] + L.candidateScales.filter { abs($0 - last) > 0.01 } } ?? L.candidateScales
        for s in scales {
            let rects = Self.slotRects(L, scale: s)
            let plates = rects.filter { Self.isItemSlot(px, $0) }.count
            // The bar's slots are light plates; an item can hide its plate, so 5 of 8 is enough.
            guard plates >= 5 else { continue }
            scale = s
            return rects.enumerated().map { i, r in
                var item: String?, price: Int?
                if let t = table, let fp = Self.fingerprint(px, r) {
                    if let hit = t.identify(fp), hit.kind == "consumable" { item = hit.name; price = hit.price }
                }
                let count = item == nil ? nil : readCount(px, r, scale: s, slot: i)
                return Slot(index: i, item: item, price: price, count: count)
            }
        }
        return nil
    }

    // MARK: counts (glyphs.read_count)

    private static let glyphs: [Character: (rows: [String], adv: Int)] = [
        "0": ([".XXXX.", "X....X", "X....X", "X....X", "X....X", "X....X", "X....X", "X....X", ".XXXX."], 8),
        "1": (["..X...", "XXX...", "..X...", "..X...", "..X...", "..X...", "..X...", "..X...", "..X..."], 5),
        "2": ([".XXXX.", "X....X", ".....X", ".....X", "....X.", "..XX..", ".X....", "X.....", "XXXXXX"], 8),
        "3": ([".XXXX.", "X....X", ".....X", ".....X", "..XXX.", ".....X", ".....X", "X....X", ".XXXX."], 8),
        "4": (["....X.", "...XX.", "..X.X.", ".X..X.", "X...X.", "XXXXXX", "....X.", "....X.", "....X."], 8),
        "5": (["XXXXXX", "X.....", "X.....", "XXXXX.", ".....X", ".....X", ".....X", "X....X", ".XXXX."], 8),
        "6": (["..XXX.", ".X....", "X.....", "XXXXX.", "X....X", "X....X", "X....X", "X....X", ".XXXX."], 8),
        "7": (["XXXXXX", ".....X", "....X.", "....X.", "...X..", "...X..", "..X...", "..X...", ".X...."], 8),
        "8": ([".XXXX.", "X....X", "X....X", "X....X", ".XXXX.", "X....X", "X....X", "X....X", ".XXXX."], 8),
        "9": ([".XXXX.", "X....X", "X....X", "X....X", "X....X", ".XXXXX", ".....X", ".....X", ".XXXX."], 8),
    ]

    /// Each digit as (fill pixels, outline pixels) relative to its cell, which starts one pixel left of
    /// and above the fill. The outline is every pixel left, right, above or below the fill.
    private static let masks: [(ch: Character, fill: [(Int, Int)], outline: [(Int, Int)], adv: Int)] = {
        glyphs.keys.sorted().map { ch in
            let g = glyphs[ch]!
            var fill = Set<[Int]>()
            for (r, row) in g.rows.enumerated() {
                for (c, v) in row.enumerated() where v == "X" { fill.insert([c + 1, r + 1]) }
            }
            var outline = Set<[Int]>()
            for f in fill {
                for (dx, dy) in [(-1, 0), (1, 0), (0, -1), (0, 1)] {
                    let p = [f[0] + dx, f[1] + dy]
                    if !fill.contains(p) { outline.insert(p) }
                }
            }
            return (ch, fill.map { ($0[0], $0[1]) }, outline.map { ($0[0], $0[1]) }, g.adv)
        }
    }()

    /// How well a digit drawn with its cell at (x0, y0) (picture pixels) explains the picture: share of
    /// fill pixels that are light and outline pixels that are dark.
    private static func score(_ px: Pixels, _ m: (ch: Character, fill: [(Int, Int)], outline: [(Int, Int)], adv: Int),
                              _ x0: Double, _ y0: Double, _ s: Double) -> Double {
        var good = 0
        for (c, r) in m.fill {
            let p = px.sample(x0 + (Double(c) + 0.5) * s, y0 + (Double(r) + 0.5) * s)
            if min(p.0, p.1, p.2) >= 130 && max(p.0, p.1, p.2) >= 190 { good += 1 }
        }
        for (c, r) in m.outline {
            let p = px.sample(x0 + (Double(c) + 0.5) * s, y0 + (Double(r) + 0.5) * s)
            if max(p.0, p.1, p.2) <= 95 { good += 1 }
        }
        return Double(good) / Double(m.fill.count + m.outline.count)
    }

    private static let accept = 0.9, margin = 0.025, maxDigits = 4   // 8 vs 9 or 0 differ by 2-4 of ~60 pixels

    /// Reads digits left to right from one cell position. -> (text, mean score)
    private static func run(_ px: Pixels, _ x0: Double, _ y0: Double, _ s: Double) -> (String, Double) {
        var text = "", total = 0.0, pen = 0.0
        while text.count < maxDigits {
            let scored = masks.map { ($0, score(px, $0, x0 + pen * s, y0, s)) }.sorted { $0.1 > $1.1 }
            guard scored[0].1 >= accept, scored[0].1 - scored[1].1 >= margin else { break }
            text.append(scored[0].0.ch)
            total += scored[0].1
            pen += Double(scored[0].0.adv)
        }
        return (text, text.isEmpty ? 0 : total / Double(text.count))
    }

    private func readCount(_ px: Pixels, _ r: (x: Double, y: Double, w: Double, h: Double), scale s: Double, slot: Int) -> Int? {
        // The count's cell origin in the slot (fonts_v2/potion_count.json, style "keyboard").
        let ox = r.x - 0.02 * s, oy = r.y + r.h - 10.9 * s
        var offsets: [(Double, Double)] = []
        if let h = hints[slot] { offsets.append(h) }
        for dy in stride(from: -1.5, through: 1.5, by: 0.25) {
            for dx in stride(from: -1.5, through: 1.5, by: 0.25) { offsets.append((dx, dy)) }
        }
        var best: (text: String, score: Double, at: (Double, Double))?
        for (i, (dx, dy)) in offsets.enumerated() {
            let (text, sc) = Self.run(px, ox + dx * s, oy + dy * s, s)
            guard !text.isEmpty else { continue }
            if best == nil || text.count > best!.text.count || (text.count == best!.text.count && sc > best!.score) {
                best = (text, sc, (dx, dy))
            }
            if i == 0 && sc >= 0.97 { break }     // the last good spot still reads cleanly
        }
        guard let b = best, !(b.text.count > 1 && b.text.first == "0") else { return nil }
        hints[slot] = b.at
        return Int(b.text)
    }

    // MARK: icon fingerprint (potions.fingerprint)

    static let N = 40
    static let inset = (0.08, 0.04, 0.08, 0.16)
    static let labelY = 0.48, colourY = 0.40, digitY = 0.62, digitX = 0.86
    static let satMin = 0.35, valMin = 0.28, hueBins = 12, bandCols = 8, shrink = 0.04
    static let bgMinShare = 0.12, ringBgMin = 0.35, emptyInkMax = 0.03

    private static func normalise(_ px: Pixels, _ r: (x: Double, y: Double, w: Double, h: Double)) -> [(Double, Double, Double)] {
        // Python crops whole pixels: int(round(share * size)) off each side.
        let w = Int(r.w), h = Int(r.h)
        let x0 = Int((inset.0 * Double(w)).rounded()), y0 = Int((inset.1 * Double(h)).rounded())
        let x1 = w - Int((inset.2 * Double(w)).rounded()), y1 = h - Int((inset.3 * Double(h)).rounded())
        return px.areaResize(x: r.x + Double(x0), y: r.y + Double(y0), w: Double(x1 - x0), h: Double(y1 - y0), to: N)
    }

    private static func isBg(_ p: (Double, Double, Double)) -> Bool {
        let mx = max(p.0, p.1, p.2), mn = min(p.0, p.1, p.2)
        return mn > 205 && mx - mn < 38
    }

    static func isItemSlot(_ px: Pixels, _ r: (x: Double, y: Double, w: Double, h: Double)) -> Bool {
        let g = normalise(px, r)
        let k = Int((0.14 * Double(N)).rounded())
        var ring = 0, ringBg = 0, bg = 0
        for y in 0..<N {
            for x in 0..<N {
                let b = isBg(g[y * N + x])
                if b { bg += 1 }
                if y < k || y >= N - k || x < k || x >= N - k { ring += 1; if b { ringBg += 1 } }
            }
        }
        return Double(ringBg) / Double(ring) >= ringBgMin && Double(bg) / Double(N * N) >= bgMinShare
    }

    private static let cells: [(Int, Int, Int, Int)] = {
        var out: [(Int, Int, Int, Int)] = []
        let y0 = Int((labelY * Double(N)).rounded()), y1 = Int((digitY * Double(N)).rounded())
        let ym = (y0 + y1) / 2
        for (ya, yb) in [(y0, ym), (ym, y1)] {
            for c in 0..<bandCols { out.append((ya, yb, c * N / bandCols, (c + 1) * N / bandCols)) }
        }
        let xs = Int((digitX * Double(N)).rounded()), ym2 = (y1 + N) / 2
        return out + [(y1, ym2, xs, N), (ym2, N, xs, N)]
    }()

    static func fingerprint(_ px: Pixels, _ r: (x: Double, y: Double, w: Double, h: Double)) -> [Double]? {
        guard isItemSlot(px, r) else { return nil }
        let g = normalise(px, r)
        let labelRow = Int((labelY * Double(N)).rounded()), colourRow = Int((colourY * Double(N)).rounded())
        let digitRow = Int((digitY * Double(N)).rounded()), digitCol = Int((digitX * Double(N)).rounded())
        var hist = [Double](repeating: 0, count: hueBins * 2)
        var cmCount = 0.0, safeN = 0.0, safeDark = 0.0, safeGrey = 0.0, safeInk = 0.0
        var notBg = [Bool](repeating: false, count: N * N)
        for y in 0..<N {
            for x in 0..<N {
                let p = g[y * N + x]
                let mx = max(p.0, p.1, p.2), mn = min(p.0, p.1, p.2)
                // OpenCV's 8-bit HSV: V = max, S = round(255 (max-min)/max), H = round(hue / 2) (0..179)
                let val = mx / 255
                let sat = mx > 0 ? ((mx - mn) / mx * 255).rounded() / 255 : 0
                var hue = 0.0
                if mx > mn {
                    if mx == p.0 { hue = 60 * (p.1 - p.2) / (mx - mn) }
                    else if mx == p.1 { hue = 120 + 60 * (p.2 - p.0) / (mx - mn) }
                    else { hue = 240 + 60 * (p.0 - p.1) / (mx - mn) }
                    if hue < 0 { hue += 360 }
                }
                hue = (hue / 2).rounded() * 2
                if hue >= 360 { hue = 0 }
                let bg = isBg(p), dark = mx < 75
                let chrom = sat >= satMin && val >= valMin && !dark
                let grey = !bg && !dark && !chrom
                let inDigits = y >= digitRow && x < digitCol
                let shadow = inDigits && hue > 185 && hue < 245 && val > 0.75 && sat < 0.70
                let safe = y >= labelRow && !inDigits
                notBg[y * N + x] = !bg
                if y >= colourRow && !shadow && chrom {
                    cmCount += 1
                    let b = min(Int(hue / (360.0 / Double(hueBins))), hueBins - 1)
                    hist[b * 2 + (val >= 0.72 ? 1 : 0)] += 1
                }
                if safe {
                    safeN += 1
                    if dark { safeDark += 1 }
                    if grey { safeGrey += 1 }
                    if !bg { safeInk += 1 }
                }
            }
        }
        let denom = cmCount + shrink * Double(N * N)
        var vec = hist.map { $0 / denom }
        let ink = safeInk / safeN
        if ink < emptyInkMax && cmCount < 12 { return nil }      // an empty slot (and its key label)
        vec += [safeDark / safeN, safeGrey / safeN, ink]
        for (ya, yb, xa, xb) in cells {
            var n = 0.0, k = 0.0
            for y in ya..<yb { for x in xa..<xb { n += 1; if notBg[y * N + x] { k += 1 } } }
            vec.append(k / n)
        }
        return vec
    }
}

/// assets/potion_table.json: fingerprints and NPC prices (potions.PotionTable, keyboard style, filter off).
struct PotionTable {
    struct Item { let name: String; let kind: String; let price: Int; let refs: [[Double]]; let seen: Bool }
    let items: [Item]
    let aliases: [String: String]

    init?(url: URL) {
        guard let data = try? Data(contentsOf: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let raw = json["items"] as? [[String: Any]] else { return nil }
        aliases = json["aliases"] as? [String: String] ?? [:]
        items = raw.compactMap { i in
            guard let name = i["name"] as? String, let fp = i["fingerprint"] as? [Double] else { return nil }
            let seen = (i["seen"] as? [[Double]]) ?? []
            return Item(name: name, kind: i["kind"] as? String ?? "consumable", price: i["price"] as? Int ?? 0,
                        refs: [fp] + seen, seen: !seen.isEmpty)
        }
    }

    static let acceptMax = 0.60, minRatio = 1.5, unseenMax = 0.30, unseenRatio = 3.0

    static func distance(_ a: [Double], _ b: [Double]) -> Double {
        let n = PotionReader.hueBins * 2
        var col = 0.0, ach = 0.0, shape = 0.0
        for i in 0..<n { col += abs(a[i] - b[i]) }
        for i in n..<(n + 3) { ach += abs(a[i] - b[i]) }
        for i in (n + 3)..<a.count { shape += abs(a[i] - b[i]) }
        shape /= Double(a.count - n - 3)
        return col + ach + 0.5 * shape * 4
    }

    func identify(_ vec: [Double]) -> (name: String, kind: String, price: Int, distance: Double)? {
        let d = items.map { it in it.refs.map { Self.distance($0, vec) }.min() ?? .infinity }
        let order = d.indices.sorted { d[$0] < d[$1] }
        guard let best = order.first else { return nil }
        let rest = order.dropFirst().filter { items[best].kind != "skill" || items[$0].kind != "skill" }
        let second = rest.first.map { d[$0] } ?? .infinity
        let seen = items[best].seen
        guard d[best] <= (seen ? Self.acceptMax : Self.unseenMax),
              second >= (seen ? Self.minRatio : Self.unseenRatio) * d[best] else { return nil }
        let it = items[best]
        return (aliases[it.name] ?? it.name, it.kind, it.price, d[best])
    }
}
