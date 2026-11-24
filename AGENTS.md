# XCast

Code is the source of truth. Intent lives in names, types and tests, so a reader learns how XCast works by reading the code that runs.

## Hard rule: code only

The repository holds code, tests, build configuration, this file, and `DESIGN.md`.

- Follow `DESIGN.md` for all UI, layout, iconography, material, color, and motion decisions.
- Write self-explanatory code: name types, functions and values for what they mean, and pin behaviour down with a test.
- Comments and documentation files are not allowed, in any language or format: no `//`, `/* */` or `#` comments, no doc comments, no READMEs, no `docs/` folder. Delete any you find in code you touch.
- Required directives are not comments and stay: `// swift-tools-version`, shebang lines.

## Working in the project

- `swift build` builds, `swift test` runs every test, `make lint` runs the architecture rules in `Tests/ArchitectureTests`, `make check` runs lint, build and test together, `make install` quits the running app, installs the new build to /Applications and relaunches it.
- Every target compiles in Swift 6 language mode; fix isolation errors with real isolation (`@MainActor`, `Sendable` types, actors), never by silencing the checker.

## Architecture rules

`Tests/ArchitectureTests` enforces them; read its failure messages and fix the code, never loosen the rule.

- Files stay under 400 lines and file names are unique across targets.
- Modules import only `XCastKit` and `XCastCore`, never another module; the shared layers never import the app.
- No `try!`, `as!`, `fatalError`, `@unchecked Sendable` outside `ForeignSendable` files, `DispatchQueue.main` outside `MainThread`, or `UserDefaults` outside `PreferenceStore`.

## After every change

- Run `make check` first.
- Run `make install` so the updated app is in /Applications and restarted, ready to test locally.
- Commit and push new code to GitHub (`git push origin main`).
