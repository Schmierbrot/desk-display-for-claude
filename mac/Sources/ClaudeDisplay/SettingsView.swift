import SwiftUI
import UniformTypeIdentifiers

enum SettingsPage: String, CaseIterable, Identifiable {
    case display = "Display", claude = "Claude", appearance = "Darstellung", updates = "Updates", general = "Allgemein"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .display: return "display"
        case .claude: return "person.crop.circle"
        case .appearance: return "paintpalette"
        case .updates: return "arrow.triangle.2.circlepath"
        case .general: return "gearshape"
        }
    }
}

/// Welche Seite die Einstellungen zeigen (von außen wählbar, z. B. „Claude“ zum Neu-Anmelden)
@Observable final class SettingsNav {
    static let shared = SettingsNav()
    var page: SettingsPage = .display
}

struct SettingsView: View {
    @Bindable private var nav = SettingsNav.shared
    private var page: SettingsPage { nav.page }
    @Bindable private var settings = AppSettings.shared
    private var updater = Updater.shared

    @ViewBuilder static func content(_ page: SettingsPage) -> some View {
        switch page {
        case .display: DisplayPage()
        case .claude: ClaudePage()
        case .appearance: AppearancePage()
        case .updates: UpdatesPage()
        case .general: GeneralPage()
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text(tr(page.rawValue)).font(DS.font(26, .bold)).padding(.bottom, 2)
                    Self.content(page)
                }
                .padding(.horizontal, 30).padding(.top, 10).padding(.bottom, 30)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.never)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)   // Größe gibt das Fenster vor
        .background(NeonBackground(theme: settings.appTheme))   // reicht hinter die Titelleiste
        .tint(settings.appTheme.accent.color)
        .preferredColorScheme(.dark)
        .appTextScale()
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                AppMark(size: 22)
                Text(tr("Claude Display")).font(DS.font(14, .bold))
            }
            .padding(.horizontal, 12).padding(.top, 14).padding(.bottom, 20)
            ForEach(SettingsPage.allCases) { p in
                Button { nav.page = p } label: {
                    HStack(spacing: 10) {
                        Image(systemName: p.icon).frame(width: 18)
                        Text(tr(p.rawValue)).font(DS.font(13, page == p ? .semibold : .regular))
                        Spacer()
                        if p == .updates && updater.appUpdate {
                            Circle().fill(settings.appTheme.accent2.color).frame(width: 7, height: 7)
                        }
                    }
                    .padding(.horizontal, 12).padding(.vertical, 9)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(page == p ? AnyShapeStyle(settings.appTheme.gradient.opacity(0.35)) : AnyShapeStyle(Color.clear))
                    )
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(.white.opacity(page == p ? 0.18 : 0), lineWidth: 0.8))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Spacer()
            Text(tr("Version %@", "\(Updater.appVersion)")).font(DS.font(11)).foregroundStyle(.secondary).padding(.horizontal, 12).padding(.bottom, 16)
        }
        .padding(10)
        .frame(width: DS.w(210))
        .background(Color.black.opacity(0.25).ignoresSafeArea())
    }
}

/// Zeile: Beschriftung links, Bedienelement rechts
struct Row<Content: View>: View {
    let label: String
    var hint: String? = nil
    @ViewBuilder let content: Content
    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text(label).font(DS.font(13, .medium))
                if let hint { Text(hint).font(DS.font(11)).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 12)
            content
        }
    }
}

struct Card<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(text: title)
            VStack(alignment: .leading, spacing: 14) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
                .glass(16)
        }
    }
}

// MARK: - Display

struct DisplayPage: View {
    @Bindable private var settings = AppSettings.shared
    private var engine = Engine.shared
    @State private var searching = false
    @State private var hostField = ""

