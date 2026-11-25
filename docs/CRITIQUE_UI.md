# UI/UX Critique — H59 Band app

**Scope reviewed:** `lib/ui.dart`, `lib/screens.dart`, `lib/features.dart`, `lib/theme.dart`, and screenshots `f_today2.png`, `f_insights.png`, `f_track.png`, `f_sleep2.png`, `f_onboard.png`.

**Brief used as the yardstick:** borderless · white background · black buttons · colour **only** for data (graph lines, chart series, ring progress). Apple-level quality; the user already rejected "ugly boxy" work.

---

## Verdict — 3 / 10

| Dimension | Score | Note |
|---|---:|---|
| Brief fidelity (white / black / borderless / data-only colour) | 4/10 | White canvas and black primary buttons are mostly right; blue is everywhere it should not be. |
| Visual craft & spacing | 3/10 | Misaligned section insets, magic-number gaps, floating dashes, invisible chart. |
| Empty states | 2/10 | A 32pt dash in a 300px void is not an empty state. |
| Dark mode | 2/10 | Hardcoded white boxes and black controls invert into invisible UI. |
| Accessibility / contrast | 3/10 | Tertiary text at ~1.7:1, sub-44pt text buttons, no chart semantics. |
| Cross-tab consistency | 4/10 | Five tabs share type tokens but disagree on action colour, placeholder language and separator weight. |

The app has a coherent *token layer* (`IosType`, `IosSpace`, `IosColor`). It does not yet have a coherent *screen layer*. The dominant failure is that the design system says "colour is for data" while the implementation uses system blue for navigation, controls, icons and onboarding, and uses a dash for almost every state.

Only two things clearly satisfy the brief and are worth keeping: the black full-width `IosButton` (`lib/ui.dart:304-318`, visible as "Continue" in `f_onboard.png`, "Add nap" in `f_sleep2.png`) and the borderless active-tab treatment (`lib/ui.dart:589-601`, black icon + black label, no pill/background).

---

## P0 — Blocking. Fix before this ships.

### P0-1. System blue is the app's second colour. It is in navigation, controls, icons and onboarding.
**Where**
- `f_sleep2.png`: bright blue back chevron `<` at top-left. Produced implicitly by `CupertinoSliverNavigationBar` in `lib/ui.dart:31-42`; `IosPage.leading` exists (`lib/ui.dart:16`) but **no screen ever supplies it**.
- `f_insights.png`: blue 1px outline around the metric segmented control and the D/W/M control. Source sets `borderColor: CupertinoColors.transparent` at `lib/screens.dart:395` and `:446`, but the captured build visibly renders blue borders — either the build is stale or a theme override wins. The shipped visual is what matters.
- `f_today2.png` + `f_track.png`: nearly every row icon is blue. Cause: `lib/ui.dart:141` — `Icon(icon, color: iconColor ?? IosColor.blue)`. The "Insights", "Reminders", "Focus", "Sleep detail", "Sport", "Activity rings", "Alarms", "Find band" rows inherit blue.
- `lib/screens.dart:707`: Band tab's **Sync** is `IosColor.blue`, while Today's Sync (`:89`) and Insights' Sync (`:385`) are black. Same action, three different colours.
- `f_onboard.png`: blue gauge icon and blue active page dot.
- `lib/screens.dart:557-592`: Track "Add data" icons use orange/indigo/teal/green for *navigation*, not data.

**Why it fails:** The brief permits colour only for data series. A back button, a tab-equivalent row icon and a segmented control are chrome, not data. Blue chrome is also the generic Flutter/iOS default, which is exactly the "not Apple-level" look the user rejected — Apple Health uses monochrome chrome with colour confined to rings and graphs.

