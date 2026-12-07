using System.Text.Json;

namespace ClaudeDisplay.Core;

/// <summary>
/// Tagesbilanz: wie viele Sitzungen heute liefen, wie viele Schritte erledigt wurden
/// und wie lange Claude gearbeitet hat. Wird um Mitternacht zurückgesetzt.
/// </summary>
public sealed class DailyStats
{
    public static DailyStats Shared { get; } = new();
    public sealed record Snapshot(int Sessions, int Steps, int Seconds);

    sealed class Store
    {
        public string Day { get; set; } = "";
        public int Seconds { get; set; }
        public List<string> Sessions { get; set; } = [];
        public Dictionary<string, int> Done { get; set; } = [];
    }

    readonly object gate = new();
    Store store;
    DateTime lastSave = DateTime.MinValue, lastTick = DateTime.UtcNow;
    static string FilePath => Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "ClaudeDisplay", "today.json");
    static string Today => DateTime.Now.ToString("yyyy-MM-dd");

    DailyStats()
    {
        try { store = JsonSerializer.Deserialize<Store>(File.ReadAllText(FilePath)) ?? new(); } catch { store = new(); }
    }

    /// <summary>Jede Sekunde mit den aktuellen Sitzungen aufrufen.</summary>
    public void Record(IReadOnlyList<SessionInfo> sessions)
    {
        lock (gate)
        {
            var now = DateTime.UtcNow;
            if (store.Day != Today) store = new Store { Day = Today };
            if (sessions.Any(s => !s.Waiting)) store.Seconds += (int)Math.Clamp(Math.Round((now - lastTick).TotalSeconds), 0, 5);
            lastTick = now;
            foreach (var s in sessions.Where(s => s.Id.Length > 0))
            {
                if (!store.Sessions.Contains(s.Id)) store.Sessions.Add(s.Id);
                store.Done[s.Id] = Math.Max(store.Done.GetValueOrDefault(s.Id), s.Done);
            }
            if (now - lastSave > TimeSpan.FromSeconds(30))
            {
                lastSave = now;
                try { Directory.CreateDirectory(Path.GetDirectoryName(FilePath)!); File.WriteAllText(FilePath, JsonSerializer.Serialize(store)); } catch { }
            }
        }
    }

    public Snapshot Current
    {
        get { lock (gate) return store.Day == Today ? new(store.Sessions.Count, store.Done.Values.Sum(), store.Seconds) : new(0, 0, 0); }
    }
}
