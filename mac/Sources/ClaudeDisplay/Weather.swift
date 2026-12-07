import Foundation
import Observation

/// Wetter für den Ruhe-Bildschirm – von Open-Meteo (kostenlos, ohne Konto/Schlüssel).
/// Geschickt werden nur die Koordinaten des eingestellten Orts; alle 15 Minuten neu.
@Observable
final class Weather {
    static let shared = Weather()

    struct Now: Equatable {
        var temp: Double
        var code: Int
        var isDay: Bool
        var at: Date
    }

    private(set) var now: Now?
    @ObservationIgnored private let lock = NSLock()
    @ObservationIgnored private var cached: Now?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var fetchedFor = ""

    /// Thread-sicher für den Renderer
    var current: Now? { lock.lock(); defer { lock.unlock() }; return cached }

    func start() {
        guard timer == nil else { return }
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 900, repeats: true) { [weak self] _ in self?.refresh() }
    }

    /// Nach Änderung des Orts sofort neu laden
    func refresh() {
        let s = AppSettings.shared
        guard !s.weatherPlace.isEmpty else { set(nil); return }
        let lat = s.weatherLat, lon = s.weatherLon
        let url = URL(string: "https://api.open-meteo.com/v1/forecast?latitude=\(lat)&longitude=\(lon)&current=temperature_2m,weather_code,is_day&timezone=auto")!
        var req = URLRequest(url: url); req.timeoutInterval = 15
        req.setValue("ClaudeDisplay/\(Updater.appVersion)", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: req) { [weak self] data, _, _ in
            guard let data, let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let c = j["current"] as? [String: Any], let t = c["temperature_2m"] as? Double else { return }
            self?.set(Now(temp: t, code: c["weather_code"] as? Int ?? 0, isDay: (c["is_day"] as? Int ?? 1) == 1, at: Date()))
        }.resume()
    }

    /// Zum Testen: Wetter für Koordinaten direkt laden und übernehmen
    func load(lat: Double, lon: Double) async -> Now? {
        let url = URL(string: "https://api.open-meteo.com/v1/forecast?latitude=\(lat)&longitude=\(lon)&current=temperature_2m,weather_code,is_day&timezone=auto")!
        guard let (data, _) = try? await URLSession.shared.data(from: url),
              let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let c = j["current"] as? [String: Any], let t = c["temperature_2m"] as? Double else { return nil }
        let n = Now(temp: t, code: c["weather_code"] as? Int ?? 0, isDay: (c["is_day"] as? Int ?? 1) == 1, at: Date())
        lock.withLock { cached = n }
        return n
    }

    private func set(_ n: Now?) {
        lock.lock(); cached = n; lock.unlock()
        DispatchQueue.main.async { self.now = n }
    }

    struct Place: Identifiable, Equatable { var name: String; var detail: String; var lat: Double; var lon: Double; var id: String { "\(lat),\(lon)" } }

    /// Ort suchen (Open-Meteo Geocoding)
    static func search(_ query: String) async -> [Place] {
        var c = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        c.queryItems = [.init(name: "name", value: query), .init(name: "count", value: "5"), .init(name: "language", value: Lang.current)]
        guard let url = c.url, let (data, _) = try? await URLSession.shared.data(from: url),
              let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let results = j["results"] as? [[String: Any]] else { return [] }
        return results.compactMap { r in
            guard let n = r["name"] as? String, let la = r["latitude"] as? Double, let lo = r["longitude"] as? Double else { return nil }
            let detail = [r["admin1"] as? String, r["country"] as? String].compactMap { $0 }.joined(separator: ", ")
            return Place(name: n, detail: detail, lat: la, lon: lo)
        }
    }

    /// Wetterart aus dem WMO-Code
    enum Kind { case clear, partly, cloudy, fog, drizzle, rain, snow, showers, thunder }
    static func kind(_ code: Int) -> Kind {
        switch code {
        case 0: return .clear
        case 1, 2: return .partly
        case 3: return .cloudy
        case 45, 48: return .fog
        case 51...57: return .drizzle
        case 61...67: return .rain
        case 71...77, 85, 86: return .snow
        case 80...82: return .showers
        case 95...99: return .thunder
        default: return .cloudy
        }
    }
    static func text(_ k: Kind) -> String {
        switch k {
        case .clear: return tr("Klar")
        case .partly: return tr("Teils bewölkt")
        case .cloudy: return tr("Bewölkt")
        case .fog: return tr("Nebel")
        case .drizzle: return tr("Nieselregen")
        case .rain: return tr("Regen")
        case .snow: return tr("Schnee")
        case .showers: return tr("Schauer")
        case .thunder: return tr("Gewitter")
        }
    }
}
