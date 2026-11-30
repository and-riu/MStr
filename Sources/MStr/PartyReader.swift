import Foundation

/// Counts the members in the game's party list by the shape of their HP-bar frames. It never reads text:
/// other players' names are not looked at or kept. A simplified port of beanguri/Maple-Classic-Exp-Overlay's
/// party_v3.py and assets/party_shapes.json (MIT).
///
/// The list has one row per member with an HP bar drawn on the game's 1024 x 768 design area as 67 x 11
/// pixels: a black frame one pixel thick and a white rim one pixel inside it (the fill changes with HP and
/// isn't used). Rows are 17 design pixels apart. The list can be dragged anywhere, so the whole window is
/// searched: top edges of a bar (dark over light, as long as the rim), each checked against the frame drawn
/// at the UI scale, then the bars must stand in one column at the exact row pitch.
///
/// A whole list gives its count; no list at all means on your own (1). A list that can't be trusted
/// (a gap, a half-hidden row, a bar standing apart, more than six) is "unclear": no count, never a guess.
/// After a party of 2 or more, an unclear look or a missing list keeps that count for a few looks ("held").
final class PartyReader {
    enum Why: String { case ok, unclear, held }

    struct Look: Equatable {
        let count: Int?         // members (1 = on your own), nil when it can't be told
        let why: Why
        let scale: Double?
        let gone: Int           // looks in a row without a list since the last party count
    }

    static let holdLooks = 5    // looks without a list a party count is kept for (~20 s at one look every 4 s)
    static let maxMembers = 6
    static let pitch = 17.0

    // The frame: "#" dark, "o" light, "." don't care (party_shapes.json).
    static let frame = [
        ".#################################################################.",
        "##ooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooo##",
        "#oo.............................................................oo#",
        "#o...............................................................o#",
        "#o...............................................................o#",
        "#o...............................................................o#",
        "#o...............................................................o#",
        "#o...............................................................o#",
        "#oo.............................................................oo#",
        "##ooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooooo##",
        ".#################################################################.",
    ]
    typealias Cells = [(x: Int, y: Int, dark: Bool)]
    private static let cells: Cells = frame.enumerated().flatMap { y, row in
        row.enumerated().compactMap { x, c in c == "." ? nil : (x, y, c == "#") }
    }
    /// Parts of the frame (left and right third, top and bottom half): a row partly hidden by a window still
    /// shows one. Only looked for right where a list's next row would be.
    private static let halves: [Cells] = [cells.filter { $0.x <= 22 }, cells.filter { $0.x >= 44 },
                                          cells.filter { $0.y <= 5 }, cells.filter { $0.y >= 5 }]

    static let shareOK = 0.93       // a bar: this share of the judged frame pixels agree
    static let shareLike = 0.75     // something bar-like (a row half hidden): makes the list unclear
    static let contrast = 100.0     // and the rim is this much lighter than the frame on average

    private(set) var last: Look?
    nonisolated(unsafe) static var debug = false

    /// Looks at a whole game window and returns the party size, holding a recent count while the list
    /// can't be read or has just gone.
    func read(_ px: Pixels, layout: GameLayout) -> Look {
        var scales = layout.candidateScales
        if let s = last?.scale { scales = [s] + scales.filter { abs($0 - s) > 0.01 } }
        let (answer, scale) = Self.look(px, scales: scales)
        let prev = (last?.count ?? 0) >= 2 ? last?.count : nil
        let gone = last?.gone ?? 0
        let look: Look
        switch answer {
        case .count(let n):
            look = Look(count: n, why: .ok, scale: scale, gone: 0)
        case .unclear:
            look = prev.map { Look(count: $0, why: .held, scale: scale ?? last?.scale, gone: gone) }
                ?? Look(count: nil, why: .unclear, scale: scale ?? last?.scale, gone: 0)
        case .none:
            if let prev, gone + 1 < Self.holdLooks {
                look = Look(count: prev, why: .held, scale: last?.scale, gone: gone + 1)
            } else {
                look = Look(count: 1, why: .ok, scale: nil, gone: 0)
            }
        }
        last = look
        return look
    }

    func forget() { last = nil }

    enum Answer: Equatable { case count(Int), unclear, none }