**Exact fix**
1. In the app's `CupertinoThemeData`, set `primaryColor: const Color(0xFF000000)` and `applyThemeToAll: true` so all implicit chevrons, segmented tints and picker accents become black.
2. In `IosPage` (`lib/ui.dart:31-42`) add `automaticallyImplyLeading: false` and pass an explicit black leading when a route can pop; do not rely on the default.
3. `lib/ui.dart:141`: change to `color: iconColor ?? IosColor.label(context)`. Delete `iconColor` overrides on navigation rows in `lib/screens.dart:231,238,245,632,637,643,649,655,661,666` and `lib/features.dart:1080,1088,2092,2115,2726`. Keep data colours only on charts/rings/sparks.
4. Replace both `CupertinoSegmentedControl`s in `lib/screens.dart:392-413` and `:443-464` with the existing borderless `_PillSelector` pattern from `lib/features.dart:185-229` (black active pill, transparent inactive, no border). Do the same for `lib/screens.dart:931-949`, `lib/features.dart:1772-1789`, `lib/features.dart:2058-2077`.
5. `lib/screens.dart:707`: use `IosColor.label(context)` like every other Sync action.
6. Onboarding: black gauge icon, black active page dot (`f_onboard.png`).

---

### P0-2. The Insights chart is empty when there is data to show, and there is no empty state when there isn't.
**Where**
- `f_insights.png`: between "average" (~y480) and the weekday labels (~y940) there is a ~460px blank white region. No line, no gridlines, no axis, no message.
- `lib/ui.dart:373`: `_LinePainter.paint` returns immediately when `values.length < 2` — **before** the hairlines at `:382-388` are drawn. So zero/one-point data yields a completely blank canvas.
- `lib/screens.dart:351`: Steps values come from `v.days`, which is empty in the captured state.
- `lib/screens.dart:468-474`: a 150px `TrendChart` is unconditional.
- `lib/screens.dart:471-473`: the D/W/M selector changes **only the x-axis label list**, never `values`. It is a non-functional control.

**Why it fails:** A health app whose hero chart is blank fails at its single most important job. Floating weekday labels with no plotted line imply a rendering bug, not "no data". The dead D/W/M control is deceptive. Apple HIG: controls must change state/result, and empty content must explain itself.

**Exact fix**
- `lib/ui.dart:373`: do not early-return before drawing. Draw the three gridlines unconditionally, then draw the series only when `values.length >= 2`. When empty, pass an `emptyLabel` into `TrendChart` and render a centred 15pt secondary message ("No steps recorded yet") in the same 150px box.
- Add y-axis value labels (at least max and min) so the line has a scale; currently the chart is unreadable even *with* data.
- `lib/screens.dart:342-357`: make `_values` actually slice by `_range` (D = last 24 hourly samples from `hrHistory`, W = 7 days, M = `v.days`), and pass real labels. Remove the control entirely if the data does not exist yet — never ship a decorative control.
- `lib/screens.dart:471-473`: stop hardcoding `['M','T','W','T','F','S','S']` for every range.

---

### P0-3. Fabricated zeros directly contradict the app's own stated honesty rule.
**Where**
- `lib/features.dart:12-14`: comment + constant say "Never substitute a fabricated zero for missing data" and define `kNoData = '—'`.
- `lib/screens.dart:11-12`: a second, independent `kNoData`/`_num` implementation.
- `lib/screens.dart:373-376`: `fmt()` returns `x.round().toString()` for every metric except sleep → empty sums render as `0`.
- `f_insights.png`: "average 0" and Statistics rows Average/Highest/Lowest/Total all `0`.
- `lib/screens.dart:506-508`: static insight text "Your steps is fairly steady across the last week. Keep your routine going…" is shown with zero records. Grammatically wrong and factually invented.
- `lib/screens.dart:600-606`: "Evening walk · Yesterday · 34 min · 3.1 km" is a hardcoded sample row in Track's "Recent entries", sitting next to two honest `—` rows.
- `lib/screens.dart:1111`: Detail screen's fallback series is `<double>[78, 80, 79, 82]` for any unknown metric, drawn as a real-looking trend.

**Why it fails:** In a health app a displayed `0` is a clinical claim. This is both an integrity failure and a consistency failure: the same app uses `—` on Today, Track and Sleep but `0` on Insights.

**Exact fix**
- `lib/screens.dart:373-376`: `if (values.isEmpty) return _kNoData;` inside `fmt`, and hide the entire Statistics section (`lib/screens.dart:480-493`) when `values.isEmpty`.
- `lib/screens.dart:505-516`: show a data-driven insight or an explicit "Not enough data yet" empty state; delete the fixed "fairly steady" sentence.
- `lib/screens.dart:600-606`: derive the recent row from `store.vitals`; if no workouts exist, render one `IosRow(title: 'No entries yet', subtitle: 'Log an activity to see it here')`.
- `lib/screens.dart:1110-1114`: replace the fabricated battery trend with `values = const <double>[]` and the shared empty chart state.
- Consolidate the duplicate `kNoData` into one token (put it in `theme.dart`).

