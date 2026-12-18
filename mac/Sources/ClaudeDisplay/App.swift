import AppKit
import ServiceManagement
import SwiftUI

@main
struct ClaudeDisplayApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @Bindable private var settings = AppSettings.shared

    var body: some Scene {
        // Menüleisten-Symbol nur im Menüleisten-Modus
        MenuBarExtra(isInserted: $settings.menuBarShown) {
            PanelView()
        } label: {
            Image(nsImage: MenuIcon.image)
        }
        .menuBarExtraStyle(.window)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var napGuard: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--render-test"), i + 1 < args.count {
            RenderTest.run(to: args[i + 1], theme: i + 2 < args.count ? Themes.preset(args[i + 2]).display : nil)
            exit(0)
        }
        if let i = args.firstIndex(of: "--render-scenarios"), i + 1 < args.count {
            RenderTest.scenarios(to: args[i + 1])
            exit(0)
        }
        if let i = args.firstIndex(of: "--render-stale"), i + 1 < args.count {
            // eigenes Layout mit veraltetem Limit-Wert (Stand …) – Arbeit und Ruhe nebeneinander
            let now = Date()
            let use = Usage(five: UsageWindow(pct: 35, reset: now.addingTimeInterval(5900)),
                            week: UsageWindow(pct: 100, reset: now.addingTimeInterval(500_000)), stale: now.addingTimeInterval(-300))
            let views = [Renderer.render(session: Sample.session, usage: use, tick: 2).image, Renderer.render(session: nil, usage: use, tick: 2).image]
            let out = CGContext(data: nil, width: 490, height: 245, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            for (n, v) in views.enumerated() { out.draw(v, in: CGRect(x: 2 + n * 245, y: 2, width: 240, height: 240)) }
            try? NSBitmapImageRep(cgImage: out.makeImage()!).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: args[i + 1]))
            exit(0)
        }
        if let i = args.firstIndex(of: "--weather-icons"), i + 1 < args.count {
            // alle Wettersymbole (Tag und Nacht) als Bild
            let c = Canvas()
            let kinds: [Weather.Kind] = [.clear, .partly, .cloudy, .fog, .drizzle, .rain, .snow, .showers, .thunder]
            for (n, k) in kinds.enumerated() {
                Widgets.weatherIcon(c, CGRect(x: 6 + CGFloat(n % 5) * 46, y: 10 + CGFloat(n / 5) * 110, width: 40, height: 40), k, day: true)
                Widgets.weatherIcon(c, CGRect(x: 6 + CGFloat(n % 5) * 46, y: 60 + CGFloat(n / 5) * 110, width: 40, height: 40), k, day: false)
            }
            try? NSBitmapImageRep(cgImage: c.image).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: args[i + 1]))
            exit(0)
        }
        if let i = args.firstIndex(of: "--weather-test"), i + 2 < args.count {
            // Ort suchen, Wetter laden, Ruhe-Bildschirm „Details“ zeichnen (ändert keine Einstellungen)
            let path = args[i + 1], place = args[i + 2]
            Task {
                guard let p = await Weather.search(place).first else { print("Ort nicht gefunden"); exit(1) }
                guard let n = await Weather.shared.load(lat: p.lat, lon: p.lon) else { print("Wetter nicht geladen"); exit(1) }
                print("Ort:", p.name, p.detail, "| \(n.temp)° Code \(n.code) →", Weather.text(Weather.kind(n.code)))
                await MainActor.run {
                    let use = Usage(five: UsageWindow(pct: 42, reset: Date().addingTimeInterval(5340)),
                                    week: UsageWindow(pct: 67, reset: Date().addingTimeInterval(130_000)), stale: nil)
                    let img = Renderer.render(session: nil, usage: use, tick: 0, layout: LayoutPresets.details).image
                    try? NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
                    print("Tagesbilanz:", DailyStats.shared.snapshot)
                    exit(0)
                }
            }
            return
        }
        if let i = args.firstIndex(of: "--parser-test"), i + 1 < args.count {
            exit(ParserTest.run(dir: args[i + 1]) ? 0 : 1)
        }
        if args.contains("--sessions-test") {
            for x in ClaudeData().sessions() {
                print("Sitzung:", x.name, "| wartet:", x.waiting, "| Modell:", x.model.map(Widgets.modelName) ?? "-",
                      "| Kontext:", x.contextPct.map { "\($0) %" } ?? "-", "| Branch:", x.branch ?? "-",
                      "| tut:", x.activity ?? "-", "| Plan:", x.done, "/", x.plan.count)
            }
            exit(0)
        }
        if args.contains("--refresh-test") {
            switch ClaudeLogin.accessToken(force: true) {
            case .success: print("Login erneuert")
            case .failure(let e): print("Fehler:", e.message)
            }
            exit(0)
        }
        if args.contains("--login-test") {
            // Zustand des Claude-Logins prüfen (ohne Geheimnisse auszugeben)
            print("Login:", ClaudeLogin.health())
            switch ClaudeLogin.accessToken() {
            case .success: print("Zugang: ok")
            case .failure(let e): print("Zugang:", e.message)
            }
            print("abgelaufen:", ClaudeLogin.expired)
            ClaudeConnect.shared.refresh()
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
                let c = ClaudeConnect.shared
                print("Verbindung:", c.state, "| läuft bald ab:", c.expiresSoon.map { ClaudeConnect.relative($0) } ?? "-")
                exit(0)
            }
            return
        }
        if args.contains("--update-test") {
            Task { @MainActor in
                await Updater.shared.check()
                let u = Updater.shared
                print("Repo:", Updater.repo ?? "-", "| App:", Updater.appVersion, "→", u.latest?.appVersion ?? "-",
                      tr("| Firmware im Release:"), u.latest?.firmwareVersion ?? "-", "| App-Update:", u.appUpdate)
                exit(0)
            }
            return
        }
        if args.contains("--cloud-test") {
            // Cloud-Abfrage prüfen; mit „bridge“ auch lokale Sitzungen mit Fernsteuerung
            CloudSessions.shared.includeBridge = args.contains("bridge")
            CloudSessions.shared.tick()
            for s in CloudSessions.shared.running() {
                print("Sitzung:", s.name, "| Laufzeit", s.secs, "s | erledigt", s.done, "/", s.plan.count,
                      "| Schritt:", s.currentStep ?? "-", "| Eingabe:", (s.prompt ?? "-").prefix(40))
            }
            if CloudSessions.shared.running().isEmpty { print("keine laufende Cloud-Sitzung") }
            if let s = ClaudeData().currentSession() { print("Display zeigt:", s.name, "| erledigt", s.done, "/", s.plan.count, "| aktiv:", s.busyCount) }
            exit(0)
        }
        if args.contains("--usage-test") {
            print(String(describing: ClaudeData().usage(live: true)))
            exit(0)
        }
        // Ohne sichtbares Fenster würde macOS die App per App Nap ausbremsen – dann
        // käme der Sekundentakt fürs Display nur noch sporadisch. Ruhezustand bleibt erlaubt.
        napGuard = ProcessInfo.processInfo.beginActivity(
            options: .userInitiatedAllowingIdleSystemSleep,
            reason: tr("Claude Display aktualisiert das Display jede Sekunde"))
        Engine.shared.start()
        CloudSessions.shared.start()
        Weather.shared.start()
        ClaudeConnect.shared.refresh()
        Updater.shared.checkIfDue()
        Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { _ in Updater.shared.checkIfDue(); ClaudeConnect.shared.refresh() }
        if !args.contains("--snapshot-ui") {
            if AppSettings.shared.setupDone {
                AppMode.apply()
                // Von Hand geöffnet (nicht beim Anmelden): immer ein Fenster zeigen –
                // das Menüleisten-Symbol kann hinter der Notch verschwinden.
                if !Self.launchedAtLogin && !AppSettings.shared.windowMode { MainWindow.show() }
                if args.contains("--show-settings") { SettingsWindow.show() }
                if args.contains("--show-layout") { LayoutEditorWindow.show() }
            } else {
                NSApp.setActivationPolicy(.regular)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { SetupWindow.show() }
            }
        }
        if let i = args.firstIndex(of: "--snapshot-ui"), i + 1 < args.count {
            // Oberfläche als Bild speichern (zum Prüfen des Layouts)
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
                var views: [(String, AnyView)] = [("panel", AnyView(PanelView())),
                                                  ("dashboard", AnyView(DashboardView().frame(width: 960, height: 640))),
                                                  ("layout", AnyView(LayoutEditorView(selected: "step").frame(width: 1060, height: 720))),
                                                  ("layout-panel", AnyView(LayoutEditorView(selected: "step").panelContent.padding(20).frame(width: 370).background(NeonBackground()))),
                                                  ("layout-panel-label", AnyView(LayoutEditorView(selected: "clock").panelContent.padding(20).frame(width: 370).background(NeonBackground()))),
                                                  ("layout-idle", AnyView(LayoutEditorView(selected: "bigClock", screen: .idle).frame(width: 1060, height: 720))),
                                                  ("dashboard-right", AnyView(DashboardView().right.padding(28).frame(width: 600).background(NeonBackground())))]
                for page in SettingsPage.allCases {
                    views.append(("page-\(page.rawValue)", AnyView(VStack(alignment: .leading, spacing: 18) { SettingsView.content(page) }
                        .padding(26).frame(width: 600).background(NeonBackground()))))
                }
                for p in SetupModel.Page.allCases {
                    let m = SetupModel(); m.page = p
                    m.devices = [FoundDevice(ip: "192.168.1.50", kind: .ready, detail: tr("Claude Display · Firmware 1.0")),
                                 FoundDevice(ip: "192.168.1.51", kind: .stock, detail: tr("SmallTV-Ultra · Original-Firmware Ultra-V9.0.41"))]
                    m.selected = m.devices[1]
                    views.append(("setup-\(p.rawValue)", AnyView(SetupView(model: m).frame(width: 760, height: 560))))
                }
                for (name, view) in views {
                    let r = ImageRenderer(content: view.environment(\.colorScheme, .dark))
                    r.scale = 2
                    if let img = r.nsImage, let tiff = img.tiffRepresentation,
                       let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                        try? png.write(to: URL(fileURLWithPath: args[i + 1] + "-\(name).png"))
                    }
                }
                exit(0)
            }
        }
    }
}

