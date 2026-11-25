# H59 vs QWatch Pro — Competitive Positioning

**Status:** Product decision document. Factual, evidence-tagged, no source-code changes.
**Scope:** Compare the H59 companion app (Flutter, Apple-inspired Cupertino, local-first) against
QWatch Pro (`com.qcwireless.qcwatch` v1.0.3.61), using only the recovered feature/protocol data
and our own product docs. **No competitor UI was used as a visual reference** — no screenshots,
layouts, colours or flows were copied or consulted. Only feature names, schemas, capability
flags, permissions, SDK APIs and activity names were analysed.

**Sources:** `FEATURE_PARITY.md`, `FEATURE_COVERAGE.md`, `RE_QWATCH_PROTOCOL.md`,
`RE_H59_PROTOCOL.md`, `PORT_OPENH59.md`, `UI_STRATEGY.md`, `PRODUCT.md`.

**Evidence tags used here:**
- `[EVIDENCE]` — directly stated in the cited document (static analysis, decompiled code, schema, manifest, or our own verified test/implementation state).
- `[ASSUMPTION]` — inference or industry-general expectation, not proven by the artefacts. Must not be stated publicly as fact.
- `[USER REQ]` — explicit user goal (best Apple-like borderless white/black UI, full feature parity, open protocol, privacy).

---

## 0. Executive summary

QWatch Pro is a **breadth-first, cloud-tethered, vendor-SDK-driven** companion app with an
extremely wide feature inventory (90+ feature families, 197 activities/services/receivers).
Its strength is coverage. Its weakness — supported by the artefacts — is a large, cluttered,
account-and-cloud-dependent surface with a broad permission footprint, paid/marketplace
content and server-side processing of health data.

H59 wins by being the opposite on the axes users actually feel: a calm, Apple-quality
interface, honest local-first data, an open/reproducible protocol, and no ads or account
wall. We do **not** win today on breadth: ECG risk, meetings/prayer/social, Strava/Health
Connect, OTA native wrappers and hardware verification are still open. The strategy is
**parity of capability without parity of clutter** — match the features over time, but compete
on trust, speed and interface quality now.

The single most defensible claim: *the phone is the screen for a screenless band, so interface
quality and data honesty are the product — not decoration around a cloud service.* [USER REQ,
PRODUCT.md §1]

---

## 1. Ground rules for using this document

1. **Feature names are fair game; visuals are not.** All competitor facts below come from DEX
   strings, Room schemas, manifests, SDK class names and asset lists — never from rendered UI.
2. **Do not conflate the two protocols.** QWatch Pro speaks a vendor `0xBC`/CRC16 protocol plus
   RealSil BeePro/SPP (`RE_QWATCH_PROTOCOL.md §2–3`). Our band speaks the **OpenH59** 16-byte
   CRC8 protocol (`RE_H59_PROTOCOL.md`, `PORT_OPENH59.md`). Recovering theirs validates our
   engineering capability; it is **not** a runtime dependency or a licensing shortcut.
3. **Mark speculation.** Anything not backed by an artefact is `[ASSUMPTION]`.
4. **Full parity is in scope.** `FEATURE_PARITY.md` supersedes the "skip novelty features"
   decision in `PRODUCT.md §4b`. Gaps are timing, not cancellation.

---

## 2. What QWatch Pro does well (features)

All items in this section are `[EVIDENCE]` from `FEATURE_PARITY.md §1–3` and
`RE_QWATCH_PROTOCOL.md §6–8` unless noted.

### 2.1 Health breadth — the deepest area
- **Core metrics:** HR (interval sync + manual), hourly/daily steps, sleep (two generations of
  protocol + nap/"lunch" sessions), SpO₂ (device + manual + interval min/max), BP (device +
  manual + calibration), HRV (detail + manual + baseline), temperature (continuous + one-shot),
  stress called "pressure" on a 0–100 scale, blood glucose + continuous glucose per hour,
  UV index.
- **Derived/advanced:** Body battery with `consume`, `charge`, `recovery_rate`, `state`,
  `confidence`, pre/post-sleep fields; one-key health check chaining multiple measurements;
  PPG raw stream + RRI blocks; wear/sensor calibration.
