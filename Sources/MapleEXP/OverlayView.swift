import SwiftUI

struct OverlayView: View {
    @ObservedObject var tracker: Tracker
    /// Shown in the menu bar's dropdown (no own background, the button goes back to the floating window).
    var inMenuBar = false
    var onQuit: () -> Void
    var onToggleMenuBar: () -> Void
    var onShowLog: () -> Void = {}
    @AppStorage("showDetails") private var showDetails = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            if let m = tracker.map {
                HStack(spacing: 4) {
                    Image(systemName: m.town ? "house" : "map")
                    Text(m.name).lineLimit(1).truncationMode(.tail)
                }
                .font(.system(size: 11)).foregroundStyle(.secondary)
                .padding(.top, -4)
            }
            if let r = tracker.last {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Lv. \(r.level)").font(.system(size: 13, weight: .semibold))
                        Spacer()
                        Text(String(format: "%.2f%%", r.pct)).font(.system(size: 12)).monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    ProgressView(value: min(r.pct, 100), total: 100).tint(Color(red: 0.62, green: 0.82, blue: 0.25))
                }
            }
            VStack(alignment: .leading, spacing: 0) {
                Text("EXP / HOUR").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                Text(Self.big(tracker.ratePerHour))
                    .font(.system(size: 32, weight: .bold, design: .rounded)).monospacedDigit()
            }
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
                row("To level", Self.duration(tracker.secondsToLevel))
            }
            .font(.system(size: 12))
            Button {
                showDetails.toggle()
            } label: {
                HStack(spacing: 4) {
                    Text(showDetails ? "Hide details" : "Details")
                    Image(systemName: showDetails ? "chevron.up" : "chevron.down")
                }
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if showDetails {
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
                    row("Last 5 min", Self.big(tracker.recentRatePerHour))
                    row("Gained", tracker.gained == 0 ? "—" : tracker.gained.formatted())
                    row("Time", Self.clock(tracker.activeSeconds))
                    row("Party", tracker.party == nil ? "—" : Run.partyLabel(tracker.party) + (tracker.partyHeld ? " (kept)" : ""))
                }
                .font(.system(size: 12))
                Divider()
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
                    row("Mesos / hr", tracker.mesosSeen ? Self.big(tracker.mesosPerHour) : (tracker.running && tracker.mesos == nil ? "open inventory" : "—"))
                    row("Net / hr", tracker.mesosSeen ? Self.big(tracker.netMesosPerHour) : "—")
                    row("Mesos", tracker.mesosSeen ? Self.signed(tracker.mesosGained) : (tracker.mesos.map { $0.formatted() } ?? "—"))
                    ForEach(tracker.potionsUsed.sorted { $0.key < $1.key }, id: \.key) { name, n in
                        row(name, "×\(n)")
                    }
                    if tracker.potionCost > 0 { row("Potion cost", "−" + tracker.potionCost.formatted()) }
                }
                .font(.system(size: 12))
                Toggle("Keep numbers across maps", isOn: $tracker.keepAcrossMaps)
                    .toggleStyle(.checkbox).font(.system(size: 11)).foregroundStyle(.secondary)
                    .help("Off: a new map starts new numbers and logs the run. On: farm across maps as one run.")
            }
            HStack(spacing: 8) {
                Button(tracker.running ? "Pause" : "Start") { tracker.toggle() }
                    .buttonStyle(.borderedProminent)
                    .tint(tracker.running ? .orange : .green)
                Button { tracker.reset() } label: { Image(systemName: "arrow.counterclockwise") }
                    .help("Reset")
                Spacer()
                Button { onShowLog() } label: { Image(systemName: "list.bullet.rectangle") }
                    .buttonStyle(.borderless).help("Log of runs by map")
                Button { onToggleMenuBar() } label: { Image(systemName: inMenuBar ? "macwindow" : "menubar.arrow.up.rectangle") }
                    .buttonStyle(.borderless)
                    .help(inMenuBar ? "Show as a floating window" : "Move to the menu bar")
                Button { onQuit() } label: { Image(systemName: "xmark") }
                    .buttonStyle(.borderless).help("Quit")
            }
            .controlSize(.small)
        }
        .padding(14)
        .frame(width: 230)
        .background {
            if !inMenuBar { RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.regularMaterial) }
        }
    }

    private var header: some View {
        HStack(spacing: 6) {
            Circle().fill(dotColor).frame(width: 7, height: 7)
            Text(statusText).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
            Spacer(minLength: 0)
        }
        .help(tracker.seen.isEmpty ? "" : "Read: EXP \(tracker.seen)")
    }

    private var statusText: String {
        switch tracker.state {
        case .noPermission: return "Allow Screen Recording, reopen"
        case .lookingForGame: return "Looking for MapleStory…"
        case .cantRead: return tracker.seen.isEmpty ? "Can't find the EXP bar" : "Can't read EXP: \(tracker.seen)"
        case .reading:
            if !tracker.running { return "Ready: press Start" }
            return tracker.autoPaused ? "Paused: no EXP for 15 s" : "Tracking"
        }
    }

    private var dotColor: Color {
        switch tracker.state {
        case .noPermission, .cantRead: return .red
        case .lookingForGame: return .gray
        case .reading: return tracker.running && !tracker.autoPaused ? .green : .yellow
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        GridRow {
            Text(label).foregroundStyle(.secondary)
            Text(value).monospacedDigit()
        }
    }

    static func big(_ v: Double?) -> String {
        guard let v, v.isFinite else { return "—" }
        switch abs(v) {
        case 1_000_000...: return String(format: "%.2fM", v / 1_000_000)
        case 10_000...: return String(format: "%.1fk", v / 1_000)
        default: return Int(v).formatted()
        }
    }

    /// The menu bar's text: EXP/hour and time to level.
    static func menuBarText(_ t: Tracker) -> String {
        guard t.ratePerHour != nil else { return t.running ? "EXP …" : "EXP" }
        return "\(big(t.ratePerHour))/h · \(duration(t.secondsToLevel))"
    }

    static func signed(_ v: Int64) -> String {
        v > 0 ? "+" + v.formatted() : v.formatted()
    }

    static func duration(_ s: Double?) -> String {
        guard let s, s.isFinite, s >= 0 else { return "—" }
        let m = Int(s / 60)
        if m >= 6000 { return "100h+" }
        return m >= 60 ? "\(m / 60)h \(m % 60)m" : (m >= 1 ? "\(m)m" : "<1m")
    }

    static func clock(_ s: Double) -> String {
        let t = Int(s)
        return String(format: "%d:%02d:%02d", t / 3600, t / 60 % 60, t % 60)
    }
}
