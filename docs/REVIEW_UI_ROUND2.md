# UI Review — Round 2 (post-fix re-review)

**Scope:** `lib/main.dart`, `lib/ui.dart`, `lib/theme.dart`, `lib/screens.dart`, `lib/features.dart`, `lib/onboarding.dart`, plus `lib/logging.dart` and screenshots `final_insights.png`, `final_detail.png`, `f_track.png`, `f_onboard.png`.

**Yardstick (unchanged):** borderless · white background · black buttons/text · colour **only** for data (graph lines, chart series, rings). No fabricated values. No dead controls.

## Evidence integrity — read this first

The screenshots do **not** represent the current source. File modification times prove it:

| Artefact | Modified |
|---|---|
| `f_onboard.png` | 23-11-2026 00:19:52 |
| `f_track.png` | 23-11-2026 00:21:57 |
| `final_insights.png` | 23-11-2026 00:49:59 |
| `final_detail.png` | 23-11-2026 00:50:32 |
| `lib/ui.dart` | 23-11-2026 00:52:43 |
| `lib/features.dart` | 23-11-2026 00:59:12 |
| `lib/screens.dart` | 23-11-2026 01:00:16 |
| `lib/main.dart` | 23-11-2026 01:17:21 |

Consequences:

- `f_track.png` is **obsolete**. It shows four coloured "Add data" icons, a blue "Sleep detail / Sport / Activity rings" trio, and a fabricated "Evening walk · 3.1 km" row. **None of these exist in current source** (`lib/screens.dart:794-943` uses `monochrome = IosColor.label(context)` and `_log.recent()`; a repo-wide grep for `Evening walk` and `3.1 km` returns zero hits). Do not cite that screenshot as a current defect or as proof of a fix.
- No screenshot postdates the final `main.dart` edit at 01:17. Every visual verdict below is therefore **provisional**; a current build must be recaptured (see P0-0).

---

## Verdict — 4.5 / 10 (was 3 / 10)

| Dimension | Round 1 | Round 2 | Note |
|---|---:|---:|---|
| Brief fidelity | 4 | 5 | Default row icons still blue; onboarding icon/dot still blue; hardcoded segmented controls remain. |
| Data honesty | 2 | 7 | Displayed zeros and the fake workout are gone; fake temporal subtitles and non-persisted logs remain. |
| Chart / empty states | 2 | 4 | Gridlines + "No data yet" added; giant dashes still dominate; D/W/M still a no-op; no y-axis labels. |
| Dark mode | 2 | 3 | A few tokens made adaptive; most controls still literally black/white. |
| Contrast / accessibility | 3 | 3 | Untouched: 11pt tertiary, 15px chevrons, 0.35 separators, no semantics, no Dynamic Type. |
| Visual verification | — | 1 | No screenshot matches current HEAD. |

The fix pass repaired the app's **credibility layer** (no more invented zeros, no more fake workout, honest battery chart) but left the **design layer** largely intact: blue chrome is still the default in `IosRow`, onboarding is still blue, and the empty state is still a large dash. This is now an *inconsistent* app rather than a broken one. It is not shippable.

---

## Prior P0 status