- **ECG:** single-lead waveform capture, sample rate, QTC/RMSSD/SDNN/PNN20/QRS/ST parameters,
  history/calendar/raw-log export, and a six-dimension risk analysis (arrhythmia,
  atherosclerosis, coronary, fatigue, myocardial, stress) with ~30 condition labels and four
  levels. `provider_mode` is explicitly `demo | estimated | unavailable` with a `rule_version`
  and a risk-disclaimer string (`FEATURE_PARITY.md F-201…F-206`).
- **Menstruation** cycle tracking with alarms.

### 2.2 Sport, GPS and integrations
- 176 coded sport types (`SportTypeCatalog`), band sport records, phone-started workouts,
  GPS run tracking with map/history and A-GPS warming, optional band GPS with location-time sync.
- **Strava** first-class: OAuth callback, TCX export, retry queue tables (`strava_gps_export`,
  `strava_sync_task`). **Google Fit / Health Connect** sync. Weight-loss program with plans.

### 2.3 Phone bridge (its clearest functional advantage today)
- Android notification listener → band with per-app switches for WeChat/QQ/WhatsApp/Facebook/
  etc.; incoming call alerts; SMS alerts with quick replies; call forwarding; contacts sync;
  ANCS bind; quiet hours/DND; custom notification light and vibration patterns.
- This is implemented natively (`BIND_NOTIFICATION_LISTENER_SERVICE`, `SmsReceiver`,
  `XPhoneStateReceiver`) — a real capability, not just a permission prompt. [EVIDENCE]
  Our equivalent notification/call/SMS bridge is already implemented per
  `FEATURE_COVERAGE.md` ("Native Kotlin bridge, privacy-safe constant payload").

### 2.4 Device control and content
- OTA firmware update, watchface marketplace (including **paid faces**), custom/DIY faces,
  themes/wallpapers/avatars/skins (~27 MB bundled `.skin` packs), touch/gesture and display
  configuration, alarms/sedentary/drink/AI reminders, power controls, diagnostic logs.
- Camera remote, music control, BLE audio (Realtek/Jieli), music/album/ebook upload,
  device recordings + Wi-Fi import, audio transcription/meeting minutes via Microsoft
  Cognitive Services.

### 2.5 Social, spiritual and content depth
- Friends/lover/couple features, praise/likes, QR pairing, horoscope, server-side AI health
  analysis, account/chat/app lock, home-card ordering.
- Full Islamic feature stack: prayer times/calculation methods, counting/goals/worship
  reminders on band, Qibla, bundled Quran text (`quran.json`, 117 KB), 99 Names
  (`anlaName.json`), tasbeeh counter.

**Assessment:** if the buying criterion is "maximum number of toggles and data types in one
app", QWatch Pro currently leads. We must not pretend otherwise. Our counter is §4 and §7.

---

## 3. Where QWatch Pro fails

### 3.1 UX / interface
- **Breadth creates clutter.** 197 activities/services/receivers and ~25 Muslim + ~18
  Friends/Lover + 10 ReduceFat activities are evidence of a very deep, dense navigation
  tree. A drag-to-reorder home-card activity (`DragSelectActivity`) implies an
  above-the-fold card grid to manage. The generic failure mode for this app category — 8–12
  competing cards, rainbow gradients, fake "medical" chrome, 11px labels, 32px tap targets,
  Material widgets and upsell banners — is documented in `UI_STRATEGY.md §Why a budget watch
  app usually looks bad`. `[EVIDENCE: activity count / card ordering; ASSUMPTION: that the
  generic symptoms are present in this specific app — no visual reference was used]`
- **Inconsistent rendering.** The APK bundles a Vue/Vant H5 webview under `assets/dist/` for
  reports and the watchface marketplace, alongside native screens. Mixing embedded web UI with
  native UI is a concrete source of visual and interaction inconsistency. `[EVIDENCE: asset
  list]`
- **Demo-mode ambiguity in health.** `provider_mode = demo` exists for ECG risk. If demo-mode
  results are ever shown indistinguishably from estimates, that is a trust problem. We do not
  know whether the app surfaces it clearly — do not claim it does. `[EVIDENCE: flag exists;
  ASSUMPTION: how it is presented to users]`
