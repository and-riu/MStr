import AppKit
import Foundation

/// `MapleEXP --selftest [window screenshots…]`: checks the parser and the tracker, then reads each
/// screenshot (a whole MapleStory window). Name a screenshot "…_expected-<exp>-<pct>.png" to check its result.
enum SelfTest {
    static func run(images: [String]) -> Bool {
        var ok = true
        func check(_ cond: Bool, _ what: String) {
            print(cond ? "  ok   \(what)" : "  FAIL \(what)")
            if !cond { ok = false }
        }

        print("Parser")
        let cases: [(String, Int64, Double, Int)] = [
            (" 50.357136.32%]", 50357, 36.32, 33),     // "[" read as "1" (seen from Vision)
            (" 50,357 [36.32%]", 50357, 36.32, 33),
            ("50357[36.32%", 50357, 36.32, 33),
            (" 68,601 [71.68%]", 68601, 71.68, 30),
            (" 789 (5.75%]", 789, 5.75, 18),
            (". 50.357136.321", 50357, 36.32, 33),       // "%]" read as "1" (seen from Vision)
        ]
        for (text, exp, pct, level) in cases {
            let r = ExpParser.parse(text)
            check(r == ExpReading(level: level, exp: exp, pct: pct), "\"\(text)\" -> \(r.map { "\($0.exp) \($0.pct)% Lv\($0.level)" } ?? "nil")")
        }
        check(ExpParser.parse(" 55.813140.25%]", preferLevel: 94) == ExpReading(level: 33, exp: 55813, pct: 40.25),
              "a wrong level being tracked (94) doesn't win over an exact fit (seen live)")
        check(ExpParser.parse("SS.813140.251") == ExpReading(level: 33, exp: 55813, pct: 40.25), "\"S\" read for 5 (seen live)")
        check(ExpParser.parse(" 558131 [0.25%]") == nil, "a near miss at a low percent is refused (0.24% shows as 0.24)")
        check(ExpParser.parse(" 1 [71.68%]") == nil, "misread that doesn't fit the table is refused")
        check(ExpParser.parse(" 1194/1200]") == nil, "HP numbers are refused")

        print("Tracker")
        let t = MainActor.assumeIsolated { () -> (Int64, Bool, Bool, Int64) in
            let tr = Tracker()
            let t0 = Date()
            tr.update(ExpReading(level: 33, exp: 138_000, pct: 99.52), seen: "", now: t0)
            tr.toggle()
            tr.update(ExpReading(level: 33, exp: 138_600, pct: 99.95), seen: "", now: t0.addingTimeInterval(5))
            tr.update(ExpReading(level: 34, exp: 400, pct: 0.25), seen: "", now: t0.addingTimeInterval(10))   // level-up
            let gainedAfterLevelUp = tr.gained
            tr.update(nil, seen: "", now: t0.addingTimeInterval(40))                                       // idle
            let paused = tr.autoPaused
            tr.update(ExpReading(level: 34, exp: 900, pct: 0.57), seen: "", now: t0.addingTimeInterval(50))
            return (gainedAfterLevelUp, paused, !tr.autoPaused, tr.gained)
        }
        check(t.0 == 1066, "gains add up across a level-up (\(t.0), expected 1066)")
        check(t.1, "pauses itself after 15 s without EXP")
        check(t.2 && t.3 == 1566, "carries on at the next EXP (\(t.3), expected 1566)")
        let noise = MainActor.assumeIsolated { () -> Int64 in
            let tr = Tracker()
            let t0 = Date()
            tr.update(ExpReading(level: 33, exp: 55813, pct: 40.25), seen: "", now: t0)
            tr.toggle()
            tr.update(ExpReading(level: 33, exp: 55819, pct: 40.25), seen: "", now: t0.addingTimeInterval(1))
            tr.update(ExpReading(level: 33, exp: 55813, pct: 40.25), seen: "", now: t0.addingTimeInterval(2))
            tr.update(ExpReading(level: 33, exp: 56013, pct: 40.39), seen: "", now: t0.addingTimeInterval(3))
            return tr.gained
        }
        let pot = MainActor.assumeIsolated { () -> (Int, Int64, Int64) in
            let tr = Tracker()
            let t0 = Date()
            func bar(_ meat: Int, _ lemon: Int) -> [PotionReader.Slot] {
                [PotionReader.Slot(index: 2, item: "Meat", price: 80, count: meat),
                 PotionReader.Slot(index: 3, item: "Lemon", price: 150, count: lemon)]
            }
            tr.updatePotions(bar(110, 149), now: t0); tr.updatePotions(bar(110, 149), now: t0)
            tr.updateMesos(32914); tr.updateMesos(32914)
            tr.toggle()
            tr.updatePotions(bar(109, 148), now: t0.addingTimeInterval(5))
            tr.updatePotions(bar(109, 149), now: t0.addingTimeInterval(6))     // a misread flicker: not counted
            tr.updatePotions(bar(107, 148), now: t0.addingTimeInterval(10))
            tr.updatePotions(bar(107, 148), now: t0.addingTimeInterval(11))
            tr.updatePotions(bar(200, 148), now: t0.addingTimeInterval(12))    // restocked
            tr.updatePotions(bar(200, 148), now: t0.addingTimeInterval(13))
            tr.updateMesos(33100); tr.updateMesos(33100)
            return ((tr.potionsUsed["Meat"] ?? 0) * 10 + (tr.potionsUsed["Lemon"] ?? 0), tr.potionCost, tr.mesosGained)
        }
        check(pot.0 == 31, "potions used: 3 Meat, 1 Lemon (\(pot.0 / 10) Meat, \(pot.0 % 10) Lemon)")
        check(pot.1 == 390, "potion cost 3 × 80 + 150 = 390 (\(pot.1))")
        check(pot.2 == 186, "mesos gained 33,100 − 32,914 = 186 (\(pot.2))")
        check(noise == 200, "a misread digit that flips back isn't counted as EXP lost (\(noise), expected 200)")

        if !images.isEmpty { print("Screenshots") }
        let reader = ExpReader()
        let potionReader = PotionReader(tableURL: potionTableURL)
        check(potionReader.hasTable, "potion table found")
        for path in images {
            guard let ns = NSImage(contentsOfFile: path),
                  let img = ns.cgImage(forProposedRect: nil, context: nil, hints: nil),
                  let strip = ExpReader.strip(fromWindow: img) else { check(false, "can't open \(path)"); continue }
            let start = Date()
            let res = reader.read(strip: strip, preferLevel: nil)
            let ms = Int(Date().timeIntervalSince(start) * 1000)
            let name = (path as NSString).lastPathComponent
            let got = res.reading.map { "\($0.exp) \(String(format: "%.2f", $0.pct))% Lv\($0.level)" } ?? "nil (read \"\(res.seen)\")"
            if let r = name.range(of: #"_expected-(\d+)-(\d+\.\d\d)"#, options: .regularExpression) {
                let parts = name[r].split(separator: "-")
                let exp = Int64(parts[1]), pct = Double(parts[2])
                let close = res.reading.map { r in r.pct == pct && abs(r.exp - (exp ?? 0)) <= r.need / 10_000 } ?? false
                if close && res.reading?.exp != exp {
                    print("  ~ok \(name): \(got), expected \(exp ?? 0): a digit off, within what the percent allows [\(ms) ms]")
                } else {
                    check(res.reading?.exp == exp && res.reading?.pct == pct, "\(name): \(got) [\(ms) ms]")
                }
            } else {
                check(res.reading != nil, "\(name): \(got) [\(ms) ms]")
            }
            if let r = name.range(of: #"_mesos-(\d+)"#, options: .regularExpression) {
                let want = Int64(name[r].split(separator: "-")[1])
                let got = MesosReader().read(img)
                check(got == want, "\(name): mesos \(got.map(String.init) ?? "nil")")
            }
            let wants = name.matches(of: #/_([QWERASDF])-(\d+)/#).map { (String($0.1), Int($0.2)!) }
            if !wants.isEmpty, let px = Pixels(img) {
                let slots = potionReader.read(px, layout: layout(for: px))
                for (key, n) in wants {
                    let i = PotionReader.keys.firstIndex(of: key)!
                    let s = slots?.first { $0.index == i }
                    check(s?.count == n, "\(name): slot \(key) \(s?.item ?? "?") ×\(s?.count.map(String.init) ?? "?")")
                }
            }
        }
        print(ok ? "All good." : "Some checks failed.")
        return ok
    }
}

extension SelfTest {
    /// The potion table: in the app bundle, or Resources/ next to the project when run from the build folder.
    static var potionTableURL: URL? {
        if let u = Bundle.main.url(forResource: "potion_table", withExtension: "json") { return u }
        let local = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Resources/potion_table.json")
        return FileManager.default.fileExists(atPath: local.path) ? local : nil
    }

    /// Screenshots made with `screencapture -l` on a Retina screen: a 28 pt (56 px) title bar.
    static func layout(for px: Pixels, titleBar: Double = 56) -> GameLayout {
        GameLayout(width: Double(px.width), height: Double(px.height) - titleBar, top: titleBar)
    }

    static func describe(_ slots: [PotionReader.Slot]?) -> String {
        guard let slots else { return "no bar" }
        return slots.filter { $0.item != nil }.map { "\(PotionReader.keys[$0.index])=\($0.item!)×\($0.count.map(String.init) ?? "?")" }.joined(separator: " ")
    }
}