| # | Prior finding | Status | Evidence |
|---|---|---|---|
| P0-1 | Blue chrome everywhere | **PARTIAL** | Fixed: theme `primaryColor: CupertinoColors.black` (`main.dart:60,64`) makes the implicit back chevron black — confirmed `final_detail.png` top-left; all Sync actions black (`screens.dart:414-415, 972-973`); Track Add-data/Explore icons now monochrome (`screens.dart:794, 802-833, 890-939`). **Not fixed:** `ui.dart:141` still `iconColor ?? IosColor.blue` — Today quick actions (`screens.dart:231-252`), Band device info (`screens.dart:1048-1060`) and Settings advanced rows (`screens.dart:1256-1287`) omit `iconColor` and therefore render blue. Onboarding icon `IosColor.blue` (`onboarding.dart:22`) and active dot `IosColor.blue` (`onboarding.dart:100`) — confirmed `f_onboard.png`. `CupertinoSegmentedControl` still used with hardcoded colours at `screens.dart:422-426, 473-477, 1197-1201` and `features.dart:1797-1799, 2083-2085`. `IosPage.leading` still never supplied by any caller (`ui.dart:39`). `ui.dart:8-9` doc now explicitly permits colour for "icons, status" — contradicts the brief. |
| P0-2 | Empty chart / dead D-W-M | **PARTIAL** | Fixed: gridlines drawn before the early return (`ui.dart:389-396`) and a centred "No data yet" message (`ui.dart:358-361`) — visible in `final_insights.png` at ~y=830. **Not fixed:** D/W/M still changes only x-axis labels (`screens.dart:478-479` sets `_range`; `:501-503` chooses label lists); `_values` (`screens.dart:370-386`) never reads `_range`. Weekday labels still render under an empty chart. Still no y-axis min/max labels, so even a populated chart has no scale (`ui.dart:382-442`). |
| P0-3 | Fabricated zeros / fake entries | **FIXED** (displayed data) | `fmt()` returns `_kNoData` when empty (`screens.dart:403`); Statistics switches to an honest empty row (`screens.dart:513-520`) — `final_insights.png` shows `—` in all four rows; "fairly steady" replaced by data-driven copy (`screens.dart:544-549`); Detail battery series now empty with an explicit message (`screens.dart:1376-1382, 1402-1409`); fake "Evening walk" removed from source, Track reads `WorkoutLog.shared` (`screens.dart:593, 793, 841-852`). Residual debt: duplicate `kNoData` in `features.dart:16` and `screens.dart:12`; stray `0` fallbacks in `screens.dart:59-61` (not displayed). |
| P0-4 | Giant dash / no empty state | **NOT FIXED** (regressed in prominence) | No `IosEmptyState` exists anywhere in `lib/`. Sleep still renders `kNoData` as a 32pt `IosType.metric` value (`features.dart:559-562`) — `final_detail.png` shows the dash at ~y=343. Insights renders the same 32pt dash, now in **full-strength `IosColor.label`** (`screens.dart:465-467`) — `final_insights.png` shows a black bar at ~y=528 above "average". Detail does the same (`screens.dart:1394-1396`). `MetricCard` empty still uses a 22pt tertiary dash (`ui.dart:216, 231-235`). "Timeline unavailable — no session data" remains tertiary 15pt (`features.dart:586-588`). Today Highlights still leaves a hole when `recent.isEmpty` (`screens.dart:206`). |
| P0-5 | Dark mode structurally broken | **PARTIAL** | Fixed: `MetricCard` background adaptive (`ui.dart:220`), `IosButton` adaptive (`ui.dart:312-319`), tab bar adaptive (`ui.dart:597`), dark canvas (`ui.dart:26-28`). **Not fixed:** hardcoded `CupertinoColors.black` at `features.dart:102, 157, 216, 1434, 1542`, `screens.dart:986, 1124, 1160, 1329`, `ui.dart:641` (toast); `CupertinoColors.white` unselected segments (`screens.dart:424, 475, 1199`; `features.dart:1799, 2085`); `_PillSelector` active black (`features.dart:216-223`); raw `systemGrey5` in painters (`ui.dart:390, 546`); `scaffoldBackgroundColor: CupertinoColors.white` (`main.dart:62`). Abandoned wash/floatingBar tokens remain (`theme.dart:48-59`). |
| P0-6 | Text contrast fails AA | **NOT FIXED** | `_Footnote` still 11pt `IosType.caption` + `IosColor.tertiary` (`features.dart:170-184`); chevrons still 15px tertiary (`ui.dart:171-176`); separators still `.withOpacity(0.35)` (`ui.dart:135`, `features.dart:81`, `screens.dart:761`); "Skip" still secondary (`onboarding.dart:76-78`) — visible in `f_onboard.png`; "Connect" still secondary (`screens.dart:78-82`); "Timeline unavailable" tertiary (`features.dart:587`); last-sync tertiary (`screens.dart:266-269`). |
| P0-7 | Tab bar not borderless | **PARTIAL** | Border removed — `FloatingTabBar` now decorates with colour only (`ui.dart:593-598`), no `Border` — confirmed by `final_insights.png` (no hairline above tabs). **Not fixed:** icons still `square_grid_2x2_fill` for Track and `gauge` for Band (`ui.dart:579-580`) — visible in `final_insights.png`; bottom spacer still magic `160` (`ui.dart:44`) with no shared `tabBarHeight`; no `tabBarHeight` constant exists. |
| P0-8 | Card-like remnants / dead params | **PARTIAL** | White box is now adaptive so it disappears on both canvases (`ui.dart:219-221`), but the 128px `BoxDecoration` remains. Dead APIs all remain: `MetricCard.wash` (`ui.dart:200`), `IosRow.iconWash` (`ui.dart:105,117`), `IosSection.color` (`ui.dart:59,67`), call sites `screens.dart:123,141,160,172,1071,1081,1226`, wash tokens (`theme.dart:48-53`), `IosRadius.card/.sheet` (`theme.dart:113-114`). |
| P0-9 | Controls do nothing / misroute | **PARTIAL** | Fixed: Track Add-data rows open real per-kind dialogs writing to `WorkoutLog` (`screens.dart:620-710, 802-833`); dead "Edit" removed; fake recent row removed. **Not fixed:** D/W/M no-op (`screens.dart:478-479`); "Add nap" still reaches a "not connected… No nap was added" dialog because `onAddNap` is never supplied (`features.dart:501-508, 655-682`; `main.dart:124` constructs `SleepDetailScreen` without it); factory reset still toast-only (`features.dart:1929-1945`); `'…not available in this build'` actions remain (`features.dart:1689, 2130`). |
| P0-10 | Sub-44pt targets | **NOT FIXED** | `minSize: 0` remains at `screens.dart:68-70, 85-87, 410-412, 968-970`, `ui.dart:181-186, 605-607`, `features.dart:208-211`. No `Semantics(button: true)` added anywhere. |
| P0-11 | No Dynamic Type / chart semantics | **NOT FIXED** | Repo-wide grep for `textScaler`, `MediaQuery.textScalerOf`, `Semantics(` returns zero hits in `lib/`. Rows still fixed at `minHeight: 52` (`ui.dart:128`); charts/rings still bare `CustomPaint` (`ui.dart:355, 465, 527`; `features.dart:577, 1535, 2635`). |

