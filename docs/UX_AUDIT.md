# UX Audit — H59 Band app

**Date:** 10 Dec 2026
**Scope:** static read of every UI file in `lib/` (`main.dart`, `screens.dart`,
`features.dart`, `device_features.dart`, `data_features.dart`, `onboarding.dart`,
`ui.dart`, `theme.dart`), the full route map, and every screen/widget.
**Method:** source-only inventory and cross-reference of entry points,
destinations and duplicated controls. No on-device walkthrough was performed in
this pass, so interaction/visual judgments come from code, not a live build.
Where a claim depends on the real band it is marked unverified.

**One-line verdict:** there are no dead pages, but there are too many pages and
doors doing the same jobs. The app needs consolidation, not new features.

**Reading order:** sections 1-10 below are the *original pre-change audit*;
see **Implementation status** at the bottom for what was subsequently changed
and what remains. Canonical current docs live in [`README.md`](README.md).

---

## 1. Inventory

The app is 5 tabs plus 11 pushed screens plus onboarding (17 screens total).
Every screen below is reachable.

| Surface | File | Entry points | What it really is |
|---|---|---|---|
| Today | `screens.dart:39` | tab | dashboard, Connect/Sync, quick actions |
| Insights | `screens.dart:328` | tab; Today quick action | chart explorer for 4 metrics |
| Track | `screens.dart:644` | tab; Today "Workout" | today summary + sleep + **feature hub** |
| Band | `screens.dart:909` | tab | device status card + static info rows |
| Settings | `screens.dart:1081` | tab; Today "Reminders" | band switches, notifications, privacy, advanced hub |
| DetailScreen | `screens.dart:1442` | Today HR/Steps/Battery cards | generic metric page (HR/Steps/Battery) |
| SleepDetailScreen | `features.dart:569` | Today Sleep card; Track sleep row; Track Explore (only when empty); `DetailScreen('Sleep')` redirect | rich sleep page |
| VitalsDetailScreen | `features.dart:270` | Track Explore | HR/SpO2/BP/stress/HRV selector |
| SportScreen | `features.dart:998` | Track Explore | stopwatch + band session + band workouts |
| AlarmsScreen | `features.dart:1358` | Track Explore; DeviceControl | alarm CRUD |
| FindBandScreen | `features.dart:1746` | Track Explore | one button + haptics toggle |
| DataScreen | `features.dart:1940` | Track Explore | sync, export/import, retention, AI history, API key |
| AiInsightsScreen | `features.dart:2488` | Insights; Settings -> Advanced | generate AI report |
| OnboardingPermissionsScreen | `features.dart:2710` | onboarding; Settings -> Advanced | permission explainer |
| PushRulesScreen | `features.dart:2851` | Settings -> Advanced | notification access + call/SMS + category switches |
| DeviceControlScreen | `device_features.dart:375` | Settings -> Notifications "Reminders"; Settings -> Advanced | alarms, reminders, HR, calls, touch, power, find-phone |
| OnboardingScreen | `onboarding.dart:8` | root when not onboarded | 4-page intro |

### Confirmed page-inventory facts

- There are **no unreachable screens**. The problem is overlapping
  reachability, not dead code.
- `DetailScreen` has a `Sleep` branch (`screens.dart:1485-1487`) that can never
  be reached through the app: `_openMetric` special-cases Sleep first
  (`main.dart:184-190`).
- `VitalsDetailScreen.initialIndex` is never passed by any caller.
- `DeviceControl.pauseSport` / `resumeSport` (`device_features.dart:134-139`)
  have no UI caller.
- `store.setReminders` (`store.dart:829`) has no UI caller, while Today still
  displays the `reminders` state.

---

## 2. Duplicate clusters

These are the genuine duplicates, ranked by how much confusion they cause.

### A. Metric detail is built three times (worst offender)

- `InsightsScreen` (`screens.dart:328`) — chart + range + statistics.
- `VitalsDetailScreen` (`features.dart:270`) — chart + measure now + details.
- `DetailScreen` (`screens.dart:1442`) — chart + past-day loader + details.
- `SleepDetailScreen` adds a fourth sleep-specific rendering, and Insights has
  its own Sleep chart.

Heart rate alone appears in six places: Today card, Insights tab, Track
section, Vitals tab, DetailScreen, Sport row. Each offers a different subset of
actions (measure now / load past day / range selector / live label).

**Recommendation:** one metric page per metric (HR, Steps, Sleep, SpO2),
opened from Today, Insights or Vitals, containing range, measure, past-day
loader and details. Delete `DetailScreen` as a generic shell.

### B. AI is split across four surfaces

- Entries: Insights "Intelligence" row (`screens.dart:624-631`) **and**
  Settings -> Advanced (`screens.dart:1318-1323`).
- Generation/consent: `AiInsightsScreen` (`features.dart:2488`).
- API key: Data -> Integrations (`features.dart:2392-2407`).
- Report history: Data (`features.dart:2314-2359`).

A user who generates a report must visit another tab to find its history, and
another section to set the key. The AI screen's failure copy says to
"configure a provider" (`features.dart:2669-2674`) with no link to the key
dialog — a dead end.

**Recommendation:** one AI page: consent, key, generate, history, clear
history. Multiple entry points are fine; multiple destinations are not.

### C. Permissions are managed in three places

- `OnboardingPermissionsScreen` (`features.dart:2710`) — used by onboarding
  **and** Settings -> Permissions guide. Contains "Grant call & SMS access"
  and "Open notification access".
- `PushRulesScreen` (`features.dart:2851`) — notification access, call/SMS
  status, the same grant button, plus category switches.
- `DeviceControlScreen` -> Calls (`device_features.dart:1197`) — call-answer
  permission.

**Recommendation:** one "Permissions & alerts" page combining notification
access, call/SMS, push categories and quiet hours. Remove the Settings
"Permissions guide" reuse and the call row from DeviceControl (link instead).

### D. Device status / connect is expressed four ways

- Today header: Connect / Connected (`screens.dart:100-135`).
- Band tab: status pip + Connect/Disconnect (`screens.dart:939-1004`).
- Settings profile: band name + "Connected band"/"No profile on device"
  (`screens.dart:1127-1152`).
- Data hero: device name + connection text + Sync now
  (`features.dart:2146-2217`).

Vocabulary differs: "Connected", "Active", green pip, "No profile on device",
"Not connected".

**Recommendation:** one authoritative status on Band; compact status
elsewhere; align wording to Connected / Not connected / Connecting.

