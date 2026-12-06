import Foundation

/// Keeps the session's numbers: EXP gained, active time, EXP/hr and time to level.
/// Pauses by itself after `idleLimit` seconds without EXP and carries on at the next gain;
/// the idle time isn't counted.
@MainActor
final class Tracker: ObservableObject {
    enum State { case lookingForGame, noPermission, cantRead, reading }

    static let idleLimit: TimeInterval = 15
    static let recentWindow: TimeInterval = 300

    @Published private(set) var state: State = .lookingForGame
    @Published private(set) var seen = ""                 // last thing read after "EXP" (debug)
    @Published private(set) var last: ExpReading?
    @Published private(set) var running = false
    @Published private(set) var autoPaused = false
    @Published private(set) var gained: Int64 = 0
    @Published private(set) var activeSeconds: TimeInterval = 0

    private var lastTotal: Int64?
    private var lastTick: Date?
    private var lastGainAt: Date?
    private var activeAtLastGain: TimeInterval = 0
    private var history: [(active: TimeInterval, gained: Int64)] = []
    private var pendingJump: Int64?
    private var pendingJumpCount = 0
    /// Reads in a row a far-off total needs before it's taken as the new starting point (another character).
    static let jumpConfirm = 3

    // Mesos (read while the inventory is open) and potions (from the quick-slot bar)
    @Published private(set) var mesos: Int64?                 // the last mesos read
    @Published private(set) var mesosGained: Int64 = 0        // change while tracking (spending counts against it)
    @Published private(set) var mesosSeen = false             // read at least once while tracking
    @Published private(set) var potionsUsed: [String: Int] = [:]
    @Published private(set) var potionCost: Int64 = 0
    private var lastMesos: Int64?
    private var pendingMesos: Int64?
    private struct Stack { var item: String; var price: Int; var count: Int; var at: Date }
    private var stacks: [Int: Stack] = [:]                   // by slot index

