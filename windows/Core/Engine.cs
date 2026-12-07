namespace ClaudeDisplay.Core;

public enum EngineStatus { Off, Error, Starting, Standby, Updating, Shown }

/// <summary>Status eines Displays.</summary>
public sealed record DisplayState(string Host, EngineStatus Status, string? Error, DeviceInfo? Device);

/// <summary>Momentaufnahme für die Oberfläche.</summary>
public sealed record EngineState(EngineStatus Status, string? Error, byte[] PreviewBgra, SessionInfo? Session, Usage? Usage, DeviceInfo? Device)
{
    public IReadOnlyList<DisplayState> Displays { get; init; } = [];
    public IReadOnlyList<SessionInfo> Sessions { get; init; } = [];
    public string Title => TitleOf(Status);
    public static string TitleOf(EngineStatus s) => s switch
    {
        EngineStatus.Starting => Lang.Tr("Verbinde …"),
        EngineStatus.Off => Lang.Tr("Pausiert"),
        EngineStatus.Shown => Lang.Tr("Verbunden"),
        EngineStatus.Standby => Lang.Tr("Anderer Rechner"),
        EngineStatus.Updating => Lang.Tr("Firmware-Update"),
        _ => Lang.Tr("Offline"),
    };
}

/// <summary>Ein Display und alles, was die App über die Verbindung zu ihm weiß.</summary>
sealed class DisplayLink(string host, uint hostId)
{
    public readonly DisplayClient Client = new(host, hostId);
    public string Host => Client.Host;
    public string? LastSettings, LastTheme, Error;
    public DateTime LastInfo = DateTime.MinValue, BackoffUntil = DateTime.MinValue, LastFull = DateTime.MinValue;
    public int Failures;
    public EngineStatus Status = EngineStatus.Starting;
    public DeviceInfo? Device;
    /// <summary>1 = sendet gerade (eigene Aufgabe je Display: ein hängendes hält die anderen nicht auf).</summary>
    public int Busy;
    public void Reset() { LastSettings = null; LastTheme = null; LastInfo = DateTime.MinValue; BackoffUntil = DateTime.MinValue; Failures = 0; }
}

/// <summary>Herzstück: liest jede Sekunde die Claude-Daten, zeichnet und schickt an alle Displays.</summary>
public sealed class Engine
{
    public static Engine Shared { get; } = new();
    public event Action<EngineState>? Changed;
    public EngineState? State { get; private set; }

    readonly ClaudeData data = new();
    readonly object gate = new();
    List<DisplayLink> links = [];
    Timer? timer;
    int tick, busy;
    volatile bool paused;
    DateTime quietSince = DateTime.UtcNow, lastAutoFirmware = DateTime.MinValue;

    public void Start() => timer ??= new Timer(_ => Step(), null, 0, 1000);

    /// <summary>Nach Änderungen an Helligkeit/Adresse/Theme sofort neu anwenden.</summary>
    public void SettingsChanged() { lock (gate) foreach (var l in links) l.Reset(); }

    void Step()
    {
        if (Interlocked.Exchange(ref busy, 1) == 1) return;     // letzter Durchlauf läuft noch
        try { lock (gate) StepLocked(); }
        finally { Interlocked.Exchange(ref busy, 0); }
    }

    void SyncLinks(List<string> hosts, uint hostId)
    {
        if (links.Select(l => l.Host).SequenceEqual(hosts)) return;
        var next = hosts.Select(h => links.FirstOrDefault(l => l.Host == h) ?? new DisplayLink(h, hostId)).ToList();
        foreach (var l in links.Where(l => !hosts.Contains(l.Host))) l.Client.Close();
        links = next;
    }

    void StepLocked()
    {
        var s = AppSettings.Shared;
        SyncLinks(s.AllHosts, s.HostId);
        // Mehrere Sitzungen: wer auf dich wartet, kommt zuerst; sonst alle 8 s die nächste
        var all = data.Sessions();
        var group = all.Any(x => x.Waiting) ? all.Where(x => x.Waiting).ToList() : all;
        SessionInfo? sess = null;
        if (group.Count > 0)
        {
            int idx = s.RotateSessions ? (tick / 8) % group.Count : 0;
            sess = group[idx] with { Index = idx + 1, Total = group.Count };
        }
        var use = data.GetUsage(s.LiveUsage, s.Enabled && links.Count > 0 && State?.Status != EngineStatus.Standby);
        DailyStats.Shared.Record(all);
        Notifier.Shared.Check(all, use);
        tick++;
        using var canvas = Renderer.Render(sess, use, tick);
        var rgb = canvas.Rgb();
        byte prio = (byte)(sess != null ? 2 : 1);
        if (sess != null) quietSince = DateTime.UtcNow;

        // Jedes Display in seiner eigenen Aufgabe – ein ausgeschaltetes bremst die anderen nicht aus.
        // Ist ein Display noch mit dem letzten Bild beschäftigt, wird es diesmal übersprungen.
        foreach (var l in links)
        {
            if (paused) { l.Status = EngineStatus.Updating; continue; }
            if (!s.Enabled) { l.Client.Close(); l.Status = EngineStatus.Off; continue; }
            if (DateTime.UtcNow < l.BackoffUntil || Interlocked.Exchange(ref l.Busy, 1) == 1) continue;
            Task.Run(() => { try { Push(l, rgb, prio, s); } finally { Interlocked.Exchange(ref l.Busy, 0); } });
        }
        var best = links.OrderByDescending(l => (int)l.Status).FirstOrDefault();
        var st = paused ? EngineStatus.Updating : best?.Status ?? EngineStatus.Off;
        AutoFirmware(s);

        // Vorschau als BGRA für Avalonia
        var src = canvas.Bitmap.GetPixelSpan();
        var bgra = new byte[src.Length];
        for (int i = 0; i < src.Length; i += 4) { bgra[i] = src[i + 2]; bgra[i + 1] = src[i + 1]; bgra[i + 2] = src[i]; bgra[i + 3] = 255; }
        if (State?.Status != st) Log.Write($"Status: {st} {best?.Error}");
        State = new EngineState(st, best?.Error, bgra, sess, use, links.FirstOrDefault()?.Device)
        {
            Displays = links.Select(l => new DisplayState(l.Host, l.Status, l.Error, l.Device)).ToList(),
            Sessions = all,
        };
        Changed?.Invoke(State);
    }

