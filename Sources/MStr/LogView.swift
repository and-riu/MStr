import SwiftUI

struct LogView: View {
    @ObservedObject var log: RunLog
    @State private var tab = 0
    @State private var selection = Set<Run.ID>()
    // Click a column's title to sort by it (high to low first), again for the other way.
    @State private var mapOrder = [MapSort.expPerHour]
    @State private var runOrder = [RunSort.when]

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $tab) {
                Text("By map").tag(0)
                Text("Runs").tag(1)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 220)
            .padding(10)
            if log.runs.isEmpty {
                Spacer()
                Text("No runs yet").font(.headline)
                Text("A run is logged when the map changes, at Reset and at Quit,\nonce it lasted a minute and gained EXP outside a town.")
                    .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center).padding(.top, 4)
                Spacer()
            } else if tab == 0 {
                Table(MapSort.sorted(log.byMap, by: mapOrder), sortOrder: $mapOrder) {
                    TableColumn("Map", sortUsing: MapSort.map) { Text($0.map) }.width(min: 140, ideal: 180)
                    TableColumn("Party", sortUsing: MapSort.party) { Text(Run.partyLabel($0.party)) }.width(50)
                    TableColumn("Lv", sortUsing: MapSort.level) { Text($0.levels).monospacedDigit() }.width(50)
                    TableColumn("Runs", sortUsing: MapSort.runs) { Text("\($0.runs)").monospacedDigit() }.width(40)
                    TableColumn("Time", sortUsing: MapSort.time) { Text(OverlayView.clock($0.seconds)).monospacedDigit() }.width(70)
                    TableColumn("EXP/hr", sortUsing: MapSort.expPerHour) { Text(OverlayView.big($0.expPerHour)).monospacedDigit() }.width(70)
                    TableColumn("Best", sortUsing: MapSort.best) { Text(OverlayView.big($0.bestExpPerHour)).monospacedDigit() }.width(70)
                    TableColumn("Mesos/hr", sortUsing: MapSort.mesosPerHour) { Text(OverlayView.big($0.mesosPerHour)).monospacedDigit() }.width(75)
                    TableColumn("Net/hr", sortUsing: MapSort.netPerHour) { Text(OverlayView.big($0.netPerHour)).monospacedDigit() }.width(70)
                }
            } else {
                Table(RunSort.sorted(log.runs, by: runOrder), selection: $selection, sortOrder: $runOrder) {
                    Group {     // (a table takes at most 10 columns directly)
                        TableColumn("When", sortUsing: RunSort.when) { (r: Run) in Text(r.started, format: .dateTime.month(.abbreviated).day().hour().minute()) }.width(min: 100, ideal: 115)
                        TableColumn("Map", sortUsing: RunSort.map) { (r: Run) in Text(r.map) }.width(min: 120, ideal: 160)
                        TableColumn("Party", sortUsing: RunSort.party) { (r: Run) in Text(Run.partyLabel(r.party)) }.width(50)
                        TableColumn("Lv", sortUsing: RunSort.level) { (r: Run) in Text(r.level.map(String.init) ?? "—").monospacedDigit() }.width(30)
                        TableColumn("Job", sortUsing: RunSort.job) { (r: Run) in Text(r.job ?? "—") }.width(min: 60, ideal: 80)
                    }
                    TableColumn("Time", sortUsing: RunSort.time) { Text(OverlayView.clock($0.seconds)).monospacedDigit() }.width(65)
                    TableColumn("EXP", sortUsing: RunSort.exp) { Text($0.exp.formatted()).monospacedDigit() }.width(70)
                    TableColumn("EXP/hr", sortUsing: RunSort.expPerHour) { Text(OverlayView.big($0.expPerHour)).monospacedDigit() }.width(65)
                    TableColumn("Mesos/hr", sortUsing: RunSort.mesosPerHour) { Text(OverlayView.big($0.mesosPerHour)).monospacedDigit() }.width(70)
                    TableColumn("Net/hr", sortUsing: RunSort.netPerHour) { Text(OverlayView.big($0.netPerHour)).monospacedDigit() }.width(65)
                    TableColumn("Potions", sortUsing: RunSort.potions) { r in
                        Text(r.potions.sorted { $0.key < $1.key }.map { "\($0.key) ×\($0.value)" }.joined(separator: ", "))
                            .help(r.potions.isEmpty ? "" : "Cost: \(r.potionCost.formatted()) mesos")
                    }.width(min: 80, ideal: 140)
                }
                .contextMenu(forSelectionType: Run.ID.self) { ids in
                    Button("Delete \(ids.count == 1 ? "Run" : "\(ids.count) Runs")", role: .destructive) { log.delete(ids) }
                        .disabled(ids.isEmpty)
                }
                .onDeleteCommand { log.delete(selection); selection = [] }
            }
        }
        .frame(minWidth: 700, minHeight: 300)
    }
}