### E. Sync buttons: six

Today, Insights, Band, Vitals, Sleep, Data:
`screens.dart:127, 464, 931`; `features.dart:407, 607, 2207`.

They are also inconsistent: Insights always says "Sync" while syncing; the
others say "Syncing".

**Recommendation:** keep contextual sync where it matters, but implement it as
one shared widget with one state machine.

### F. Auto-sync and haptics each have two controls

- Auto sync: Settings -> Band (`screens.dart:1184-1189`) and Data ->
  Automatic sync with interval (`features.dart:2221-2249`). Same store setter,
  different UI; the interval is editable in only one.
- Haptics: Settings (`screens.dart:1227-1229`) and FindBand
  (`features.dart:1877-1884`). Both control *phone* haptics, not band haptics.

### G. Sleep appears four ways

Today highlight graph, Track sleep row, Insights Sleep chart, SleepDetail
page. SleepDetail itself repeats stage numbers twice: the legend under the
graph (`features.dart:658-671`) and the Stages section
(`features.dart:677-702`).

### H. Alarms have two routes

Track -> Explore and Settings -> Device control both push the same
`AlarmsScreen`. Duplicate routes are cheaper to fix than duplicate
implementations, but it is still two doors to one room.

---

## 3. Unnecessary or low-value surfaces

Ranked by how confidently they can be cut or merged.

1. **Battery detail page** (`screens.dart:1489-1494`). The Today battery card
   opens a page whose chart is intentionally empty and whose content is the
   current charge plus "history is not recorded". Make the card non-tappable or
   show the level inline. It cannot become useful without battery history.
2. **FindBand as a full page** (`features.dart:1746`). One action, a pulse
   animation, connection status and a haptics switch that duplicates Settings.
   Make it a Band-tab action or a sheet. Pair it with the inverse "find phone"
   test currently buried in DeviceControl (`device_features.dart:1090-1114`).
3. **Band tab as it exists now** (`screens.dart:909`). Device card +
   firmware/battery/error rows + "What the band does" marketing filler. Either
   make it the device-control hub (move alarms, reminders, HR, touch, calls,
   power, find band/phone there) or fold it into Settings. Currently it is a
   whole tab with almost nothing only it can do.
4. **Focus timer** (`main.dart:262-326`). Not a page, but a "feature" that does
   not mute notifications, does not control the band, is not persisted, and has
   no visible countdown unless the dialog is reopened. Remove it, or make it
   real (visible countdown, band DND, persistence).
5. **Manual "Set band time" row** (`device_features.dart:870-887`). The app
   already sets the band clock automatically on connect (`ble.dart:671`).
6. **Sport summary rows when idle** (`features.dart:1232-1251`). Four rows that
   always read "—" (distance, calories, steps, route), plus a footnote. Show the
   summary only after a session, or replace with one honest empty state.
7. **Sleep goal slider inside "Quality"** (`features.dart:724-737`). It is a
   goal, not quality. Move it to a sleep-settings area.
8. **"Pull recovered sleep details" + "Unverified recovered sleep"**
   (`features.dart:740-787`). Diagnostic workflow with protocol jargon on a
   consumer page. Move to diagnostics.
9. **Insights "Insight" section** (`screens.dart:593-619`). It only says
   "based on N records, more data gives a clearer trend" and sits directly
   above a section called "Intelligence". Merge or make it data-driven.
10. **Settings "Permissions guide"** reuse of an onboarding page with a
    "Continue" button that just pops (`main.dart:232-234`;
    `features.dart:2818-2835`). If it stays, it should be a real permissions
    page, not onboarding with a different title.

---

## 4. Navigation traps and misleading labels

| Where | Label | What actually happens | Fix |
|---|---|---|---|
| Today header (`screens.dart:103-120`) | "Connected" | Tapping **disconnects** | Show status separately; label the action "Disconnect" or use a menu |
| Today quick actions (`main.dart:343`) | "Reminders" | Switches to the **Settings tab** | Open a Reminders page/sheet |
| Today quick actions (`main.dart:345`) | "Workout" | Switches to the **Track tab** (no recording UI there) | Open Sport |
| Settings -> Notifications (`screens.dart:1239-1245`) | "Reminders" | Opens a page titled **"Device control"** | Rename or route to the reminders page |
| Track -> Explore (`screens.dart:882`) | "Data & sync" subtitle "Export, import, **Health Connect**" | Health Connect was removed; Data has no Health Connect | Fix copy |
| Track -> Explore (`screens.dart:868`) | "All vitals" subtitle includes **temperature** | Vitals has HR, SpO2, BP, stress, HRV only | Remove temperature or add it |
| Data (`features.dart:2256-2299`) | "Export JSON/CSV" | Copies to clipboard (`main.dart:218-221`) | Say "Copy JSON/CSV" or add a share sheet |
| Settings (`screens.dart:1246-1252`) | "Quiet hours" | A manual switch, no time window | Rename "Quiet mode" or add a schedule |
| Settings / FindBand | "Haptics" | Controls phone haptics, not band haptics | Rename "Phone haptics" |
| Onboarding (`onboarding.dart:46-47`) | "pick your H59 from the list" | There is **no list**; connect auto-scans and picks the best match (`ble.dart:525-577`) | Fix copy or add a real picker |
| Tab bar (`ui.dart:886-899`) | Track = grid icon, Band = gauge icon | Semantics do not match | Use activity/watch icons |
| Settings -> Privacy (`screens.dart:1281-1286`) | "Replay setup" | Immediately swaps the app to onboarding, no confirmation | Confirm or label clearly |

### "Reminders" has three meanings

1. Today quick action -> Settings tab.
2. Settings row -> DeviceControl page.
3. DeviceControl section -> alarms + sedentary + drink.

And the actual `store.reminders` state shown on Today ("Reminders on") has no
control anywhere (`store.dart:829-834` has no UI caller). That is an orphan
setting.

---

## 5. Junk-drawer pages

These pages are not unnecessary, but each does 5-8 unrelated jobs. Split by
user goal, not by protocol.

- **DeviceControlScreen** (`device_features.dart:865-1185`): Clock, Action
  button (3 concepts), Calls permission, Reminders (alarms + sedentary +
  drink), HR sampling, Firmware gesture, Find-phone test, Battery saver,
  Reboot, Close Bluetooth, Factory reset.
  Split into **Band controls** (HR, touch, action button, find phone),
  **Reminders** (alarms, sedentary, drink), **Power/diagnostics** (reboot,
  close BT, factory reset, set time), and move call permission to Alerts.