    // Map and runs: a run ends when the map changes (numbers start over unless keepAcrossMaps),
    // at Reset and at Quit; one that lasted a minute and gained EXP outside a town goes to the log.
    @Published private(set) var map: MapList.Entry?
    @Published private(set) var job: String?
    @Published private(set) var party: Int?              // members now (1 = solo), nil while it can't be told
    @Published private(set) var partyHeld = false        // the list can't be seen: the last count is kept
    private var partySeconds: [Int: Double] = [:]        // active seconds at each party size this run
    @Published var keepAcrossMaps: Bool {
        didSet { defaults.set(keepAcrossMaps, forKey: "keepAcrossMaps") }
    }
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        keepAcrossMaps = defaults.bool(forKey: "keepAcrossMaps")
    }
    var onRunFinished: ((Run) -> Void)?
    private var pendingMap: String?
    private var pendingMapCount = 0
    /// Reads in a row (one every 3 s) a new map needs: Vision misreads a name now and then, sometimes twice running.
    static let mapConfirm = 3
    private var runStarted = Date()
    private var runMaps: Set<String> = []
    private var pendingCounts: [Int: (item: String, count: Int)] = [:]

    // MARK: numbers for the view

    var ratePerHour: Double? {
        activeSeconds >= 20 ? Double(gained) / activeSeconds * 3600 : nil
    }

    var recentRatePerHour: Double? {
        guard activeSeconds >= 20 else { return nil }
        if activeSeconds <= Self.recentWindow { return ratePerHour }
        let start = activeSeconds - Self.recentWindow
        let base = history.last(where: { $0.active <= start })?.gained ?? history.first?.gained ?? 0
        return Double(gained - base) / Self.recentWindow * 3600
    }

    var mesosPerHour: Double? {
        activeSeconds >= 20 && mesosSeen ? Double(mesosGained) / activeSeconds * 3600 : nil
    }

    var netMesosPerHour: Double? {
        activeSeconds >= 20 && mesosSeen ? Double(mesosGained - potionCost) / activeSeconds * 3600 : nil
    }

    var secondsToLevel: Double? {
        guard let r = last, let rate = recentRatePerHour ?? ratePerHour, rate > 0 else { return nil }
        return Double(r.need - r.exp) / rate * 3600
    }

    // MARK: controls

    func toggle() {
        running.toggle()
        autoPaused = false
        let now = Date()
        lastTick = now
        lastGainAt = now
        activeAtLastGain = activeSeconds
        lastTotal = last?.total
        lastMesos = mesos
        if running && activeSeconds == 0 { runStarted = now; runMaps = map.map { [$0.name] } ?? [] }   // a fresh run, not a resume
    }

    func reset() {
        finishRun()
        startNumbers()
    }

    /// Ends the run in progress: logs it if it counts.
    func finishRun(now: Date = Date()) {
        defer { runMaps = map.map { [$0.name] } ?? []; runStarted = now }
        guard activeSeconds >= RunLog.minSeconds, gained > 0 else { return }
        if runMaps.count <= 1, map?.town == true { return }
        let name = runMaps.count > 1 ? "Several maps" : (map?.name ?? "Unknown map")
        onRunFinished?(Run(started: runStarted, ended: now, map: name, level: last?.level, job: job,
                           seconds: activeSeconds, exp: gained, mesos: mesosSeen ? mesosGained : nil,
                           potionCost: potionCost, potions: potionsUsed, party: runParty))
    }

    private func startNumbers() {
        gained = 0
        activeSeconds = 0
        activeAtLastGain = 0
        history = []
        autoPaused = false
        lastTick = Date()
        lastGainAt = Date()
        lastTotal = last?.total
        pendingJump = nil
        mesosGained = 0
        mesosSeen = false
        lastMesos = mesos
        potionsUsed = [:]
        potionCost = 0
        partySeconds = [:]
    }

    /// The party size of most of the run's active time.
    var runParty: Int? { partySeconds.max { $0.value < $1.value || ($0.value == $1.value && $0.key > $1.key) }?.key }

    // MARK: input

    func noGame(permission: Bool) {
        state = permission ? .lookingForGame : .noPermission
        advanceClock(Date())
    }

    func update(_ reading: ExpReading?, seen: String, now: Date = Date()) {
        self.seen = seen
        advanceClock(now)
        guard let reading else {
            state = .cantRead
            return
        }
        state = .reading
        last = reading
        guard running else { lastTotal = reading.total; return }
        guard let prev = lastTotal else { lastTotal = reading.total; return }

        let delta = reading.total - prev
        if delta == 0 { return }
        // The level being tracked sets what's plausible: a misread can fit the table exactly at a far higher
        // level (any 6 digits at 0.02% fit level 98's 4.5 billion), and that level's need allows anything.
        let limit = min(reading.need, ExpTable.need(level: ExpTable.level(total: prev)) ?? reading.need)
        // The percent only pins the EXP down to about need/10,000 (±7 EXP at level 33), so a digit
        // misread within that (55,813 read as 55,819 and back) is noise, not EXP lost.
        if delta < 0 && -delta <= max(2, limit / 5_000) { return }
        if delta > limit || delta < -limit / 5 {
            // Too big a jump for one second (another character, or a misread that still fit the table):
            // take it as the new starting point once it's read the same a few times in a row.
            if pendingJump == reading.total { pendingJumpCount += 1 } else { pendingJump = reading.total; pendingJumpCount = 1 }
            if pendingJumpCount >= Self.jumpConfirm { lastTotal = reading.total; pendingJump = nil }
            return
        }
        pendingJump = nil
        lastTotal = reading.total
        gained += delta          // a loss (dying) counts too
        if delta > 0 {
            if autoPaused { autoPaused = false; lastTick = now }
            lastGainAt = now
            activeAtLastGain = activeSeconds
        }
        history.append((activeSeconds, gained))
        if let cut = history.firstIndex(where: { $0.active >= activeSeconds - Self.recentWindow - 60 }), cut > 1 {
            history.removeFirst(cut - 1)
        }
    }

    /// The map read off the minimap (nil: not looked at this time, or not readable). A new map counts
    /// once it's read `mapConfirm` times in a row; changing maps ends the run.
    func updateMap(_ entry: MapList.Entry?, now: Date = Date()) {
        guard let entry, entry.name != map?.name else { if entry != nil { pendingMap = nil; pendingMapCount = 0 }; return }
        if pendingMap == entry.name { pendingMapCount += 1 } else { pendingMap = entry.name; pendingMapCount = 1 }
        guard pendingMapCount >= Self.mapConfirm else { return }
        pendingMap = nil
        pendingMapCount = 0
        let first = map == nil
        if running && !first {
            if keepAcrossMaps {
                runMaps.insert(entry.name)
            } else {
                finishRun(now: now)
                map = entry
                startNumbers()
                runMaps = [entry.name]
                return
            }
        }
        map = entry
        if first || !running { runMaps = [entry.name] }
    }

    func updateJob(_ j: String?) { if let j, j != job { job = j } }

    /// The party list's reading (nil: not looked at this time).
    func updateParty(_ look: PartyReader.Look?) {
        guard let look else { return }
        if party != look.count { party = look.count }
        if partyHeld != (look.why == .held) { partyHeld = look.why == .held }
    }

    /// The mesos in the inventory (nil while it's closed). A new value counts once it's read twice in a row.
    func updateMesos(_ value: Int64?) {
        guard let value else { pendingMesos = nil; return }
        guard value == pendingMesos || value == mesos else { pendingMesos = value; return }
        pendingMesos = nil
        mesos = value
        guard running else { lastMesos = value; return }
        if let prev = lastMesos { mesosGained += value - prev }
        lastMesos = value
        mesosSeen = true
    }

    static let drinkRate = 4.0      // the most one stack can lose in a second (original: 2.75 holding the key)

    /// The quick-slot bar's potions (nil when the bar isn't in sight). A count counts once it's read
    /// twice in a row; a drop in a stack is potions used, a rise is a restock.
    func updatePotions(_ slots: [PotionReader.Slot]?, now: Date = Date()) {
        guard let slots else { return }
        for slot in slots {
            guard let item = slot.item, let count = slot.count else {
                if slot.item == nil { stacks[slot.index] = nil; pendingCounts[slot.index] = nil }
                continue
            }
            if let old = stacks[slot.index], old.item == item, old.count == count { pendingCounts[slot.index] = nil; continue }
            guard let p = pendingCounts[slot.index], p.item == item, p.count == count else {
                pendingCounts[slot.index] = (item, count)
                continue
            }
            pendingCounts[slot.index] = nil
            if running, let old = stacks[slot.index], old.item == item, count < old.count {
                let drop = old.count - count
                let allowed = Int(Self.drinkRate * min(max(now.timeIntervalSince(old.at), 2), 60))
                if drop <= allowed {
                    potionsUsed[item, default: 0] += drop
                    potionCost += Int64(drop * (slot.price ?? 0))
                }
            }
            stacks[slot.index] = Stack(item: item, price: slot.price ?? 0, count: count, at: now)
        }
    }

    private func advanceClock(_ now: Date) {
        defer { lastTick = now }
        guard running, !autoPaused, let t = lastTick else { return }
        activeSeconds += now.timeIntervalSince(t)
        if let p = party { partySeconds[p, default: 0] += now.timeIntervalSince(t) }
        if let g = lastGainAt, now.timeIntervalSince(g) >= Self.idleLimit {
            autoPaused = true
            activeSeconds = activeAtLastGain   // the idle stretch doesn't count
        }
    }
}
