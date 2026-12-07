import AppKit
import Observation

enum EngineStatus: Equatable {
    case starting, off, shown, standby, updating
    case error(String)

    var title: String {
        switch self {
        case .starting: return tr("Verbinde …")
        case .off: return tr("Pausiert")
        case .shown: return tr("Verbunden")
        case .standby: return tr("Anderer Rechner")
        case .updating: return tr("Firmware-Update")
        case .error: return tr("Offline")
        }
    }

    /// Rangfolge, wenn mehrere Displays verbunden sind (das beste zählt)
    var rank: Int {
        switch self {
        case .shown: return 5
        case .updating: return 4
        case .standby: return 3
        case .starting: return 2
        case .error: return 1
        case .off: return 0
        }
    }
}

/// Ein Display und alles, was die App über die Verbindung zu ihm weiß
final class DisplayLink {
    let client: DisplayClient
    var host: String { client.host }
    var lastSettings: String?           // zuletzt geschickte Helligkeit/Schlafen
    var lastTheme: String?              // zuletzt geschicktes Theme + Sprache
    var lastInfo = Date.distantPast
    var backoffUntil = Date.distantPast
    var failures = 0
    var lastFull = Date.distantPast
    var status: EngineStatus = .starting
    var device: DeviceInfo?
    /// Eigene Warteschlange je Display: ein hängendes Display hält die anderen nicht auf
    let queue: DispatchQueue
    private let busyLock = NSLock()
    private var busyFlag = false

    init(host: String, hostId: UInt32) {
        client = DisplayClient(host: host, hostId: hostId)
        queue = DispatchQueue(label: "claude-display.link.\(host)", qos: .utility)
    }

    /// true, wenn das Display frei war und jetzt beschäftigt ist
    func begin() -> Bool { busyLock.lock(); defer { busyLock.unlock() }; if busyFlag { return false }; busyFlag = true; return true }
    func end() { busyLock.lock(); busyFlag = false; busyLock.unlock() }

    func reset() { lastSettings = nil; lastTheme = nil; lastInfo = .distantPast; backoffUntil = .distantPast; failures = 0 }
}

/// Status eines Displays für die Oberfläche
struct DisplayState: Equatable, Identifiable {
    var host: String
    var status: EngineStatus
    var device: DeviceInfo?
    var id: String { host }
}

/// Herzstück: liest jede Sekunde die Claude-Daten, zeichnet und schickt an alle Displays.
@Observable
final class Engine {
    static let shared = Engine()

    private(set) var status: EngineStatus = .starting
    private(set) var preview: CGImage?
    private(set) var session: SessionInfo?
    private(set) var sessions: [SessionInfo] = []
    private(set) var usage: Usage?
    /// Hauptdisplay (das erste in der Liste)
    private(set) var device: DeviceInfo?
    private(set) var displays: [DisplayState] = []
    private(set) var updateProgress: Double?
    private(set) var updateMessage: String?

    @ObservationIgnored private let queue = DispatchQueue(label: "claude-display.engine", qos: .utility)
    @ObservationIgnored private var timer: DispatchSourceTimer?
    @ObservationIgnored private let data = ClaudeData()
    @ObservationIgnored private var links: [DisplayLink] = []
    @ObservationIgnored private var tick = 0
    @ObservationIgnored private var paused = false
    @ObservationIgnored private var quietSince = Date()
    @ObservationIgnored private var lastAutoFirmwareCheck = Date.distantPast

    private init() {}

