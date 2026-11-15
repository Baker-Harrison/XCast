# XCast modules

XCast is one app made of a launcher plus **modules**. Each module started as a standalone
menu bar app and now plugs in through `XCastModule` (`Sources/XCastKit/Module.swift`).

| Module | id | Target | Was |
|---|---|---|---|
| Capture | `capture` | `CaptureKit` | XShot |
| Window Snapping | `windows` | `WindowsKit` | Magnet clone |
| Window Switcher | `switcher` | `SwitcherKit` | AltTab clone |
| System Monitor | `monitor` | `MonitorKit` + `CMonitor` | Statline |
| Focus Timer | `focus` | `FocusKit` | Tomato 2 |
| Keep Awake | `awake` | `AwakeKit` | XAmphetamine |
| PDF Library | `pdfs` | `PDFLibraryKit` | connects to XPDF (still its own app) |

## Default global shortcuts

| Shortcut | What |
|---|---|
| ⌥Space | Open XCast |
| ⌥⇥ / ⌥⇧⇥ / ⌥\` | Window Switcher (all windows / backwards / current app) |
| ⌃⌥ ← → ↑ ↓, U I J K, D F G, E R T, ↵, C, ⌫ | Window Snapping (halves, quarters, thirds, two thirds, maximize, center, restore) |
| ⌃⌥⌘ ← → | Window Snapping: previous / next display |
| ⇧⌘3 / ⇧⌘4 / ⇧⌘5 | Capture fullscreen / area / record (replaces the macOS shortcuts while on) |
| ⌃⌥1, ⌃⌥6, ⌃⌥W, ⌃⌥P, ⌃⌥S, ⌃⌥O, ⌃⌥H | Capture: all-in-one, GIF, window, previous area, scrolling, text, history |
| ⌃⌥⇧T / ⌃⌥⇧D | Capture: self-timer / toggle desktop icons |
| ⌃⌘T | Focus Timer window |
| ⌃⌥⌘A | Keep Awake on/off |

Two modules must never claim the same default. Check this table when adding one.

## The contract

- **Lifecycle.** `start()` runs at launch when the module is on, and when it is turned on in
  Settings. `stop()` runs at quit and when it is turned off, and must undo *everything*:
  status items, hotkeys, timers, event taps, observers, power assertions.
- **Launcher.** `commands()` are searched like any other command. A command can open a
  searchable `.grid` of previews (`previewPath`, grouped by `section`, with an optional `badge`),
  and an action with `keepsLauncherOpen` refreshes the list instead of closing the launcher. `results(for:)` adds rows
  computed from the query (`awake 2h`). Commands can open a searchable list (`.list`), show a
  big metric card (`display: .metric`), carry ⌘K actions (`extraActions`) and detail text.
  Commands that act on "the current window" target `XCastHost.previousApp()`.
- **Menu bar.** XCast has exactly one menu bar item. Modules never create an `NSStatusItem`.
  `menuItems()` returns one item (the module name, with a submenu) and, only while something
  runs, one urgent top-level action before it ("Stop Recording 0:42"). Live state goes through
  `XCastHost.setMenuBarStatus(id, MenuBarStatus(...))`; the most important status replaces
  XCast's icon (recording > timer > activity > info). Pass `image` for a drawn label (System
  Monitor's stats, Focus Timer's clock face). Clear it with `nil` when done. A module that
  samples data only for its label checks `XCastHost.isMenuBarStatusVisible(id)` and listens for
  `XCastHost.menuBarVisibilityChanged`, so it can pause while a more important status covers it.
- **Settings.** `settingsView()` is the module's page in the one XCast Settings window. Use
  `SettingsTabs` for several panes and `Form { … }.formStyle(.grouped)`, with no fixed frame.
  Launch at login, About, Quit and permission onboarding belong to XCast, not modules.
- **Permissions.** Declare them in `permissions`; the Permissions page lists them together.
  Never prompt in `start()` or in the background. Ask only when the user invokes a feature that
  needs it, through `XCastHost.requestPermission(permission, moduleName)`. Check with
  `permission.status` (cheap) first. Notifications go through `XCastNotifier.post`, which asks
  the first time something is actually posted.
- **Energy.** A module that isn't being used costs nothing: no repeating timers, no polling,
  no screen capture, no mouse-move monitors, no sampling. Work starts when the user opens or
  invokes something and stops when they're done. Timers that must run get a tolerance.
- **Hotkeys.** Use `XCastKit.HotKey`. Never install a second Carbon hotkey handler: it
  would swallow every other hotkey in the app. An event tap that can swallow keys runs on its
  own thread and only waits on the main thread for keys it might act on (see Window Switcher's
  `TapGate`), so typing in other apps never waits on XCast.
- **Capture UI.** A window that is part of taking a capture (overlays, countdowns, toasts,
  recording controls) calls `CaptureChrome.mark(window)`. Screenshots and recordings leave those
  out and include every other XCast window, like any other app's.
- **Global monitors.** Install a mouse or keyboard monitor only while the setting that needs it
  is on, and remove it when the setting is turned off.
- **Storage.** `UserDefaults.standard` keys prefixed `<id>.`; files under
  `~/Library/Application Support/XCast/<Module>/`. Migrate once from the old app's domain.
- **Words.** User-facing text names XCast or the module, never the old app. Old app names stay
  as search keywords.