- **Onboarding friction for background sync.** The app ships background-running guides and
  requests `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`; users must be walked through OS battery
  settings for sync to work reliably. `[EVIDENCE: manifest + activity names]`
- **No stated accessibility/performance bar.** No documented equivalent of our 44 pt targets,
  WCAG AA contrast, <1.5 s first screen, or 60 fps chart target exists in the artefacts.
  `[ASSUMPTION: absence means it is not prioritised]`

### 3.2 Cloud dependence
- Many features are server-backed: AI health analysis (`ai_analyze_entity`, server endpoints),
  meeting transcription (Microsoft Cognitive Services), social/lover/friends, horoscope,
  watchface marketplace, Firebase Cloud Messaging and server-originated push
  (`Action_PENDING_PUSH_*`), account login/register/profile (`uid`). `[EVIDENCE]`
- Health data is explicitly upload-oriented: tables carry `isUploadServer`, `sync` and
  `last_sync_time` columns; the schema is "consistent with batch synchronization to watch
  followed by server upload" (`RE_QWATCH_PROTOCOL.md §7.1`). `[EVIDENCE]`
- Consequence: core value depends on account creation, network availability and vendor servers.
  Offline behaviour is not documented in the artefacts. `[ASSUMPTION: degraded offline
  experience]`

### 3.3 Privacy
- **Very broad permission footprint:** Bluetooth, fine/coarse/background location,
  `NEARBY_WIFI_DEVICES`, contacts read/write, `CALL_PHONE`, `READ_PHONE_STATE`, `READ_CALL_LOG`,
  `ANSWER_PHONE_CALLS`, `READ_PHONE_NUMBERS`, `RECEIVE_SMS`, `READ_SMS`, `CAMERA`,
  `RECORD_AUDIO`, full notification-listener binding, `WRITE_SETTINGS`, `DEVICE_POWER`,
  `INTERACT_ACROSS_USERS`, exact alarms, internet and legacy storage. `[EVIDENCE: manifest,
  FEATURE_PARITY.md §1.3]`
- **Third-party processors:** Baidu Location, Amap indoor positioning, Microsoft Cognitive
  Services Speech, Google Play Services, Firebase, plus location caches (AP/CL/RGCAREA/…)
  stored locally. Health and location data flow through multiple vendors. `[EVIDENCE:
  RE_QWATCH_PROTOCOL.md §1.4]`
- **Notification text handling is not proven local.** The notification listener receives full
  notification content and the app also ships Firebase + server push + cloud AI. Whether
  notification text is uploaded is **not** established by static analysis. `[ASSUMPTION — do
  not claim as fact publicly; use it as a design rationale for our own on-device rule]`
- Our differentiator is the opposite and is verifiable in our own code: notification text is
  processed on-device and never leaves the phone; the native bridge sends a privacy-safe
  constant payload to the band (`PRODUCT.md §1.5`, `FEATURE_COVERAGE.md`). `[EVIDENCE: our side]`

### 3.4 Ads / upsells
- **Confirmed upsell:** a watchface marketplace with a `pay_watch_face` table, paid faces,
  `Action_maxWatchFace`, `watchFaceMarketVersion` and `serverMarketSize`. Monetisation is built
  into the device-personalisation path. `[EVIDENCE]`
- **Embedded store surface:** the H5 `assets/dist` marketplace is a commercial, server-driven
  surface inside a health app. `[EVIDENCE]`
- **Traditional banner ads / interruptive interstitials:** **not observed** in the artefacts.
  `[ASSUMPTION — do not claim competitor has ads. Say "paid content and marketplace upsells",
  which is provable.]`
- Our position is absolute and simple: **no ads, no upsell banners, no gamified streaks**
  (`PRODUCT.md §1.3`, `UI_STRATEGY.md §What we will not do`). `[USER REQ, EVIDENCE]`

---

## 4. Our advantages

