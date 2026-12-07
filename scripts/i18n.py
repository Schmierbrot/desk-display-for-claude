#!/usr/bin/env python3
"""Übersetzungen für Mac- und Windows-App.

  i18n.py extract   deutsche Texte aus den Oberflächen-Dateien sammeln (→ i18n/strings.txt)
  i18n.py wrap      diese Texte im Quelltext über tr()/Lang.Tr() leiten
  i18n.py gen       i18n/en.json → Translations.swift und Translations.cs erzeugen
  i18n.py check     fehlende Übersetzungen auflisten

Schlüssel ist der deutsche Text; Platzhalter %@ (Text) und %d (Zahl) wie auf dem Mac.
"""
import json
import os
import re
import sys

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
MAC = os.path.join(ROOT, "mac/Sources/ClaudeDisplay")
WIN = os.path.join(ROOT, "windows")
I18N = os.path.join(ROOT, "i18n")

SWIFT_FILES = ["SettingsView.swift", "Dashboard.swift", "PanelView.swift", "Setup.swift", "LayoutEditor.swift",
               "ClaudeConnect.swift", "Updater.swift", "Layout.swift", "App.swift", "DesignSystem.swift", "UsageHistory.swift"]
CS_FILES = ["UI/SettingsWindow.cs", "UI/MainWindow.cs", "UI/PanelWindow.cs", "UI/SetupWindow.cs", "UI/LayoutEditorWindow.cs",
            "UI/UsageChart.cs", "UI/Theme.cs", "Core/ClaudeConnect.cs", "Core/Updater.cs", "Core/Layout.cs", "App.cs"]

GERMAN = re.compile(r"[äöüÄÖÜß]|\b(der|die|das|und|oder|mit|nicht|ist|ein|eine|dein|deine|auf|für|von|bei|noch|wird|kein|keine|im|zu|sich|wie|nach|aus|alle|nur|wenn)\b")
# Wörter, die als einzelnes großgeschriebenes Wort auch übersetzt werden sollen
SINGLE = re.compile(r"^[A-ZÄÖÜ][a-zäöüß]+[ .…:]*$")
SKIP_CALLS = ("Log.write(", "Log.Write(", "forKey:", "systemName:", "systemImage:", "Exception(", "IOException(", "UserDefaults",
              "forHTTPHeaderField", "Headers", "ParseAdd(", "Content-Disposition", "print(", "Console.WriteLine(")


def read(p):
    with open(p, encoding="utf-8") as f:
        return f.read()


def literals(src, cs=False):
    """(start, end, text, is_interpolated) für jedes einfache Zeichenkettenliteral."""
    out, i, n = [], 0, len(src)
    while i < n:
        c = src[i]
        if src.startswith("//", i):                         # Kommentar
            i = src.find("\n", i)
            i = n if i < 0 else i
            continue
        if src.startswith("/*", i):
            j = src.find("*/", i + 2)
            i = n if j < 0 else j + 2
            continue
        if src.startswith('"""', i):                        # mehrzeilige Literale auslassen
            j = src.find('"""', i + 3)
            i = n if j < 0 else j + 3
            continue
        if cs and src.startswith('@"', i):
            j = i + 2
            while j < n and not (src[j] == '"' and src[j + 1:j + 2] != '"'):
                j += 2 if src[j] == '"' else 1
            i = j + 1
            continue
        interp_cs = cs and src.startswith('$"', i)
        if c == '"' or interp_cs:
            start = i
            j = i + (2 if interp_cs else 1)
            interp = False
            while j < n and src[j] != '"':
                if src[j] == "\\":
                    if not cs and src[j + 1:j + 2] == "(":         # Swift: \( … )
                        interp = True
                        j = skip_parens(src, j + 1)
                        continue
                    j += 2
                    continue
                if interp_cs and src[j] == "{":
                    if src[j + 1:j + 2] == "{":
                        j += 2
                        continue
                    interp = True
                    j = skip_braces(src, j)
                    continue
                if src[j] == "\n":
                    break
                j += 1
            end = j + 1
            text = src[start + (2 if interp_cs else 1):j]
            out.append((start, end, text, interp))
            i = end
            continue
        if c == "'" and cs:                                 # C#-Zeichen 'x'
            j = src.find("'", i + 1)
            if 0 < j - i <= 4:
                i = j + 1
                continue
        i += 1
    return out


