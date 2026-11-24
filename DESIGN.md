# XCast Design System

XCast is a native macOS command surface and utility suite built on **Apple Liquid Glass** and the **calm, precision craft of Tesla and Uber**. Every screen should feel like a single machined instrument — never a stack of widgets or boxed cards thrown together.

This document is the standing design authority for every UI change in XCast.

## 1. Core Principles

- **One calm canvas, never nested boxes.** The window itself is a floating Liquid Glass sheet (`XCastSurfaceView`). Inside it, structure comes from typography, spacing, alignment, and crisp `0.5pt` hairlines — not wrapping every row, sidebar item, and stat in translucent boxes.
- **Earned color only.** Default to monochrome ink (`primary`, `secondary`, `tertiary`) on adaptive Liquid Glass. Color is reserved strictly for *meaning*: live playback or recording state, semantic health (`nominal`, `elevated`, `critical`), primary confirmation actions, or atmospheric album art bleed. Never decorate rows, rails, or navigation tabs with candy-colored icon tiles.
- **Hero-first hierarchy.** Every view has one unmistakable focal point (the search prompt in the Launcher, album art and track in Now Playing, the primary live telemetry figure in System Monitor). Everything else recedes into quiet, scannable precision.
- **Equal Light and Dark craft.** Never tune for Dark mode and leave Light mode washed out. Use adaptive semantic colors, system materials, and color-scheme-aware hairline and fill opacities so both appearances maintain ≥ 4.5:1 body contrast and crisp edge definition.
- **Tactile speed.** XCast is keyboard-first and live. Transitions are short, physical springs (`0.14–0.18s`, zero bounce). Numerals that update live always use `.monospacedDigit()` so layouts never jitter.

## 2. Surfaces & Materials

| Layer | Implementation | Usage |
|---|---|---|
| Floating Sheet | `XCastSurfaceView` (`NSGlassEffectView` `.regular` on macOS 26+, `.hudWindow` fallback) | Launcher panel (`22pt` radius), Monitor popover (`20pt` radius), Mini Player (`18pt` radius) |
| Floating Popover / Overlay | `.xcastGlassSurface(cornerRadius:)` (`.glassEffect(.regular)` on macOS 26+) | Action Panel (`14pt` radius), floating pills, elevated controls |
| Selection / Active Row | Adaptive subtle ink fill (`primary` 9% dark / 7% light) + `0.5pt` hairline | Selected launcher row, active sidebar item, hovered interactive pill |
| Elevated Inset Well | `XCastSurface.wellFill` (`primary` 4% dark / 3.5% light) + `0.5pt` hairline | Only for true hero artifacts (Now Playing card, Calculation card, Graph frame) — never stacked inside another well |
| Structural Divider | `XCastHairline` (`0.5pt`, `primary` 10% dark / 8% light) | Header/footer separation, sidebar split, stat column dividers, process list separators |

**Hard rule:** Never place a bordered card inside another bordered card, and never wrap sidebar rows or key-value stats in individual boxes.

## 3. Color System

### Ink Hierarchy
- **Primary** (`.primary`): Headlines, primary figures, row titles, active icons.
- **Secondary** (`.secondary`): Subtitles, inactive nav icons, secondary labels, tabular values at rest.
- **Tertiary** (`.tertiary`): Section labels, timestamps, keyboard hints, inactive metadata.

### Semantic Status (`XCastStatus`)
- **Nominal / Live** (`XCastStatus.nominal`): `#28C864` — active playback, healthy system dot, positive confirmation.
- **Elevated / Warning** (`XCastStatus.elevated`): `#F5A623` — high CPU/memory/temperature warning, Awake active state.
- **Critical / Alert** (`XCastStatus.critical`): `#F04438` — severe load, recording indicator, destructive action.
- **Telemetry Primary** (`XCastStatus.telemetry`): `#3B82F6` (refined cool blue) — primary data series when a single accent graph line is needed.

### Telemetry Graphs
Keep multi-series charts restrained and legible on both Light and Dark glass:
- **Primary series**: `XCastStatus.telemetry` or monochrome `.primary` ink.
- **Secondary series**: Muted slate (`Color.primary.opacity(0.45)`) or desaturated semantic tone.
- **Health coloring**: Bars and status dots shift from monochrome/telemetry to `elevated` (warn) and `critical` (bad) only when crossing thresholds.

## 4. Iconography

- **Clean SF Symbols, no rainbow badges.** Navigation tabs, launcher command rows, and sidebar rails use monochrome SF Symbols (`weight: .medium`, `.hierarchical` or `.monochrome` rendering) at `14–16pt` directly on the surface.
- **Real app & file icons** render at `24pt` with high-quality interpolation and no artificial frame.
- **Prominent circular controls** (e.g., Play/Pause) use high-contrast inverted ink (`.primary` fill with background-colored glyph) and crisp circular hit targets.
- **Avoid `XCastIconBadge` in new and redesigned surfaces.** Where legacy views still call `XCastIconBadge`, it defaults to a quiet monochrome treatment rather than saturated colored squares.

