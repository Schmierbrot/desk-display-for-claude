# Claude Display

**A tiny desk display for Claude Code.** Shows live what Claude is working on – progress, current step and your usage limit – on an inexpensive [GeekMagic SmallTV-Ultra](https://github.com/GeekMagicClock/smalltv-ultra) (ESP8266, 240 × 240 px).

**[Deutsche Version → README.md](README.md)** · The app and the display speak English and German.

![Display templates](docs/display-themes.png)

## Features

- **Live session** – name, running time, progress ring and current step of the Claude Code session that is working right now – from the desktop app, the terminal and **cloud sessions** (Claude Code in the browser)
- **Waiting for you** – when Claude asks a question or needs an approval, the display changes color and says so
- **Several sessions** – the display cycles through all sessions that are working
- **Usage limit** – 5-hour and weekly limit with time to reset, updated about every minute; a clear warning from 90 %, and a 24-hour / 7-day history in the app
- **Own clock** – when no computer is running, the display shows time and date (NTP)
- **Mac and PC at the same time** – the computer with an active session gets the display
- **Several displays** – one app drives any number of displays, e.g. at the office and at home
- **Notifications** – a heads-up on your computer when Claude is waiting for you or the limit reaches 90 %
- **Weather and daily summary** – on the idle screen: weather for your place (Open-Meteo) and what Claude got done today
- **Setup assistant** – finds the display on your Wi-Fi, installs the firmware on new devices, connects your Claude account
- **Fully customizable** – templates (Neon, Claude, Aurora, Sunset, Mono) or your own colors, logo and title – separately for app and display
- **Layout editor** – move, resize and hide every element on the display or add your own texts and lines; templates (Standard, Focus, Large limits, Large, Details), guides and undo
- **Menu bar or window** – unobtrusive in the menu bar / system tray, or as an app with a dashboard
- **Text size** – the whole app in four steps from “Small” to “Very large”
- **Reliable transfer** – instant reconnect after drop-outs, regular full frames for self-correction; the firmware cleans up dead connections and watches the Wi-Fi
- **Updates via GitHub** – app updates right in the app; new display firmware can be installed automatically
- **Night mode and sleep** – dims at night and turns the light off when no computer has been running for a while

## What you need

- a **GeekMagic SmallTV-Ultra** (the ESP8266 version, *not* “Pro”)
- **macOS 14** or later, or **Windows 10/11**
- a **Claude account** (Pro or Max) – the app installs the official Claude Code CLI if needed and signs you in through it

## Installation

Download the latest version from [**Releases**](../../releases/latest):

| System | File |
|---|---|
| macOS | `ClaudeDisplay-mac.pkg` – installer, the setup assistant starts afterwards |
| Windows | `ClaudeDisplay.exe` – just run it, no installation needed |

The files are not signed. macOS: right-click → *Open*. Windows: *More info* → *Run anyway*.

On first launch the assistant walks you through everything:

1. **Connect Claude** – installs Claude Code if needed and opens the sign-in in your browser
2. **Find the display** – searches your Wi-Fi (`claude-display.local` and your network) or takes an IP address
3. **Install firmware** – only for a new SmallTV-Ultra, over Wi-Fi
4. **Set up Wi-Fi** – the display opens the network “Claude-Display-Setup”, where you enter your Wi-Fi once
5. **Choose look and app mode**

## Important notes

- **Unofficial project.** Not made by Anthropic. “Claude” is a trademark of Anthropic.
- **Usage limit and cloud sessions:** The app reads both through the local Claude Code CLI login and undocumented interfaces. They may change at any time; then only that part of the display is missing. Cloud sessions can be turned off in the settings.
- **Firmware:** Installing it replaces the original firmware (weather, photos). Going back to the original firmware may require an activation code from GeekMagic. The USB port only supplies power – if a firmware doesn't start at all, only a serial adapter helps.
- **Notifications on the Mac:** because the app is not signed, macOS doesn't allow it to send system notifications – it shows its own small notice in the top right corner instead.
- **Privacy:** Everything runs locally. The app only talks to your display on your Wi-Fi, to Anthropic (limit, login, cloud sessions), to GitHub (updates) and – only if you set a place for the weather – to Open-Meteo (coordinates only). No telemetry.

## How it works

```
Claude Code ──► ~/.claude/sessions + transcripts ─┐
Anthropic API (limit) ────────────────────────────┤
                                                  ▼
                               Claude Display (Mac/Windows)
                               draws 240×240 and sends only
                               changed pixels via TCP (port 7777)
                                                  ▼
                               SmallTV-Ultra with custom firmware
                               (HTTP: status, brightness, theme, OTA)
```

## Building it yourself

```bash
# Firmware (PlatformIO)
cd firmware && pio run -e display

# macOS app (Xcode 15+); ./make_installer.sh also builds the .pkg
cd mac && ./build.sh --no-install

# Windows app (.NET 8)
cd windows && dotnet publish -c Release -r win-x64 -o publish
```

**Tests:** `ClaudeDisplay --parser-test tests/fixtures` checks session detection (desktop app, terminal, cloud, waiting state); `python3 scripts/i18n.py check` checks that every text is translated. Both run on every push in GitHub Actions – on macOS and on real Windows.

**Translations:** all UI texts go through `tr()` (Mac) / `Lang.Tr()` (Windows). The German text is the key, the English one lives in `i18n/en.json`; `python3 scripts/i18n.py gen` generates the tables for both apps.

**Releases:** push a tag like `v1.5.0` – GitHub Actions builds firmware, macOS installer and Windows app on clean machines, tests them and publishes the release with the notes from `.github/release-notes/v1.5.0.md`.

## License

[MIT](LICENSE)