1. **Interface quality as the primary product.** Exact Apple HIG type ramp in Inter, 16 pt
   margins, 44 pt tap targets, real `Cupertino*` widgets, semantic colours with automatic dark
   mode, floating pill tab bar, honest charts, `—` for missing data, no gradients except a
   subtle trend fade. Benchmark: <1.5 s to first screen, 60 fps charts, zero clipped content,
   WCAG AA. `[EVIDENCE: UI_STRATEGY.md]` `[USER REQ]`
2. **Local-first, private by construction.** On-device notification processing; no account
   required for core use; local persistence (`AppPersistence`); cached data with "Synced x min
   ago"; opt-in AI over aggregated data only. `[EVIDENCE: PRODUCT.md, FEATURE_COVERAGE.md]`
   `[USER REQ]`
3. **Open, reproducible protocol.** The H59 wire protocol was recovered from Hermes bytecode
   (`RE_H59_PROTOCOL.md`) and implemented as a pure-Dart, transport-agnostic library
   (`lib/protocol.dart`, `PORT_OPENH59.md`) with 24/24 protocol tests and 40/40 project tests
   passing. The competitor protocol was independently recovered from decompiled code
   (`RE_QWATCH_PROTOCOL.md`) — proving we can implement features without depending on a closed
   vendor AAR. `[EVIDENCE]` `[USER REQ: open protocol]`
4. **No vendor lock-in for the core.** Everything critical (scan/connect, live HR/RRI, history
   sync, sleep, SpO₂, vitals, sport types, alarms, haptics, export/import) runs in Dart with
   no proprietary SDK. MChannel/native is reserved for OS APIs and genuinely high-risk binary
   paths (DFU, codecs) in `FEATURE_PARITY.md §5`. `[EVIDENCE]`
5. **Honesty as a feature.** Source labels (`device|manual|app|derived`), `syncedAt`, explicit
   `estimated/unavailable` states for ECG, and "reference only / not a medical device" copy
   (`FEATURE_PARITY.md §8`). Missing data is never fabricated. `[EVIDENCE]`
6. **No commercial noise.** No ads, no paid-face store, no upsell banners, no streaks.
   `[EVIDENCE]` `[USER REQ]`
7. **Parity roadmap already exists.** `FEATURE_PARITY.md` maps all 90+ features to six surfaces
   with P0–P3 priorities, milestones M0–M8 and acceptance criteria — so breadth can be added
   without inventing new top-level tabs. `[EVIDENCE]`
8. **Engineering hygiene.** `flutter analyze` clean; 40/40 tests pass; debug APK builds
   (`FEATURE_COVERAGE.md §Verification evidence`). `[EVIDENCE]`

---

## 5. Our disadvantages and honest current gaps

These are real and must not be papered over in roadmap or sales conversations.

| Gap | State | Evidence / consequence |
|---|---|---|
| Hardware pass with the band | Pending | Real-time streaming and bulk sync not yet verified on the physical band (`FEATURE_COVERAGE.md §Honest gaps`). Protocol code is unit-tested against captured frames, not yet proven end-to-end. |
| ECG risk analysis | Not implemented | Vendor-side model; no wire format recovered; high medical/regulatory risk (`FEATURE_COVERAGE.md`, `FEATURE_PARITY.md §5.2`). We can implement waveform + HR/RMSSD/SDNN/QTc labelled "estimated", but 6-dimension risk parity is blocked without licensed algorithm/service. |
| ECG acquisition | Not implemented | `HealthEcgRsp` framing not yet recovered; would need pure-Dart frame work or an MChannel wrapper. |
| OTA / DFU | Scaffold + stub | `OtaManager` has a 7-step `DfuHandle` map but native platform wrapper is a stub; watchfaces likewise (`FEATURE_COVERAGE.md`). High brick risk if rushed. |
| Gemini AI key | Blocked | `API_KEY_INVALID` from Google; app degrades gracefully. AI report is opt-in and aggregated, but non-functional until a valid key is supplied. |
| Health Connect / Strava | Stubs | "Not connected" stubs; credential/permission dependent. Competitor has both shipping. |
| Meetings / prayer / Quran / social | Not implemented | Marked "low-priority novelty" in `FEATURE_COVERAGE.md` — **this framing conflicts with the current full-parity requirement** and must be corrected to P3-planned, not skipped. |
| Call answer/reject from band | Explicit partial parity | Needs `InCallService` + companion-device role. |
| Temperature / body battery / UV / glucose | UI only | Selectors exist in `VitalsDetailScreen`; data fields pending on-device mapping. |
| Inferred record layouts | Needs validation | Weather (0x1A), contacts, music/camera control payloads inferred, not hardware-confirmed. |
| iOS platform gaps | Structural | General notification access, SMS and call log are Android-only; iOS must show an honest disabled state (`FEATURE_PARITY.md §5.3`). This narrows parity on iOS no matter how much we build. |
| Breadth gap overall | Large | QWatch Pro has 90+ shipped features; we have a parity *plan* and a partially implemented subset. Timing, not intent, is the differentiator today. |
| No paid-content revenue | Business gap | We forgo marketplace monetisation by choice. Sustainability is a `[ASSUMPTION]` question, not a technical one. |

