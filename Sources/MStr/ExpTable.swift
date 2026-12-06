// EXP needed to finish each level in MapleStory Classic World (index 0 = level 1).
// Source: meowdb.com/msclassic/guides/exp-table-level-1-to-100, as used by
// beanguri/Maple-Classic-Exp-Overlay (MIT).

enum ExpTable {
    static let need: [Int64] = [
        15, 34, 57, 92, 135, 372, 560, 840, 1242, 1716,
        2360, 3216, 4200, 5460, 7050, 8840, 11040, 13716, 16680, 20216,
        24402, 28980, 34320, 40512, 47216, 54900, 63666, 73080, 83720, 95700,
        108480, 122760, 138666, 155540, 174216, 194832, 216600, 240500, 266682, 294216,
        324240, 356916, 391160, 428280, 468450, 510420, 555680, 604416, 655200, 709716,
        748608, 789631, 832902, 878545, 926689, 977471, 1031036, 1087536, 1147132, 1209994,
        1276301, 1346242, 1420016, 1497832, 1579913, 1666492, 1757815, 1854143, 1955750, 2062925,
        2175973, 2295216, 2420993, 2553663, 2693603, 2841212, 2996910, 3161140, 3334370, 3517093,
        3709829, 3913127, 4127566, 4353756, 4592341, 4844001, 5109452, 5389449, 5684790, 11938059,
        25069923, 52646838, 110558359, 232172553, 487562361, 1023880958, 2150150011, 4515315023, 9482161548,
    ]

    /// EXP earned before reaching each level (index 0 = level 1).
    static let before: [Int64] = {
        var out: [Int64] = [0]
        for n in need.dropLast() { out.append(out.last! + n) }
        return out
    }()

    /// The level a lifetime total falls in.
    static func level(total: Int64) -> Int {
        (before.lastIndex { $0 <= total } ?? 0) + 1
    }

    static func need(level: Int) -> Int64? {
        (1...need.count).contains(level) ? need[level - 1] : nil
    }

    /// Lifetime EXP for a level and the EXP shown on the bar: lets gains add up across level-ups.
    static func total(level: Int, exp: Int64) -> Int64 {
        before[level - 1] + exp
    }

    /// Levels where `exp` is exactly `pct`% once rounded to 2 decimals, as the bar shows it
    /// (50,357 of 138,666 = 36.3153% shows as 36.32%). Much stricter than `levels`.
    static func exactLevels(exp: Int64, pct: Double) -> [Int] {
        need.indices.compactMap { i in
            let n = need[i]
            return exp < n && abs(Double(exp) * 100 / Double(n) - pct) <= 0.006 ? i + 1 : nil
        }
    }

    /// Levels whose requirement fits `exp` at `pct`% (the bar shows 2 decimals).
    /// A misread almost never fits, so readings that don't are thrown away.
    static func levels(exp: Int64, pct: Double) -> [Int] {
        guard pct > 0 else { return [] }
        let req = Double(exp) / (pct / 100)
        let err = 0.002 + 0.01 / pct
        return need.indices.compactMap { i in
            let n = need[i]
            return abs(req - Double(n)) <= err * Double(n) && exp < n ? i + 1 : nil
        }
    }
}