    func start() {
        guard timer == nil else { return }
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now(), repeating: 1.0, leeway: .milliseconds(50))
        t.setEventHandler { [weak self] in self?.step() }
        t.resume()
        timer = t
        // Nach dem Ruhezustand sind alte Verbindungen tot – sofort neu verbinden
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: nil) { [weak self] _ in
            self?.queue.async { self?.links.forEach { l in l.queue.async { l.client.close() }; l.reset() } }
        }
    }

    /// Nach Änderungen an Helligkeit/Adresse/Theme sofort neu anwenden.
    func settingsChanged() {
        queue.async { [weak self] in self?.links.forEach { $0.reset() } }
    }

    /// Verbindungen an die eingestellten Displays anpassen
    private func syncLinks(_ hosts: [String], _ hostId: UInt32) {
        guard links.map(\.host) != hosts else { return }
        var next: [DisplayLink] = []
        for h in hosts {
            if let l = links.first(where: { $0.host == h }) { next.append(l) }
            else { next.append(DisplayLink(host: h, hostId: hostId)) }
        }
        for l in links where !hosts.contains(l.host) { l.queue.async { l.client.close() } }
        links = next
    }

    private func step() {
        let s = AppSettings.shared
        let enabled = s.enabled, live = s.liveUsage
        syncLinks(s.allHosts, s.hostId)

        // Mehrere Sitzungen: wer auf dich wartet, kommt zuerst; sonst alle 8 s die nächste
        let all = data.sessions()
        let group = all.contains(where: \.waiting) ? all.filter(\.waiting) : all
        var sess: SessionInfo? = nil
        if !group.isEmpty {
            let i = s.rotateSessions ? (tick / 8) % group.count : 0
            sess = group[i]
            sess?.index = i + 1; sess?.total = group.count
        }
        let use = data.usage(live: live, fetch: enabled && status != .standby)
        DailyStats.shared.record(all)
        Notifier.shared.check(sessions: all, usage: use)
        tick += 1
        let canvas = Renderer.render(session: sess, usage: use, tick: tick)
        let image = canvas.image
        let rgb = canvas.rgb, prio: UInt8 = sess != nil ? 2 : 1
        if sess != nil { quietSince = Date() }

        // Jedes Display in seiner eigenen Warteschlange – ein ausgeschaltetes bremst die anderen nicht aus.
        // Ist ein Display noch mit dem letzten Bild beschäftigt, wird es diesmal übersprungen.
        for l in links {
            if paused { l.status = .updating; continue }
            if !enabled { l.queue.async { l.client.close() }; l.status = .off; continue }
            if Date() < l.backoffUntil || !l.begin() { continue }
            l.queue.async { [weak self] in
                self?.push(l, rgb, prio, s)
                l.end()
            }
        }
        var st: EngineStatus = links.isEmpty ? .off : links.map(\.status).max { $0.rank < $1.rank } ?? .off
        if paused { st = .updating }
        if st != status { Log.write("Status: \(st)") }
        let states = links.map { DisplayState(host: $0.host, status: $0.status, device: $0.device) }
        autoFirmware(s)
        DispatchQueue.main.async {
            self.status = st
            self.preview = image
            if self.session != sess { self.session = sess }
            if self.sessions != all { self.sessions = all }
            if self.usage != use { self.usage = use }
            if self.displays != states { self.displays = states }
            let primary = states.first?.device
            if self.device != primary { self.device = primary }
        }
    }

    private func push(_ l: DisplayLink, _ rgb: [UInt8], _ prio: UInt8, _ s: AppSettings) {
        // Jede Minute ein Vollbild: korrigiert alles, was unterwegs verloren gegangen sein könnte
        if Date().timeIntervalSince(l.lastFull) > 60 { l.client.forceFullFrame(); l.lastFull = Date() }
        do {
            let r: PushResult
            do { r = try l.client.push(rgb: rgb, priority: prio) }
            catch DisplayError.connect(let e) { throw DisplayError.connect(e) }   // nicht erreichbar: nicht gleich nochmal
            catch DisplayError.resolve { throw DisplayError.resolve }
            catch { r = try l.client.push(rgb: rgb, priority: prio) }   // ein Abbruch: sofort neu verbinden und nochmal
            l.failures = 0
            l.status = r == .shown ? .shown : .standby
            if r == .shown {
                let b = s.brightness()
                let key = "\(b)/\(Int(s.dayBrightness))/\(s.nightMode ? Int(s.nightBrightness) : Int(s.dayBrightness))/\(s.nightStart)/\(s.nightEnd)/\(s.sleepAfter)"
                if key != l.lastSettings {
                    l.client.setBrightness(b, day: Int(s.dayBrightness), night: s.nightMode ? Int(s.nightBrightness) : Int(s.dayBrightness),
                                           nightStart: s.nightStart, nightEnd: s.nightEnd, sleepAfter: s.sleepAfter)
                    l.lastSettings = key
                }
                let theme = s.displayTheme, lang = Lang.current
                let tkey = "\(theme.hashValue)/\(lang)"
                if tkey != l.lastTheme { l.client.setTheme(theme, lang: lang); l.lastTheme = tkey }
            } else {
                l.lastSettings = nil; l.lastTheme = nil
            }
        } catch {
            l.status = .error(error.localizedDescription)
            l.lastSettings = nil; l.lastTheme = nil
            // steigende Wartezeit: 1, 2, 4, 8, höchstens 10 s
            l.failures += 1
            l.backoffUntil = Date().addingTimeInterval(min(10, pow(2, Double(l.failures - 1))))
            if l.failures == 1 || l.failures % 10 == 0 { Log.write("Display \(l.host): \(error.localizedDescription) (Versuch \(l.failures))") }
        }
        if Date().timeIntervalSince(l.lastInfo) > 15 {
            l.lastInfo = Date()
            if let info = l.client.info() { l.device = info }
        }
    }

    // MARK: Firmware

    /// Neue Firmware ohne Klick aufspielen – nur in einem ruhigen Moment (2 Minuten keine Sitzung).
    private func autoFirmware(_ s: AppSettings) {
        guard s.autoFirmware, !paused, Date().timeIntervalSince(quietSince) > 120,
              Date().timeIntervalSince(lastAutoFirmwareCheck) > 600 else { return }
        lastAutoFirmwareCheck = Date()
        let versions = links.compactMap { l in l.device.map { (l.host, $0.version) } }
        DispatchQueue.main.async {
            let u = Updater.shared
            let outdated = versions.filter { u.firmwareUpdate(device: $0.1) }.map(\.0)
            guard !outdated.isEmpty else { return }
            Log.write("Automatisches Firmware-Update für \(outdated.count) Display(s)")
            Task { await u.installFirmware(hosts: outdated, automatic: true) }
        }
    }

    /// Firmware auf die angegebenen Displays spielen (Standard: alle), eins nach dem anderen.
    func updateFirmware(data fw: Data, filename: String, hosts: [String]? = nil) {
        updateMessage = tr("Lade Firmware hoch …")
        updateProgress = 0
        queue.async { [weak self] in
            guard let self else { return }
            self.paused = true
            let targets = self.links.filter { hosts?.contains($0.host) ?? true }
            self.updateNext(targets, fw, filename, done: [])
        }
    }

    private func updateNext(_ rest: [DisplayLink], _ fw: Data, _ filename: String, done: [String]) {
        guard let l = rest.first else {
            return finishUpdate(done.isEmpty ? tr("Kein Display erreichbar.") : done.joined(separator: " · "))
        }
        l.queue.sync {}            // laufendes Senden abwarten
        l.client.close()
        let label = links.count > 1 ? "\(l.host): " : ""
        l.client.uploadFirmware(fw, filename: filename, progress: { p in
            DispatchQueue.main.async { self.updateProgress = p }
        }, completion: { result in
            switch result {
            case .failure(let e):
                self.queue.async { self.updateNext(Array(rest.dropFirst()), fw, filename,
                                                   done: done + [label + tr("Fehlgeschlagen: %@", e.localizedDescription)]) }
            case .success:
                DispatchQueue.main.async { self.updateMessage = tr("Display startet neu …"); self.updateProgress = nil }
                self.queue.async {
                    let msg = self.waitForReboot(l)
                    self.updateNext(Array(rest.dropFirst()), fw, filename, done: done + [label + msg])
                }
            }
        })
    }

    private func waitForReboot(_ l: DisplayLink) -> String {
        Thread.sleep(forTimeInterval: 4)
        for _ in 0..<40 {
            if let info = l.client.info(), info.uptime < 60 {
                l.device = info
                return tr("Fertig – Firmware %@ läuft.", info.version)
            }
            Thread.sleep(forTimeInterval: 2)
        }
        return tr("Display meldet sich nicht zurück. Bitte Stromversorgung prüfen.")
    }

    private func finishUpdate(_ msg: String) {
        queue.async {
            self.paused = false
            self.links.forEach { $0.reset() }
        }
        DispatchQueue.main.async {
            self.updateMessage = msg
            self.updateProgress = nil
        }
    }
}