---

## NEW regressions introduced by the fix pass

1. **The empty-value dash is now black and more prominent.** Round 1 used tertiary grey for the 32pt dash. Current code uses `IosColor.label(context)` at `screens.dart:466`, `screens.dart:1395` and `features.dart:561`. Screenshots show a high-contrast black bar floating above "average" (`final_insights.png` ~y=528) and above "No sleep session recorded" (`final_detail.png` ~y=343). This makes the "giant dash floating in white space" problem *worse*, not better.
2. **Screenshot/source divergence.** `f_track.png` depicts UI that no longer exists; no screenshot reflects the final `main.dart` state. Any sign-off based on these artefacts is invalid (see P0-0).
3. **Fabricated temporal claims around honest dashes.** Track's "From your band" rows still hardcode subtitles "Last night" and "This morning" while the values are `—` (`screens.dart:868-881`). `f_track.png` shows exactly this: `Sleep — Last night —` and `Resting heart rate — This morning —`. Claiming a time window for a value that does not exist is a new integrity failure.
4. **New manual logs are not persisted.** `WorkoutLog.shared` (`screens.dart:593`) has `encode()`/`decode()` (`logging.dart:146-179`) but neither is called anywhere; `persistence.dart` contains no `WorkoutLog` reference. Every entry added through the new dialogs disappears on restart.
5. **Dark-mode contradictions in newly edited paths.** The Status/Settings appearance control is now visually borderless in light mode but is *more* broken in dark mode: `unselectedColor: CupertinoColors.white` (`screens.dart:1199`) puts white text on a dark background only if the theme overrides it; combined with `activeColor: CupertinoColors.black` switches (`screens.dart:1160, 1329`) and `scaffoldBackgroundColor: CupertinoColors.white` (`main.dart:62`) the Dark setting is internally inconsistent.

---

## Remaining blockers, ranked with exact fixes

### P0 — must fix before any visual sign-off

**P0-0. Recapture evidence.** Rebuild from current HEAD and capture Today, Insights, Track, Sleep detail, Onboarding, Band, Settings in both light and dark. Delete `f_track.png`. Until then, accept no "verified" claim.

**P0-1. Kill the remaining blue chrome at source.**
- `lib/ui.dart:141`: `color: iconColor ?? IosColor.label(context)`.
- `lib/onboarding.dart:22, 29, 37, 44`: set all `_Step.color` to `IosColor.label(context)`; `:100` active dot → `IosColor.label(context)`.
- Delete every hardcoded `CupertinoSegmentedControl` colour block (`screens.dart:423-426, 474-477, 1198-1201`; `features.dart:1798-1801, 2084-2087`) and use `adaptive()` or switch to the borderless pill pattern.
- Add `Semantics`/`onFeature` completion for rows that only look tappable.

**P0-2. Replace the dash empty states.** Create `IosEmptyState` in `lib/ui.dart` and use it at `features.dart:552-604`, `screens.dart:447-508` (hero metric), `screens.dart:1387-1416`, and `ui.dart:216-235`. Never render `'—'` at 32pt; use a 15pt secondary sentence plus the next action.

