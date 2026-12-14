import Foundation

/// Sorts a log table by one column. A column's first click sorts high to low (newest first for dates),
/// names go A to Z first; the next click turns it around. Rows that show "—" go last either way.
struct ColumnSort<Row>: SortComparator {
    let column: String
    var order: SortOrder
    private let compareValues: @Sendable (Row, Row, SortOrder) -> ComparisonResult

    /// Numbers and dates: high to low on the first click.
    init<V: Comparable>(_ column: String, first: SortOrder = .reverse, _ value: @escaping @Sendable (Row) -> V?) {
        self.column = column
        order = first
        compareValues = { a, b, order in
            switch (value(a), value(b)) {
            case (nil, nil): return .orderedSame
            case (nil, _): return .orderedDescending       // no value: last, whichever way
            case (_, nil): return .orderedAscending
            case let (x?, y?):
                let up: ComparisonResult = x < y ? .orderedAscending : y < x ? .orderedDescending : .orderedSame
                return order == .forward ? up : up.flipped
            }
        }
    }

    /// Names: A to Z on the first click, the way Finder orders them ("Map 2" before "Map 10").
    init(_ column: String, text: @escaping @Sendable (Row) -> String?) {
        self.init(column, first: .forward) { text($0).map(Name.init) }
    }

    func compare(_ a: Row, _ b: Row) -> ComparisonResult { compareValues(a, b, order) }

    static func == (a: Self, b: Self) -> Bool { a.column == b.column && a.order == b.order }
    func hash(into h: inout Hasher) { h.combine(column); h.combine(order) }

    private struct Name: Comparable {
        let s: String
        static func < (a: Name, b: Name) -> Bool { a.s.localizedStandardCompare(b.s) == .orderedAscending }
    }
}

private extension ComparisonResult {
    var flipped: ComparisonResult {
        switch self {
        case .orderedAscending: .orderedDescending
        case .orderedDescending: .orderedAscending
        case .orderedSame: .orderedSame
        }
    }
}

/// The columns of the "Runs" tab, and the order they fall back on when two rows tie.
enum RunSort {
    static let when = ColumnSort<Run>("When") { $0.started }
    static let map = ColumnSort<Run>("Map", text: { $0.map })
    static let party = ColumnSort<Run>("Party") { $0.party }
    static let level = ColumnSort<Run>("Lv") { $0.level }
    static let job = ColumnSort<Run>("Job", text: { $0.job })
    static let time = ColumnSort<Run>("Time") { $0.seconds }
    static let exp = ColumnSort<Run>("EXP") { $0.exp }
    static let expPerHour = ColumnSort<Run>("EXP/hr") { $0.expPerHour }
    static let mesosPerHour = ColumnSort<Run>("Mesos/hr") { $0.mesosPerHour }
    static let netPerHour = ColumnSort<Run>("Net/hr") { $0.netPerHour }
    static let potions = ColumnSort<Run>("Potions") { $0.potions.isEmpty ? nil : $0.potionCost }   // by what they cost

    static func sorted(_ runs: [Run], by order: [ColumnSort<Run>]) -> [Run] { runs.sorted(using: order + [when]) }
}

/// The columns of the "By map" tab.
enum MapSort {
    typealias Row = RunLog.MapSummary
    static let map = ColumnSort<Row>("Map", text: { $0.map })
    static let party = ColumnSort<Row>("Party") { $0.party }
    static let level = ColumnSort<Row>("Lv") { $0.topLevel }
    static let runs = ColumnSort<Row>("Runs") { $0.runs }
    static let time = ColumnSort<Row>("Time") { $0.seconds }
    static let expPerHour = ColumnSort<Row>("EXP/hr") { $0.expPerHour }
    static let best = ColumnSort<Row>("Best") { $0.bestExpPerHour }
    static let mesosPerHour = ColumnSort<Row>("Mesos/hr") { $0.mesosPerHour }
    static let netPerHour = ColumnSort<Row>("Net/hr") { $0.netPerHour }

    static func sorted(_ rows: [Row], by order: [ColumnSort<Row>]) -> [Row] { rows.sorted(using: order + [expPerHour, map]) }
}
