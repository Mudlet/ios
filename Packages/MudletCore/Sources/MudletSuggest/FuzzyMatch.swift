/// Scores how well a typed query matches a candidate as a case-insensitive subsequence: "gc" matches "get coins from
/// corpse". A prefix scores highest, then matches on word starts, then runs of consecutive characters; scattered
/// characters and gaps score least. nil means no match.
///
/// O(q·m) time and O(m) memory for a query of q UTF-16 units and a candidate of m, after an O(m) check that rejects
/// most candidates first.
public enum FuzzyMatch {
    /// What a candidate that starts with the query gets on top of its character scores
    public static let prefixBonus = 100.0

    private static let match = 1.0
    private static let wordStart = 6.0
    private static let textStart = 4.0
    private static let consecutive = 4.0
    private static let gap = 1.0
    private static let leading = 0.2
    private static let none = -1e9

    public static func score(_ query: String, _ candidate: String) -> Double? {
        score(query.units, candidate.units)
    }

    /// A query as score takes it: its UTF-16 units and their lower case
    struct Query {
        let units: Units
        let lowered: Units

        init(_ units: Units) {
            self.units = units
            lowered = units.map(TextUnits.lowercase)
        }
    }

    /// A candidate as score takes it, which a caller that scores it again and again keeps
    struct Candidate {
        let units: Units
        let lowered: Units

        init(_ text: String) {
            units = text.units
            lowered = units.map(TextUnits.lowercase)
        }
    }

    static func score(_ query: Units, _ candidate: Units) -> Double? {
        score(Query(query), Candidate(String(units: candidate)))
    }

    static func score(_ query: Query, _ candidate: Candidate) -> Double? {
        if query.units.isEmpty { return 0 }
        let q = query.lowered
        let c = candidate.lowered
        if !isSubsequence(q, c) { return nil }
        // previous[j]: the best score for matching q[0...i-1] with q[i-1] at c[j]
        var previous = [Double](repeating: none, count: c.count)
        var current = [Double](repeating: 0, count: c.count)
        for i in q.indices {
            // max over k <= j-2 of previous[k] minus the gap between k and j
            var gapped = none
            for j in c.indices {
                if j >= 2 { gapped = max(gapped, previous[j - 2]) - gap }
                current[j] = none
                if c[j] != q[i] { continue }
                let bonus = charScore(c, j)
                if i == 0 {
                    current[j] = bonus - leading * Double(j)
                } else {
                    let adjacent = j >= 1 ? previous[j - 1] + consecutive : none
                    let best = max(gapped, adjacent)
                    if best > none / 2 { current[j] = best + bonus }
                }
            }
            swap(&previous, &current)
        }
        let best = previous.max() ?? none
        let prefix = TextUnits.hasPrefix(candidate.units, query.units, ignoreCase: true)
        return best + (prefix ? prefixBonus : 0)
    }

    private static func isSubsequence(_ q: Units, _ c: Units) -> Bool {
        var i = 0
        for ch in c where ch == q[i] {
            i += 1
            if i == q.count { return true }
        }
        return false
    }

    private static func charScore(_ c: Units, _ j: Int) -> Double {
        if j == 0 { return match + wordStart + textStart }
        if !TextUnits.isLetterOrDigit(c[j - 1]) && TextUnits.isLetterOrDigit(c[j]) { return match + wordStart }
        return match
    }
}