extension AppDelegate {
    /// Erneut geöffnet (Doppelklick, Dock, Spotlight): Dashboard zeigen – in jedem Modus.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if AppSettings.shared.setupDone { MainWindow.show() } else { SetupWindow.show() }
        return true
    }

    /// Start über "Beim Anmelden öffnen"?
    static var launchedAtLogin: Bool {
        let e = NSAppleEventManager.shared().currentAppleEvent
        return e?.eventID == kAEOpenApplication &&
            e?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

/// Starten beim Anmelden (Anmeldeobjekte in den Systemeinstellungen).
enum LoginItem {
    static var enabled: Bool { SMAppService.mainApp.status == .enabled }
    static func set(_ on: Bool) throws {
        if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
    }
}

/// Symbol für die Menüleiste: kleines Display mit leuchtendem Punkt (Vorlage, passt sich hell/dunkel an).
enum MenuIcon {
    static let image: NSImage = {
        let img = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.setStrokeColor(NSColor.black.cgColor)
            ctx.setFillColor(NSColor.black.cgColor)
            ctx.setLineWidth(1.6)
            ctx.addPath(CGPath(roundedRect: CGRect(x: 2.3, y: 2.3, width: 13.4, height: 13.4), cornerWidth: 3.4, cornerHeight: 3.4, transform: nil))
            ctx.strokePath()
            ctx.setLineWidth(1.8)
            ctx.setLineCap(.round)
            ctx.addArc(center: CGPoint(x: 9, y: 9), radius: 3.6, startAngle: -.pi / 2, endAngle: .pi * 1.05, clockwise: false)
            ctx.strokePath()
            ctx.fillEllipse(in: CGRect(x: 7.9, y: 7.9, width: 2.2, height: 2.2))
            return true
        }
        img.isTemplate = true
        return img
    }()
}