    /// The answer for one picture, without any memory: the first scale that shows a bar decides.
    static func look(_ px: Pixels, scales: [Double]) -> (Answer, Double?) {
        let v = Value(px)
        for s in scales {
            let (bars, _) = findBars(v, s)
            if !bars.isEmpty { return (readColumn(v, bars, s), s) }
        }
        // Nothing but bar-like spots (the minimap's frame corner is one) is no list: only a spot next to a
        // column of real bars makes a list unclear (readColumn).
        return (.none, nil)
    }

    // MARK: picture

    /// The picture's brightness (HSV value: the largest of R, G, B), top row first.
    struct Value {
        let w: Int, h: Int
        let v: [UInt8]
        init(_ px: Pixels) {
            let n = px.width * px.height
            var out = [UInt8](repeating: 0, count: n)
            px.data.withUnsafeBufferPointer { d in
                for i in 0..<n { out[i] = max(d[i * 4], d[i * 4 + 1], d[i * 4 + 2]) }
            }
            w = px.width; h = px.height
            v = out
        }
        @inline(__always) func at(_ x: Int, _ y: Int) -> Int { Int(v[y * w + x]) }
    }

    private static func dark(_ s: Double) -> Int { abs(s - 1) < 0.01 ? 80 : max(80, Int(255 * 0.55 / s)) }
    private static func bright(_ s: Double) -> Int { abs(s - 1) < 0.01 ? 140 : min(140, Int(255 * (1 - 0.55 / s) * 0.9)) }

    // MARK: finding bars

    struct Bar { let x: Double; let y: Double; let share: Double }

    /// Runs where a dark pixel has a light one one or two rows under it, at least minLen long: a bar's top edge
    /// over its rim. -> (y, x0, x1) with x1 exclusive.
    static func topRuns(_ v: Value, minLen: Int, maxLen: Int, dark: Int, bright: Int) -> [(Int, Int, Int)] {
        var out: [(Int, Int, Int)] = []
        guard v.h > 2 else { return out }
        v.v.withUnsafeBufferPointer { p in
            for y in 0..<(v.h - 2) {
                let r0 = y * v.w, r1 = r0 + v.w, r2 = r1 + v.w
                var start = -1
                for x in 0...v.w {
                    let on = x < v.w && Int(p[r0 + x]) < dark && (Int(p[r1 + x]) >= bright || Int(p[r2 + x]) >= bright)
                    if on { if start < 0 { start = x } }
                    else if start >= 0 {
                        let len = x - start
                        if len >= minLen && len <= maxLen { out.append((y, start, x)) }
                        start = -1
                    }
                }
            }
        }
        return out
    }

    /// How well the frame drawn with its top-left design pixel at screen (ox, oy) explains the picture: the share
    /// of judged frame pixels that agree, and the rim's lightness over the frame's. A design pixel is judged at
    /// the screen pixel under its centre when that pixel lies wholly inside it (so smoothing barely touches it).
    static func agree(_ v: Value, _ ox: Double, _ oy: Double, _ s: Double, _ cells: Cells = cells) -> (share: Double, judged: Int, contrast: Double) {
        var ok = 0, judged = 0
        var darkSum = 0.0, darkN = 0, lightSum = 0.0, lightN = 0
        let dk = dark(s) + 30, lt = bright(s) + 10
        let tight = s >= 1.5        // a whole screen pixel fits inside a design pixel somewhere
        for c in cells {
            let cx = ox + (Double(c.x) + 0.5) * s, cy = oy + (Double(c.y) + 0.5) * s
            let px = Int(floor(cx)), py = Int(floor(cy))
            guard px >= 0, py >= 0, px < v.w, py < v.h else { continue }
            if tight {
                let x0 = ox + Double(c.x) * s, y0 = oy + Double(c.y) * s
                guard Double(px) >= x0 - 0.01, Double(px + 1) <= x0 + s + 0.01,
                      Double(py) >= y0 - 0.01, Double(py + 1) <= y0 + s + 0.01 else { continue }
            }
            let val = v.at(px, py)
            judged += 1
            if c.dark { darkSum += Double(val); darkN += 1; if val < dk { ok += 1 } }
            else { lightSum += Double(val); lightN += 1; if val > lt { ok += 1 } }
        }
        guard judged > 0, darkN > 0, lightN > 0 else { return (0, 0, 0) }
        return (Double(ok) / Double(judged), judged, lightSum / Double(lightN) - darkSum / Double(darkN))
    }