    var body: some View {
        HStack(alignment: .center, spacing: 22) {
            DevicePreview(image: engine.preview, size: 170)
            VStack(alignment: .leading, spacing: 10) {
                StatusChip(status: engine.status)
                Text(statusText).font(DS.font(13)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        Card(title: tr("Verbindung")) {
            Row(label: tr("Display ansteuern")) { Toggle("", isOn: $settings.enabled).toggleStyle(.switch).labelsHidden() }
            // Alle Displays – die App schickt allen dasselbe Bild
            ForEach(Array(settings.allHosts.enumerated()), id: \.element) { i, host in
                let st = engine.displays.first { $0.host == host }
                HStack(spacing: 10) {
                    Image(systemName: "display").foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(host).font(DS.font(13, .medium)).textSelection(.enabled)
                        Text(st?.device.map { tr("Firmware %@", $0.version) } ?? (i == 0 ? tr("Hauptdisplay") : tr("Weiteres Display")))
                            .font(DS.font(11)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    StatusChip(status: st?.status ?? .starting)
                    Button { remove(host) } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                        .buttonStyle(.plain).help(tr("Entfernen"))
                }
            }
            Row(label: settings.allHosts.isEmpty ? tr("IP-Adresse") : tr("Weiteres Display")) {
                HStack {
                    TextField("z. B. 192.168.1.50", text: $hostField).textFieldStyle(.roundedBorder).frame(width: 160)
                        .onSubmit(apply)
                    Button(tr("Hinzufügen"), action: apply).buttonStyle(NeonButtonStyle(prominent: false))
                        .disabled(hostField.trimmingCharacters(in: .whitespaces).isEmpty)
                    Button { search() } label: {
                        if searching { ProgressView().controlSize(.small) } else { Text(tr("Suchen")) }
                    }
                    .buttonStyle(NeonButtonStyle(prominent: false))
                }
            }
        }
        Card(title: tr("Helligkeit")) {
            slider(tr("Tagsüber"), $settings.dayBrightness, "sun.max.fill")
            Row(label: tr("Nachts dimmen")) { Toggle("", isOn: $settings.nightMode).toggleStyle(.switch).labelsHidden() }
            if settings.nightMode {
                slider(tr("Nachts"), $settings.nightBrightness, "moon.stars.fill")
                Row(label: tr("Nachtzeit")) {
                    HStack {
                        Picker("", selection: $settings.nightStart) { hours }.labelsHidden().frame(width: 90)
                        Text(tr("bis")).foregroundStyle(.secondary)
                        Picker("", selection: $settings.nightEnd) { hours }.labelsHidden().frame(width: 90)
                    }
                }
            }
            Row(label: tr("Licht aus ohne Rechner"), hint: tr("Läuft so lange kein Rechner, geht das Display aus (ab Firmware 1.2).")) {
                Picker("", selection: $settings.sleepAfter) {
                    Text(tr("Nie")).tag(0)
                    Text("30 min").tag(30)
                    Text("1 Std.").tag(60)
                    Text("2 Std.").tag(120)
                    Text("4 Std.").tag(240)
                }
                .labelsHidden().frame(width: 120)
            }
            Text(tr("Gilt auch, wenn kein Rechner läuft – das Display merkt sich den Plan."))
                .font(DS.font(11)).foregroundStyle(.secondary)
        }
        .onChange(of: settings.nightMode) { Engine.shared.settingsChanged() }
        .onChange(of: settings.nightStart) { Engine.shared.settingsChanged() }
        .onChange(of: settings.nightEnd) { Engine.shared.settingsChanged() }
        .onChange(of: settings.sleepAfter) { Engine.shared.settingsChanged() }
        if let d = engine.device {
            Card(title: tr("Gerät")) {
                info(tr("Firmware"), d.version)
                info(tr("IP-Adresse"), d.ip)
                info(tr("WLAN-Signal"), "\(d.rssi) dBm · \(signalWord(d.rssi))")
                info(tr("Läuft seit"), Renderer.fmtReset(TimeInterval(d.uptime)))
                info(tr("Zeigt gerade"), d.owner == settings.hostId ? tr("diesen Mac") : d.owner == 0 ? tr("eigene Uhr") : tr("einen anderen Rechner"))
            }
        }
    }

    private var hours: some View {
        ForEach(0..<24, id: \.self) { Text(String(format: "%02d:00", $0)).tag($0) }
    }

    private func slider(_ title: String, _ value: Binding<Double>, _ icon: String) -> some View {
        Row(label: title) {
            HStack {
                Image(systemName: icon).foregroundStyle(.secondary)
                Slider(value: value, in: 0...100) { e in if !e { Engine.shared.settingsChanged() } }.frame(width: 220)
                Text("\(Int(value.wrappedValue))%").monospacedDigit().frame(width: 40, alignment: .trailing)
            }
        }
    }

    private func info(_ k: String, _ v: String) -> some View {
        Row(label: k) { Text(v).font(DS.font(13)).foregroundStyle(.secondary).textSelection(.enabled) }
    }

    private var statusText: String {
        switch engine.status {
        case .shown: return tr("Das Display zeigt die Claude-Sitzungen dieses Macs.")
        case .standby: return tr("Ein anderer Rechner mit aktiver Claude-Sitzung hat gerade Vorrang. Danach übernimmt dieser Mac wieder.")
        case .error(let m): return tr("%@. Prüfe, ob das Display Strom hat und im WLAN ist.", "\(m)")
        case .off: return settings.host.isEmpty ? tr("Noch kein Display eingerichtet.") : tr("Pausiert – das Display zeigt seine eigene Uhr.")
        case .updating: return tr("Firmware wird aktualisiert …")
        case .starting: return tr("Verbinde mit %@ …", "\(settings.host)")
        }
    }

    /// Display hinzufügen (das erste wird das Hauptdisplay)
    private func apply() { add(hostField) ; hostField = "" }

    private func add(_ ip: String) {
        let h = ip.trimmingCharacters(in: .whitespaces)
        guard !h.isEmpty, !settings.allHosts.contains(h) else { return }
        if settings.host.isEmpty { settings.host = h } else { settings.extraHosts.append(h) }
        settings.setupDone = true
        Engine.shared.settingsChanged()
    }

    private func remove(_ h: String) {
        if settings.host == h {
            settings.host = settings.extraHosts.first ?? ""
            if !settings.extraHosts.isEmpty { settings.extraHosts.removeFirst() }
        } else {
            settings.extraHosts.removeAll { $0 == h }
        }
        Engine.shared.settingsChanged()
    }

    private func search() {
        searching = true
        Task {
            let found = await Discovery.scan()
            await MainActor.run {
                searching = false
                // alle gefundenen Claude Displays hinzufügen, die noch fehlen
                for d in found where d.kind == .ready { add(d.ip) }
            }
        }
    }

    private func signalWord(_ rssi: Int) -> String {
        rssi > -55 ? tr("sehr gut") : rssi > -67 ? tr("gut") : rssi > -75 ? tr("mäßig") : tr("schwach")
    }
}

// MARK: - Claude

struct ClaudePage: View {
    @Bindable private var settings = AppSettings.shared
    private var claude = ClaudeConnect.shared

    var body: some View {
        Card(title: tr("Konto")) {
            ClaudeConnectView()
        }
        Card(title: tr("Nutzungslimit")) {
            Row(label: tr("Live-Nutzungslimit"), hint: tr("Etwa jede Minute über deinen Claude-Code-Login.")) {
                Toggle("", isOn: $settings.liveUsage).toggleStyle(.switch).labelsHidden()
            }
        }
        Card(title: tr("Sitzungen")) {
            Row(label: tr("Cloud-Sitzungen anzeigen"), hint: tr("Auch Claude Code im Browser oder in der Cloud – über deinen Claude-Code-Login. Sitzungen auf diesem Rechner haben Vorrang.")) {
                Toggle("", isOn: $settings.cloudSessions).toggleStyle(.switch).labelsHidden()
            }
            Row(label: tr("Mehrere Sitzungen abwechselnd zeigen"), hint: tr("Arbeiten mehrere gleichzeitig, wechselt das Display alle 8 Sekunden. Wartet eine auf dich, hat sie Vorrang.")) {
                Toggle("", isOn: $settings.rotateSessions).toggleStyle(.switch).labelsHidden()
            }
        }
        Card(title: tr("Mitteilungen")) {
            Row(label: tr("Wenn Claude auf dich wartet"), hint: tr("Rückfrage, Freigabe oder Ende einer Runde mit einer Frage an dich.")) {
                Toggle("", isOn: $settings.notifyWaiting).toggleStyle(.switch).labelsHidden()
            }
            Row(label: tr("Wenn das Limit 90 % erreicht"), hint: tr("Einmal pro 5-Stunden-Fenster.")) {
                Toggle("", isOn: $settings.notifyLimit).toggleStyle(.switch).labelsHidden()
            }
        }
        .onChange(of: settings.notifyWaiting) { if settings.notifyWaiting { Notifier.shared.requestPermission() } }
        .onChange(of: settings.notifyLimit) { if settings.notifyLimit { Notifier.shared.requestPermission() } }
    }
}

/// Status und Aktionen der Claude-Verbindung (auch im Einrichtungs-Assistenten)
struct ClaudeConnectView: View {
    private var claude = ClaudeConnect.shared
    @State private var code = ""

    var body: some View {
        let t = AppSettings.shared.appTheme
        let good = Color(nsColor: AppSettings.shared.displayTheme.good.ns)
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                ZStack {
                    Circle().fill(t.gradient.opacity(0.25)).frame(width: 46, height: 46)
                    Image(systemName: claude.isConnected ? "checkmark" : "person.fill")
                        .font(DS.sys(size: 19, weight: .semibold))
                        .foregroundStyle(claude.isConnected ? good : .white)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(DS.font(15, .semibold))
                    Text(subtitle).font(DS.font(12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                action
            }
            if case .loggingIn = claude.state {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(tr("Melde dich im Browser bei Claude an …")).font(DS.font(12.5))
                        Spacer()
                        if claude.loginURL != nil {
                            Button(tr("Seite erneut öffnen")) { claude.openLoginPage() }.buttonStyle(NeonButtonStyle(prominent: false))
                        }
                    }
                    if claude.needsCode {
                        HStack {
                            TextField(tr("Code aus dem Browser einfügen"), text: $code).textFieldStyle(.roundedBorder)
                            Button(tr("Bestätigen")) { claude.submitCode(code); code = "" }.buttonStyle(NeonButtonStyle())
                        }
                    }
                }
            }
            if case .installing = claude.state, !claude.log.isEmpty {
                Text(claude.log.split(separator: "\n").suffix(5).joined(separator: "\n"))
                    .font(DS.sys(size: 10.5, design: .monospaced)).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10).background(RoundedRectangle(cornerRadius: 8).fill(.black.opacity(0.3)))
            }
        }
    }

    private var title: String {
        switch claude.state {
        case .checking: return tr("Prüfe Claude …")
        case .notInstalled: return tr("Claude Code fehlt")
        case .installing: return tr("Claude Code wird installiert …")
        case .loggedOut: return tr("Nicht angemeldet")
        case .loggingIn: return tr("Anmeldung läuft")
        case .connected(let plan): return plan.map { tr("Verbunden · %@", "\($0)") } ?? tr("Verbunden")
        case .expired: return tr("Login abgelaufen")
        case .failed(let m): return m
        }
    }

    private var subtitle: String {
        switch claude.state {
        case .notInstalled: return tr("Die App liest Sitzungen und Limit über die offizielle Claude-Code-App. Sie wird mit einem Klick installiert.")
        case .loggedOut: return tr("Melde dich mit deinem eigenen Claude-Konto an (Pro oder Max).")
        case .connected:
            if let d = claude.expiresSoon { return tr("Der Login läuft %@ ab – melde dich neu an, damit das Limit weiter angezeigt wird.", ClaudeConnect.relative(d)) }
            return tr("Sitzungen und Nutzungslimit kommen aus deinem Claude-Code-Login.")
        case .expired: return tr("Claude verlangt etwa alle 30 Tage eine neue Anmeldung. Bis dahin fehlt das Nutzungslimit.")
        case .installing: return tr("Offizieller Installer von claude.ai")
        default: return tr("Claude Code")
        }
    }

    @ViewBuilder private var action: some View {
        switch claude.state {
        case .notInstalled, .failed: Button(tr("Claude Code installieren")) { claude.install() }.buttonStyle(NeonButtonStyle())
        case .loggedOut: Button(tr("Mit Claude anmelden")) { claude.login() }.buttonStyle(NeonButtonStyle())
        case .loggingIn: Button(tr("Abbrechen")) { claude.cancel() }.buttonStyle(NeonButtonStyle(prominent: false))
        case .connected:
            if claude.expiresSoon != nil { Button(tr("Neu anmelden")) { claude.login() }.buttonStyle(NeonButtonStyle()) }
            Button(tr("Abmelden")) { claude.logout() }.buttonStyle(NeonButtonStyle(prominent: false))
        case .expired: Button(tr("Neu anmelden")) { claude.login() }.buttonStyle(NeonButtonStyle())
        default: ProgressView().controlSize(.small)
        }
    }
}

// MARK: - Darstellung

/// Beispieldaten für die Vorschau der Vorlagen
enum Sample {
    static let session = SessionInfo(name: tr("Mein Projekt"), secs: 754,
                                     plan: [PlanItem(text: "a", status: "completed"), PlanItem(text: "b", status: "completed"),
                                            PlanItem(text: tr("Tests schreiben"), status: "in_progress"), PlanItem(text: "d", status: "pending")],
                                     prompt: nil, busyCount: 1)
    static let usage = Usage(five: UsageWindow(pct: 42, reset: Date().addingTimeInterval(7200)),
                             week: UsageWindow(pct: 67, reset: Date().addingTimeInterval(170_000)), stale: nil)
    static func preview(_ t: DisplayTheme, active: Bool = true) -> CGImage {
        Renderer.render(session: active ? session : nil, usage: usage, tick: 3, theme: t).image
    }
}

struct AppearancePage: View {
    @Bindable private var settings = AppSettings.shared
    @State private var previews: [String: CGImage] = [:]

    var body: some View {
        Card(title: tr("Display – Vorlage")) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 14)], spacing: 14) {
                ForEach(Themes.presets) { p in
                    themeTile(id: p.id, name: p.name, image: previews[p.id])
                }
                themeTile(id: "custom", name: tr("Eigene"), image: previews["custom"])
            }
        }
        if settings.displayThemeId == "custom" { displayEditor }

        Card(title: tr("Display – Layout")) {
            HStack(spacing: 14) {
                ForEach(LayoutPresets.all) { p in layoutTile(p) }
                if !LayoutPresets.all.contains(where: { $0.layout == settings.displayLayout }) {
                    layoutTile(LayoutPreset(id: "custom", name: tr("Eigenes"), layout: settings.displayLayout))
                }
            }
            HStack(spacing: 12) {
                Button { LayoutEditorWindow.show() } label: { Label(tr("Layout-Editor öffnen"), systemImage: "rectangle.3.group") }
                    .buttonStyle(NeonButtonStyle())
                Text(tr("Elemente frei verschieben, skalieren, ausblenden und eigene Texte hinzufügen."))
                    .font(DS.font(11.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }

        WeatherCard()

        Card(title: tr("App – Farben")) {
            HStack(spacing: 12) {
                ForEach(Themes.presets) { p in appChip(id: p.id, name: p.name, theme: p.app) }
                appChip(id: "custom", name: tr("Eigene"), theme: settings.appCustom)
            }
            if settings.appThemeId == "custom" {
                Divider().opacity(0.3)
                colorRow(tr("Akzent"), $settings.appCustom.accent)
                colorRow(tr("Akzent 2 (Verlauf)"), $settings.appCustom.accent2)
                colorRow(tr("Hintergrund"), $settings.appCustom.background)
                colorRow(tr("Karten"), $settings.appCustom.surface)
                Menu(tr("Aus Vorlage übernehmen")) {
                    ForEach(Themes.presets) { p in Button(p.name) { settings.appCustom = p.app } }
                }
                .frame(width: 200)
            }
        }
        .onAppear(perform: renderPreviews)
        .onChange(of: settings.displayCustom) { renderPreviews() }
    }

    private var displayEditor: some View {
        Card(title: tr("Eigenes Display-Design")) {
            Row(label: tr("Titel oben"), hint: tr("Text neben dem Logo")) {
                TextField(tr("Titel"), text: $settings.displayCustom.title).textFieldStyle(.roundedBorder).frame(width: 200)
            }
            Row(label: tr("Logo")) {
                Picker("", selection: $settings.displayCustom.logo) {
                    ForEach(LogoStyle.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden().frame(width: 300)
            }
            Divider().opacity(0.3)
            colorRow(tr("Akzent"), $settings.displayCustom.accent)
            colorRow(tr("Akzent 2 (Verlauf)"), $settings.displayCustom.accent2)
            colorRow(tr("Text"), $settings.displayCustom.text)
            colorRow(tr("Text gedämpft"), $settings.displayCustom.muted)
            colorRow(tr("Text schwach"), $settings.displayCustom.dim)
            colorRow(tr("Rahmen"), $settings.displayCustom.edge)
            colorRow(tr("Balken-Hintergrund"), $settings.displayCustom.track)
            colorRow(tr("Gut (unter 60 %)"), $settings.displayCustom.good)
            colorRow(tr("Achtung (60–85 %)"), $settings.displayCustom.warn)
            colorRow(tr("Kritisch (über 85 %)"), $settings.displayCustom.bad)
            Menu(tr("Aus Vorlage übernehmen")) {
                ForEach(Themes.presets) { p in Button(p.name) { settings.displayCustom = p.display } }
            }
            .frame(width: 200)
            Text(tr("Tipp: Dunkle Grautöne zeigt das Display heller als hier – Rahmen und Balken-Hintergrund lieber dunkel wählen."))
                .font(DS.font(11)).foregroundStyle(.secondary)
        }
    }

    private func layoutTile(_ p: LayoutPreset) -> some View {
        let selected = settings.displayLayout == p.layout
        return Button {
            if p.id == "custom" { LayoutEditorWindow.show() } else { settings.displayLayout = p.layout }
        } label: {
            VStack(spacing: 8) {
                Image(decorative: Renderer.render(session: Sample.session, usage: Sample.usage, tick: 3, layout: p.layout).image, scale: 1)
                    .resizable().interpolation(.high)
                    .frame(width: 112, height: 112)
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(selected ? AnyShapeStyle(settings.appTheme.gradient) : AnyShapeStyle(Color.white.opacity(0.1)),
                                      lineWidth: selected ? 2.5 : 1))
                Text(p.name).font(DS.font(12, selected ? .bold : .medium))
            }
        }
        .buttonStyle(.plain)
    }

    private func colorRow(_ label: String, _ c: Binding<RGB>) -> some View {
        Row(label: label) {
            HStack(spacing: 8) {
                Text("#" + c.wrappedValue.hex).font(DS.sys(size: 11, design: .monospaced)).foregroundStyle(.secondary)
                ColorPicker("", selection: RGB.binding(c), supportsOpacity: false).labelsHidden()
            }
        }
    }

    private func themeTile(id: String, name: String, image: CGImage?) -> some View {
        let selected = settings.displayThemeId == id
        return Button {
            if id == "custom" && settings.displayThemeId != "custom" {
                settings.displayCustom = settings.displayTheme      // aktuelles Design als Startpunkt
            }
            settings.displayThemeId = id
            Engine.shared.settingsChanged()
        } label: {
            VStack(spacing: 8) {
                Group {
                    if let image { Image(decorative: image, scale: 1).resizable().interpolation(.high) } else { Color.black }
                }
                .frame(width: 130, height: 130)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(selected ? AnyShapeStyle(settings.appTheme.gradient) : AnyShapeStyle(Color.white.opacity(0.1)),
                                  lineWidth: selected ? 2.5 : 1))
                .shadow(color: selected ? settings.appTheme.accent.color.opacity(0.5) : .clear, radius: 10)
                Text(name).font(DS.font(12, selected ? .bold : .medium))
            }
        }
        .buttonStyle(.plain)
    }

    private func appChip(id: String, name: String, theme: AppTheme) -> some View {
        let selected = settings.appThemeId == id
        return Button {
            if id == "custom" && settings.appThemeId != "custom" { settings.appCustom = settings.appTheme }
            settings.appThemeId = id
        } label: {
            VStack(spacing: 6) {
                Circle().fill(LinearGradient(colors: [theme.accent.color, theme.accent2.color], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 34, height: 34)
                    .overlay(Circle().strokeBorder(.white.opacity(selected ? 0.9 : 0.15), lineWidth: selected ? 2.5 : 1))
                    .shadow(color: theme.accent.color.opacity(selected ? 0.7 : 0), radius: 8)
                Text(name).font(DS.font(11, selected ? .bold : .regular))
            }
        }
        .buttonStyle(.plain)
    }

    private func renderPreviews() {
        var p: [String: CGImage] = [:]
        for t in Themes.presets { p[t.id] = Sample.preview(t.display) }
        p["custom"] = Sample.preview(settings.displayCustom)
        previews = p
    }
}

// MARK: - Updates

struct UpdatesPage: View {
    @Bindable private var settings = AppSettings.shared
    private var updater = Updater.shared
    private var engine = Engine.shared
    @State private var showFirmwareFile = false

    var body: some View {
        Card(title: tr("App")) {
            Row(label: tr("Installiert"), hint: updater.latest.map { tr("Neueste: %@", "\($0.appVersion)") }) {
                Text(Updater.appVersion).font(DS.font(13, .semibold))
            }
            HStack {
                if updater.appUpdate {
                    Button(tr("Auf %@ aktualisieren", "\(updater.latest!.appVersion)")) { Task { await updater.installApp() } }
                        .buttonStyle(NeonButtonStyle())
                }
                Button { Task { await updater.check() } } label: {
                    if updater.checking { ProgressView().controlSize(.small) } else { Text(tr("Nach Updates suchen")) }
                }
                .buttonStyle(NeonButtonStyle(prominent: !updater.appUpdate))
                if let page = updater.latest?.page {
                    Button(tr("Auf GitHub ansehen")) { NSWorkspace.shared.open(page) }.buttonStyle(NeonButtonStyle(prominent: false))
                }
            }
            if let m = updater.message { Text(m).font(DS.font(12)).foregroundStyle(.secondary) }
            Row(label: tr("Automatisch prüfen"), hint: tr("Einmal täglich auf GitHub")) {
                Toggle("", isOn: $settings.autoUpdate).toggleStyle(.switch).labelsHidden()
            }
        }
        Card(title: tr("Display-Firmware")) {
            Row(label: tr("Auf dem Display")) { Text(engine.device?.version ?? tr("unbekannt")).foregroundStyle(.secondary) }
            Row(label: tr("Neueste")) { Text(updater.latest?.firmwareVersion ?? Updater.bundledFirmware).foregroundStyle(.secondary) }
            Row(label: tr("Automatisch aktualisieren"), hint: tr("Neue Firmware ohne Klick aufspielen – nur wenn gerade keine Sitzung läuft.")) {
                Toggle("", isOn: $settings.autoFirmware).toggleStyle(.switch).labelsHidden()
            }
            HStack {
                if updater.firmwareUpdate(device: engine.device?.version) {
                    Button(tr("Firmware %@ aufspielen", "\(updater.latest!.firmwareVersion!)")) { Task { await updater.installFirmware() } }
                        .buttonStyle(NeonButtonStyle())
                } else if let url = FirmwarePage.bundled, engine.device != nil {
                    Button(tr("Mitgelieferte Firmware %@ aufspielen", "\(Updater.bundledFirmware)")) {
                        if let data = try? Data(contentsOf: url) { Engine.shared.updateFirmware(data: data, filename: "firmware.bin.gz") }
                    }
                    .buttonStyle(NeonButtonStyle(prominent: false))
                }
                Button(tr("Datei wählen …"), action: FirmwarePage.pickFile).buttonStyle(NeonButtonStyle(prominent: false))
            }
            .disabled(engine.status == .updating)
            if let p = engine.updateProgress {
                GradientBar(value: p, colors: [settings.appTheme.accent.color, settings.appTheme.accent2.color])
            }
            if let m = engine.updateMessage {
                HStack(spacing: 8) {
                    if engine.status == .updating { ProgressView().controlSize(.small) }
                    Text(m).foregroundStyle(.secondary)
                }
            }
            Text(tr("Das Update läuft über WLAN und dauert etwa 20 Sekunden. Das Display startet danach neu."))
                .font(DS.font(11)).foregroundStyle(.secondary)
        }
    }
}

enum FirmwarePage {
    static var bundled: URL? { Bundle.main.url(forResource: "firmware", withExtension: "bin.gz") }

    static func pickFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "bin") ?? .data, UTType(filenameExtension: "gz") ?? .data]
        panel.allowsMultipleSelection = false
        panel.message = tr("Firmware-Datei (.bin oder .bin.gz) für das Claude Display wählen")
        guard panel.runModal() == .OK, let url = panel.url, let data = try? Data(contentsOf: url) else { return }
        Engine.shared.updateFirmware(data: data, filename: url.lastPathComponent)
    }
}