---

### P0-4. Empty states are a giant dash floating in dead white space.
**Where**
- `f_sleep2.png`: a 32pt `—` at y≈320, then "No sleep session recorded" at y≈390, then "Timeline unavailable — no session data" at y≈465, then ~150px of nothing before STAGES. The whole header block is ~300px for zero information.
- `lib/features.dart:542-555`: `session == null ? kNoData : session.durationLabel` using `IosType.metric`.
- `lib/features.dart:568-571`: the timeline empty line uses tertiary text.
- `lib/ui.dart:229-233`: `MetricCard` renders `value == '—'` at `IosType.title2` (22pt) tertiary; `f_today2.png` shows four cards whose only "value" is a faint short horizontal line.
- `f_today2.png`: Highlights headline "Your week at a glance" + "Connect your band to start collecting data." then a large blank gap where the missing `StepsChart` would be (`lib/screens.dart:206-220` conditionally omits it).

**Why it fails:** A dash at 22–32pt reads as a broken divider, not a value. It also wastes the most valuable vertical real estate on the screen. HIG empty states should state what is missing, why, and the single next action.

**Exact fix**
- Create one `IosEmptyState(icon, title, message, actionLabel, onAction)` in `lib/ui.dart`: centred, 20pt semibold title, 15pt secondary one-line message, optional black `IosButton`, total height ~180.
- `lib/features.dart:542-571`: replace the header block with `IosEmptyState(title: 'No sleep recorded', message: 'Connect your band or log a session to see your stages.', actionLabel: 'Add nap'...)` when `session == null`.
- `lib/ui.dart:229-233`: do not render the dash in `metric`/`title2`. Render `IosType.body` secondary text "No data" and keep the metric slot visually quiet, or render the whole card in the empty variant.
- `lib/screens.dart:206-220`: when `recent.isEmpty`, show the empty-state component instead of leaving a hole.

---

### P0-5. Dark mode is structurally broken.
**Where**
- `lib/ui.dart:219`: `decoration: const BoxDecoration(color: CupertinoColors.white)` — `MetricCard` stays a white rectangle inside `IosPage`'s black canvas (`lib/ui.dart:28`). This is the "boxy" look the user rejected, but only visible in dark mode.
- `lib/screens.dart:392-395, 443-447, 931-935` and `lib/features.dart:1773-1776, 2059-2062`: `selectedColor: black`, `unselectedColor: white`, `pressedColor: systemGrey5` are hardcoded. In dark mode the resolved label text is white on a white unselected segment → invisible.
- `lib/screens.dart:893-900, 1062-1065`; `lib/features.dart:99-103, 154-161, 1409-1416`: sliders, switches and black day pills use literal `CupertinoColors.black`. On a black background they disappear.
- `lib/features.dart:185-229`: `_PillSelector` active pill is `CupertinoColors.black` — invisible against black.
- `lib/ui.dart:623-630`: `ToastPill` is hardcoded black; in dark mode it has no visible boundary.
- `lib/ui.dart:382-384, 530`: `CupertinoColors.systemGrey5` is assigned to a `Paint` without resolving it for the current brightness → chart gridlines and ring tracks keep a light value on black.
- `lib/theme.dart:56-59`: `IosColor.floatingBar` (a properly adaptive token) is defined and never used.

**Why it fails:** The Settings screen offers a Dark mode (`lib/screens.dart:927-952`), so this is a shipped user-facing option, not a theoretical state. White cards on black also break the "no boxes" rule.

**Exact fix**
- `lib/ui.dart:217-220`: delete the `BoxDecoration` entirely; let the canvas show through.
- Replace every hardcoded black/white control colour with `adaptive(context, CupertinoColors.black, CupertinoColors.white)` from `lib/theme.dart:10` (and the inverse for text), including the segmented controls, sliders, switches, pills, day circles and toast.
- Resolve chart/ring greys: `CupertinoDynamicColor.resolve(CupertinoColors.systemGrey5, context)` (pass `context` into the painters or pass a resolved `Color`).
- Use or delete `IosColor.floatingBar`, `blueWash…purpleWash`, `IosRadius.card`, `IosRadius.sheet` — they are abandoned styling remnants.