def skip_parens(src, j):
    """j zeigt auf '(' – gibt Position nach der passenden ')' zurück (mit verschachtelten Strings)."""
    depth = 0
    while j < len(src):
        c = src[j]
        if c == '"':
            k = j + 1
            while k < len(src) and src[k] != '"':
                if src[k] == "\\" and src[k + 1:k + 2] == "(":
                    k = skip_parens(src, k + 1)
                    continue
                k += 2 if src[k] == "\\" else 1
            j = k + 1
            continue
        if c == "(":
            depth += 1
        elif c == ")":
            depth -= 1
            if depth == 0:
                return j + 1
        j += 1
    return j


def skip_braces(src, j):
    depth = 0
    while j < len(src):
        c = src[j]
        if c == '"':
            k = src.find('"', j + 1)
            j = k + 1
            continue
        if c == "{":
            depth += 1
        elif c == "}":
            depth -= 1
            if depth == 0:
                return j + 1
        j += 1
    return j


def is_german(text):
    t = re.sub(r"\\\(.*?\)|\{[^}]*\}", "", text)
    if len(t.strip()) < 2:
        return False
    t = t.strip()
    if re.search(r"https?://|\.(swift|cs|json|png|gz|bin|exe|pkg)$|^[a-z0-9_.-]+$|^[A-Z0-9_]+$", t):
        return False
    # mehrteilige Bezeichnung mit großem Anfangsbuchstaben („Display ansteuern“)
    multi = bool(re.match(r"^[A-ZÄÖÜ][\w\-äöüß]*[ ,][\w\s,.…:–()+%\-äöüß\"„“?!→·]+$", t))
    compound = bool(re.match(r"^[A-ZÄÖÜ][a-zäöüßA-ZÄÖÜ]*-[A-ZÄÖÜa-zäöüß-]+[ .…:]*$", t))   # „IP-Adresse“
    return bool(GERMAN.search(t)) or bool(SINGLE.match(t)) or multi or compound


def context_ok(src, start):
    line_start = src.rfind("\n", 0, start) + 1
    before = src[line_start:start]
    if any(k in before for k in SKIP_CALLS):
        return False
    if re.search(r"(tr|Lang\.Tr)\(\s*$", before):         # schon übersetzt
        return False
    if before.rstrip().endswith("case") or re.search(r"\[\s*$", before):
        return False
    return True


def to_key(text, interp, cs):
    """Literal → Schlüssel mit %@ und Liste der Ausdrücke"""
    if not interp:
        return text, []
    args = []
    if cs:
        def rep(m):
            expr = m.group(1)
            fmt = None
            depth = 0
            for idx, ch in enumerate(expr):                 # Formatangabe {x:00} abtrennen
                depth += ch in "([" - 0 if False else 0
            if re.match(r"^[^?]*:[0-9#.]+$", expr):
                expr, fmt = expr.rsplit(":", 1)
            args.append(f'({expr}).ToString("{fmt}")' if fmt else expr)
            return "%@"
        key = re.sub(r"(?<!\{)\{([^{}]+)\}(?!\})", rep, text)
        key = key.replace("{{", "{").replace("}}", "}")
        return key, args
    out, i = "", 0
    while i < len(text):
        if text.startswith("\\(", i):
            j = skip_parens(text, i + 1)
            args.append('"' + text[i:j] + '"')
            out += "%@"
            i = j
        else:
            out += text[i]
            i += 1
    return out, args


def unescape(s):
    return s.replace('\\"', '"').replace("\\n", "\n")


def files():
    for f in SWIFT_FILES:
        yield os.path.join(MAC, f), False
    for f in CS_FILES:
        yield os.path.join(WIN, f), True