## 5. Typography Scale

Use SF Pro (`.default`) for UI copy and `.monospacedDigit()` on all dynamic numbers, percentages, durations, counts, and telemetry. Use `.monospaced` only for code, IPs, paths, or raw text previews.

| Role | Size | Weight | Tracking | Notes |
|---|---|---|---|---|
| Hero Metric | `34pt` | `.semibold` | `-0.8` | Primary System Monitor readout (`24%`, `18.4 GB`, `46°C`) |
| Display Title | `20–22pt` | `.semibold` | `-0.4` | Workspace headlines, full Media track title |
| Search Input | `19pt` | `.regular` | `-0.2` | Launcher search prompt |
| Card / Hero Title | `14.5pt` | `.semibold` | `-0.15` | Now Playing track title, section headline |
| Primary Row | `13.5pt` | `.medium` (selected) / `.regular` | `0` | Launcher results, sidebar items |
| Stat Value | `15pt` | `.semibold` | `-0.2` | Hairline-divided `StatStrip` readouts, tabular digits |
| Secondary / Subtitle | `12pt` | `.regular` | `0` | Artist/album, subtitles, process names |
| Section / Group Label | `11pt` | `.semibold` | `+0.2` | Quiet `.tertiary` label, more space above (`14–16pt`) than below (`6pt`) |
| Micro / KeyCap | `10.5pt` | `.medium` | `0` | Keyboard hints, timestamps, chart legends |

## 6. Spacing & Radii

- **Base grid**: `4pt` / `8pt` increments.
- **Window radii**: Launcher `22pt`, Popover `20pt`, Mini Player `18pt`, all `.continuous`.
- **Inner radii**: Hero card `14pt`, Popover menu `14pt`, Selected row `10pt`, Control pill `8pt`.
- **Window chrome**: Search header `56pt` tall (`18pt` horizontal padding); Footer `38pt` tall (`16pt` horizontal padding).
- **List rows**: `42pt` standard height, `12pt` horizontal padding inside an `8pt` outer gutter.
- **Detail views**: `20pt` outer padding, `18pt` section rhythm.

## 7. Signature Surface Patterns

### Launcher
- Single Liquid Glass sheet (`780 × 540pt`).
- **Search header**: Generous `56pt` bar, crisp `19pt` input, zero visual clutter.
- **Home strip** (when at root with empty query): One slim, borderless horizontal workspace rail (monochrome icon + label, subtle pill hover, quiet `⌘1–⌘7` shortcut revealed softly) plus floating Liquid Glass live status capsules only when an activity is running.
- **Result rows**: Clean `42pt` rows with crisp selection highlight, monochrome symbol icons, right-aligned tabular accessories.
- **Footer**: Quiet `38pt` strip with `0.5pt` top hairline, minimal breadcrumb left, primary action + `Actions ⌘K` right.

### Now Playing Card
- `88pt` tall hero card inside the Launcher list with `14pt` continuous corners.
- **Atmospheric artwork bleed**: Deeply blurred (`42pt`) album art subtly washed behind the card (`0.12` light / `0.22` dark) with crisp hairline edge so text remains effortlessly legible.
- **Artwork**: `58×58pt` (`11pt` radius) with soft physical shadow and `0.5pt` specular inner ring.
- **Metadata**: Confident `14.5pt` track title, `12pt` artist/album subtitle, live playing status dot + tabular elapsed/total duration.
- **Controls**: Generously spaced monochrome transport buttons with a high-contrast circular Play/Pause hero button and an interactive scrubbable capsule progress track inset cleanly along the bottom.

### System Monitor
- **Launcher Workspace**: Calm `216pt` borderless left rail (monochrome symbol, title, right-aligned tabular reading; clean pill selection) + `0.5pt` vertical hairline + spacious right detail canvas.
- **Detail Canvas**: Hero `34pt` tabular reading + sleek `4pt` progress bar → hairline-divided typographic stat row (no stat boxes) → tall, clean `68pt` live area graph → scannable hairline-separated process list.
- **Menu Bar Popover**: Borderless `356pt` Liquid Glass floating panel (`XCastSurfaceView`), quiet top health line (status dot + plain text, no loud colored banner), crisp collapsible rows, and hairline-separated expanded details.

## 8. Motion & Interaction

- **Springs**: `.snappy(duration: 0.16, extraBounce: 0)` for selections, expansions, and popovers.
- **Hover / Press**: `.easeOut(duration: 0.12)` for subtle fill and `1.04x` tactile scale on primary circular buttons.
- **No decorative loops**: Never pulse, bounce, or animate idle chrome. Motion only communicates state change or live data progression.