- **DataScreen** (`features.dart:1940-2420`): sync hero, auto-sync, export,
  import, AI report history, retention, API key, privacy notes.
  Split into **Data** (export/import/retention), **AI**, **Alerts/sync**.
- **Settings -> Advanced** (`screens.dart:1312-1345`): AI, Device control,
  Band alerts, Permissions guide. Four unrelated destinations under one vague
  label.
- **Track -> Explore** (`screens.dart:838-888`): Sport, Alarms, All vitals,
  Find band, Data & sync (+ conditional Sleep detail). A settings menu hiding
  under Track.
- **AiInsightsScreen**: generate + consent, while key and history live
  elsewhere.

---

## 6. Jargon leaking into the user-facing UI

The honesty effort is commendable, but technical explanations are now part of
normal screens instead of a diagnostics area:

- Track: "Lunch-sleep protocol (bc 0x3E)" (`screens.dart:832`).
- Sleep: "no recovered sleep TargetSettingReq", "sleep_lunch_protocol",
  "bc 0x27", "cmd 13" (`features.dart:724-787`).
- Vitals: "Hourly maxima from the bc 0x2A history" (`features.dart:512, 542`).
- Sport: "Band session (cmd 0x77)", "ACK not decoded yet", "sport-plus sync
  (bc 0x41/0x43)" (`features.dart:1206-1214, 1299`).
- Device control: "Vendor appType table; write payload is inferred", "Keys come
  from the recovered H59/vendor bytecode" (`device_features.dart:1030,
  1170-1173`).

**Recommendation:** plain-language sentence first ("Band vibration is
unverified"), technical detail behind an "Advanced/Diagnostics" page or a
disclosure. Keep the honesty; change the audience.

There is also a mechanical problem: `IosRow` forces **subtitle maxLines: 1**
(`ui.dart:156-160`), so many of these careful explanations are ellipsized
anyway. The honesty copy is often literally unreadable. Allow 2-3 lines for
explanatory rows.

---

## 7. Smaller but real defects

- **Pushed pages have 160px of blank space at the bottom** (`ui.dart:45`) even
  though the tab bar does not exist on pushed routes. On tab pages it is also
  more than the 62px bar + inset needs. Every screen is longer than it is.
- **Settings search only filters whole sections** (`screens.dart:1093-1098`),
  and there is **no "no results" state**; gibberish gives an almost empty page
  with no feedback.
- **Import silently replaces all health data** (`main.dart:222-224` ->
  `store.replaceVitals`, `store.dart:1244`). The dialog never warns. Add a
  confirmation and state what is replaced.
- **Retention prunes immediately** when 90 days is tapped
  (`features.dart:2376-2385`). Destructive choice, no confirmation, only an
  after-the-fact toast.
- **"Clear saved AI reports"** has no confirmation
  (`features.dart:2345-2354`).
- **AI "Enable & generate" turns consent on and sends in one tap**
  (`features.dart:2598-2612`), while the copy says "Nothing is sent until you
  turn this on". That is consent by convenience; require the switch first, or
  label the button "Turn on and send".
- **Alarms has two add CTAs** on one page: nav "Add" and a full-width
  "Add alarm" (`features.dart:1500-1542`).
- **Sport picker shows raw IDs** ("4 · Walk") and the 176-item catalog has
  duplicate names (two Kendo, two Snowboard, multiple Football)
  (`features.dart:819-996, 1133-1139`). A 176-item spinner without search is
  also painful.
- **Connect/Sync text buttons use `minimumSize: Size.zero`**
  (`screens.dart:103-133` and others), well below a 44pt target.
- **No Dynamic Type handling**: fixed type sizes and fixed row minimum heights
  (`theme.dart`, `ui.dart`). This was flagged in earlier UI reviews and is
  still true.

---

## 8. Cross-cutting patterns

1. **Three competing hubs.** Track -> Explore, Settings, and DeviceControl all
   contain device features. A user can reach alarms, HR, permissions and data
   from more than one place, with different labels.
2. **The Band tab is a status page, not a control surface.** Meanwhile the
   controls live in Settings and DeviceControl.
3. **The Track tab is half activity, half settings.** Its Explore list is the
   real feature menu of the app.
4. **Data management is buried under Track.** Export/import, retention and the
   AI key are in Track -> Explore -> Data, not Settings.
5. **Technical confidence is surfaced as product copy.** Protocol details and
   "inferred/unverified" notes appear on consumer pages rather than a
   diagnostics surface.
6. **The same honesty copy is often truncated** by one-line subtitles.

---

## 9. Recommended target structure

Keep the 5 tabs, but give each tab exactly one job:

```
Today      Dashboard. Quick actions that actually act:
           Reminders -> Reminders page, Workout -> Sport, Insights -> tab.
Insights   The single home for exploring a metric (HR / Steps / Sleep / SpO2)
           plus the Vitals catalog (SpO2, BP, stress, HRV measurement).
Track      Activity history only: today summary, sleep, sport sessions,
           band workouts, naps. No feature hub.
Band       Device hub: connect/sync/status + alarms, reminders, HR interval,
           touch/action button, calls, power, find band/phone, diagnostics.
Settings   App-level only: alerts/push rules, permissions, quiet mode,
           data export/import/retention/delete, AI (key+consent+history),
           privacy, about.