// MARK: - Allgemein

struct GeneralPage: View {
    @Bindable private var settings = AppSettings.shared
    @State private var login = LoginItem.enabled
    @State private var loginError: String?

    var body: some View {
        Card(title: tr("Darstellung der App")) {
            HStack(spacing: 12) {
                ModeCard(mode: "menubar", selected: settings.appMode == "menubar") { setMode("menubar") }
                ModeCard(mode: "window", selected: settings.appMode == "window") { setMode("window") }
            }
        }
        Card(title: tr("Schriftgröße")) {
            Picker("", selection: $settings.textScale) {
                Text(tr("Klein")).tag(0.9)
                Text(tr("Normal")).tag(1.0)
                Text(tr("Groß")).tag(1.15)
                Text(tr("Sehr groß")).tag(1.3)
            }
            .pickerStyle(.segmented).labelsHidden()
            Text(tr("Gilt für alle Fenster der App. Die Schrift auf dem Display stellst du im Layout-Editor ein."))
                .font(DS.font(11)).foregroundStyle(.secondary)
        }
        Card(title: tr("Sprache")) {
            Picker("", selection: $settings.language) {
                Text(tr("Wie das System")).tag("auto")
                Text(tr("Deutsch")).tag("de")
                Text(tr("English")).tag("en")
            }
            .pickerStyle(.segmented).labelsHidden()
            .onChange(of: settings.language) { Engine.shared.settingsChanged() }
            Text(tr("Gilt für die App und das Display.")).font(DS.font(11)).foregroundStyle(.secondary)
        }
        Card(title: tr("Start")) {
            Row(label: tr("Beim Anmelden starten")) {
                Toggle("", isOn: $login).toggleStyle(.switch).labelsHidden()
                    .onChange(of: login) { _, on in
                        do { try LoginItem.set(on) } catch {
                            loginError = error.localizedDescription
                            login = LoginItem.enabled
                        }
                    }
            }
            if let loginError { Text(loginError).foregroundStyle(.red).font(DS.font(11)) }
        }
        Card(title: tr("Über")) {
            Row(label: tr("Version")) { Text(Updater.appVersion).foregroundStyle(.secondary) }
            Row(label: tr("Rechner-Kennung")) { Text(String(format: "%08X", settings.hostId)).foregroundStyle(.secondary).textSelection(.enabled) }
            HStack {
                Button(tr("Einrichtungs-Assistent starten")) { SetupWindow.show() }.buttonStyle(NeonButtonStyle(prominent: false))
                if let repo = Updater.repo, let url = URL(string: "https://github.com/\(repo)") {
                    Button(tr("Projekt auf GitHub")) { NSWorkspace.shared.open(url) }.buttonStyle(NeonButtonStyle(prominent: false))
                }
            }
        }
    }

