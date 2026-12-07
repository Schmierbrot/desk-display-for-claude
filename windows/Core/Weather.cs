using System.Text.Json;

namespace ClaudeDisplay.Core;

/// <summary>
/// Wetter für den Ruhe-Bildschirm – von Open-Meteo (kostenlos, ohne Konto/Schlüssel).
/// Geschickt werden nur die Koordinaten des eingestellten Orts; alle 15 Minuten neu.
/// </summary>
public sealed class Weather
{
    public static Weather Shared { get; } = new();
    public sealed record Now(double Temp, int Code, bool IsDay, DateTime At);
    public sealed record Place(string Name, string Detail, double Lat, double Lon);
    public enum Kind { Clear, Partly, Cloudy, Fog, Drizzle, Rain, Snow, Showers, Thunder }

    static readonly HttpClient http = new() { Timeout = TimeSpan.FromSeconds(15) };
    volatile Now? current;
    Timer? timer;
    public Now? Current => current;
    public event Action? Changed;

    public void Start() => timer ??= new Timer(_ => _ = Refresh(), null, TimeSpan.Zero, TimeSpan.FromMinutes(15));

    public async Task Refresh()
    {
        var s = AppSettings.Shared;
        if (string.IsNullOrEmpty(s.WeatherPlace)) { current = null; Changed?.Invoke(); return; }
        try
        {
            var inv = System.Globalization.CultureInfo.InvariantCulture;
            var url = $"https://api.open-meteo.com/v1/forecast?latitude={s.WeatherLat.ToString(inv)}&longitude={s.WeatherLon.ToString(inv)}&current=temperature_2m,weather_code,is_day&timezone=auto";
            using var req = new HttpRequestMessage(HttpMethod.Get, url);
            req.Headers.UserAgent.ParseAdd("ClaudeDisplay/" + Updater.AppVersion);
            using var resp = await http.SendAsync(req);
            var c = JsonDocument.Parse(await resp.Content.ReadAsStringAsync()).RootElement.GetProperty("current");
            current = new Now(c.GetProperty("temperature_2m").GetDouble(), c.GetProperty("weather_code").GetInt32(),
                              c.GetProperty("is_day").GetInt32() == 1, DateTime.UtcNow);
            Changed?.Invoke();
        }
        catch { }
    }

    /// <summary>Ort suchen (Open-Meteo Geocoding).</summary>
    public static async Task<List<Place>> Search(string query)
    {
        try
        {
            var url = $"https://geocoding-api.open-meteo.com/v1/search?name={Uri.EscapeDataString(query)}&count=5&language={Lang.Current}";
            var j = JsonDocument.Parse(await http.GetStringAsync(url)).RootElement;
            if (!j.TryGetProperty("results", out var r)) return [];
            return r.EnumerateArray().Select(x => new Place(x.GetProperty("name").GetString() ?? "",
                string.Join(", ", new[] { "admin1", "country" }.Select(k => x.TryGetProperty(k, out var v) ? v.GetString() : null).Where(v => v != null)),
                x.GetProperty("latitude").GetDouble(), x.GetProperty("longitude").GetDouble())).ToList();
        }
        catch { return []; }
    }

    public static Kind KindOf(int code) => code switch
    {
        0 => Kind.Clear, 1 or 2 => Kind.Partly, 3 => Kind.Cloudy, 45 or 48 => Kind.Fog,
        >= 51 and <= 57 => Kind.Drizzle, >= 61 and <= 67 => Kind.Rain, (>= 71 and <= 77) or 85 or 86 => Kind.Snow,
        >= 80 and <= 82 => Kind.Showers, >= 95 and <= 99 => Kind.Thunder, _ => Kind.Cloudy,
    };

    public static string Text(Kind k) => Lang.Tr(k switch
    {
        Kind.Clear => "Klar", Kind.Partly => "Teils bewölkt", Kind.Cloudy => "Bewölkt", Kind.Fog => "Nebel",
        Kind.Drizzle => "Nieselregen", Kind.Rain => "Regen", Kind.Snow => "Schnee", Kind.Showers => "Schauer", _ => "Gewitter",
    });
}
