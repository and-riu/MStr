import AppKit
import Foundation

/// `MStr --selftest [window screenshots…]`: checks the parser and the tracker, then reads each
/// screenshot (a whole MapleStory window). Name a screenshot "…_expected-<exp>-<pct>.png" to check its result.
enum SelfTest {
    static func run(images: [String]) -> Bool {
        var ok = true
        func check(_ cond: Bool, _ what: String) {
            print(cond ? "  ok   \(what)" : "  FAIL \(what)")
            if !cond { ok = false }
        }
        let settingsBefore = UserDefaults.standard.object(forKey: "keepAcrossMaps") as? Bool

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
            let tr = Tracker(defaults: scratchDefaults)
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
            let tr = Tracker(defaults: scratchDefaults)
            let t0 = Date()
            tr.update(ExpReading(level: 33, exp: 55813, pct: 40.25), seen: "", now: t0)
            tr.toggle()
            tr.update(ExpReading(level: 33, exp: 55819, pct: 40.25), seen: "", now: t0.addingTimeInterval(1))
            tr.update(ExpReading(level: 33, exp: 55813, pct: 40.25), seen: "", now: t0.addingTimeInterval(2))
            tr.update(ExpReading(level: 33, exp: 56013, pct: 40.39), seen: "", now: t0.addingTimeInterval(3))
            return tr.gained
        }
        let pot = MainActor.assumeIsolated { () -> (Int, Int64, Int64) in
            let tr = Tracker(defaults: scratchDefaults)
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
        let runs = MainActor.assumeIsolated { () -> [String] in
            var logged: [Run] = []
            let tr = Tracker(defaults: scratchDefaults)
            tr.keepAcrossMaps = false
            tr.onRunFinished = { logged.append($0) }
            let t0 = Date()
            let wall = MapList.Entry(name: "Over the Wall", key: "overthewall", town: false)
            let corner = MapList.Entry(name: "Perion Street Corner", key: "perionstreetcorner", town: false)
            let perion = MapList.Entry(name: "Perion", key: "perion", town: true)
            @MainActor func exp(_ e: Int64, _ t: Double) { tr.update(ExpReading(level: 33, exp: e, pct: Double(e) * 100 / 138666), seen: "", now: t0.addingTimeInterval(t)) }
            tr.updateMap(wall, now: t0); tr.updateMap(wall, now: t0); tr.updateMap(wall, now: t0)
            exp(60000, 0); tr.toggle()
            for i in 1...9 { exp(60000 + Int64(i) * 100, Double(i) * 10) }                // 90 s, +900
            tr.updateMap(corner, now: t0.addingTimeInterval(95)); tr.updateMap(corner, now: t0.addingTimeInterval(96)); tr.updateMap(corner, now: t0.addingTimeInterval(96))
            let afterChange = tr.gained
            exp(61000, 100); exp(61100, 110)                                               // 10 s: too short to log
            tr.updateMap(perion, now: t0.addingTimeInterval(115)); tr.updateMap(perion, now: t0.addingTimeInterval(116)); tr.updateMap(perion, now: t0.addingTimeInterval(116))
            for i in 1...8 { exp(61100 + Int64(i) * 50, 116 + Double(i) * 10) }             // in town: not logged
            tr.reset()
            tr.keepAcrossMaps = true
            for i in 1...4 { exp(61600 + Int64(i) * 100, 200 + Double(i) * 10) }
            tr.updateMap(wall, now: t0.addingTimeInterval(245)); tr.updateMap(wall, now: t0.addingTimeInterval(246)); tr.updateMap(wall, now: t0.addingTimeInterval(246))
            for i in 5...8 { exp(61600 + Int64(i) * 100, 200 + Double(i) * 10) }
            tr.finishRun()
            return logged.map { "\($0.map) \($0.exp)" } + ["after change \(afterChange)"]
        }
        check(runs == ["Over the Wall 900", "Several maps 900", "after change 0"],
              "runs: logged per map, numbers restart on a new map, towns and short runs skipped, across maps as one (\(runs))")
        let partyRun = MainActor.assumeIsolated { () -> Int? in
            var logged: [Run] = []
            let tr = Tracker(defaults: scratchDefaults)
            tr.onRunFinished = { logged.append($0) }
            let t0 = Date()
            func look(_ n: Int?) -> PartyReader.Look { PartyReader.Look(count: n, why: n == nil ? .unclear : .ok, scale: 2, gone: 0) }
            tr.update(ExpReading(level: 33, exp: 60000, pct: 60000 * 100 / 138666), seen: "", now: t0)
            tr.toggle()
            for i in 1...12 {
                tr.updateParty(look(i <= 3 ? 1 : (i == 8 ? nil : 3)))       // 30 s solo, then a party of 3 (one unclear look)
                tr.update(ExpReading(level: 33, exp: 60000 + Int64(i) * 100, pct: Double(60000 + i * 100) * 100 / 138666), seen: "", now: t0.addingTimeInterval(Double(i) * 10))
            }
            tr.finishRun()
            return logged.first?.party
        }
        check(partyRun == 3, "a run's party size is the one of most of its time (\(partyRun.map(String.init) ?? "nil"), expected 3)")
        let held: [String] = {
            // A party of 3 read, then the list gone: kept for a few looks, then solo.
            let r = PartyReader()
            var out: [String] = []
            guard let party = NSImage(contentsOfFile: "tests/images/partysyn_expected-61375-44.26_party-3.png")?.cgImage(forProposedRect: nil, context: nil, hints: nil),
                  let none = NSImage(contentsOfFile: "tests/images/play_expected-61375-44.26_mesos-34343_E-106_R-142.png")?.cgImage(forProposedRect: nil, context: nil, hints: nil),
                  let pp = Pixels(party), let pn = Pixels(none) else { return ["no test images"] }
            for px in [pp] + Array(repeating: pn, count: PartyReader.holdLooks) {
                let l = r.read(px, layout: layout(for: px))
                out.append("\(l.count.map(String.init) ?? "?")\(l.why == .held ? "h" : "")")
            }
            return out
        }()
        check(held == ["3", "3h", "3h", "3h", "3h", "1"], "party: a count is kept while the list is gone a moment, then solo (\(held))")
        print("Migration")
        let mig: (moved: Bool, keptNew: Bool, settings: Bool, notOverwritten: Bool) = {
            let fm = FileManager.default
            let root = fm.temporaryDirectory.appendingPathComponent("mstr-migration-\(UUID().uuidString)")
            defer { try? fm.removeItem(at: root) }
            func write(_ dir: String, _ text: String) {
                let d = root.appendingPathComponent(dir)
                try? fm.createDirectory(at: d, withIntermediateDirectories: true)
                try? text.write(to: d.appendingPathComponent("runs.json"), atomically: true, encoding: .utf8)
            }
            func read(_ dir: String) -> String? { try? String(contentsOf: root.appendingPathComponent(dir).appendingPathComponent("runs.json"), encoding: .utf8) }
            let suite = "mstr-selftest-\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: suite)!
            defer { defaults.removePersistentDomain(forName: suite) }
            defaults.set(true, forKey: "menuBarMode")
            write("Maple EXP", "old")
            Migration.run(appSupport: root, oldSettings: ["showDetails": true, "menuBarMode": false, "NSWindow Frame MapleEXPPanel": "1 2 3 4"], newDefaults: defaults)
            let moved = read("MStr") == "old" && !fm.fileExists(atPath: root.appendingPathComponent("Maple EXP").path)
            let settings = defaults.bool(forKey: "showDetails") && defaults.string(forKey: "NSWindow Frame MapleEXPPanel") == "1 2 3 4"
            let notOverwritten = defaults.bool(forKey: "menuBarMode")
            write("Maple EXP", "older")         // both folders there (a second launch, or both apps used): MStr's stays
            Migration.run(appSupport: root, oldSettings: nil, newDefaults: defaults)
            return (moved, read("MStr") == "old" && read("Maple EXP") == "older", settings, notOverwritten)
        }()
        check(mig.moved, "migration moves the old folder when MStr's is missing")
        check(mig.keptNew, "migration never overwrites MStr's data")
        check(mig.settings, "migration copies the old settings (details, panel position)")
        check(mig.notOverwritten, "migration doesn't overwrite a setting MStr already has")
        let mapReader = MapReader(listURL: resourceURL("maps", "txt"))
        check(mapReader.list.find("Over the WaIl")?.name == "Over the Wall", "a map name with a misread letter snaps to the list")
        check(mapReader.list.find("The Burnt Land !!!I")?.name == "The Burnt Land III"
              && mapReader.list.find("The Burnt Land !!!")?.name == "The Burnt Land III",
              "\"III\" read as \"!!!I\" is still III, not I (seen live)")
        check(mapReader.list.find("The Burnt Land I")?.name == "The Burnt Land I", "a real \"I\" stays I")
        let flicker = MainActor.assumeIsolated { () -> (Int64, String?) in
            // Two misreads in a row of the map's name mustn't end the run and zero the numbers.
            let tr = Tracker(defaults: scratchDefaults)
            tr.keepAcrossMaps = false
            let t0 = Date()
            let three = MapList.Entry(name: "The Burnt Land III", key: "theburntlandiii", town: false)
            let one = MapList.Entry(name: "The Burnt Land I", key: "theburntlandi", town: false)
            @MainActor func exp(_ e: Int64, _ t: Double) { tr.update(ExpReading(level: 34, exp: e, pct: Double(e) * 100 / 155540), seen: "", now: t0.addingTimeInterval(t)) }
            tr.updateMap(three); tr.updateMap(three); tr.updateMap(three)
            exp(14000, 0); tr.toggle()
            for i in 1...12 {
                tr.updateMap(i == 5 || i == 6 ? one : three)
                exp(14000 + Int64(i) * 20, Double(i) * 3)
            }
            return (tr.gained, tr.map?.name)
        }
        check(flicker.0 == 240 && flicker.1 == "The Burnt Land III",
              "two misreads of the map's name in a row don't restart the numbers (\(flicker.0), \(flicker.1 ?? "nil"))")
        let bogus = MainActor.assumeIsolated { () -> (Int64, Int64) in
            // A misread that fits the table exactly at a high level (0.02% of level 98's 4.5 billion) once,
            // then twice in a row: neither is EXP gained (seen live: a run logged 4,197,294,478 EXP at level 33).
            let tr = Tracker(defaults: scratchDefaults)
            let t0 = Date()
            let bad = ExpReading(level: 98, exp: 928_229, pct: 0.02)
            @MainActor func exp(_ e: Int64, _ t: Double) { tr.update(ExpReading(level: 33, exp: e, pct: Double(e) * 100 / 138666), seen: "", now: t0.addingTimeInterval(t)) }
            exp(60000, 0); tr.toggle()
            exp(60100, 1)
            tr.update(bad, seen: "", now: t0.addingTimeInterval(2))
            exp(60200, 3)
            tr.update(bad, seen: "", now: t0.addingTimeInterval(4)); tr.update(bad, seen: "", now: t0.addingTimeInterval(5))
            exp(60300, 6); exp(60400, 7)
            let afterMisreads = tr.gained
            // Another character (read the same way 3 times): the new starting point, nothing gained.
            for i in 0..<3 { tr.update(ExpReading(level: 50, exp: 300_000, pct: 42.27), seen: "", now: t0.addingTimeInterval(8 + Double(i))) }
            tr.update(ExpReading(level: 50, exp: 300_500, pct: 42.34), seen: "", now: t0.addingTimeInterval(11))
            return (afterMisreads, tr.gained - afterMisreads)
        }
        check(bogus.0 == 400, "a misread at a far higher level isn't counted, even twice in a row (\(bogus.0), expected 400)")
        check(bogus.1 == 500, "another character's EXP becomes the new starting point (\(bogus.1), expected 500)")
        check(mapReader.list.find("Perion")?.town == true && mapReader.list.find("Hidden Street") == nil, "towns are known; street names aren't maps")
        check(ExpReader.job(in: "A ssassin") == "Assassin" && ExpReader.job(in: "Wispr") == nil, "job read from the status bar")
        check(noise == 200, "a misread digit that flips back isn't counted as EXP lost (\(noise), expected 200)")

        // A browser tab about the game (like a Reddit post about MStr) has "MapleStory" in its title too,
        // and can be the bigger window.
        let game = GameCapture.Candidate(title: "MapleStory", app: "MapleStory Classic World", width: 1024, height: 796)
        let tab = GameCapture.Candidate(title: "MapleStory Classic World EXP tracker for Mac : r/macgaming", app: "Safari", width: 1352, height: 849)
        let wine = GameCapture.Candidate(title: "MapleStory", app: "wine64-preloader", width: 1024, height: 796)
        let launcher = GameCapture.Candidate(title: "MapleStory Launcher", app: "MapleStory Launcher", width: 900, height: 600)
        check(GameCapture.pick([tab, game]) == 1, "the game window wins over a bigger browser tab that mentions MapleStory")
        check(GameCapture.pick([tab]) == nil, "a browser tab alone isn't the game")
        check(GameCapture.pick([tab, wine]) == 1, "the game under another Wine wrapper is still found by its title")
        check(GameCapture.pick([launcher]) == nil, "the launcher isn't the game")

        print("Log sorting")
        let day = Date(timeIntervalSince1970: 1_796_000_000)
        func run(_ map: String, minutesIn: Double, exp: Int64, mesos: Int64?, level: Int?, job: String?,
                 potions: [String: Int] = [:], cost: Int64 = 0) -> Run {
            Run(id: UUID(), started: day.addingTimeInterval(minutesIn * 60), ended: day.addingTimeInterval(minutesIn * 60 + 600),
                map: map, level: level, job: job, seconds: 600, exp: exp, mesos: mesos,
                potionCost: cost, potions: potions)
        }
        let sample = [
            run("Ant Tunnel 10", minutesIn: 0, exp: 9000, mesos: 500, level: 31, job: "Fighter", potions: ["Meat": 4], cost: 320),
            run("Ant Tunnel 2", minutesIn: 30, exp: 3000, mesos: nil, level: nil, job: nil),
            run("ant Tunnel 3", minutesIn: 60, exp: 6000, mesos: 1200, level: 33, job: "Assassin"),
        ]
        func names(_ rs: [Run]) -> String { rs.map { $0.map.suffix(2).trimmingCharacters(in: .whitespaces) }.joined(separator: " ") }
        var up = RunSort.expPerHour; up.order = .forward
        var mesosUp = RunSort.mesosPerHour; mesosUp.order = .forward
        check(names(RunSort.sorted(sample, by: [RunSort.when])) == "3 2 10", "runs: newest first by default")
        check(names(RunSort.sorted(sample, by: [RunSort.expPerHour])) == "10 3 2", "a number column's first click: high to low")
        check(names(RunSort.sorted(sample, by: [up])) == "2 3 10", "its second click: low to high")
        check(names(RunSort.sorted(sample, by: [RunSort.mesosPerHour])) == "3 10 2"
              && names(RunSort.sorted(sample, by: [mesosUp])) == "10 3 2", "a run with no mesos (—) goes last both ways")
        check(names(RunSort.sorted(sample, by: [RunSort.map])) == "2 3 10", "names: A to Z first, numbers in order, case ignored")
        check(names(RunSort.sorted(sample, by: [RunSort.level])) == "3 10 2" && names(RunSort.sorted(sample, by: [RunSort.job])) == "3 10 2",
              "level high to low and job A to Z, the unread one last")
        check(names(RunSort.sorted(sample, by: [RunSort.potions])) == "10 3 2", "potions sort by their cost, runs without any last (newest first among them)")
        check(names(RunSort.sorted(sample, by: [RunSort.party])) == "3 2 10", "a tie (no party read in any run) falls back to newest first")
        let maps = MainActor.assumeIsolated {
            RunLog.summaries(sample + [run("Ant Tunnel 2", minutesIn: 90, exp: 12000, mesos: nil, level: 35, job: nil)])
        }
        func mapNames(_ ms: [RunLog.MapSummary]) -> String { ms.map { $0.map.suffix(2).trimmingCharacters(in: .whitespaces) }.joined(separator: " ") }
        check(mapNames(MapSort.sorted(maps, by: [MapSort.expPerHour])) == "10 2 3", "by map: EXP/hr high to low by default")
        check(mapNames(MapSort.sorted(maps, by: [MapSort.runs])) == "2 10 3", "by map: runs high to low, ties by EXP/hr")
        check(mapNames(MapSort.sorted(maps, by: [MapSort.level])) == "2 3 10", "by map: Lv by the highest level reached there")
        check(mapNames(MapSort.sorted(maps, by: [MapSort.best])) == "2 10 3", "by map: best run high to low")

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
            if name.hasPrefix("lv33_assassin") || name.hasPrefix("play_") || name.hasPrefix("burnt3_") {
                let want = name.hasPrefix("lv33_assassin") ? "Perion Street Corner" : name.hasPrefix("burnt3_") ? "The Burnt Land III" : "Over the Wall"
                let got = MapReader(listURL: resourceURL("maps", "txt")).read(img, titleBar: 56, every: 0)?.name
                check(got == want, "\(name): map \(got ?? "nil")")
            }
            if let r = name.range(of: #"_mesos-(\d+)"#, options: .regularExpression) {
                let want = Int64(name[r].split(separator: "-")[1])
                let got = MesosReader().read(img)
                check(got == want, "\(name): mesos \(got.map(String.init) ?? "nil")")
            }
            if let px = Pixels(img) {
                let t0 = Date()
                let (answer, scale) = PartyReader.look(px, scales: layout(for: px).candidateScales)
                let ms = Int(Date().timeIntervalSince(t0) * 1000)
                let tag = name.firstMatch(of: #/_party-(\d+|x)/#).map { String($0.1) }
                let want: [PartyReader.Answer] = tag == nil ? [.none, .count(1)] : (tag == "x" ? [.unclear] : [.count(Int(tag!)!)])
                check(want.contains(answer), "\(name): party \(answer) at scale \(scale.map { String($0) } ?? "–") [\(ms) ms]")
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
        check(UserDefaults.standard.object(forKey: "keepAcrossMaps") as? Bool == settingsBefore,
              "the self-test leaves the app's real settings as they were")
        print(ok ? "All good." : "Some checks failed.")
        return ok
    }
}

extension SelfTest {
    /// Settings for the trackers made by the self-test, so it never changes the app's own.
    static let scratchDefaults: UserDefaults = {
        let name = "io.github.and-riu.MStr.selftest"
        let d = UserDefaults(suiteName: name)!
        d.removePersistentDomain(forName: name)
        return d
    }()

    /// The potion table: in the app bundle, or Resources/ next to the project when run from the build folder.
    static var potionTableURL: URL? { resourceURL("potion_table", "json") }

    /// A bundled resource, or Resources/ in the project when run from the build folder.
    static func resourceURL(_ name: String, _ ext: String) -> URL? {
        if let u = Bundle.main.url(forResource: name, withExtension: ext) { return u }
        let local = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Resources/\(name).\(ext)")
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