---

### P0-6. Text contrast fails WCAG AA in the most important places.
**Where**
- `lib/features.dart:178-180`: `_Footnote` uses `IosType.caption` (11pt) with `IosColor.tertiary` — ~1.7:1 on white. Used on Vitals, Sleep, Sport, Alarms, Find, Device, Data, AI, Permissions.
- `lib/features.dart:568-571`: "Timeline unavailable — no session data" — same tertiary/11pt.
- `lib/ui.dart:174-176`: chevrons are size 15 at `IosColor.tertiary` — effectively invisible.
- `lib/ui.dart:135, 232, 268-269`: separators at `0.35` opacity and placeholder labels at tertiary.
- `lib/screens.dart:78-81`: "Connect" is secondary grey; `:107-108` "Edit" is secondary; `f_onboard.png`: "Skip" is secondary.
- `lib/features.dart:179` uses `height: 1.45` with 11pt, making lines airy but still unreadable.

**Why it fails:** Apple HIG and WCAG both require meaningful text to be legible; 11pt tertiary is decorative at best. "Connect", "Edit", "Skip" are actions — they must read as actions.

**Exact fix**
- `_Footnote` (`lib/features.dart:178-180`): `IosType.footnote` (13pt) with `IosColor.secondary(context)`; reserve tertiary for truly decorative text only.
- All empty/missing-data messages: `IosColor.secondary`, 15pt minimum.
- Action labels: `IosColor.label(context)`, 17pt body/headline, never secondary.
- Chevrons: size 16–18 at `IosColor.secondary`, or replace with an accessible `Semantics(label: 'Open …')` button.
- Separators: `IosColor.separator(context)` at full opacity, 0.5px — the current 0.35 multiplier produces a near-invisible line.

---

### P0-7. The tab bar is not borderless and contradicts its own doc comment.
**Where**
- `lib/ui.dart:548` says "Flat, **borderless** tab bar on the white canvas", but `lib/ui.dart:582-584` adds `Border(top: BorderSide(..., width: 0.5))`. Visible in every screenshot as a full-width hairline above the tabs.
- `lib/ui.dart:44`: bottom spacer is a magic `116`, unrelated to the tab bar's `62 + bottomInset` (`:578`). On devices with a 0 inset that leaves 54px of dead space; with a 34px inset the clearance is only 20px.
- `lib/ui.dart:560-569`: `gauge` for a tab labelled "Band" and `square_grid_2x2_fill` for "Track" are semantically wrong (a gauge is a speedometer; a grid means app catalogue).

**Why it fails:** The brief explicitly says borderless. A hairline plus a hardcoded offset is the residue of a floating card design. Tab icons should communicate their tab at a glance.

**Exact fix**
- Delete the `decoration` at `lib/ui.dart:580-585`. If separation is needed at all, let content spacing do it.
- Define `static const double tabBarHeight = 62;` in `FloatingTabBar`, compute bottom spacer as `tabBarHeight + bottomInset + 24`, and use it at `lib/ui.dart:44`.
- Replace icons: Band → `CupertinoIcons.watch` (or a device glyph), Track → `CupertinoIcons.checkmark_circle` / `figure.walk`; keep Today/Insights/Settings.

---

### P0-8. Card-like remnants are still in the widget tree.
**Where**
- `lib/ui.dart:192-219`: `MetricCard` is a fixed 128px-high `Container` with a hardcoded white `BoxDecoration`, even though its doc comment says "no background, no border".
- `lib/features.dart:48-53`: five `*Wash` tokens; `lib/screens.dart:123,141,160,172,559,568,577,586,602,609,618` pass `wash:`/`iconWash:` values — **none are read by any widget**. `MetricCard.wash` (`lib/ui.dart:210`) and `IosRow.iconWash` (`lib/ui.dart:105`) are dead parameters.
- `lib/ui.dart:59,67`: `IosSection.color` is declared and never used.
- `lib/theme.dart:20-25, 56-59, 111-116`: `card`, `elevated`, `fill`, `bar`, `floatingBar`, `IosRadius.card`, `IosRadius.sheet` — unused surface/radius tokens from the rejected boxed design.