```

This removes the need for:

- `Track -> Explore` as a second settings menu.
- `DeviceControlScreen` as a separate mega-page (sections move to Band /
  Alerts / Diagnostics).
- `FindBandScreen` as a full page (Band action).
- `DetailScreen` (folded into metric pages).
- `DataScreen`'s AI sections (move to AI).
- `OnboardingPermissionsScreen` in Settings (replaced by Permissions &
  alerts).

The pushed-page set then drops from 11 to roughly 7-8: Sleep, Sport, Alarms,
Data, AI, Permissions & alerts, Diagnostics, optionally Band advanced.

---

## 10. Priority roadmap

### P0 - do first (cheap, high trust impact)

1. Fix Today quick actions: Reminders -> real page, Workout -> Sport.
2. "Connected" header button -> explicit Disconnect / status.
3. Remove the Battery detail page (or stop linking to it).
4. Fix stale copy: Health Connect, temperature, "pick from list".
5. Remove the duplicate Haptics switch; rename to "Phone haptics".
6. Remove or wire the orphan `reminders` toggle.
7. Allow multi-line row subtitles so honesty copy is readable.

### P1 - structural

8. One AI page (key + consent + generate + history).
9. Split Data into Data / AI / sync settings; move the entry to Settings.
10. Split DeviceControl by goal; move sections to Band / Alerts / Diagnostics.
11. One metric-detail pattern; delete `DetailScreen`.
12. One Permissions & alerts page.
13. Decide what Band tab is: device hub, or merge into Settings.
14. Add confirmations for import, retention and AI-history clear.

### P2 - polish

15. Sport summary only when a session exists; searchable/deduplicated sport
    picker.
16. Settings search: row-level filtering + no-results state.
17. Bottom spacer per route type; tab icons; tap targets; Dynamic Type.
18. Move protocol jargon behind a Diagnostics page.

---

## 11. What to keep

- The 5-tab shell and Today as the dashboard.
- `SleepDetailScreen` as the single rich sleep renderer.
- `AlarmsScreen` (one implementation, two routes at most).
- The push-rules idea (after merging permissions).
- The export/import engine (after renaming "export" to what it does).
- The honesty policy itself, including explicit "unverified" labels.

The bones are good. The problem is that every new capability got its own page
and its own door, and the old doors were never closed.

---

## Appendix - screens by reachability

| Screen | Reachable from | Verdict |
|---|---|---|
| Today | tab | keep |
| Insights | tab, Today | keep as the single chart explorer |
| Track | tab, Today | re-scope to activity only |
| Band | tab | make the device hub or merge |
| Settings | tab, Today | re-scope to app-level settings |
| DetailScreen | Today cards | merge into metric pages, delete |
| SleepDetailScreen | Today, Track (x2), DetailScreen | keep, single renderer |
| VitalsDetailScreen | Track Explore | keep, merge HR/SpO2 with metric pages |
| SportScreen | Track Explore | keep, fix summary + picker |
| AlarmsScreen | Track Explore, DeviceControl | keep, one route ideally |
| FindBandScreen | Track Explore | merge into Band |
| DataScreen | Track Explore | keep, split, move entry to Settings |
| AiInsightsScreen | Insights, Settings | keep, absorb AI key + history |
| OnboardingPermissionsScreen | Onboarding, Settings | keep for onboarding; remove Settings reuse |
| PushRulesScreen | Settings Advanced | keep, merge permissions |
| DeviceControlScreen | Settings (x2) | keep, split |
| OnboardingScreen | root | keep |


---

## Implementation status - 10 Dec 2026

**Historical verification limitation (superseded below):** this earlier pass
had no Flutter/Dart SDK. The later **Current simplification pass** verifies
`flutter analyze`, `flutter test` and `flutter build apk --debug` on Flutter
3.35.7. Nothing is claimed verified on physical H59 hardware.

### Navigation traps - done
- Today "Connected" -> "Disconnect"; Connect/Disconnect retained.
- Today Reminders -> Device control (Reminders section); orphan
  `store.reminders` toggle wired in; Today display now has a matching control.
- Today Workout -> Sport.
- Settings "Reminders" copy corrected; quiet hours -> Quiet mode; phone
  haptics renamed; duplicate phone-haptics switch removed from Find band.
- Stale copy removed: Health Connect; temperature; export labeling
  (Export JSON/CSV -> Copy JSON/CSV); protocol names in user copy;
  onboarding "pick your H59 from the list".
- Tab icons updated for Track/Band.
- Replay setup requires confirmation.

### Unnecessary surfaces - done
- Focus timer removed.
- Battery detail page unlinked from Today (implementation left harmless).
- Duplicate Add alarm CTA removed.
- Find band moved into Band tab as inline action; FindBandScreen was removed
  in the later simplification pass; no longer in Track.
- Manual set band time removed (app sets time on connect).
- Sport summary shown only after a session; honest blank fields only inside it.
- Settings Advanced split into Band control / Alerts & permissions / AI.

### Junk drawers - partial
- **Device control:** Clock removed; Find band moved out; Reminders expanded;
  misleading protocol copy rewritten; sections not fully split into separate
  pushed pages.
- **Data:** AI report history, clear history, and Gemini API key moved to AI;
  confirmation added. Sync + auto-sync + export + import + retention +
  privacy remain in Data; not fully renamed/split.
- **Track Explore:** stale rows removed; Find band removed; still contains
  multiple destinations.
- **Settings Advanced:** renamed/regrouped into three goal sections; permissions
  guide and DeviceControl not merged.

### Jargon - partial
- Reworded user-facing jargon in Track, Sleep, Vitals, Sport, Device control,
  Settings (bc/cmd/0xNN references removed from listed consumer copy;
  "inferred/unverified" honesty preserved in plain language).
- Full diagnostics page not added.
- `IosRow` subtitles: maxLines 1 -> 3.

### Smaller defects - done
- Bottom spacer per route type; shorter on pushed pages; tab clearance on tabs.
- Settings search no-results state; matching remains section-level
  (not row-level).
- Import confirmation + replace-all warning.
- Retention confirmation when shortening; retention index bug fixed
  (persisted days were used as a pill index); immediate-prune warning.
- Clear AI reports confirmation.
- AI consent no longer auto-sends; button splits Turn on insights ->
  Generate report; failure offers API key; "Enable & generate" removed.
- All `minimumSize: Size.zero` (and formerly `minSize: 0`) on interactive
  widgets replaced with 44x44 minimums.
- Sport picker: raw IDs removed; duplicate names removed; search added.
- Sport rendering bug `${_when(...)}` interpolation fixed.
- Insights Sync shows Syncing while syncing.

### Smaller defects - not done
- Dynamic Type full verification (Flutter auto-scales text but fixed-height
  layouts/clipping cannot be checked without building); row-level settings
  search; diagnostics page; battery
  implementation removal; complete metric-detail consolidation. FindBandScreen
  code removal completed in the later simplification pass.

---

## Current simplification pass — 10 Dec 2026

**Verification on Flutter 3.35.7:** `dart format`, `flutter analyze --no-pub`,
`flutter test --no-pub`, and `flutter build apk --debug --no-pub` pass (221
tests; `build/app/outputs/flutter-apk/app-debug.apk`). Android SDK command-line
tools + packages installed at `C:\Android\Sdk`; licenses accepted. No physical
H59 verification. Earlier sections above are historical baseline; this section +
`docs/PRODUCT.md`, `docs/USER_MANUAL.md`, `docs/API_REFERENCE.md`,
`docs/REALNESS.md` describe current shipped changes.

### Removed routes / dead code
- `FindBandScreen` + pulse painter + `_openFeature('find')` removed; canonical
  **Find band** lives on Band; separate Find phone test lives in Band controls.
- `DetailScreen` reduced to **Heart rate + Steps**; shadowed `Sleep` + empty
  `Battery` branches removed; `_openMetric` Sleep redirect retained; Battery is
  inline on Today, not pushed.
- `TrendChart` + `_LinePainter`; `VitalsDetailScreen.initialIndex`;
  `DataScreen.reportStore` + `onApiKeyChanged`.
- Track **Explore** removed. Sport / Alarms / Vitals / Data keep canonical
  destinations. Band static **What the band does** filler removed. Insights
  filler **Insight** removed.
- `FindBandScreen` references in `docs/PRODUCT`, `docs/USER_MANUAL`,
  `docs/API_REFERENCE` removed; earlier historical baseline marked superseded.

### Consolidation
- `formatting.dart`: `kNoData`, `numOrDash`, `hm`, `minutesLabel`,
  `shortMinutesLabel`, `durationLabel`, weekday + date helpers.
- `ui.dart`: `SwitchRow`, `SliderRow`, `PillSelector`, `ConnectToggle`,
  `SyncButton`. Replaced `_SwitchRow`, `_ControlSwitch`, `_switchRow`,
  `_SliderRow`, `_ControlSlider`, `_PillSelector`, repeated Sync buttons,
  repeated Connect/Disconnect handler; `store.toggleConnection`.
- **Connect/Disconnect** canonical Band; Today connection status routes to Band.
- **Sync** canonical shared `SyncButton`; retained on Today + Band; removed
  Insights / Sleep / Vitals / Data duplicate Sync buttons. Connecting already
  pulls history. Auto-sync + interval configured only in Data.
- **Reminders**: app-side `reminders`, `sedentaryReminder`, `drinkReminder`,
  `sitIntervalMinutes` shared + persisted. Sedentary + drink + interval no
  longer use competing local-only DeviceControl booleans. Effective frames are
  `master && individual`; Quiet mode suppresses reminder sending; reconnect
  reapplies reminder state. Alarm persistence is awaited.
- **Reconnect**: once per fresh link, app reminders + saved alarms are restored;
  all saved slots restored + stale slots cleared; reconnect is idempotent;
  disconnected reminder + alarm edits persist. Reapply frames remain
  hardware-unverified; protocol payloads keep original inferred/verified labels.
- **Onboarding**: four pages → three; permissions inline; shared
  `PermissionActions`; Bluetooth / call & SMS / notification access; optional
  location; find-band Connect; no extra Continue-to-pop + Continue-to-advance.
  (The pushed `OnboardingPermissionsScreen` was later removed in the final
  architecture pass; onboarding and Settings now share the same actions.)
- **Sleep**: duplicate stage legend + repeated stage totals merged; one stage
  bar + one stage table; reused `SleepSession` getters; Sleep goal moved to
  Settings. Recovered-sleep diagnostic remains (not moved to Diagnostics).
- **Sport**: hardcoded `167` removed; `kUniqueSportIds` + `kSportTypeCount`
  computed from `kSportTypes`; permanently blank Distance / Calories / Steps /
  Route fields removed; summary shows only real Duration. Raw catalog has 176
  vendor ids; shipped picker shows duplicate-name-removed unique sport types.
- **Route instance protection**: `_pushOnce` prevents duplicate pushes of the
  same canonical route; `_openFeature`, `_openMetric`, alarm shortcuts share
  navigation; one `_AlarmEditor`; one AI implementation.
- **Copy**: Quiet mode scope accurate; export wording Copy; connection wording;
  Gemini actual `AiConfig.model` display; remove inaccurate SMS quick-reply
  claims; Sport counts generated; Factory reset protocol jargon removed.
- **Push/Presence**: no notification text/titles/senders/package data; quick
  reply no UI caller; app does not claim band acknowledgement.

### Remaining honestly open
Complete metric-shell unification beyond shared components; full Permissions &
Alerts merge into one page; DeviceControl pushed-section reorganization vs
in-page sections; schedule verification; reapply of `_batterySaver`, `_touchApp`
and other unverified local-only band settings; no-results + row-level search
already partial; Dynamic Type; physical H59 verification;
documentation historical baseline not fully rewritten.

---

## Final architecture pass — 10 Dec 2026

Supersedes the "Remaining honestly open" list of the previous pass. Source +
tests only; no physical H59 was available, so hardware behaviour remains
unverified (see `docs/REALNESS.md`).

### 1. One metric architecture
- New `lib/metric_detail.dart`: a single `MetricDefinition` registry
  (`kMetricDefinitions`) + shared data-source functions (`metricSeries`,
  `metricValue`, `metricStats`, `metricDetails`, `metricRangeLabels`) + one
  `MetricDetailScreen`. It handles identity, title/units, current value,
  measurement timestamp/source, history and ranges, chart, statistics, empty
  states, measurement actions and data-source explanations.
- `DetailScreen` and `VitalsDetailScreen` were removed after migrating their
  behaviour. Insights reads the same registry and ranges; its **Explore** row
  opens the shared page.
- Sleep stays specialized (`SleepDetailScreen`) and is marked
  `specialized: true`; it reuses the shared navigation conventions and visual
  components instead of being forced into the numeric layout.
- Preserved: historical HR retrieval (`requestHrDay`), live-vs-recorded HR
  labelling, step totals, SpO₂ spot value vs hourly maxima, capability gating,
  and honest `—` blanks.

### 2. One Permissions & Alerts destination
- `PermissionsAlertsScreen` is now the only permissions destination, in five
  sections: device permissions; phone notifications (master, notification
  access, categories); calls & SMS status; advanced Android access; privacy.
- `PushRulesScreen` and `OnboardingPermissionsScreen` were removed. Onboarding
  reuses the same `PermissionExplainers` + `PermissionGrantButtons` +
  `PermissionActions` inline.
- Runtime permissions (grant buttons) and system-settings access (rows that
  open Android settings) are kept distinct and explained.

### 3. Device management split into real destinations
- `DeviceControlScreen` was removed and replaced by three pushed screens in
  `lib/device_settings.dart`:
  - `RemindersScreen` — master/sedentary/drink/sit interval + the single alarm
    editor (canonical persisted state, no recreated reminder logic).
  - `BandControlsScreen` — action button single/double/triple, tap window +
    live burst status, HR sampling interval, firmware gesture.
  - `PowerDiagnosticsScreen` — battery saver, find-phone test, diagnostics,
    reboot, close Bluetooth, factory reset (all destructive actions confirm).
- The Band tab owns these via a **Manage band** section; Settings →
  Notifications links to Reminders; the recovered sleep diagnostic stays on
  the Sleep page where its read is useful.

### 4. Persistence
- Newly persisted: `batterySaver`, `touchAppType` (`touchApp`), alongside the
  already-persisted reminder settings, alarms, HR interval and tap window.
- Both are re-sent on each fresh link through `AppStore.onReapplyBandPrefs`
  (wired in `main.dart`, same pattern as saved alarms).
- The UI labels them as **saved intent** with **no band read-back**; they are
  never shown as confirmed hardware state. `_findPhoneTest` stays transient
  (it is a running test, not a preference); `_sitIntervalDraft` is transient
  slider state over the persisted value.

### 5. Navigation ownership
- Settings owns configuration + data/privacy (Data management moved there).
- Band owns physical-device management (connect, find, reminders, controls,
  power/diagnostics).
- Insights owns metric exploration; Track owns activity/workouts (new
  Workouts row to the canonical Sport screen).
- Removed feature keys: `devicectl`, `push`, `permissions`, `vitals`. One
  `PermissionsAlertsScreen`, one `AiInsightsScreen`, one `DataScreen`.

### 6. Accessibility / interaction
- Fixed a real Dynamic Type overflow in the shared `IosSection` header (title
  is now constrained; the action keeps its width).
- Settings search now filters individual rows (not whole sections) and keeps
  the honest no-results state.
- Added regression tests for metric configuration/navigation, permissions
  consolidation, device-control routing, persistence, reconnect re-apply,
  row-level search and large text.

### Validation (this pass)
- `dart format lib test`
- `flutter analyze --no-pub` → No issues found
- `flutter test --no-pub` → 233 passed (221 previous + 12 new)
- `flutter build apk --debug --no-pub` → debug APK built
- `git diff --check` → clean (line-ending warnings only)

### Remaining honestly open
- Physical H59 verification of every band-side effect (reminder schedules,
  battery saver, touch gesture, alarm restore, HR sampling). The app reports
  GATT write acceptance, not band execution.
- Band reminder schedules (start/end hours, days) are not exposed because the
  payload layout is unverified.
- Historical sections of this document are kept as the original audit
  baseline; the "Current" sections describe the final architecture.

---

## Iconography refinement — 10 Dec 2026

Focused visual pass; architecture, layouts, navigation, behaviour, BLE and
persistence unchanged.

- New `IosIcon` tokens in `theme.dart`: one size per role (`nav`, `row`,
  `action`, `status`, `empty`) and semantic colours (`primary`, `secondary`,
  `muted`, `active`, `success`, `warning`, `destructive`).
- Removed all decorative icon tints and coloured icon containers:
  `IosRow`/`SwitchRow` no longer accept a `tileColor`; every row glyph is bare
  and neutral. `MetricCard` glyphs are neutral (its colour now styles only the
  real data sparkline), and the Settings avatar surface is neutral.
- Colour is kept only where it means something: selected tab accent, connected
  / connecting status dots, error text and destructive rows, permission
  granted/needed values, and the battery ring (now red ≤20%, amber ≤50%,
  green above, grey when unknown, instead of always green).
- Sleep-stage and chart colours remain: they are data encodings, not icon
  decoration.
- Verification: `flutter analyze` clean, 239 tests pass, and a temporary
  real-font render of Settings was inspected before/after (harness removed).

## Product-quality pass — 10 Dec 2026

Architecture was left intact; this pass is presentation, interaction and
app-side reliability only. No BLE/protocol bytes changed.

### Design system
- `IosButton` now has real `enabled`, `secondary` and `destructive` variants:
  one solid-blue primary action per screen, tinted supporting actions (permission
  grants, exports, applies), red only for irreversible actions. A disabled
  button is grey and not tappable instead of looking active.
- `IosButton` uses min-height + padding, so two-line labels at large text no
  longer clip.
- `IosRow` gained a `destructive` title style and constrains long values
  (ellipsis instead of overflow).
- `SliderRow` uses a bounded value label and merges semantics; `SwitchRow`
  merges semantics so the toggle is announced with its label.
- `BarChart` axis labels are per-label constrained, and its painter (plus
  `SleepStageBar`) sits behind a `RepaintBoundary`.
- New shared `EmptyState` for honest blank sections.
- The app theme is now `h59Theme()` in `theme.dart`; `main.dart` and visual
  renders share it.

### Screens
- Today: connection status moved out of the nav-bar trailing (which cannot fit
  it with Sync at large text) into a compact tappable status strip with the
  human date; Sync is the only nav action.
- Insights: the hero is the current/latest value (the average already existed in
  Statistics); range charts use real axis labels from the shown slice.
- MetricDetail: stateful range selector, real last-sample timestamp when the
  metric has one, shared empty state; all six numeric metrics still share it.
- Track: Workouts row owns Sport; footer shortened.
- Band: connection failures are shown inline next to the Connect button;
  Manage band remains the device-management home.
- Settings: search field clears, filters individual rows, and its no-results
  state suggests searchable terms.
- Sleep: readable session pills, read-only sleep goal/progress.
- Sport: sport chosen before starting; primary action disables while starting or
  stopping.
- Alarms: repeat-day row fits narrow screens; delete is red and confirmed.
- Reminders: an effective-state row explains master AND individual switches.
- Power & diagnostics: split into Power / Phone alerts / Diagnostics /
  Band actions / Danger zone (factory reset red + confirmed).
- Permissions & Alerts: explicit Privacy section; Advanced Android access last.
- Data management: one clipboard confirmation, no duplicate toast + dialog;
  export failures are reported; no file is implied.
- AI Insights: generate disables while running; a caption states exactly what
  Generate sends.

### Verification
- Widget/layout tests (`test/ui_quality_test.dart`): every destination at
  320x640 with 1.0x and 2.0x text, the alarm editor at 2.0x, Today's status
  strip, the disabled button state and switch semantics.
- Temporary golden renders with the real Inter font were generated at
  390x844 and inspected for Today, Insights, Track, Band, Settings, Metric
  detail, Sleep, Sport, Reminders, Power & diagnostics, Permissions & Alerts,
  Data management and AI Insights; the harness and images were then removed.
- No Android emulator/system image was available, so there is no emulator
  screenshot run; the inspection above used Flutter's own renderer.
- Remaining: physical H59 behaviour is still unverified, as always.
### Colour icons, goal placement, detailed sleep, time-scrubbable charts
- The four glanceable glyphs carry named metric colours again
  (`IosIcon.heart` red, `sleep` indigo, `steps` blue, `batteryFor` by charge:
  green/orange/red/grey). `MetricCard` colours its glyph with the series
  colour by default; battery overrides by live charge. All other row icons
  stay neutral, and destructive rows stay red.
- Step goal moved Settings -> Steps detail page ("Daily goal" section under
  the trend, with today's progress %). Sleep goal moved Settings -> Sleep
  page ("Goal" section under Quality, with recorded-vs-goal %). Both remain
  phone-stored, never band-synced, and say so on their own pages.
- Sleep page now renders the same detailed stage graph as Today plus axis
  labels (Awake/REM/Light/Deep), a coloured legend with durations and
  night shares, a minute scrubber over real band slices (readout: clock,
  stage, slice length; totals-only sessions state there is nothing to
  scrub), stage rows with colour dots and shares, a recent-nights trend,
  and band naps.
- Every Insights/detail bar chart is time-based and interactive: each bar
  is the value at its real point in time (HR timestamps, step dates, sleep
  start times, SpO2 hour-of-day, stress/HRV 30-min slots). Dragging the
  chart or moving the time slider highlights that bar and reads back its
  timestamp + value; metrics without a band clock say "Sample N of M".
- Verified on the physical SM-S931B with live band data (HR scrub readout,
  sleep scrubber over real slices, steps goal slider, Settings without
  goals) and by `test/metric_scrubber_test.dart`.
### Correction: no slider bars, battery rule, shorter pages
- The slider bars under graphs were removed at user request: graphs are
  scrubbed by dragging/tapping the graph itself (readout unchanged). The
  sleep stage graph works the same way.
- Battery was amber at 23% (a <=50% warning tier). That tier is gone:
  battery is green while charge is fine, red only at <=20%, and the label
  says "Low battery" out loud at that point (Today card, Band header and
  Charge row). Unknown stays grey.
- Pages trimmed: metric detail lost its duplicate hero sparkline (the
  Trend chart is the one graph) and one footnote; the Sleep page lost the
  second "Recent nights" chart (multi-night totals remain in
  Insights > Sleep). One graph per page, shorter scrolls.
### Detail pages brought to home standard
- Charts: removed the selection dimming that washed dense series into a
  pale slab (all bars now full metric colour, selected point marked by a
  dot + readout), tightened plot padding, and dropped the 0..220 HR axis
  that wasted half the chart height (zero baseline, data-scaled top).
- Metric hero rebuilt home-style (coloured glyph, value, unit) without the
  repeated label, dead-space card and duplicated "last sample" line.
- Row values now right-align at the edge (iOS settings style) instead of
  shrink-wrapping into a floating middle column — app-wide `IosRow` fix.
- Removed nonsense stats: summed "Total" for samples (24542 bpm) and the
  raw "Records" count. Totals remain only for steps/sleep.
- Verified on SM-S931B: Heart rate and Steps detail pages.
### Header balance pass (dead right-hand space)
- Metric detail hero is now two-column: value block left, `LAST SAMPLE`
  date/time (or last sync) right-aligned — no dead right half.
- Range selectors are full-width segmented controls (`PillSelector
  expanded`) instead of left-floating pills with empty space after them.
- Insights header rebuilt the same way (coloured glyph + label, value,
  LAST SYNC right, segmented range below) — the old squeezed-corner pills
  clipped the last option ("24h").
- Sleep hero: date range top-left, indigo goal ring (% of sleep goal)
  top-right, duration below. `BatteryRing` gained a fixed-tint override.
- Verified on SM-S931B: Heart rate detail, Insights (Sleep), Sleep.
### One chart language + visible today steps
- All painters unified: baseline-anchored bars, top-rounded only, full
  metric colour, no guide lines. Sleep stage graph lost its overlaid
  REM/Light/Deep chips and centre caption (legend below the graph names
  the colours); Insights sleep, Today highlights, Sleep page and metric
  trends now share the same visual system.
- Steps: hero now uses `todaySteps()` (live count vs today's band history
  record, larger/latest wins) instead of only the live counter, daily
  sample dates show date-only (no fake 00:00), tiny bars get a minimum
  visible height + marker dot, and the Daily goal section lists
  "Today · <date> — N steps (whole-day total so far)" and
  "Yesterday · <date> — N steps (completed full day)" explicitly.
- Verified on SM-S931B: Steps detail, Sleep detail (clean stage graph,
  drag scrub intact).
### Intraday steps (Today range)
- The band's cmd 67 sends real 15-minute step records with timestamps;
  they were previously aggregated to daily totals and discarded. They now
  flow BandReading -> Vitals.stepSamples -> persisted cache (additive).
- Steps ranges are Today / 7d / 30d. Today graphs each quarter-hour slot
  the band reported (zero slots are not sent by the band), scrubbing reads
  back the real time + steps in that slot. The Steps page opens on Today.
  Older days accumulate slot records from each day's syncs going forward;
  pre-existing caches fall back to the whole-day total bar.
- Painter: flat/single-point series scale from a zero baseline instead of
  collapsing to a dash (a lone 00:00 slot at 2am renders as a real bar).
### HR ping-logic fix: band interval logging is the background system
- Bug: while connected the app re-sent cmd-105 startMeasure every 5 s
  indefinitely (720/hr), and stopping live HR also sent
  `setHrLogging(false)`, silently disabling the band's own schedule.
- Fix: the band measures on its own cadence (cmd 0x16/22 `[2,1,N]`,
  applied once on connect and on change) and stores samples read at sync.
  Realtime streaming runs only while the Heart rate page is open, capped
  at 3 min per session; stopping it never touches band logging.
- Interval control moved Band Controls -> Heart rate page ("Band
  sampling" presets 5/10/15/30/60 + band read-back row). Default 10 min.
- Verified on SM-S931B via logcat: 0 cmd-105 TX in 12 s on Today
  (previously every 5 s), live TX only on the Heart rate page; Today now
  honestly shows "latest recorded" until the HR page is opened.
### Date-specific browsing everywhere (Sleep-page pattern)
- `metricDayOptions`/`metricDaySeries`: calendar days with real data per
  metric. Date pills (weekday + day, like Sleep nights) now sit above the
  chart on metric detail pages AND Insights for heart rate, steps and
  sleep; picking a day graphs that day's own timeline (steps 15-min
  slots, HR samples, night total), picking a range returns to trend mode.
- SpO2/stress/HRV/blood pressure get no date pills: their band data has
  no calendar date (hour/slot of day only) — none invented. Their graphs
  remain time-scrubbable by clock label.
- Verified on SM-S931B: Steps date pills Wed 9/Thu 10/Fri 11, Thu 10 mode
  active with hero last-sample following the selected day.
### Metric pages redesigned from scratch (one template)
- Old template: hero card -> date pills -> range pills -> TREND section ->
  goal -> measure -> past-days -> sampling -> Statistics rows -> Details
  rows -> three footnotes, each block separated by 32px section gaps.
- New template (all metric detail pages + Insights stats): one continuous
  flow with a tight rhythm — hero (icon+name, value+unit inline, last
  sample right) -> one control cluster (date pills, then range segmented)
  -> chart -> hairline -> SUMMARY 2-column tile grid (statistics and
  details merged; steps lead with Today/Yesterday whole-day tiles) ->
  goal slider / measure / past-days / band-sampling actions -> single
  combined footnote. No section cards, no duplicate row lists.
- Verified with a real-font golden render of the Steps page and the full
  test suite at 320px / 2x text.
### One control layer (dates XOR ranges) + honest sampling row
- Removed the stacked date-pills + range-pills duplication: metrics with
  real calendar dates (heart rate, steps, sleep) are browsed by DAY ONLY
  (latest day default); range segmented controls remain only for undated
  metrics (SpO2/stress/HRV/BP). Same rule in Insights.
- Band sampling collapsed from preset pill strip + separate reports row
  to one row: title, current value, chevron -> native action-sheet preset
  picker; subtitle carries the band read-back honestly.
- Dropped duplicate Source/Last-sync summary tiles (hero + footnote
  already carry them) and the redundant past-day average list (loaded
  days now appear as date pills; "Load yesterday" is one row).
- Hero unit stacks under the value (no inline truncation at 2x text).
### Sleep page declutter + roller goal; hero area rebuilt
- Sleep goal slider replaced by a roller: one row (moon, value, chevron)
  opening a sheet with hour/minute CupertinoPicker wheels (10-min steps,
  alarm-editor style), applying on Done.
- Sleep page below the graph merged into one Stages tile grid (Deep/
  Light/REM/Awake + Efficiency + Sleep score with honest subtitles),
  then the goal roller row, then naps. Quality/Goal sections and their
  gaps are gone.
- Deleted the "Check extra sleep details" button and the unverified
  cmd-13 section it fed.
- Metric hero area rebuilt: one meta line (icon+name left, LAST SAMPLE
  stamp right), then full-width value+unit beneath — no competing
  columns. Date pills hide when only one day exists.
- Verified live on SM-S931B: roller sheet (8h/0min wheels), sleep grid +
  goal row, HR hero with Band sampling row showing setting 10 min vs
  band-reported 5 min distinctly.
### Sleep page bottom stripped to essentials
- Deleted the Stages tile grid (it duplicated the legend under the graph
  verbatim), the Quality section, and the 3-line footnote paragraph.
  What remains below the graph: Efficiency row, Sleep score row, Sleep
  goal roller row, naps only when recorded, one-line footnote.
- Nap rows compacted to single-line title/subtitle.
### Hero/control area rebuilt (no floating elements)
- Metric + Insights heroes are now one left-aligned column: meta row
  (icon+name), value, unit line carrying the sample timestamp — the
  floating right-hand LAST SAMPLE/LAST SYNC columns are gone.
- PillSelector: inactive pills get a quiet grey fill (same shape as the
  black active pill — no naked text vs black blob), slightly shorter
  visual height, and hosts that pre-pad pass contentPadding so the first
  pill aligns with the value edge instead of double-insetting.
- Chart readout restyled two-tone (secondary time, semibold value), no
  clock icon; gaps tightened (md -> sm around controls).
- Date pills hide when only one day exists (nothing to choose).
### Hero balance fix
- Metric + Insights heroes are balanced two-column headers again, but
  done right: value block left (identity, value, unit), sample/sync
  stamp right VERTICALLY CENTRED against the value block (semibold value
  over its caption label) — no floating top-right orphan, no dead right
  half.
- Date pills use the full-width segmented form when there are <=7 days
  (scrollable only beyond that), so the control row fills the width
  instead of clustering left.
### Canonical date picker everywhere
- Replaced all date-pill selectors (metric details, Insights, Sleep
  nights) with one `MetricDateRow` control: calendar row showing the
  selected day ("Today · Fri 11 Dec" / "Yesterday · ..." / "Wed 9 Dec"),
  tapping opens a wheel date-picker sheet bounded to the first/last day
  that actually has band data. Same component, same placement, same
  bounds logic on every dated page.
- Undated metrics (SpO2/stress/HRV/BP) still use segmented ranges —
  they have no calendar dates to pick, and none are invented.
- Sleep nights: picker bounds are first/last night; picking a dateless
  day between nights resolves to the nearest night.
### HR page: no auto-pinging, no day-load button
- Opening the Heart rate page used to auto-start realtime cmd-105
  streaming (5 s repings, 3-min cap) — that was the constant pinging,
  unrelated to the 10-min band sampling interval. Removed: page open
  now sends nothing; a one-tap "Measure heart rate now" spot reading is
  the only realtime request. Verified on-device: 0 cmd-105 TX in 12 s
  with the HR page open.
- Spot-measure completion now resets the live-lock tracker (it could
  previously stay "locked" after measuring).
- "Load yesterday's heart rate" button removed: synced days now appear
  in the date picker automatically; the manual day-pull button was a
  leftover workaround.
### All buttons black
- `IosButton` primary is now solid black (was iOS blue); secondary is
  neutral grey fill with label text (was blue wash + blue text).
  Destructive stays red — that one colour is safety semantics, not theme.
- Same monochrome accent applied consistently: theme primaryColor black,
  selected-tab accent black, switch track black, slider default black,
  picker checkmarks black. Data colours unchanged (heart red, steps
  blue, sleep indigo, stage palette, battery status).