    private func setMode(_ m: String) {
        settings.appMode = m
        AppMode.apply()
    }
}

/// Auswahlkarte: Menüleiste oder App-Fenster
struct ModeCard: View {
    let mode: String
    let selected: Bool
    let action: () -> Void

    var body: some View {
        let t = AppSettings.shared.appTheme
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: mode == "window" ? "macwindow" : "menubar.rectangle")
                    .font(DS.sys(size: 28, weight: .light)).foregroundStyle(t.gradient)
                Text(mode == "window" ? tr("App-Fenster") : tr("Menüleiste")).font(DS.font(14, .semibold))
                Text(mode == "window" ? tr("Großes Dashboard mit Dock-Symbol – wie eine normale App.")
                                      : tr("Unauffällig oben in der Menüleiste, ein Klick öffnet das Panel."))
                    .font(DS.font(11.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .glass(16, highlight: selected ? t.accent.color : nil)
            .overlay(alignment: .topTrailing) {
                if selected {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(t.accent.color).padding(12)
                }
            }
        }
        .buttonStyle(.plain)
    }
}


/// Ort fürs Wetter auf dem Ruhe-Bildschirm
struct WeatherCard: View {
    @Bindable private var settings = AppSettings.shared
    private var weather = Weather.shared
    @State private var query = ""
    @State private var results: [Weather.Place] = []
    @State private var searching = false