---

## 6. Feature matrix

Legend for H59 column: **Done** = implemented and unit-tested; **HW?** = implemented but needs
hardware pass; **UI** = interface only; **Stub** = explicit placeholder; **Scaffold** = partial;
**Planned** = in the P0–P3 roadmap, not started. Target column reflects `FEATURE_PARITY.md`.

| Feature family | QWatch Pro | H59 now | H59 target | Notes / evidence |
|---|---|---|---|---|
| BLE scan / connect / bind / MTU | Yes (BleOperateManager) | HW? (lib/ble.dart) | Done | `FEATURE_COVERAGE.md` |
| Live HR + RRI | Yes | HW? (OpenH59 decoders, tests pass) | Done | `PORT_OPENH59.md`; `stopHr()` bug fixed in our design |
| HR / stress / HRV history | Yes (interval sync) | HW? (25 tests) | Done | 5-min HR, 30-min stress/HRV |
| Steps / distance / calories | Yes (hourly + daily) | HW? | Done | 15-min buckets |
| Sleep (staged + nap) | Yes (2 protocols) | HW? (staged) | Done (both protocols) | Nap support still target-only |
| SpO₂ (hourly + on-demand) | Yes + interval | HW? (hourly parser) | Done (interval + manual) | |
| BP on-demand + manual | Yes + calibration | Done (builders + UI) | Done (+ calibration) | Calibration pending |
| Temperature / UV / glucose | Yes | UI only | Done | Data mapping pending |
| Body battery | Yes (derived algorithm) | UI only | Done | Vendor algorithm not recovered; re-implement + label |
| ECG waveform + parameters | Yes | Not implemented | Done (estimated states) | Blocked on framing |
| ECG 6-dimension risk | Yes (server/demo mode) | Not implemented | Honest best-effort | Hardware/regulatory constraint |
| One-key check / PPG / RRI | Yes | On-demand vitals UI | Done | |
| Sport types | 176 | Done (`kSportTypes`) | Done | |
| Band sport records / phone-started sport | Yes | Planned | Done | P2 |
| GPS run + map + history | Yes | Planned | Done | P2; native foreground service |
| Strava / Health Connect | Yes, shipping | Stub | Done | P2 |
| Notifications → band (per-app) | Yes, native | Done (privacy-safe constant payload) | Done | Our payload deliberately carries no text |
| Call / SMS alert, quick replies | Yes | Done (bridge) / Partial (answer/reject) | Done | InCallService gap |
| Contacts sync | Yes | Done (opt-in PII gates) | Done | Record layout inferred |
| Alarms / reminders / DND | Yes | Done (AlarmsScreen) | Done | |
| Device settings (intervals, brightness, touch, power) | Yes | Done | Done | |
| Find band / haptics | Yes | Done | Done | |
| OTA / DFU | Yes | Scaffold + stub | Done | MChannel/native required |
| Watchfaces / themes / wallpapers | Yes, incl. paid market | Scaffold + stub | Done | We will not add paid upsells |
| Camera / music control | Yes | Done (payload inferred) | Done | |
| Recordings + Wi-Fi import / transcription | Yes | Not implemented | Done | P2/P3, native + cloud |
| AI health analysis | Yes (server) | Opt-in Gemini, key invalid | Done | Aggregated data only |
| Social / friends / lover / horoscope | Yes | Not implemented | Done | P3 |
| Prayer / Quran / 99 names | Yes | Not implemented | Done | P3 |
| Data export / import | Not evidenced | Done (15 tests) | Done | Our advantage |
| Local persistence / offline cache | Yes (Room + server) | Done | Done | |
| Apple-grade borderless UI | No (per artefacts) | In progress against spec | Done | Our primary differentiator |
| No ads / upsells | Paid faces + market | Done (by design) | Done | Our differentiator |

