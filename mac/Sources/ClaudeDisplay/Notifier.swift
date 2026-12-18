import Foundation
import UserNotifications

/// Mitteilungen am Mac: wenn Claude auf dich wartet und wenn das 5-Stunden-Limit 90 % erreicht.
final class Notifier {
    static let shared = Notifier()

    private var waitingIds = Set<String>()
    private var limitWarnedFor: Date?          // Reset-Zeitpunkt des Fensters, für das schon gewarnt wurde
    private var lastFivePct = 0
    private var authorized = false
    private var asked = false

    /// Einmal fragen, ob Mitteilungen erlaubt sind (nur wenn eine Mitteilungsart eingeschaltet ist)
    /// Mitteilungen gibt es nur für die App als Paket (.app) – sonst bricht macOS ab
    private var available: Bool { Bundle.main.bundlePath.hasSuffix(".app") && Bundle.main.bundleIdentifier != nil }

    func requestPermission() {
        guard !asked, available else { return }
        asked = true
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { ok, err in
            self.authorized = ok
            Log.write("Mitteilungen erlaubt: \(ok)" + (err.map { " (\($0.localizedDescription))" } ?? ""))
        }
    }

    /// Jede Sekunde vom Engine-Takt aufgerufen
    func check(sessions: [SessionInfo], usage: Usage?) {
        let s = AppSettings.shared
        if (s.notifyWaiting || s.notifyLimit) && !asked { requestPermission() }

        let nowWaiting = Set(sessions.filter(\.waiting).map { $0.id.isEmpty ? $0.name : $0.id })
        if s.notifyWaiting {
            for sess in sessions where sess.waiting && !waitingIds.contains(sess.id.isEmpty ? sess.name : sess.id) {
                post(tr("Claude wartet auf dich"), "\(sess.name) – \(localizedActivity(sess.activity ?? "Wartet auf dich"))", id: "wait-\(sess.id)")
            }
        }
        waitingIds = nowWaiting

        if let five = usage?.five, usage?.stale == nil {
            if s.notifyLimit, five.pct >= 90, lastFivePct < 90, limitWarnedFor != five.reset {
                limitWarnedFor = five.reset
                let left = five.reset.map { Renderer.fmtReset($0.timeIntervalSinceNow) } ?? "–"
                post(tr("Nutzungslimit fast erreicht"), tr("5-Stunden-Limit bei %d %% – Reset in %@", five.pct, left), id: "limit")
            }
            lastFivePct = five.pct
        }
    }

    private var loginWarned = false

    /// Einmal pro Ablauf: Login abgelaufen, das Limit fehlt bis zur neuen Anmeldung
    func loginExpired() {
        guard !loginWarned else { return }
        loginWarned = true
        post(tr("Claude-Login abgelaufen"), tr("Claude verlangt etwa alle 30 Tage eine neue Anmeldung. Öffne Claude Display und melde dich neu an – bis dahin fehlt das Nutzungslimit."), id: "login")
    }

    func loginValid() { loginWarned = false }

    private func post(_ title: String, _ body: String, id: String) {
        // Ohne Erlaubnis für Systemmitteilungen (nicht signierte App): eigenes Hinweisfenster
        guard authorized, available else { Toast.show(title, body); return }
        let c = UNMutableNotificationContent()
        c.title = title; c.body = body; c.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id + "-\(Date().timeIntervalSince1970)", content: c, trigger: nil)) { err in
            if let err { Log.write("Mitteilung fehlgeschlagen: \(err.localizedDescription)") }
        }
    }
}
