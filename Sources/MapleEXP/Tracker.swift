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
    }

    func reset() {
        gained = 0
        activeSeconds = 0
        activeAtLastGain = 0
        history = []
        autoPaused = false
        lastTick = Date()
        lastGainAt = Date()
        lastTotal = last?.total
        pendingJump = nil
    }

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
        let limit = reading.need
        // The percent only pins the EXP down to about need/10,000 (±7 EXP at level 33), so a digit
        // misread within that (55,813 read as 55,819 and back) is noise, not EXP lost.
        if delta < 0 && -delta <= max(2, limit / 5_000) { return }
        if delta > limit || delta < -limit / 5 {
            // Too big a jump for one second (another character, or a misread that still fit the table):
            // take it as the new starting point once it's read twice in a row.
            if pendingJump == reading.total { lastTotal = reading.total; pendingJump = nil }
            else { pendingJump = reading.total }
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

    private func advanceClock(_ now: Date) {
        defer { lastTick = now }
        guard running, !autoPaused, let t = lastTick else { return }
        activeSeconds += now.timeIntervalSince(t)
        if let g = lastGainAt, now.timeIntervalSince(g) >= Self.idleLimit {
            autoPaused = true
            activeSeconds = activeAtLastGain   // the idle stretch doesn't count
        }
    }
}