    var body: some View {
        Card(title: tr("Wetter")) {
            if settings.weatherPlace.isEmpty {
                Text(tr("Zeigt das Wetter auf dem Ruhe-Bildschirm. Daten von Open-Meteo – geschickt werden nur die Koordinaten deines Orts."))
                    .font(DS.font(12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } else {
                Row(label: settings.weatherPlace, hint: weather.now.map { "\(Int($0.temp.rounded()))° · \(Weather.text(Weather.kind($0.code)))" } ?? tr("Wird geladen …")) {
                    Button(tr("Entfernen")) { settings.weatherPlace = ""; Weather.shared.refresh() }.buttonStyle(NeonButtonStyle(prominent: false))
                }
            }
            HStack {
                TextField(tr("Ort, z. B. Berlin"), text: $query).textFieldStyle(.roundedBorder).onSubmit(search)
                Button { search() } label: {
                    if searching { ProgressView().controlSize(.small) } else { Text(tr("Suchen")) }
                }
                .buttonStyle(NeonButtonStyle(prominent: false)).disabled(query.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            ForEach(results) { p in
                Button { choose(p) } label: {
                    HStack {
                        Image(systemName: "mappin.circle").foregroundStyle(.secondary)
                        Text(p.name).font(DS.font(13, .medium))
                        Text(p.detail).font(DS.font(11)).foregroundStyle(.secondary)
                        Spacer()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func search() {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return }
        searching = true
        Task {
            let r = await Weather.search(q)
            await MainActor.run { results = r; searching = false }
        }
    }

    private func choose(_ p: Weather.Place) {
        settings.weatherLat = p.lat; settings.weatherLon = p.lon
        settings.weatherPlace = p.name
        results = []; query = ""
        Weather.shared.refresh()
        // Wetter auf dem Ruhe-Bildschirm einblenden – anstelle von „Alles ruhig“, falls noch aus
        var l = settings.displayLayout
        if let wi = l.idle.firstIndex(where: { $0.kind == .weather }), !l.idle[wi].visible {
            if let ci = l.idle.firstIndex(where: { $0.kind == .calm && $0.visible }) {
                let c = l.idle[ci]
                l.idle[wi].x = 10; l.idle[wi].y = c.y; l.idle[wi].w = 220; l.idle[wi].h = c.h
                l.idle[ci].visible = false
            }
            l.idle[wi].visible = true
            settings.displayLayout = l
        }
    }
}
