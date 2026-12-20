# XCast

XCast is a native macOS productivity app built with Swift 6, SwiftUI and AppKit. It brings search, clipboard history, capture, window management, media controls and other everyday tools together behind one keyboard shortcut.

## What makes XCast special?

### 1. One app, many ways in

A command should behave the same whether you find it in search, press a global shortcut or choose it from the menu bar. Give each operation one implementation and let each entry point call it. A tool can have its own personality without making people learn a new way to navigate.

### 2. Quiet until needed

Open the launcher to a single search field. Clearing the query should take you right back there. Someone who types “music” wants to see what's playing. They don't need a list of every playback shortcut. Keep the full command set discoverable in All Tools.

### 3. Fast enough to stay in the flow

Every keystroke is on the critical path. Watch for disk access during search, repeated ranking work, expensive list updates and timers that outlive their windows. Measure the interaction that feels slow. A launcher that's quick to open but stutters on the third keystroke still feels slow.

### 4. At home on the Mac

Respect keyboard focus, the active display, system appearance, accessibility preferences and the app the user came from. Follow [DESIGN.md](DESIGN.md) for layout, typography, iconography, materials, color and motion.

## A note on building XCast

The goal is to keep the best parts of the tools we use every day and make them feel like they belong together. Start with the thing someone is trying to do. Count the steps from their current app to the result and back.

When the developer picks a mockup, treat it as the visual reference. Compare the running app with it. An extra header, shortcut legend or floating control can change the whole feel of a small window. If a control needs to stay, know what action would otherwise become unreachable.

Use judgment about scope. Fix the cause, keep the change focused and leave unrelated code alone. The developer's explicit instructions take precedence over these defaults.

## Terminology

- **Launcher** is the floating window. **Root** is its initial search screen.
- **Command** is an operation a module exposes. A **result** is a selectable item with a primary action and optional secondary actions.
- **Workspace** is a tool's dedicated view inside the launcher. A **worktree** is a separate Git checkout.
- **Module** owns a feature. The **host** connects it to app-wide capabilities such as navigation and settings.

## The three ways to hurt yourself

1. **Testing against real data.** Clipboard entries, captures, snippets and usage history can contain private information. Use temporary stores and synthetic fixtures. Keep personal content out of logs, screenshots and commits.
2. **Treating a worktree as a separate Mac.** Every checkout targets the same installed app. Coordinate installation when work overlaps. Use the project's install target and avoid broad process cleanup.
3. **Forgetting the way out.** A panel can look perfect and still steal focus, leave a hotkey active or keep polling after dismissal. Exercise Escape, closing and reopening. Check that the previous selection, query and focus return where expected.

## Hit every surface

For each change, walk the paths that apply. A search result, a workspace and a detached player can all show the same song.

- **Entry points.** Search, All Tools, pins, global shortcuts, menu bar and settings. Check direct invocation as well as navigation through the launcher.
- **Input.** Try keyboard and pointer input. Check Return, Escape, selection visibility and focus after a transition.
- **State.** Exercise both directions, such as start and stop, pin and unpin, or grant and revoke. Include empty data, missing permissions and unavailable companion apps where relevant.
- **Presentation.** Inspect light and dark appearances, long titles and constrained windows. For positioning changes, check multiple displays and the visible screen frame.
- **Lifetime.** Close and reopen the feature. Check observers, timers, tasks and temporary resources are released when their work ends.

## Development and test data

Use Swift Package Manager from the repository root. Check `xcodebuild -version` and `swift --version` when local and CI results differ. The CI toolchain is set in [.github/workflows/build.yml](.github/workflows/build.yml).

| Task | Command |
| --- | --- |
| Build a debug executable | `swift build` |
| Run a focused suite | `swift test --filter WorkspaceRedesignTests` |
| Run architecture checks | `make lint` |
| Run all tests | `swift test` |
| Measure launcher scrolling | `swift test --filter measureScrolling` |
| Build the signed app bundle | `make app` |

## Verifying

- Pin behavior down with a test. For a bug, reproduce the failure and verify the fix. Prefer a focused case in the suite that owns the behavior.
- For UI work, use the running app. Enter through the normal path, complete the task and return. Inspect the rendered result. Use before and after captures for layout changes and a short recording for motion when useful.
- For performance work, compare the same workload before and after. Keep correctness checks distinct from timing measurements. Investigate intermittent failures even if a rerun passes.
- Report what you verified, what you couldn't exercise and any remaining user-visible tradeoffs.

### After every change

1. Run `make check` first. It runs architecture checks, the build and the full test suite. Fix failures at their source.
2. Run `make install`. It quits XCast, installs the new build in `/Applications` and relaunches it. Confirm the installed app is running.
3. Review the diff, commit the intended changes and push to GitHub with `git push origin main`.

## Pull requests

Open a PR only when requested. Check the target branch and remote. Describe the problem, the change and how you verified it. Include relevant visual evidence without committing review artifacts to the repository.

## Documentation and work artifacts

Code is the source of truth. Choose names, types and tests that explain intent. Keep the repository to code, tests, build configuration, this file and [DESIGN.md](DESIGN.md).

- No comments or doc comments in any language. Remove comments from code you touch. Preserve required directives such as `// swift-tools-version` and shebangs.
- No READMEs or documentation folders. Keep plans, research notes, logs, screenshots and agent scratch files outside the worktree.

## Where code lives

| Area | Start here |
| --- | --- |
| App lifecycle and composition | [Sources/XCast/App](Sources/XCast/App) |
| Panel, keyboard routing and navigation | [Sources/XCast/Launcher](Sources/XCast/Launcher) |
| Search, ranking and result construction | [Sources/XCast/Screens](Sources/XCast/Screens) |
| Launcher presentation and preferences UI | [Views](Sources/XCast/Views) and [Settings](Sources/XCast/Settings) |
| App-level integrations | [Sources/XCast/Services](Sources/XCast/Services) |
| Feature implementations | [Sources/Modules](Sources/Modules) |
| Module contracts, shared controls and platform adapters | [Sources/XCastKit](Sources/XCastKit) |
| UI-independent logic and data types | [Sources/XCastCore](Sources/XCastCore) |
| Target dependencies and build settings | [Package.swift](Package.swift) |
| Tests and enforced boundaries | [Tests](Tests) and [ArchitectureTests](Tests/ArchitectureTests) |

## Taste

- Keep platform quirks at the boundary. Let views render state and send actions. Keep business rules testable without opening a window.
- Modules may depend on XCastKit and XCastCore, never another feature module. Shared layers never import the app. Keep UI frameworks out of XCastCore.
- Follow the existing module layout. Keep files under 400 lines and Swift filenames unique across targets.
- Use real Swift 6 isolation with actors, `@MainActor` and `Sendable` types. Keep `@unchecked Sendable` confined to ForeignSendable files and `DispatchQueue.main` to MainThread.
- Use PreferenceStore for `UserDefaults`, SettingsStore for module settings and the shared factory for floating panels. Avoid global singletons.
- No `try!`, `as!` or `fatalError`. Make failure states explicit and recoverable.
- Read [the architecture tests](Tests/ArchitectureTests/ArchitectureTests.swift) when a check fails. Fix the code. Never weaken a rule to get a green build.
