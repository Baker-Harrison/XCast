# XCast Design System

XCast combines **Apple Liquid Glass** with the **high-contrast, sculpted precision of Tesla and Uber**. Every window feels like a machined instrument panel — crisp obsidian or alabaster surfaces, stark inverted primary controls, bold geometric typography, and zero clutter.

This document is the standing design authority for every UI change in XCast.

## 1. Core Principles

- **Sculpted contrast, never milky glass.** Raw transparent blur washes out text and telemetry. Every floating sheet uses native `NSGlassEffectView` tinted with an adaptive architectural smoke (deep obsidian in Dark mode, crisp alabaster in Light mode) so Liquid Glass refraction frames the edges while interior content reads with razor-sharp contrast.
- **Stark polarity for primary focus (Uber / Tesla signature).** Active primary controls — Play/Pause, primary action pills, hovered quick-controls, selected command icons — invert cleanly: pure white (`#FFFFFF`) fill with pure black (`#09090B`) ink in Dark mode; pure black (`#09090B`) fill with pure white (`#FFFFFF`) ink in Light mode.
- **Confident hierarchy, never timid gray.** Section labels are crisp `12.5–13pt` semibold in readable slate/silver ink, primary metrics are monumental (`46pt` tabular), and rows breathe generously (`46–48pt`).
- **One grouped surface per block, never nested boxes.** Use `XCastSurface.elevated` for unified instrument blocks (the search pill, Now Playing console, unified hairline-divided stat bar, live graph panel, grouped process table). Never nest a card inside a card.
- **Earned semantic color only.** Icons and chrome are monochrome. Color appears strictly for meaning: nominal green, elevated amber, critical red, primary telemetry blue, and subtle localized album artwork glow.
- **Equal Light and Dark craft.** Both appearances have dedicated smoked/frosted glass tints, elevated card fills, specular borders, and ambient shadows.

## 2. Surfaces & Materials

| Layer | Dark Mode | Light Mode | Usage |
|---|---|---|---|
| Sheet Backdrop (`XCastSurfaceView`) | `NSGlassEffectView` `.regular` + obsidian tint `rgb(15,15,18) @ 78%` | `NSGlassEffectView` `.regular` + alabaster tint `rgb(245,245,248) @ 84%` | Launcher (`24pt` radius), Monitor popover (`22pt` radius), Mini Player (`18pt` radius) |
| Elevated Surface (`XCastSurface.elevated`) | `rgb(32,32,37) @ 92%` + top specular hairline | `#FFFFFF @ 94%` + `0.5pt` hairline + soft drop shadow | Search pill, Now Playing console, active sidebar pill, unified StatStrip, graph frame, process table |
| Control Plate (`XCastSurface.control`) | `rgb(45,45,51) @ 90%` | `rgb(232,232,237) @ 95%` | Tesla circular quick-controls, command icon circles, secondary pill buttons |
| Inverted CTA (`XCastSurface.invertedFill`) | `#FFFFFF` fill / `#09090B` ink | `#09090B` fill / `#FFFFFF` ink | Play/Pause hero circle, primary launcher CTA, hovered quick-control circle, selected command icon |
| Selection Row (`XCastSurface.selectionFill`) | `white @ 11%` | `black @ 6.5%` | Selected list rows |
| Structural Hairline (`XCastHairline`) | `white @ 9%` (`0.5pt`) | `black @ 8%` (`0.5pt`) | Section splits, internal stat dividers, process row dividers |

## 3. Color System

### Ink Hierarchy
- **Primary** (`.primary`): Pure crisp white (Dark) / jet black (Light) for headlines, hero metrics, and primary labels.
- **Secondary** (`XCastSurface.secondaryInk`): `#9E9EA8` (Dark) / `#5C5C66` (Light) — readable labels, subtitles, section titles, inactive symbols.
- **Muted** (`XCastSurface.mutedInk`): `#6B6B75` (Dark) / `#8A8A94` (Light) — timestamps, keycaps, subtle metadata.