---

## 7. Why we can win

This is the argument to use internally and in messaging. Each step is grounded.

### 7.1 We compete on the surface the user actually touches
The band has **no display** (`PRODUCT.md §1.1`), so every reading, control and confirmation
lives in the phone app. That makes interface quality the core of the product, not a skin.
QWatch Pro's breadth (197 components, embedded H5 store, card-ordering screen) is exactly the
clutter pattern our UI strategy rejects. We win by **subtraction**: fewer elements, correct
typography, generous spacing, real Cupertino controls, no ads. `[EVIDENCE + USER REQ]`

### 7.2 The recovered protocol makes capability achievable without vendor dependence
- We recovered **their** protocol independently: UUIDs (`6e40fff0…`, `de5bf72a…`), 6-byte
  `0xBC` framing, CRC16 init `0xFFFF` poly `0x8408`, response validator, command IDs
  (`0x2E`, `0x2A`, `0x49`, `0x78`, `0x80/0x81/0x91/0xD1`), OTA chunking and the RealSil vendor
  op table — across four cross-checked techniques (`RE_QWATCH_PROTOCOL.md §0, §10`).
- We recovered **our own** band's complete wire protocol from Hermes bytecode — every command,
  parser and CRC in JS, no custom native library — and ported it to pure Dart with passing
  tests (`RE_H59_PROTOCOL.md`, `PORT_OPENH59.md`).
- Therefore: feature parity is an engineering schedule, not a black-box dependency. We do not
  need to license a closed AAR to deliver core value, and we can audit every byte we send.
  `[EVIDENCE]`

### 7.3 Local-first is a structural advantage, not a feature
QWatch Pro's schema is built for server upload; it uses multiple cloud/location vendors and a
full notification listener. Our design keeps notification text on the phone, requires no
account for core use, and still shows cached data with provenance when offline. Privacy is
**verifiable in our architecture** rather than promised in a policy. `[EVIDENCE: both sides]`

### 7.4 Honesty beats decorative confidence
A competitor ECG mode with `provider_mode=demo` shows how easily "data" in this category can be
ambiguous. Our rules — muted dash instead of fake zero, source/timestamp on every sample,
`estimated/unavailable` states, medical disclaimers — turn trust into a differentiator.
`[EVIDENCE + USER REQ]`

### 7.5 We can add breadth without adding clutter
`FEATURE_PARITY.md §6` maps all 90+ features onto the existing six surfaces (Today, Insights,
Track, Band, Settings, Detail) with no new tabs, plus a searchable feature index planned at P2.
QWatch Pro needed ~197 components; our roadmap needs grouped rows and Detail pages. That is the
scalable way to reach parity while keeping the Apple-like feel. `[EVIDENCE]`

### 7.6 Quality bar is measurable
<1.5 s first screen, 60 fps charts, ≥44 pt targets, WCAG AA, zero clipped content, clean
`flutter analyze`, 40 passing tests. These are written targets we can verify on the real Galaxy
S25; no comparable bar is documented for the competitor. `[EVIDENCE + ASSUMPTION about competitor]`

**One-sentence thesis:** *We can match QWatch Pro's feature list because we recovered the
protocol; we can beat it because our phone-side app is local-first, honest and built to Apple's
quality bar instead of being a cloud storefront with 197 screens.*

---

## 8. Messaging and positioning summary

### Category
"The calm, private companion for your H59 band — every feature, none of the noise."

### Positioning statement
For people who want their band's data to be **theirs**, H59 is a companion app that puts Apple-
grade design, on-device privacy and complete feature coverage in one quiet interface. Unlike
cloud-tethered band apps that push paid faces, account walls and clutter, H59 keeps your
notifications and health data on your phone and shows honest numbers with clear provenance.

