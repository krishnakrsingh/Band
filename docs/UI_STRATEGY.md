# H59 — UI Strategy & Benchmark

## Goal

Build the **best-looking band companion app available on Android**, using Apple's
Human Interface Guidelines as the quality bar — without copying any competitor's
interface. Competitor UI is explicitly **not** a reference; only their feature
set is useful input.

---

## Why a budget watch app usually looks bad

Typical companion apps for cheap bands fail in the same predictable ways:

- Cluttered dashboards with 8–12 competing cards above the fold.
- Rainbow gradients, neon accents and oversized rounded buttons.
- Fake "medical" chrome — heartbeats, pulses, rings, glows used as decoration.
- Tiny 11px labels and 32px tap targets.
- Material widgets that look nothing like the polished iOS/Apple Health reference.
- Ads, upsell banners and gamified streaks interrupting data.

**We win by subtraction.** Fewer elements, correct typography, generous spacing,
real controls, and data that is actually true.

---

## The design system (exact spec)

### Typography
Apple HIG type ramp, rendered in **Inter variable** (closest free analogue to SF Pro;
Flutter's default Roboto is visually wrong for this).

| Style | Size | Weight | Use |
|---|---|---|---|
| Large Title | 34 | 400 | Nav bar, collapses on scroll |
| Title 1 | 28 | 400 | Section hero |
| Title 2 | 22 | 400 | Card headline |
| Title 3 | 20 | 600 | Sub-headline |
| Headline | 17 | 600 | Row emphasis |
| Body | 17 | 400 | Primary text |
| Subhead | 15 | 400 | Secondary text |
| Footnote | 13 | 400 | Captions, metadata |
| Caption | 11 | 400 | Axis labels |
| Metric | 32 | 400, tabular | Data figures (never 70pt) |

### Layout
- 16pt side margins.
- 8pt grid: 4 / 8 / 12 / 16 / 24 / 32.
- 44pt minimum tap targets.
- 10pt grouped-card radius, 12pt tinted-card radius, 14pt sheets.
- 12pt gaps between cards, 24pt between sections.
- Hairline separators inset to 16pt.

### Colour
- Semantic system colours from `CupertinoColors` so dark mode is automatic.
- Accent (blue) only for: selection, navigation actions, links, active tab.
- Status colours only for meaning: red = heart, green = battery/OK, orange = goal line.
- Apple Health-style tinted washes for pinned metric cards (soft red/blue/indigo/green).
- No gradients except a subtle 28%→0% fade under trend lines.

### Navigation
- Large title in the nav bar; cross-fades to a small centred title on scroll.
- Nav-bar **text buttons** for Sync / Connect — there is no Android FAB.
- iOS 26-style **floating centred pill tab bar** with translucent material and
  soft shadow; tab shell reserves space so content is never clipped.
- Native `CupertinoPageRoute` push transitions on detail screens.

### Controls
Real Cupertino widgets, not lookalikes: `CupertinoSwitch`, `CupertinoSlider`,
`CupertinoSegmentedControl`, `CupertinoPicker`, `CupertinoButton`,
`CupertinoSliverNavigationBar`. Icons are SF-Symbol-shaped `CupertinoIcons`.

### Data display
- Compact pinned tiles with glyph, label, figure, unit and sparkline — the Apple
  Health "Favorites" pattern.
- Plain-language Highlights headline ("A good night of sleep") instead of a wall of numbers.
- Smooth line charts and rounded bar charts drawn with `CustomPainter` for exact
  control over stroke weight, curve and fade.
- Missing data renders as a muted tertiary dash — never a fabricated zero.

### Motion & feel
- Haptic `selectionClick` on meaningful taps (toggleable in Settings).
- 0.45 opacity pressed states, native route animations, no bounce/gimmick motion.
- Charts and figures update in place as live HR arrives.

### Accessibility
- 17pt body minimum, 11pt absolute minimum.
- Every interactive row has a text label.
- Full dark mode via semantic colours.
- Dynamic Type sizing is a follow-up, not a launch blocker.

---

## Signature screens

1. **Today** — the proof screen. Four tinted Health-style tiles, a quiet weekly
   step chart with a dashed goal line, and three grouped quick actions. No clutter.
2. **Insights** — real segmented controls, a smooth chart, and four statistics.
3. **Band** — small status card with battery ring, one clear primary action.
4. **Settings** — inset grouped rows and authentic switches/sliders; feels like iOS Settings.
5. **Metric detail** — big honest figure, chart, source and last-sync provenance.

---

## What we will not do

- No Material 3 widgets, bottom sheets with drag handles, or FABs.
- No animated heart emojis, pulsing glows, neon gradients or confetti.
- No fake data presented as real.
- No ads, upsells or streak gamification.

---

## Benchmark targets

| Metric | Target |
|---|---|
| Time to first meaningful screen | < 1.5 s on Galaxy S25 |
| Scroll / chart frame rate | 60 fps, no jank on 7-day charts |
| Tap target size | ≥ 44 pt everywhere |
| Text contrast | WCAG AA on both light and dark |
| Screens with clipped content behind tab bar | 0 |
| Crash / runtime error count on walkthrough | 0 |

---

## Verification method

1. `flutter analyze` must be clean.
2. Release/debug APK installed on the **real Galaxy S25 with the band worn**.
3. Walk all flows A–H from `PRODUCT.md` on hardware, capturing screenshots.
4. Repeat in dark mode.
5. Compare screenshots against the spec above — not against any competitor.