/// `ClaudeDisplay --render-test datei.png` zeichnet Beispielansichten (zum Prüfen ohne Display).
enum RenderTest {
    /// Testbilder: normal · wartet · Limit fast voll · Vorlage „Details“ (zum Prüfen ohne Display)
    static func scenarios(to path: String) {
        let now = Date()
        let plan = [PlanItem(text: "a", status: "completed"), PlanItem(text: "b", status: "completed"),
                    PlanItem(text: tr("Tests schreiben"), status: "in_progress"), PlanItem(text: "d", status: "pending")]
        var base = SessionInfo(name: tr("Mein Projekt"), secs: 312, plan: plan, prompt: nil, busyCount: 2,
                               model: "claude-opus-5-5", contextPct: 63, branch: "feature/display",
                               activity: "Bearbeitet Renderer.swift", index: 1, total: 2)
        let use = Usage(five: UsageWindow(pct: 42, reset: now.addingTimeInterval(5340)),
                        week: UsageWindow(pct: 67, reset: now.addingTimeInterval(130_000)), stale: nil)
        var waiting = base; waiting.waiting = true; waiting.activity = tr("Hat eine Frage an dich"); waiting.total = 1
        let hot = Usage(five: UsageWindow(pct: 93, reset: now.addingTimeInterval(2700)), week: use.week, stale: nil)
        base.index = 1
        let views = [Renderer.render(session: base, usage: use, tick: 2, layout: LayoutPresets.standard).image,
                     Renderer.render(session: waiting, usage: use, tick: 2, layout: LayoutPresets.standard).image,
                     Renderer.render(session: base, usage: hot, tick: 2, layout: LayoutPresets.standard).image,
                     Renderer.render(session: base, usage: use, tick: 2, layout: LayoutPresets.details).image]
        let out = CGContext(data: nil, width: 980, height: 245, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        out.setFillColor(CGColor(gray: 0.2, alpha: 1)); out.fill(CGRect(x: 0, y: 0, width: 980, height: 245))
        for (i, v) in views.enumerated() { out.draw(v, in: CGRect(x: 2 + i * 245, y: 2, width: 240, height: 240)) }
        let rep = NSBitmapImageRep(cgImage: out.makeImage()!)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }

    static func run(to path: String, theme: DisplayTheme? = nil) {
        let now = Date()
        let use = Usage(five: UsageWindow(pct: 32, reset: now.addingTimeInterval(5340)),
                        week: UsageWindow(pct: 62, reset: now.addingTimeInterval(130_000)), stale: nil)
        let sess = SessionInfo(name: tr("Mein Projekt"), secs: 159,
                               plan: [PlanItem(text: "a", status: "completed"),
                                      PlanItem(text: "b", status: "completed"),
                                      PlanItem(text: tr("Mac-App bauen und schön machen"), status: "in_progress"),
                                      PlanItem(text: "d", status: "pending")],
                               prompt: nil, busyCount: 2)
        let views = [Renderer.render(session: sess, usage: use, tick: 3, theme: theme).image,
                     Renderer.render(session: nil, usage: use, tick: 0, theme: theme).image]
        let out = CGContext(data: nil, width: 980, height: 490, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        out.setFillColor(.white); out.fill(CGRect(x: 0, y: 0, width: 980, height: 490))
        out.interpolationQuality = .none
        for (i, img) in views.enumerated() {
            out.draw(img, in: CGRect(x: 5 + i * 490, y: 5, width: 480, height: 480))
        }
        let rep = NSBitmapImageRep(cgImage: out.makeImage()!)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}


/// `ClaudeDisplay --parser-test tests/fixtures` – prüft die Sitzungserkennung an nachgebauten Protokollen
enum ParserTest {
    static func run(dir: String) -> Bool {
        let base = URL(fileURLWithPath: dir)
        guard let data = try? Data(contentsOf: base.appendingPathComponent("expected.json")),
              let expected = try? JSONSerialization.jsonObject(with: data) as? [String: [String: Any]] else {
            print("expected.json fehlt"); return false
        }
        var ok = true
        for (file, exp) in expected.sorted(by: { $0.key < $1.key }) {
            let url = base.appendingPathComponent(file)
            let t: TranscriptState
            if file.hasSuffix(".json") {
                t = TranscriptState(cloud: ())
                let events = (try? JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [[String: Any]]) ?? []
                events.forEach { t.feed($0) }
            } else {
                t = TranscriptState(url: url); t.update()
            }
            let done = t.plan.filter { $0.status == "completed" }.count
            let step = t.plan.first { $0.status == "in_progress" }?.text ?? t.plan.first { $0.status == "pending" }?.text
            let got: [String: Any?] = ["done": done, "total": t.plan.count, "step": step, "waiting": t.awaitingUser,
                                       "model": t.model, "context": t.contextPct, "branch": t.branch, "activity": t.activity, "prompt": t.lastPrompt]
            var errors: [String] = []
            for (k, v) in exp {
                let g = got[k] ?? nil
                let same: Bool
                switch v {
                case is NSNull: same = g == nil
                case let n as NSNumber where CFGetTypeID(n) == CFBooleanGetTypeID(): same = (g as? Bool) == n.boolValue
                case let n as NSNumber: same = (g as? Int) == n.intValue
                case let s as String: same = (g as? String) == s
                default: same = false
                }
                if !same { errors.append("\(k): erwartet \(v), bekommen \(g.map { "\($0)" } ?? "nil")") }
            }
            print(errors.isEmpty ? "PASS \(file)" : "FAIL \(file): " + errors.joined(separator: "; "))
            ok = ok && errors.isEmpty
        }
        print(ok ? "Alle Tests bestanden" : "Tests fehlgeschlagen")
        return ok
    }
}