### Semantic Status (`XCastStatus`)
- **Nominal / Live** (`XCastStatus.nominal`): `#28C864` — playing indicator, healthy dot, positive state.
- **Elevated / Warning** (`XCastStatus.elevated`): `#F5A623` — warm thermal / elevated load / Awake active.
- **Critical / Alert** (`XCastStatus.critical`): `#F04438` — heavy load / thermal alert / recording / destructive.
- **Telemetry Primary** (`XCastStatus.telemetry`): `#3B82F6` — primary live usage gauge and curve.

## 4. Iconography

- **Sculpted monochrome plates, zero rainbow tiles.** Launcher quick-controls use `40×40pt` tactile circles (`XCastSurface.control`, inverting on hover). Command rows use `32×32pt` circular monochrome plates (inverting on selection). Real app icons render natively at `28×28pt`.
- **Clean SF Symbols**: `.medium` weight, consistent sizing (`15–17pt`), `.hierarchical` or `.monochrome` rendering.

## 5. Typography Scale

Use SF Pro (`.default`) throughout with `.monospacedDigit()` on every live readout, timer, count, and percentage. Use `.monospaced` only for code, IP addresses, or raw text previews.

| Role | Size | Weight | Tracking | Notes |
|---|---|---|---|---|
| Hero Telemetry | `46pt` | `.medium` | `-1.4` | System Monitor primary readout (`24%`, `18.4 GB`, `46°C`) |
| Display Title | `20–22pt` | `.semibold` | `-0.4` | Workspace titles, full Media track title |
| Search Input | `17pt` | `.medium` | `-0.15` | Sculpted Uber-style search pill |
| Stat Figure | `17pt` | `.semibold` | `-0.3` | Unified `StatStrip` column values |
| Card Title | `16pt` | `.semibold` | `-0.25` | Now Playing track title, Popover header |
| Primary Row | `14pt` | `.medium` / `.semibold` | `0` | Launcher results, Monitor rail items |
| Secondary / Artist | `12.5–13pt` | `.regular` / `.medium` | `0` | Artist, subtitles, section headers, process names |
| Micro / Timestamp | `11pt` | `.medium` | `0` | Scrub timestamps, keycaps, stat labels |

## 6. Spacing & Radii

- **Window radii**: Launcher `24pt`, Popover `22pt`, Mini Player `18pt`, all `.continuous`.
- **Inner radii**: Elevated consoles/blocks `16pt`, Search pill `13pt`, Selected rows `12pt`, Small controls `10pt`.
- **Launcher dimensions**: `800 × 560pt`, search header `68pt`, footer `42pt`, standard row `48pt`.

## 7. Signature Surface Patterns

### Launcher
- Sculpted `44pt` elevated search pill inside a `68pt` breathing header (Uber "Where to?" clarity).
- Tesla quick-control strip at home: evenly spaced `40×40pt` monochrome circles that invert to high-contrast stark white/black on hover, with concise labels underneath.
- `48pt` result rows with `32×32pt` circular monochrome icon plates (inverting on selection) and a stark inverted primary CTA pill in the footer.

### Now Playing Card
- `116pt` sculpted elevated media console (`16pt` radius) with localized artwork edge glow, `80×80pt` artwork, `16pt` track title, interactive capsule scrubber with elapsed/remaining tabular timestamps, and a `44pt` stark inverted Play/Pause hero circle.

### System Monitor
- **Launcher Workspace**: `206pt` Tesla left navigation rail (`44pt` rows, elevated active pill) + right telemetry canvas with `46pt` hero readout, `8pt` capsule gauge bar, unified hairline-divided elevated `StatStrip`, `116pt` smooth Bezier live area graph with glowing endpoint dot, and grouped elevated Top Apps table.
- **Menu Bar Popover**: `372pt` smoked/frosted Liquid Glass floating sheet with bold `"System"` header, live status pill, circular header action buttons, `46pt` collapsible rows with `6pt` gauges, and sculpted elevated expanded detail wells.

## 8. Motion & Interaction

- **Springs**: `.snappy(duration: 0.16, extraBounce: 0)` for selections, tab switches, and expansions.
- **Tactile Controls**: `.easeOut(duration: 0.12)` for inverted hover snaps and `1.05x` scale on circular controls.
