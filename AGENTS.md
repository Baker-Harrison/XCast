# XCast

Code is the source of truth. Intent lives in names, types and tests, so a reader learns how XCast works by reading the code that runs.

## Hard rule: code only

The repository holds code, tests, build configuration and this file.

- Write self-explanatory code: name types, functions and values for what they mean, and pin behaviour down with a test.
- Comments and documentation files are not allowed, in any language or format: no `//`, `/* */` or `#` comments, no doc comments, no READMEs, no `docs/` folder. Delete any you find in code you touch.
- Required directives are not comments and stay: `// swift-tools-version`, shebang lines.

## Working in the project

- `swift build` builds, `swift test` runs every test, `make install` quits the running app, installs the new build to /Applications and relaunches it.
- Every target compiles in Swift 6 language mode; fix isolation errors with real isolation (`@MainActor`, `Sendable` types, actors), never by silencing the checker.

## After every change

- Run `make install` so the updated app is in /Applications and restarted, ready to test locally.
- Commit and push new code to GitHub (`git push origin main`).
