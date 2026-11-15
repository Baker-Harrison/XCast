# XCast modules

XCast is one app made of a launcher plus **modules**. Each module started as a standalone
menu bar app and now plugs in through `XCastModule` (`Sources/XCastKit/Module.swift`).

| Module | id | Target | Was |
|---|---|---|---|
| Keep Awake | `awake` | `AwakeKit` | XAmphetamine |

## The contract

- **Lifecycle.** `start()` runs at launch when the module is on, and when it is turned on in
  Settings. `stop()` runs at quit and when it is turned off, and must undo *everything*:
  status items, hotkeys, timers, event taps, observers, power assertions.
- **Launcher.** `commands()` are searched like any other command. `results(for:)` adds rows
  computed from the query (`awake 2h`). Commands can open a searchable list (`.list`), show a
  big metric card (`display: .metric`), carry ⌘K actions (`extraActions`) and detail text.
  Commands that act on "the current window" target `XCastHost.previousApp()`.
- **Menu bar.** `menuItems()` returns one item (the module name, with a submenu) for XCast's
  menu. A module keeps its own status item only when it shows something live (a timer, stats,
  a recording indicator), and lets the user turn it off.
- **Settings.** `settingsView()` is the module's page in the one XCast Settings window. Use
  `SettingsTabs` for several panes and `Form { … }.formStyle(.grouped)`, with no fixed frame.
  Launch at login, About, Quit and permission onboarding belong to XCast, not modules.
- **Permissions.** Declare them in `permissions`; the Permissions page lists them together.
- **Hotkeys.** Use `XCastKit.HotKey`. Never install a second Carbon hotkey handler: it
  would swallow every other hotkey in the app.
- **Storage.** `UserDefaults.standard` keys prefixed `<id>.`; files under
  `~/Library/Application Support/XCast/<Module>/`. Migrate once from the old app's domain.
- **Words.** User-facing text names XCast or the module, never the old app. Old app names stay
  as search keywords.