    /// The best placement near (x, y) within ±reach pixels, in steps of `step`.
    static func fit(_ v: Value, _ x: Double, _ y: Double, _ s: Double, reach: Double, step: Double, _ cells: Cells = cells) -> Bar? {
        var best: (Double, Double, Double, Double)?     // share, contrast, x, y
        var dy = -reach
        while dy <= reach + 1e-9 {
            var dx = -reach
            while dx <= reach + 1e-9 {
                let a = agree(v, x + dx, y + dy, s, cells)
                if a.judged >= cells.count / 3,
                   best == nil || a.share > best!.0 || (a.share == best!.0 && a.contrast > best!.1) {
                    best = (a.share, a.contrast, x + dx, y + dy)
                }
                dx += step
            }
            dy += step
        }
        guard let b = best, b.1 >= contrast else { return nil }
        return Bar(x: b.2, y: b.3, share: b.0)
    }

    /// Every bar at scale s, and how many bar-like spots that aren't quite bars.
    static func findBars(_ v: Value, _ s: Double) -> (bars: [Bar], near: Int) {
        let rim = 63 * s
        let runs = topRuns(v, minLen: max(6, Int(0.7 * rim)), maxLen: Int(rim + 2 * s + 3), dark: dark(s), bright: bright(s))
        guard runs.count <= 2000 else { return ([], 0) }        // a picture too busy to check
        var bars: [Bar] = [], near = 0
        var tried: [(Double, Double)] = []
        for (y, x0, x1) in runs {
            for xb in [Double(x0) - 2 * s, Double(x1) - 65 * s] {
                let yb = Double(y) + 1 - s
                if tried.contains(where: { abs($0.0 - xb) <= 1 && abs($0.1 - yb) <= 1 }) { continue }
                tried.append((xb, yb))
                if bars.contains(where: { abs($0.x - xb) <= 2 + s && abs($0.y - yb) <= 1.5 + s }) { continue }
                guard let b = fit(v, xb, yb, s, reach: 1.0, step: 0.5) else { continue }
                if debug && b.share >= shareLike { print(String(format: "  s %.3f bar at %.1f, %.1f share %.3f", s, b.x, b.y, b.share)) }
                if b.share >= shareOK { bars.append(b) }
                else if b.share >= shareLike { near += 1 }
            }
        }
        return (bars, near)
    }

    // MARK: the column

    /// What a set of bars says: the count of a whole, evenly spaced column, or unclear.
    static func readColumn(_ v: Value, _ bars: [Bar], _ s: Double) -> Answer {
        let pitch = Self.pitch * s, tol = 0.75 + 0.25 * s
        var best: [Int: Bar] = [:]
        for ref in bars {
            var col: [Int: Bar] = [:]
            for b in bars {
                let k = Int(((b.y - ref.y) / pitch).rounded())
                if abs(b.x - ref.x) <= tol + 0.5, abs(b.y - ref.y - Double(k) * pitch) <= tol, col[k] == nil { col[k] = b }
            }
            if col.count > best.count { best = col }
        }
        guard let lo = best.keys.min(), let ref = best[lo] else { return .unclear }
        let stray = bars.count - best.count
        var rows = Set(best.keys.map { $0 - lo })
        // Look where more rows would be (above, below, gaps) with a fine fit: a row the first pass missed still counts.
        var unsure = 0
        var probed = Set<Int>()
        var grown = true
        while grown && rows.count <= maxMembers {
            grown = false
            let a = rows.min()!, z = rows.max()!
            for k in [a - 1, z + 1] + (a...z).filter({ !rows.contains($0) }) where !probed.contains(k) {
                probed.insert(k)
                let x = ref.x, y = ref.y + Double(k) * pitch
                if let b = fit(v, x, y, s, reach: 0.5, step: 0.25), b.share >= shareOK { rows.insert(k); grown = true; continue }
                if halves.contains(where: { (fit(v, x, y, s, reach: 0.5, step: 0.25, $0)?.share ?? 0) >= shareOK }) { unsure += 1 }
            }
        }
        let n = rows.max()! - rows.min()! + 1
        if stray > 0 || unsure > 0 || rows.count != n || n > maxMembers { return .unclear }
        return .count(n)
    }
}
