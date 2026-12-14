import Foundation

/// One finished run: what was gained on a map, in how long. Kept on this Mac only.
struct Run: Codable, Identifiable, Hashable {
    var id = UUID()
    let started: Date
    let ended: Date
    let map: String            // "Several maps" when "Keep numbers across maps" was on and the map changed
    let level: Int?
    let job: String?
    let seconds: Double        // active time (idle stretches left out)
    let exp: Int64
    let mesos: Int64?          // nil when the inventory was never read during the run
    let potionCost: Int64
    let potions: [String: Int]
    var party: Int? = nil      // members most of the run (1 = solo); nil when never read (or runs from before)

    var expPerHour: Double { exp > 0 && seconds > 0 ? Double(exp) / seconds * 3600 : 0 }
    var mesosPerHour: Double? { mesos.map { Double($0) / seconds * 3600 } }
    var netPerHour: Double? { mesos.map { Double($0 - potionCost) / seconds * 3600 } }

    static func partyLabel(_ n: Int?) -> String { n.map { $0 <= 1 ? "Solo" : "\($0) ppl" } ?? "—" }
}

@MainActor
final class RunLog: ObservableObject {
    static let shared = RunLog()

    @Published private(set) var runs: [Run] = []

    /// A run counts when it lasted a minute and gained EXP somewhere that isn't a town.
    static let minSeconds: Double = 60

    private let url: URL = {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(Migration.folder, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("runs.json")
    }()

    init() {
        if let data = try? Data(contentsOf: url) {
            let dec = JSONDecoder()
            dec.dateDecodingStrategy = .iso8601
            runs = (try? dec.decode([Run].self, from: data)) ?? []
        }
    }

    func add(_ run: Run) {
        runs.insert(run, at: 0)
        save()
    }

    func delete(_ ids: Set<Run.ID>) {
        runs.removeAll { ids.contains($0.id) }
        save()
    }

    private func save() {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(runs) { try? data.write(to: url, options: .atomic) }
    }

    /// Per map and party size: all its runs added up, best EXP/hr first.
    struct MapSummary: Identifiable {
        var id: String { "\(map)|\(party ?? 0)" }
        let map: String
        let party: Int?
        let runs: Int
        let seconds: Double
        let expPerHour: Double
        let bestExpPerHour: Double
        let mesosPerHour: Double?
        let netPerHour: Double?
        let levels: String
        let topLevel: Int?
    }

    var byMap: [MapSummary] { Self.summaries(runs) }

    static func summaries(_ runs: [Run]) -> [MapSummary] {
        Dictionary(grouping: runs, by: { MapKey(map: $0.map, party: $0.party) }).map { key, rs in
            let secs = rs.reduce(0) { $0 + $1.seconds }
            let exp = rs.reduce(Int64(0)) { $0 + $1.exp }
            let withMesos = rs.filter { $0.mesos != nil }
            let mSecs = withMesos.reduce(0) { $0 + $1.seconds }
            let mesos = withMesos.reduce(Int64(0)) { $0 + ($1.mesos ?? 0) }
            let cost = withMesos.reduce(Int64(0)) { $0 + $1.potionCost }
            let lv = rs.compactMap(\.level)
            let levels = lv.isEmpty ? "—" : (lv.min() == lv.max() ? "\(lv.min()!)" : "\(lv.min()!)–\(lv.max()!)")
            return MapSummary(map: key.map, party: key.party, runs: rs.count, seconds: secs,
                              expPerHour: secs > 0 ? Double(exp) / secs * 3600 : 0,
                              bestExpPerHour: rs.map(\.expPerHour).max() ?? 0,
                              mesosPerHour: mSecs > 0 ? Double(mesos) / mSecs * 3600 : nil,
                              netPerHour: mSecs > 0 ? Double(mesos - cost) / mSecs * 3600 : nil,
                              levels: levels, topLevel: lv.max())
        }.sorted { $0.expPerHour > $1.expPerHour }
    }

    private struct MapKey: Hashable { let map: String; let party: Int? }
}
