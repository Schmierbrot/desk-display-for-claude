namespace ClaudeDisplay.Core;

/// <summary>Meldet, wenn Claude auf dich wartet oder das 5-Stunden-Limit 90 % erreicht. Die Oberfläche zeigt es an.</summary>
public sealed class Notifier
{
    public static Notifier Shared { get; } = new();
    /// <summary>Titel, Text</summary>
    public event Action<string, string>? Notify;

    HashSet<string> waiting = [];
    DateTime? limitWarnedFor;
    int lastFivePct;

    bool loginWarned;

    /// <summary>Einmal pro Ablauf: Login abgelaufen, das Limit fehlt bis zur neuen Anmeldung</summary>
    public void LoginExpired(bool expired)
    {
        if (!expired) { loginWarned = false; return; }
        if (loginWarned) return;
        loginWarned = true;
        Notify?.Invoke(Lang.Tr("Claude-Login abgelaufen"), Lang.Tr("Claude verlangt etwa alle 30 Tage eine neue Anmeldung. Öffne Claude Display und melde dich neu an – bis dahin fehlt das Nutzungslimit."));
    }

    public void Check(IReadOnlyList<SessionInfo> sessions, Usage? usage)
    {
        var s = AppSettings.Shared;
        string Key(SessionInfo x) => x.Id.Length > 0 ? x.Id : x.Name;
        var now = sessions.Where(x => x.Waiting).Select(Key).ToHashSet();
        if (s.NotifyWaiting)
            foreach (var x in sessions.Where(x => x.Waiting && !waiting.Contains(Key(x))))
                Notify?.Invoke(Lang.Tr("Claude wartet auf dich"), $"{x.Name} – {ClaudeData.LocalizedActivity(x.Activity ?? "Wartet auf dich")}");
        waiting = now;

        if (usage is { Stale: null } u)
        {
            if (s.NotifyLimit && u.Five.Pct >= 90 && lastFivePct < 90 && limitWarnedFor != u.Five.Reset)
            {
                limitWarnedFor = u.Five.Reset;
                var left = u.Five.Reset is { } r ? Renderer.FmtReset(r - DateTime.UtcNow) : "–";
                Notify?.Invoke(Lang.Tr("Nutzungslimit fast erreicht"), Lang.Tr("5-Stunden-Limit bei %d %% – Reset in %@", u.Five.Pct, left));
            }
            lastFivePct = u.Five.Pct;
        }
    }
}
