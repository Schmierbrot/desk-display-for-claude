using System.Globalization;

namespace ClaudeDisplay.Core;

/// <summary>Sprache der App und des Displays: Deutsch oder Englisch (Standard: wie das System).</summary>
public static class Lang
{
    /// <summary>"de" oder "en"</summary>
    public static string Current => AppSettings.Shared.Language switch
    {
        "de" => "de",
        "en" => "en",
        _ => CultureInfo.CurrentUICulture.TwoLetterISOLanguageName == "de" ? "de" : "en",
    };
    public static bool English => Current == "en";

    /// <summary>Übersetzt einen deutschen Text (der Text ist der Schlüssel). Platzhalter wie in C#: {0}, {1}.</summary>
    public static string Tr(string de, params object[] args)
    {
        var text = English && Translations.En.TryGetValue(de, out var en) ? en : de;
        if (args.Length == 0) return text;
        // gemeinsame Übersetzungstabelle mit dem Mac: %@ / %d → {0}, {1} …
        int n = 0;
        var fmt = System.Text.RegularExpressions.Regex.Replace(text.Replace("{", "{{").Replace("}", "}}"), "%(@|d|%)", m => m.Value == "%%" ? "%" : "{" + n++ + "}");
        return string.Format(CultureInfo.CurrentCulture, fmt, args);
    }
}