**P0-3. Wire D/W/M or delete it.** In `screens.dart:370-386`, slice by `_range` (D = last 24 hourly `hrHistory` points, W = last 7 `days`, M = full `days`) and derive labels from the actual timestamps (`:501-503`). If no hourly series exists, delete the control.

**P0-4. Fix "Add nap".** Pass `onAddNap` from `main.dart:124` and open a real time/duration sheet that writes a `LogEntry(kind: sleep)`, or remove the button. Do not ship a primary action whose only outcome is "No nap was added".

**P0-5. Dark mode.** Replace all `CupertinoColors.black/white` literals listed in P0-5 above with `adaptive(context, ...)`; use `CupertinoDynamicColor.resolve(CupertinoColors.systemGrey5, context)` in `_LinePainter` and `_RingPainter`; set `scaffoldBackgroundColor: IosColor.background(context)` (`main.dart:62`); delete or implement the wash tokens.

**P0-6. Contrast.** `_Footnote` → `IosType.footnote` + `IosColor.secondary` (`features.dart:180-182`); chevrons → 17px secondary (`ui.dart:174-175`); separators → full-opacity `IosColor.separator`, 0.5px (`ui.dart:135` and the other three sites); action labels → label colour.

### P1 — serious

- **P1-1** Persist manual logs: call `WorkoutLog.encode()` in `AppPersistence` save and `decode()` on init; wire through `AppStore`. Otherwise the new Track feature is cosmetic.
- **P1-2** Remove the "Last night" / "This morning" subtitles when the value is `—` (`screens.dart:868-881`).
- **P1-3** Tab icons: `CupertinoIcons.watch` for Band, `CupertinoIcons.checkmark_circle` for Track (`ui.dart:579-580`); compute the bottom spacer from `62 + bottomInset + 24` instead of `160` (`ui.dart:44`).
- **P1-4** Consolidate `kNoData` into `theme.dart`; delete duplicate at `screens.dart:12`.
- **P1-5** Add min/max y-axis labels to `TrendChart` (`ui.dart:382-442`) and a "Goal —" legend for the dashed goal line, or remove the goal line.
- **P1-6** All nav-bar text buttons → `minSize: 44, padding: EdgeInsets.symmetric(horizontal: 12)`; day circles 44×44.
- **P1-7** Format the Today date as `EEEE, MMMM d` instead of raw ISO (`screens.dart:100`); `title3 → w400` (`theme.dart:73`); `metricSmall → w400` (`theme.dart:97`).
- **P1-8** Remove the 12px extra Favorites inset (`screens.dart:109-111`) and the double `md` padding inside `IosSection` (`screens.dart:448-450, 535-537`).
- **P1-9** Replace remaining "not available in this build" dialogs with disabled rows and an explanatory subtitle (`features.dart:1689, 1945, 2130`).

### P2 — polish/debt

- Delete `wash` / `iconWash` / `IosSection.color` params and all call sites; delete `IosRadius.card/.sheet`, wash tokens, `floatingBar`, `IosColor.card/elevated/fill/bar` (`theme.dart:20-25, 48-59, 113-114`).
- `ToastPill`: `bottom: 62 + bottomInset + 12`, adaptive background, max width 360 (`ui.dart:632-647`).
- `SparkBars`: fill width with flexible bars; return zero height for all-zero data (`ui.dart:263-289`).
- Default `IosSection` headers to title case; reserve all-caps for categorical headers (`ui.dart:83-86`).
- Add `Semantics` labels to charts/rings and apply `MediaQuery.textScalerOf(context)` to the type ramp.
- Remove unused `IosType.title1` or keep it only for onboarding (it is currently used at `onboarding.dart:153`).

---

## Final word

The fix pass addressed the *content* criticisms well — zero fabrication, an honest battery chart, real logging dialogs, a borderless tab bar and black implicit navigation are genuine improvements. But the brief's three visual rules are still violated in source: colour remains the default for navigation row icons and onboarding (`ui.dart:141`, `onboarding.dart:22,100`), the "card" box and dead styling params remain (`ui.dart:217-221`), and the empty state is still a large dash — now black (`screens.dart:466`, `features.dart:561`). Add a completely broken dark mode, zero accessibility work, and screenshots that predate the final build, and the app lands at **4.5/10**. It is closer to the brief than round 1, but it is not yet the "Apple-level, nothing extra" result the user asked for.
