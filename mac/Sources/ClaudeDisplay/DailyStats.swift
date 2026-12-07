import Foundation

/// Tagesbilanz: wie viele Sitzungen heute liefen, wie viele Schritte erledigt wurden
/// und wie lange Claude gearbeitet hat. Wird um Mitternacht zurückgesetzt.
final class DailyStats {
    static let shared = DailyStats()

    struct Snapshot: Equatable { var sessions = 0; var steps = 0; var seconds = 0 }

    private struct Store: Codable {
        var day = ""
        var seconds = 0
        var sessions: [String] = []
        var done: [String: Int] = [:]     // Sitzung → höchste Zahl erledigter Schritte heute
    }

    private let lock = NSLock()
    private var store: Store
    private var lastSave = Date.distantPast
    private var lastTick = Date()

    private init() {
        store = (UserDefaults.standard.data(forKey: "dailyStats")).flatMap { try? JSONDecoder().decode(Store.self, from: $0) } ?? Store()
    }

    private static var today: String {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f.string(from: Date())
    }

    /// Jede Sekunde mit den aktuellen Sitzungen aufrufen
    func record(_ sessions: [SessionInfo]) {
        lock.lock(); defer { lock.unlock() }
        let now = Date()
        if store.day != Self.today { store = Store(day: Self.today) }
        let working = sessions.filter { !$0.waiting }
        if !working.isEmpty { store.seconds += max(0, min(5, Int(now.timeIntervalSince(lastTick).rounded()))) }
        lastTick = now
        for s in sessions where !s.id.isEmpty {
            if !store.sessions.contains(s.id) { store.sessions.append(s.id) }
            store.done[s.id] = max(store.done[s.id] ?? 0, s.done)
        }
        if now.timeIntervalSince(lastSave) > 30, let d = try? JSONEncoder().encode(store) {
            UserDefaults.standard.set(d, forKey: "dailyStats"); lastSave = now
        }
    }

    var snapshot: Snapshot {
        lock.lock(); defer { lock.unlock() }
        guard store.day == Self.today else { return Snapshot() }
        return Snapshot(sessions: store.sessions.count, steps: store.done.values.reduce(0, +), seconds: store.seconds)
    }
}