    static void Push(DisplayLink l, byte[] rgb, byte prio, AppSettings s)
    {
        // Jede Minute ein Vollbild: korrigiert alles, was unterwegs verloren gegangen sein könnte
        if (DateTime.UtcNow - l.LastFull > TimeSpan.FromSeconds(60)) { l.Client.ForceFullFrame(); l.LastFull = DateTime.UtcNow; }
        try
        {
            PushResult r;
            try { r = l.Client.Push(rgb, prio); }
            catch (UnreachableException) { throw; }   // nicht erreichbar: nicht gleich nochmal
            catch { r = l.Client.Push(rgb, prio); }   // ein Abbruch: sofort neu verbinden und nochmal
            l.Failures = 0; l.Error = null;
            l.Status = r == PushResult.Shown ? EngineStatus.Shown : EngineStatus.Standby;
            if (r == PushResult.Shown)
            {
                int b = s.Brightness(), night = (int)(s.NightMode ? s.NightBrightness : s.DayBrightness);
                var key = $"{b}/{(int)s.DayBrightness}/{night}/{s.NightStart}/{s.NightEnd}/{s.SleepAfter}";
                if (key != l.LastSettings) { l.Client.SetBrightness(b, (int)s.DayBrightness, night, s.NightStart, s.NightEnd, s.SleepAfter); l.LastSettings = key; }
                var theme = s.DisplayTheme;
                var tkey = theme.GetHashCode() + "/" + Lang.Current;
                if (tkey != l.LastTheme) { l.Client.SetTheme(theme, Lang.Current); l.LastTheme = tkey; }
            }
            else { l.LastSettings = null; l.LastTheme = null; }
        }
        catch (Exception e)
        {
            l.Status = EngineStatus.Error; l.Error = e.Message;
            l.LastSettings = null; l.LastTheme = null;
            // steigende Wartezeit: 1, 2, 4, 8, höchstens 10 s
            l.Failures++;
            l.BackoffUntil = DateTime.UtcNow.AddSeconds(Math.Min(10, Math.Pow(2, l.Failures - 1)));
            if (l.Failures == 1 || l.Failures % 10 == 0) Log.Write($"Display {l.Host}: {e.Message} (Versuch {l.Failures})");
        }
        if (DateTime.UtcNow - l.LastInfo > TimeSpan.FromSeconds(15))
        {
            l.LastInfo = DateTime.UtcNow;
            if (l.Client.Info() is { } info) l.Device = info;
        }
    }

    // ---- Firmware ------------------------------------------------------------

    /// <summary>Neue Firmware ohne Klick aufspielen – nur in einem ruhigen Moment (2 Minuten keine Sitzung).</summary>
    void AutoFirmware(AppSettings s)
    {
        if (!s.AutoFirmware || paused || DateTime.UtcNow - quietSince < TimeSpan.FromMinutes(2)
            || DateTime.UtcNow - lastAutoFirmware < TimeSpan.FromMinutes(10)) return;
        lastAutoFirmware = DateTime.UtcNow;
        var outdated = links.Where(l => l.Device is { } d && Updater.Shared.FirmwareUpdate(d.Version)).Select(l => l.Host).ToList();
        if (outdated.Count == 0) return;
        Log.Write($"Automatisches Firmware-Update für {outdated.Count} Display(s)");
        _ = Updater.Shared.InstallFirmware(outdated);
    }

    /// <summary>Firmware auf die angegebenen Displays spielen (Standard: alle), eins nach dem anderen.</summary>
    public async Task<string> UpdateFirmwareAsync(byte[] fw, string filename, IReadOnlyList<string>? hosts = null)
    {
        paused = true;
        List<DisplayLink> targets;
        lock (gate) { targets = links.Where(l => hosts == null || hosts.Contains(l.Host)).ToList(); foreach (var l in targets) l.Client.Close(); }
        var results = new List<string>();
        try
        {
            foreach (var l in targets)
            {
                var label = links.Count > 1 ? l.Host + ": " : "";
                try
                {
                    await l.Client.UploadFirmwareAsync(fw, filename);
                    await Task.Delay(4000);
                    string msg = Lang.Tr("Display meldet sich nicht zurück. Bitte Stromversorgung prüfen.");
                    for (int i = 0; i < 40; i++)
                    {
                        var info = await Task.Run(l.Client.Info);
                        if (info is { Uptime: < 60 }) { l.Device = info; msg = Lang.Tr("Fertig – Firmware %@ läuft.", info.Version); break; }
                        await Task.Delay(2000);
                    }
                    results.Add(label + msg);
                }
                catch (Exception e) { results.Add(label + Lang.Tr("Fehlgeschlagen: %@", e.Message)); }
            }
            return results.Count == 0 ? Lang.Tr("Kein Display erreichbar.") : string.Join(" · ", results);
        }
        finally
        {
            paused = false;
            SettingsChanged();
        }
    }
}