### Three message pillars
1. **Beautiful by design, not by decoration.** Borderless white/black Cupertino UI, real
   controls, one clear action per screen. No ads, banners, gradients-as-decoration or streaks.
   *Proof:* UI_STRATEGY.md spec; benchmark targets; six-surface architecture.
2. **Private by architecture.** Notification text never leaves the phone; no account needed for
   core use; cached data works offline. *Proof:* native privacy-safe payload; local persistence.
3. **Complete, and open.** All 90+ behaviours on a P0–P3 roadmap, driven by a recovered,
   documented, pure-Dart protocol — no closed vendor SDK for the core. *Proof:* RE docs, 40
   tests, FEATURE_PARITY.md.

### Proof points to lead with (in this order)
- "Every reading on one calm screen — no card pile, no upsell banners."
- "Your notification text stays on your phone. We send a constant haptic trigger to the band."
- "Works from saved data when Bluetooth is off — with a timestamp, never a fake number."
- "The protocol is open and documented; the core app is independent of any vendor SDK."

### Language to use / avoid
| Use | Avoid (unsupported or self-defeating) |
|---|---|
| "Paid faces and marketplace upsells" `[EVIDENCE]` | "Competitor is full of ads" `[ASSUMPTION]` |
| "Cloud-dependent features" `[EVIDENCE]` | "They sell your health data" `[ASSUMPTION — no evidence]` |
| "We process notifications on-device" `[EVIDENCE]` | "They upload your notifications" `[ASSUMPTION]` |
| "Full feature parity on our roadmap" `[EVIDENCE]` | "We already have every feature" `[FALSE today]` |
| "Estimated, not diagnosed" `[EVIDENCE]` | Any medical efficacy claim |

### What not to promise yet
- Hardware-verified real-time streaming/sync, ECG risk parity, Strava/Health Connect shipping,
  OTA/watchfaces out of stub, or iOS notification/SMS/call parity. Say "on the roadmap" or
  "Android-only", never "done".

---

## 9. Product decisions implied by this analysis

1. **Keep the UI spec non-negotiable.** Treat UI_STRATEGY.md as a quality contract; feature work
   must not reintroduce card clutter, FABs, Material widgets or upsell surfaces. `[EVIDENCE]`
2. **Reclassify P3 "novelty" items as planned parity.** Update `FEATURE_COVERAGE.md`'s "low-
   priority novelty" label for meetings/prayer/Quran/social to "P3 — full parity scope", so the
   docs do not contradict `FEATURE_PARITY.md`. (No source changes made here.)
3. **Prioritise hardware verification of the transport before new features.** It is the highest-
   leverage gap: it validates the open-protocol advantage end to end.
4. **Decide the ECG position explicitly.** Either (a) ship waveform + derived parameters with
   honest `estimated` labelling and no diagnosis claim, or (b) delay — but do not silently claim
   six-dimension risk parity. `[EVIDENCE + regulatory caution]`
5. **Keep the no-ads/no-paid-store stance as positioning, and solve sustainability separately.**
   It is a deliberate differentiator, not an oversight.
6. **Do not license the vendor AAR for the core.** Use native/MChannel only for OS APIs and
   high-risk binary paths (DFU, codecs), preserving the open-protocol advantage.
7. **Disclose platform gaps on iOS**, never fabricate disabled-feature data.
8. **Only make competitor claims that carry an `[EVIDENCE]` tag above.** Everything else is
   internal reasoning.

---

## 10. Bottom line

QWatch Pro is the breadth incumbent with real strengths in health metrics, the phone bridge and
integrations — and real weaknesses in clutter, cloud dependence, a very broad permission
footprint, paid marketplace upsells and unverifiable notification/health-data handling. H59 is
narrower today but is built on the two things that are hard to retrofit: an open, recovered
protocol and a local-first, Apple-quality phone experience. The winning move is to close the
feature gap on schedule **without** importing the competitor's clutter, cloud dependency or
commercial noise, and to communicate only what the evidence supports.
