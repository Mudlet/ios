/// Counts of what followed what: a key (a previous command, a game line) to the commands sent next. Bounded: at most
/// maxKeys keys, the least recently used (updated or asked about) evicted first, and maxNextPerKey commands per key,
/// the least counted evicted first. A key's counts halve once they add up to more than ageAt, so what the player does
/// now outweighs what they did months ago. Not thread-safe; CommandSuggester holds the lock.
final class TransitionTable {
    static let ageAt = 64.0
    static let minCount = 0.25

    private struct Counts {
        // In the order first counted, as Android's LinkedHashMap keeps them: ties are broken by it
        var entries: [(next: String, count: Double)] = []
        var used = 0

        func index(of next: String) -> Int? { entries.firstIndex { $0.next == next } }
        var total: Double { entries.reduce(0) { $0 + $1.count } }
    }

    private let maxKeys: Int
    private let maxNextPerKey: Int
    private var table: [String: Counts] = [:]
    // Stamps each key's last use, for the least recently used
    private var clock = 0

    init(maxKeys: Int, maxNextPerKey: Int) {
        self.maxKeys = maxKeys
        self.maxNextPerKey = maxNextPerKey
    }

    var keys: Int { table.count }

    private func touch(_ key: String) -> Counts {
        clock += 1
        var counts = table[key] ?? Counts()
        counts.used = clock
        return counts
    }

    private func store(_ key: String, _ counts: Counts) {
        table[key] = counts
        if table.count > maxKeys, let eldest = table.min(by: { $0.value.used < $1.value.used })?.key {
            table[eldest] = nil
        }
    }

    func add(_ key: String, _ next: String) {
        var counts = touch(key)
        if let i = counts.index(of: next) {
            counts.entries[i].count += 1
        } else {
            counts.entries.append((next, 1))
        }
        if counts.entries.count > maxNextPerKey {
            var weakest: Int?
            for (i, entry) in counts.entries.enumerated() where entry.next != next {
                if weakest == nil || entry.count < counts.entries[weakest!].count { weakest = i }
            }
            if let weakest { counts.entries.remove(at: weakest) }
        }
        if counts.total > Self.ageAt {
            counts.entries = counts.entries.map { ($0.next, $0.count / 2) }.filter { $0.count >= Self.minCount }
        }
        store(key, counts)
    }

    /// Puts back a count entries() gave, for loading saved state; bad counts are ignored
    func restore(_ key: String, _ next: String, _ count: Double) {
        guard count >= Self.minCount && count <= Self.ageAt else { return }
        var counts = touch(key)
        if let i = counts.index(of: next) {
            counts.entries[i].count = count
        } else if counts.entries.count < maxNextPerKey {
            counts.entries.append((next, count))
        }
        store(key, counts)
    }

    /// What followed key, each with its share smoothed by one unseen observation: one sighting gives 0.5
    func probabilities(_ key: String) -> [(next: String, p: Double)] {
        guard table[key] != nil else { return [] }
        let counts = touch(key)
        table[key] = counts
        let total = counts.total + 1
        return counts.entries.map { ($0.next, $0.count / total) }
    }

    func removeNext(_ next: String) {
        for key in Array(table.keys) {
            table[key]!.entries.removeAll { $0.next == next }
            if table[key]!.entries.isEmpty { table[key] = nil }
        }
    }

    func removeKey(_ key: String) {
        table[key] = nil
    }

    func clear() {
        table.removeAll()
    }

    /// Every (key, next, count), least recently used key first, so restoring them keeps the order
    func entries() -> [(key: String, next: String, count: Double)] {
        table.sorted { $0.value.used < $1.value.used }.flatMap { key, counts in
            counts.entries.map { (key, $0.next, $0.count) }
        }
    }
}