**Why it fails:** Dead styling APIs are how the "ugly boxy" version crawls back. In dark mode the leftover white `MetricCard` box becomes literally visible.

**Exact fix**
- Delete `wash`/`iconWash`/`color` parameters and every call site above. Delete the unused tokens. Remove `BoxDecoration` from `MetricCard`.
- If the section tint is ever wanted, implement it once in `IosSection` with `adaptive()` — not as per-row parameters nobody consumes.

---

### P0-9. Controls that do nothing, or do the wrong thing.
**Where**
- `lib/screens.dart:107-108`: "Edit" in Favorites is a plain `Text`, not a `CupertinoButton`; no `onTap`. It looks tappable in `f_today2.png`.
- `lib/screens.dart:562-592`: all four "Add data" rows (Workout, Sleep, Water, Mindfulness) call `store.addDemoWorkout`. Tapping "Water" records a workout.
- `lib/screens.dart:628-666`: "Add nap" ends in a dialog saying manual logging is not connected (`lib/features.dart:647-663`). The primary action on the Sleep screen is a no-op.
- `lib/screens.dart:471-473`: D/W/M does not change data.
- `lib/features.dart:1903-1924`: "Restore factory settings" has a destructive confirmation whose only outcome is a toast saying nothing happened.

**Why it fails:** HIG requires controls to do what their label says. Dead and mislabelled controls destroy trust faster than imperfect visuals.

**Exact fix**
- Either wire "Edit" to a real favourites reorder screen or remove it.
- Route each Track "Add data" row to its own feature screen (`sleep`, `water`, `mindfulness`, `sport`) via the existing `onFeature` callback.
- Remove "Add nap" until logging exists, or make it open a real time-entry sheet.
- Remove D/W/M until ranges are implemented.
- Replace "not available in this build" dialogs with disabled rows and an inline subtitle ("Requires band protocol") rather than inviting a tap.

---

### P0-10. Touch targets are far below 44pt.
**Where**
- `lib/screens.dart:67-90`: "Connect", "Sync" use `minSize: 0` and `padding: EdgeInsets.symmetric(horizontal: 4)` → roughly 24–32pt tall.
- `lib/screens.dart:107-108` "Edit", `lib/screens.dart:1224` "Add", `lib/screens.dart:513-518` Sleep "Sync", `f_onboard.png` "Skip": same pattern.
- `lib/ui.dart:171-176`: chevron glyph 15px inside a row that is at least 52px tall — the row is tappable, but the visible affordance is tiny and tertiary.
- `lib/features.dart:1398-1419`: 40×40 day circles — below 44.

**Why it fails:** Apple HIG minimum is 44×44pt. These are the primary navigation actions on every screen.

**Exact fix**
- For every bare text button use `CupertinoButton(minSize: 44, padding: const EdgeInsets.symmetric(horizontal: 12), ...)`. In a nav bar, prefer an icon button with a 44×44 hit area.
- Day circles: 44×44, keep the 40px visual as an inner `Container`.
- Add `Semantics(button: true, label: <action>)` where the label is not obvious.

---

### P0-11. No Dynamic Type support and no accessibility semantics on charts.
**Where**
- `lib/theme.dart:62-100`: every `TextStyle` has a fixed `fontSize`; no `MediaQuery.textScaler` or `apply` anywhere.
- `lib/screens.dart:155-159` etc.: subtitles use `maxLines: 1, overflow: ellipsis`; `lib/ui.dart:128` fixes rows at `minHeight: 52`.
- `lib/ui.dart:348, 449, 511`: `CustomPaint` charts/rings with no `Semantics`, no axis text, no alternative representation.
- `lib/features.dart:579, 709, 1507`: rings and timelines are also pure `CustomPaint`.

**Why it fails:** Accessibility settings will clip or truncate values and subtitles; VoiceOver users get nothing from the charts, which are the core content.