def extract():
    keys = {}
    for path, cs in files():
        src = read(path)
        for start, end, text, interp in literals(src, cs):
            if is_german(text) and context_ok(src, start):
                key, _ = to_key(text, interp, cs)
                keys.setdefault(unescape(key), os.path.basename(path))
    # Texte, die schon über tr()/Lang.Tr laufen
    for path, cs in list(files()) + [(os.path.join(MAC, f), False) for f in os.listdir(MAC) if f.endswith(".swift")] + \
            [(os.path.join(WIN, "Core", f), True) for f in os.listdir(os.path.join(WIN, "Core")) if f.endswith(".cs")]:
        src = read(path)
        for m in re.finditer(r'(?:\btr|Lang\.Tr)\(\s*"((?:[^"\\]|\\.)*)"', src):
            keys.setdefault(unescape(m.group(1)), os.path.basename(path))
    os.makedirs(I18N, exist_ok=True)
    with open(os.path.join(I18N, "strings.txt"), "w", encoding="utf-8") as f:
        for k in sorted(keys):
            f.write(k.replace("\n", "\\n") + "\n")
    print(f"{len(keys)} Texte → i18n/strings.txt")


def wrap():
    total = 0
    for path, cs in files():
        src = read(path)
        edits = []
        for start, end, text, interp in literals(src, cs):
            if not (is_german(text) and context_ok(src, start)):
                continue
            key, args = to_key(text, interp, cs)
            fn = "Lang.Tr" if cs else "tr"
            lit = '"' + key + '"'
            edits.append((start, end, f"{fn}({lit}{''.join(', ' + a for a in args)})"))
        for start, end, rep in reversed(edits):
            src = src[:start] + rep + src[end:]
        total += len(edits)
        with open(path, "w", encoding="utf-8") as f:
            f.write(src)
    print(f"{total} Stellen umgestellt")


def esc_swift(s):
    return s.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n")


def gen():
    en = json.load(open(os.path.join(I18N, "en.json"), encoding="utf-8"))
    sw = ["// Automatisch erzeugt aus i18n/en.json (scripts/i18n.py gen) – nicht von Hand ändern.",
          "enum Translations {", "    static let en: [String: String] = ["]
    sw += [f'        "{esc_swift(k)}": "{esc_swift(v)}",' for k, v in sorted(en.items())]
    sw += ["    ]", "}", ""]
    with open(os.path.join(MAC, "Translations.swift"), "w", encoding="utf-8") as f:
        f.write("\n".join(sw))
    cs = ["// Automatisch erzeugt aus i18n/en.json (scripts/i18n.py gen) – nicht von Hand ändern.",
          "namespace ClaudeDisplay.Core;", "", "public static class Translations", "{",
          "    public static readonly Dictionary<string, string> En = new()", "    {"]
    cs += [f'        ["{esc_swift(k)}"] = "{esc_swift(v)}",' for k, v in sorted(en.items())]
    cs += ["    };", "}", ""]
    with open(os.path.join(WIN, "Core", "Translations.cs"), "w", encoding="utf-8") as f:
        f.write("\n".join(cs))
    print(f"{len(en)} Übersetzungen erzeugt")


def check():
    en = json.load(open(os.path.join(I18N, "en.json"), encoding="utf-8"))
    missing = [l.rstrip("\n").replace("\\n", "\n") for l in open(os.path.join(I18N, "strings.txt"), encoding="utf-8")
               if l.rstrip("\n").replace("\\n", "\n") not in en]
    for m in missing:
        print("FEHLT:", m.replace("\n", "\\n"))
    bad = [k for k, v in en.items() if k.count("%@") != v.count("%@") or k.count("%d") != v.count("%d")]
    for b in bad:
        print("PLATZHALTER:", b)
    print(f"{len(missing)} fehlen, {len(bad)} mit falschen Platzhaltern")
    return 1 if missing or bad else 0


if __name__ == "__main__":
    cmd = sys.argv[1] if len(sys.argv) > 1 else "check"
    sys.exit({"extract": extract, "wrap": wrap, "gen": gen, "check": check}[cmd]() or 0)
