# XCast

A fast, keyboard-first launcher for macOS, in the spirit of Raycast. Press **⌥Space**, type, hit **↵**.

Native Swift (AppKit + SwiftUI), no dependencies, macOS 15 Sequoia or later.

## Features

| | |
|---|---|
| **App launcher** | Fuzzy search over everything in `/Applications`, `/System/Applications`, `~/Applications`. Acronyms work (`vsc` → Visual Studio Code). Quit/hide running apps, show in Finder, copy path. |
| **Smart ranking** | Results you use often and recently rise to the top ("frecency"). Empty search shows your suggestions. |
| **Calculator** | `2^10`, `sqrt(2) * pi`, `20% of 150`, `100 + 10%`, `5!`, `round(3.14159, 2)`. Trig uses degrees. |
| **Unit conversion** | `10 km to mi`, `72 f in c`, `3 cups to ml`, `1.5 gb in mib`, `60 mph to km/h`, `2 acres in m2`… |
| **Clipboard history** | Searchable history with a preview pane, pinning, paste-to-app. Skips content password managers mark as concealed. |
| **Snippets** | Saved text with placeholders (`{date}`, `{clipboard}`, `{cursor}`, `{date:yyyy-MM-dd}`…). Optional system-wide keyword expansion — type `;sig` anywhere. |
| **Quick links & web search** | `gh swiftui` → GitHub search. Google, DuckDuckGo, GitHub, Wikipedia, YouTube, Maps, Translate built in; add your own. Unmatched queries fall back to web search. |
| **Window management** | Halves, quarters, thirds, two-thirds, maximize, almost maximize, center, reasonable size, next display. |
| **System commands** | Lock screen, sleep, sleep displays, restart, shut down, log out, empty trash, toggle dark mode, mute/volume, eject all disks, screen saver, hide/quit all apps. Destructive ones ask first. |
| **File search** | Spotlight-backed search by file name; open, Quick Look, Open With, reveal, copy path. |
| **Emoji picker** | Every emoji the system knows, searchable by name. |
| **Script commands** | Drop a script in the scripts folder with `# @xcast.title …` metadata and it becomes a command — with arguments, and full-output / compact / silent modes. Existing `@raycast.*` script commands work unchanged. |
| **Capture** *(module)* | Screenshots, recordings and GIFs, scrolling capture, text recognition, annotation, pinning and searchable capture history. ⇧⌘3/4/5 by default. |
| **Window Snapping** *(module)* | Drag windows to screen edges or use ⌃⌥ shortcuts for halves, quarters, thirds, displays and Restore. |
| **Window Switcher** *(module)* | ⌥⇥ switcher with thumbnails across Spaces. Type part of any window title in XCast to jump to it. |
| **System Monitor** *(module)* | Menu bar stats and dashboard. Type `cpu`, `ram`, `battery`, `ip` or `weather` for a live answer. |
| **Focus Timer** *(module)* | Pomodoro timer with a menu bar countdown, weekly stats and site/app blocking. `focus 50` starts a 50-minute session. |
| **PDF Library** *(module)* | Recent PDFs and Study Sets from XPDF, opened where you left off. |
| **Keep Awake** *(module)* | Formerly XAmphetamine. `awake 2h`, keep awake while an app runs or a file downloads, triggers (power, Wi-Fi, schedule, displays…), Drive Alive. ⌃⌥⌘A toggles a session. Lives in XCast’s menu bar menu; XCast’s icon shows a bolt during sessions. |
| **Utilities** | Open URLs and paths typed directly, generate UUIDs, copy timestamps. |

## Keyboard

| Key | Action |
|---|---|
| ⌥Space | Toggle XCast (change it in Settings) |
| ↑ ↓ / ⌃N ⌃P | Move selection (⌥↑ ⌥↓ jumps between sections) |
| ↵ | Primary action |
| ⌘↵ | Secondary action |
| ⌘K | All actions for the selected item |
| Esc | Clear search → go back → close |
| ⌫ on an empty search | Go back |
| ⌘, | Settings |

Items also have their own shortcuts, e.g. ⌘⇧C copy, ⌘⇧F show in Finder, ⌘⇧P pin, ⌃X delete — shown in the ⌘K panel.

## Build & run

Requires Xcode 16+ (or the Swift 6 toolchain) on macOS 15+.

Modules (features that used to be standalone apps) live in `Sources/Modules/` and plug in through the `XCastModule` protocol in `Sources/XCastKit/`. Turn each one on or off on its page in Settings. See `docs/MODULES.md` for the contract and the default shortcuts.

```sh
make run        # builds build/XCast.app and opens it
make install    # copies it to /Applications
make test       # unit tests for the core library
```

Or open `Package.swift` in Xcode and run the `XCast` scheme.

`scripts/build-app.sh` produces an ad-hoc-signed bundle. Set `SIGN_IDENTITY` to sign with your Developer ID, and `UNIVERSAL=1` for an arm64 + x86_64 build. CI (`.github/workflows/build.yml`) runs the tests and uploads a zipped `XCast.app` on every push.

### Permissions

- **Accessibility** — needed to paste into other apps, move windows and expand snippets. XCast prompts when first needed; you can also grant it in *Settings → General → Permissions*. Ad-hoc signed builds get a new signature on every rebuild, so macOS may ask again after rebuilding — remove the old entry in *System Settings → Privacy & Security → Accessibility* and re-add it.
- **Automation** — the first time a system command runs, macOS asks to let XCast control *System Events* / *Finder*.

The global hotkey itself uses the Carbon hotkey API and needs no permission.

## Script commands

Scripts live in `~/Library/Application Support/XCast/Script Commands` (configurable). A sample is created on first launch.

```bash
#!/bin/bash
# @xcast.schemaVersion 1
# @xcast.title Say Hello
# @xcast.mode fullOutput          # fullOutput | compact | silent
# @xcast.icon 👋
# @xcast.packageName Examples
# @xcast.argument1 { "type": "text", "placeholder": "Your name", "optional": true }
# @xcast.needsConfirmation false

echo "Hello, ${1:-World}!"
```

Any language works: executable files run directly, others use their shebang line (or `bash`). `/opt/homebrew/bin` and `/usr/local/bin` are on `PATH`.

## Project layout

```
Sources/XCastCore/     Platform-independent logic (unit tested)
  FuzzyMatcher         ranking for search
  Calculator           expression parser
  UnitConverter        unit conversion
  Frecency             usage-based ranking
  ClipboardHistory     history model
  Snippets             snippets, placeholders, keyword detection
  QuickLink            quick links, URL detection
  ScriptCommand        script metadata parser
  EmojiCatalog         emoji from Unicode properties
  WindowLayout         window geometry
Sources/XCast/         The macOS app
  App/                 entry point, delegate, settings model
  Launcher/            panel, view model, screen stack
  Screens/             root search, commands, clipboard, snippets, files, emoji
  Services/            hotkey, clipboard monitor, app index, paste, windows, scripts
  Views/               SwiftUI views
  Settings/            settings window
Tests/XCastCoreTests/
```

Data is stored as JSON in `~/Library/Application Support/XCast/`.

XCast is an independent project and is not affiliated with Raycast.