**Exact fix**
- Wrap the type ramp in a helper that applies `MediaQuery.textScalerOf(context)` (or set `textScaleFactor` on the app's `MediaQuery` and let rows grow via `minHeight` instead of fixed `height`).
- Replace `minHeight: 52` with `padding`-driven height so rows expand.
- Give every chart a `Semantics(label: 'Steps trend, 7 days, average <x>, highest <y>')` container and hide the raw painter with `excludeSemantics: true`; expose the same numbers in the Statistics rows (which already exist).

---

## P1 — Serious. Fix before polish.

### P1-1. Section inset mismatch — content does not line up.
**Where:** `lib/screens.dart:104-111`: `IosSection` already applies `md = 16`, then the Favorites child adds another `EdgeInsets.fromLTRB(sm = 12, …)`. Total left inset = **28px**, while Quick actions rows (`lib/screens.dart:226-259`) and every other section sit at **16px**. `f_today2.png` confirms it: heart-rate icon at x≈62, "Insights" icon at x≈34, but both section headers start at x≈34.

**Why:** A 12px jump between adjacent sections is visible and reads as sloppy alignment. Apple's inset grouped layouts use one consistent leading margin.

**Fix:** Set the Favorites padding to `EdgeInsets.symmetric(vertical: IosSpace.sm)` (zero horizontal). Also audit `lib/screens.dart:417-420, 497-498` where cards add their own `md` padding inside an `IosSection` that already pads `md` — producing 32px insets.

### P1-2. Typography ramp has errors and the wrong weight in places.
**Where**
- `lib/theme.dart:72-74`: `title3` is `fontWeight: w600`. Apple's 20pt title3 is regular/w400 (semibold is reserved for 17pt headline). Every device name and profile name inherits this (`lib/screens.dart:726-728, 863`).
- `lib/ui.dart:230-233`: empty metric uses 22pt `title2` while filled metric uses 32pt — two different ramps for the same slot.
- `lib/screens.dart:99-101`: date is `DateTime.now().toIso8601String().substring(0,10).replaceAll('-', ' / ')` → "2026 / 11 / 23". Raw ISO with spaces around slashes is developer output, not a human date.
- `lib/screens.dart:139`: "of 10000 goal" — no thousands separator.
- `lib/screens.dart:506`: "Your steps is fairly steady" — subject/verb disagreement.
- `lib/theme.dart:3-7` claims sizes/weights "follow Apple's HIG type ramp exactly"; `title3` contradicts the claim.

**Fix:** `title3 → w400`; use one metric size for filled and empty states (change colour, not size); format the date as `MMMM d` / `EEEE, MMMM d` via `DateFormat` or `intl`; format goals with `NumberFormat.decimalPattern()`; rewrite or delete the insight sentence.

### P1-3. Separator system is inconsistent across screens.
**Where:** `lib/ui.dart:135` uses `separator.withOpacity(0.35)` at 0.5px; `lib/screens.dart:1045-1046` uses full `separator` at 0.4px; `lib/features.dart:79-80` uses 0.35 again; the tab bar adds a third border at `:583`; the nav bar removes its border at `lib/ui.dart:41`.

**Why:** The same visual element has three weights. Combined with the near-invisible 0.35 alpha, lists lose structure.

**Fix:** One helper `IosColor.separator(context)` at 0.5px, full opacity, zero borders on chrome. Section headers use spacing, not lines.

### P1-4. Repeated all-caps section headers become visual noise.
**Where:** `lib/ui.dart:83-86` uppercases every section title. Track (`lib/screens.dart:554,598,629`) has three in a row; Settings (`:876,915,927,955,976,988`) has six. Sleep (`lib/features.dart:591,611,629`) has three.

**Why:** Every screen reads like a form. Apple uses sentence/title case for most grouped section headers; all-caps is appropriate for a single short "Favorites" label, not an entire page of them.

**Fix:** Pass a `style` or `uppercase` flag to `IosSection`; default to title case 13pt semibold secondary, reserve uppercase for the two or three truly categorical headers.

### P1-5. Chart series are unlabelled and goal lines have no legend.
**Where**
- `lib/ui.dart:366-431`: `_LinePainter` draws three gridlines, a gradient fill and a dot, but no y-values, no units, no accessible description.
- `lib/ui.dart:483-489`: goal is an orange dashed line with no legend anywhere in `f_today2.png`/Insights.
- `lib/features.dart:2583-2636`: activity rings use red/green/blue with a grey track at `gray.withOpacity(0.14)`; the Stand ring is always 0 (`lib/features.dart:2471`), so a third of the chart never renders.

**Fix:** Label at least min/max on the chart, add a "Goal —" legend chip beside the goal, and either remove the Stand ring or give it a real data source. Keep the series colours (that *is* legitimate data colour).

### P1-6. Two different AI report UIs with different presentation.
**Where:** `lib/screens.dart:296-337` shows a `CupertinoAlertDialog` with raw report text; `lib/features.dart:2236-2430` has a full `AiInsightsScreen` with inline report, suggestions and disclaimer. Both are reachable (Today → Insights → Intelligence, and Settings → Advanced → AI insights).

**Why:** Same feature, two visual languages; the dialog has no privacy disclaimer and dumps `recommendations.join('\n• ')` as unstyled text.

**Fix:** Remove the Insights-tile path (`lib/screens.dart:518-531`) or make it push `AiInsightsScreen`. One implementation only.

### P1-7. Reversed/hardcoded data in Track and Device screens.
**Where**
- `lib/screens.dart:600-606` fake "Evening walk" (see P0-3).
- `lib/features.dart:1021`: sport picker rows read `"$id · ${kSportTypes[id]}"` → users see "4 · Walk". Raw vendor IDs belong in diagnostics, not a picker.
- `kSportTypes` contains duplicates (e.g. `141/142` both "Kendo", `190/191` both "Snowboard", four "Football" entries) — visible as confusing repeated options.
- `lib/features.dart:1643-1651`: Device settings state (`_hrInterval`, `_brightness`, `_time24h`, …) is local and resets on every tab switch; the footnote at `:1930-1933` admits nothing is written to the band.

**Fix:** Show only names; deduplicate the catalog display list; move device settings into `AppStore` or disable the controls with an explanatory subtitle instead of pretending they persist.

### P1-8. Onboarding composition is 80% empty space and uses blue accents.
**Where:** `f_onboard.png`: first content appears at y≈680; the icon/title/body cluster ends at y≈1090; next element (page dots) is at y≈1630. That is ~680px blank above and ~520px blank below on an 852pt-tall canvas.

**Why:** The brief asks for Apple-level quality. Apple onboarding pages use a full-bleed illustration or a balanced hero; a small icon marooned in white with a blue dot reads as an unfinished placeholder.

**Fix:** Use a large centred monochrome device illustration/line drawing (~240pt), tighten the cluster to the vertical centre third (icon → title → one short paragraph), make page dots black/gray, and keep the black Continue button pinned 24px above the safe-area inset. Ensure "Skip" is a 44×44 black action.

### P1-9. Bottom spacer / toast can collide with the tab bar.
**Where:** `lib/ui.dart:622` positions `ToastPill` at `bottom: 80`; the tab bar is `62 + bottomInset` (`:578`). On a 34px-inset device the tab bar top is at 96px, so the toast's 42px body sits *behind* it.

**Fix:** `bottom: 62 + bottomInset + 12`, using the shared tab-bar constant.

### P1-10. "Connect" and connection status are duplicated and ambiguous.
**Where:** `f_today2.png` shows a grey "Connect" text in the nav bar; `lib/screens.dart:69-82` toggles connect/disconnect. The Band tab has a large black "Connect band" button (`lib/screens.dart:762-772`) plus a green/gray status pip (`:732-738`), plus "Connection: Active/Inactive" rows (`:786-789`), plus "Sync" in the nav bar.

**Why:** Four places express the same state with different labels ("Connected", "Active", green dot, "Connect band"). The nav-bar text button uses a grey colour that reads as disabled while it is actually the primary path to connect.

**Fix:** Keep one authoritative status on the Band tab; on Today use a single black 44pt "Connect" button or an icon. Align the label vocabulary to Connected / Not connected everywhere.

---

## P2 — Polish and debt.

1. **`lib/theme.dart:92-99`** — `metric` (32pt w400 tabular) is good for data; `metricSmall` (24pt w500) breaks the regular-weight pattern. Make it w400.
2. **`lib/theme.dart:66-68`** — `title1` (28pt) is never used. Delete unused styles; keep the ramp honest.
3. **`lib/theme.dart:102-109`** — the 4/8/12/16/24/32 grid is respected loosely; magic offsets of 1, 2, 3, 5, 6 and 14px appear in `lib/screens.dart:121,155,197,229,434,438` and `lib/features.dart:91,149,546,1152`. Snap to the grid.
4. **`lib/ui.dart:261-288`** — `SparkBars` uses fixed 4px bars + 3px margin, so an N-value series never fills the card width and the right edge is ragged. Use `Flexible` bars with equal spacing and a clamped max height.
5. **`lib/ui.dart:268-269`** — all-zero spark data returns a blank 14px box. Render nothing (zero height) or show a subtle baseline; don't reserve dead space.
6. **`lib/ui.dart:16,38-39`** — `IosPage.leading` is never used by any caller; dead API that blocks the black-back-button fix.
7. **`lib/features.dart:1220-1225,1256-1260`** — Alarms has both a nav-bar "Add" text button and a full-width "Add alarm" button. Keep one.
8. **`lib/screens.dart:826` / `f_onboard.png`** — "H59" hardcoded in copy; fine for now but should come from a single product constant.
9. **`lib/screens.dart:265-270`** — "Never synced"/"Synced 3 min ago" in tertiary 13pt centred at the very bottom; too faint to be useful. Use secondary.
10. **`lib/features.dart:326-336`** — Vital pills show nine metrics, seven of which are `—`. A 9-item horizontal scroller with 7 empty destinations is a poor first impression; show only sourced vitals and offer "More metrics" behind an explicit action.
11. **`lib/theme.dart:38-45`** — system tints are raw constants; that is fine for data, but the light-mode values (`#30B0C7` teal, `#34C759` green) are low-contrast on white as thin 2.6px lines (`lib/ui.dart:420`). Consider darkened data variants for 1–2px strokes.
12. **`lib/screens.dart:548-674`** — Track's "Explore" section has seven rows with chevrons; combined with "Add data" and "Recent entries" the tab is a wall of identical rows with no visual hierarchy. Group with at most one header per 3–4 rows, or use a grid of monochrome icon tiles.
13. **`lib/features.dart:1409-1416`** — repeat-day circles use black fill/white text; correct for the brief, but 40px targets need 44px (see P0-10).
14. **`lib/ui.dart:613-638`** — `ToastPill` text is 13pt on black; fine contrast, but the pill has no icon and no max width, so long messages wrap awkwardly. Cap width at 360 and centre.

---

## Requested checklist

| Item | Status | Evidence |
|---|---|---|
| Typography scale / weights | Fail | `lib/theme.dart:73` wrong title3 weight; mixed 22/32pt placeholder; no Dynamic Type; raw ISO date. |
| Spacing grid | Partial | Tokens exist (`lib/theme.dart:102-109`) but Favorites inset 28px vs 16px elsewhere; magic 116px spacer; double `md` padding in card sections. |
| Contrast | Fail | Tertiary 11pt footnotes ~1.7:1; separators at 0.35 alpha; grey action labels. |
| Dead space | Fail | Insights chart ~460px blank; Sleep header ~300px for a dash; Onboarding ~1200px blank. |
| Card-like remnants | Fail | `MetricCard` hardcoded white 128px box; unused `wash`/`color`/radius tokens; tab-bar border. |
| Blue remnants | Fail | Back chevron, segmented outlines, default row icon, Band Sync, onboarding icon + dot. |
| Tab bar | Fail | Border present despite "borderless" doc; wrong icons; brittle spacer. |
| Chart visibility with real data | Fail | Blank canvas for 0/1 point series; no scale; D/W/M no-op; goal line unlabelled. |
| Empty states | Fail | Giant dashes; tertiary one-liners; no next action. |
| Dark mode | Fail | White metric boxes, hardcoded black controls, invisible unselected segments. |
| Accessibility | Fail | Sub-44pt targets, fixed sizes, no chart semantics, no button labels. |
| Navigation | Fail | Blue back button; Edit dead; Track rows mis-route; Add nap no-op; tab switch resets local state. |
| Consistency across 5 tabs | Fail | Sync black vs blue; `—` vs `0`; separator weights differ; two AI UIs; Favorites inset differs. |

---

## Required order of work

1. P0-1 → P0-2 → P0-3 (colour, chart, honest data) — these define the product's credibility.
2. P0-4 → P0-5 → P0-6 (empty states, dark mode, contrast) — these define legibility.
3. P0-7 → P0-8 → P0-9 → P0-10 → P0-11 (chrome, remnants, dead controls, targets, accessibility).
4. P1, then P2.

Do not add new features until the five captured screens pass the brief with **no blue chrome, no fabricated numbers, no blank charts, and no visible boxes**.
