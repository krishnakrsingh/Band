# Privacy / Security Critique — Notification Push & AI Health Insights

**Role:** independent privacy/security review (subagent). **No app source was modified.**
**Scope:** all `android/app/src/main/kotlin/com/h59/h59/push/**/*.kt`, `lib/push.dart`,
`lib/ai.dart`, `lib/data_features.dart`, `lib/persistence.dart`,
`docs/NOTIFICATION_PUSH_PLAN.md`, `docs/PUSH_IMPLEMENTATION.md`, `docs/AI_INTEGRATION.md`.
Supporting wiring in `lib/screens.dart`, `lib/features.dart`, `lib/main.dart`,
`android/app/src/main/AndroidManifest.xml` was read to verify how the audited layers are
actually reached.

## Executive answer to the brief

| Question | Answer |
|---|---|
| Notification text / SMS body / caller number / package name leave device? | **No** from the push path (verified per component below). **Yes, health data** leaves via Gemini — and on one screen without consent. |
| AI opt-in truly opt-in (no network before consent)? | **No.** `lib/screens.dart:308` force-enables the AI client before the request on a row labelled “Opt-in”. **P0.** |
| API key safe / no hardcode? | No source literal ✓, but `--dart-define` compiles the key into the AOT binary (extractable) ✗, and a plaintext SharedPreferences key slot exists ✗. |
| Exported files leaking PII? | Not today (`onExport` is unwired), but the JSON payload embeds a user-editable `deviceName` — latent leak. |
| Permissions minimal? | Almost. `ACCESS_NOTIFICATION_POLICY` and `POST_NOTIFICATIONS` are unnecessary; no `READ_SMS`/`READ_CALL_LOG`/`CALL_PHONE` ✓. |
| Kotlin bytecode path that could leak extras? | None today; the bridge's `String payload` parameter is a latent foot-gun. |
| Android 13–16 compliance? | `exported` flags, listener permission, no FGS, no dynamic receivers are correct. Missing runtime-grant UX, one API-level off-by-one, Play declarations pending. |
| DoS / unbounded queues? | Native queues are bounded correctly. One unbounded import path. |
| Failures degrade gracefully? | Yes across native, storage and AI layers (no-ops, result objects, timeouts, cancellation). |

**Privacy score: 6 / 10.** The native capture layer is genuinely well designed (data
minimisation is enforced in bytecode, not just comments) and the AI transport layer itself
is careful. The score is dragged down by one real P0 consent bypass on the default tab,
client-side key embedding, and a small set of latent/over-broad surfaces that should be
cleaned up before release.

---

## Positive controls verified (do not regress)

- `H59NotificationListenerService.kt:59-68` reads **no** `tickerText`, `extras`, title or body;
  emits `kind/type/source/ts/dnd` only. `source` is `PushTypes.label(type)`, **not** the raw
  package name (`:64`), which is stricter than the plan's example at `NOTIFICATION_PUSH_PLAN.md:413`.
- `PackageTypeMapper.map()` (`PushTypes.kt:49-69`) uses `packageName` solely for an on-device
  lookup, never emits or writes it.
- `SmsReceiver.kt:13-17` never calls `getMessagesFromIntent()`; only `hasExtra("pdus")` is
  checked — no SMS text enters process memory.
- `CallMonitor.kt:26-29` never reads `EXTRA_INCOMING_NUMBER`; no `READ_CALL_LOG` is declared.
- `BandHapticBridge.kt:9-11, 40-46` — the only string ever handed to the band is the
  compile-time constant `"h59"`; `PushHaptics.buzz()` is the single call funnel.
- `PushEventBus.kt:29,37` caps the pending queue at 128; `H59NotificationListenerService.kt:12`
  uses a 64-entry `LruCache`; `data_features.dart:632,703-708` caps report history at 20.
- `ai.dart:315-327` checks `enabled` and key **before** constructing the client or posting;
  the key is sent in `x-goog-api-key` (`:342-347`), not the URL; `AiConfig.toString()` (`:199-200`)
  omits it; `:398-401` always closes the client; `.timeout()` at `:372`; full error mapping
  and `analyzeSafe` result object at `:404-416`.
- `AndroidManifest.xml:54,68,74,80` sets `android:exported="false"` on every receiver and
  the service; `BIND_NOTIFICATION_LISTENER_SERVICE` is on the service element (`:56`), not a
  `uses-permission`; no FGS and no dynamically registered receivers.
- `push.dart:111-226` is a graceful no-op on non-Android platforms and on
  `MissingPluginException`/`PlatformException`.

---

## P0 — must fix before any release

### P0-1 — AI opt-in is bypassed on the default Insights tab; network request fires with zero consent

**File:line:** `lib/screens.dart:294`, `lib/screens.dart:296-309` (especially **308** and **309**),
`lib/screens.dart:522-528`, `lib/main.dart:205`.

`GeminiHealthAi()` at line 294 correctly starts with `AiConfig.enabled == false`
(`lib/ai.dart:148`). But `_openAiReport()` then calls `_ai.config.enable()` **unconditionally**
at line 308, immediately followed by `_ai.analyzeSafe(summary.toString())` at line 309. The
user-facing row at lines 522-528 is explicitly labelled *“Opt-in · Gemini 3 · aggregated data
only”*, and the widget is the default second tab (`lib/main.dart:205`). One tap sends heart
rate, resting HR, SpO2, steps, sleep duration and battery (`screens.dart:297-305`) to
`generativelanguage.googleapis.com`, together with the `x-goog-api-key` header. This
contradicts `docs/AI_INTEGRATION.md:14-16` and `docs/PUSH_IMPLEMENTATION.md`-style privacy
claims. It also means the `optInRequired` guard in `ai.dart:315-320` can never fire on this
path.

**Exact fix:** delete `lib/screens.dart:308`. Then consolidate onto the already-correct gate
in `lib/features.dart:2309-2320` — either remove the duplicate "Intelligence" section
(`lib/screens.dart:518-531`) so `AiInsightsScreen` (`main.dart:136-139`) is the only AI entry
point, or add `bool _aiOptedIn = false;` to `_InsightsScreenState`, drive both
`_ai.config.enable()/disable()` and the tap handler from a single explicit switch whose
subtitle states that the health summary leaves the device, and early-return from
`_openAiReport` with an "enable first" message when `_aiOptedIn == false`. Add a widget test
asserting **no HTTP call** before the switch is toggled.

---

## P1 — fix before shipping

### P1-1 — API key is compiled into the shipped binary by `--dart-define`

**File:line:** `lib/ai.dart:149` (`String.fromEnvironment('GEMINI_API_KEY')`),
`docs/AI_INTEGRATION.md:37-52` (release-build recipe).

There is no hard-coded literal in source ✓, but `dart-define` values become string constants
in the Dart AOT snapshot; `strings lib/arm64-v8a/libapp.so | grep AIza` recovers the key from
any downloaded APK. A released client key is a public key: quota theft, billing abuse and
misattribution follow. `AiConfig.toString()` hiding it and the header-not-URL choice are good
but do not change extractability.

**Exact fix:** do not ship a usable key in the client. Host a small proxy you control, point
`AiConfig.baseUrl` at it, and inject the real key server-side (remove the
`x-goog-api-key` header at `lib/ai.dart:342-347`, or make it conditional on an explicit
debug-only flag). If a client key is unavoidable for this build, restrict it in Google Cloud
to the `com.h59.h59` Android app (SHA-1 + package), the Generative Language API only, and a
low daily quota — and treat it as fully public. Additionally build with a git-ignored
`--dart-define-from-file` so the key never lands in shell history or CI logs.

### P1-2 — Plaintext API-key persistence slot exists and contradicts the documented guarantee

**File:line:** `lib/persistence.dart:203` (`String get apiKey`),
`lib/persistence.dart:216` (`saveApiKey`), `lib/persistence.dart:250-271` (writes the whole
`_settings` map as plaintext `jsonEncode` into `SharedPreferences` key `h59.settings`).

`saveApiKey` has no call sites today, so this is latent, not active. But if wired, the key is
stored unencrypted in app data (readable on a rooted device, in unencrypted backups, and via
`adb backup` on debuggable builds). It directly contradicts `docs/AI_INTEGRATION.md:64`:
*"Keys are held in memory only — nothing is written to disk by this layer."*

**Exact fix:** delete lines 203 and 216 of `lib/persistence.dart` and ensure no `apiKey`
entry exists in `_settings`. If runtime key entry is later required, use `flutter_secure_storage`
(Android Keystore / `EncryptedSharedPreferences`) with a dedicated key and never include it in
the `h59.settings` blob or any export.

### P1-3 — Unnecessary sensitive permissions remain declared

**File:line:** `android/app/src/main/AndroidManifest.xml:11` (`POST_NOTIFICATIONS`),
`android/app/src/main/AndroidManifest.xml:16` (`ACCESS_NOTIFICATION_POLICY`).

`ACCESS_NOTIFICATION_POLICY` is required only to *change* DND; the code merely **reads**
`currentInterruptionFilter` at `H59NotificationListenerService.kt:43-45`, which needs no
permission. On Android 13+ this appears as "Do Not Disturb access" in App info and adds Play
declaration burden. `POST_NOTIFICATIONS` is an API-33 runtime permission and no notification
or foreground service is posted anywhere in the audited code, so it is also unused.

**Exact fix:** delete `AndroidManifest.xml:16` and, unless a notification is actually added,
delete `AndroidManifest.xml:11`. If an HR alert notification is planned, keep line 11 but add
the contextual `Permission.notification.request()` call in `OnboardingPermissionsScreen`
(the plan's step 4 at `NOTIFICATION_PUSH_PLAN.md:644` is not implemented). The remaining
permissions — `READ_PHONE_STATE`, `RECEIVE_SMS`, `SEND_SMS`, `RECEIVE_BOOT_COMPLETED`,
`VIBRATE`, BLE set — are justified by the implemented code and are minimal.

### P1-4 — Runtime grants are never requested, so the capture stack silently does nothing on API 23+

**File:line:** `lib/push.dart:128-152` (status only), no `permission_handler` request anywhere;
`NotificationPushPlugin.kt:115-117` correctly refuses to send SMS without `SEND_SMS`.

Not a leak — it degrades gracefully — but `RECEIVE_SMS`/`READ_PHONE_STATE` remain denied, so
the advertised haptics never fire on the S25. `docs/PUSH_IMPLEMENTATION.md:75-76` acknowledges
the wiring is outside the owned files.

**Exact fix:** implement plan §7 step 4 in the permissions UI: request `Permission.phone` and
`Permission.sms` in a user gesture, one group at a time, then call `PushApi.status()` again on
resume. Keep notification access as a Settings deep link (`PushApi.openNotificationSettings()`),
never as a runtime permission.

---

## P2 — cleanup / defence in depth

### P2-1 — “Enable & generate” conflates consent with transmission

**File:line:** `lib/features.dart:2343-2352`.

Even on the correctly-gated `AiInsightsScreen`, the button at lines 2347-2352 auto-enables AI
and immediately calls `_generate()` in the same tap. That is a single combined action, not a
separate informed opt-in.

**Exact fix:** when `_optedIn == false`, make the button only call
`setState(() => _optedIn = true)` (plus `service.setEnabled(true)`) with an explanatory
caption, and require a second tap of a clearly labelled "Send health summary to Google"
button to call `_generate()`.

### P2-2 — Export payload embeds a user-editable device name

**File:line:** `lib/data_features.dart:89-90` (`'deviceName': vitals.deviceName`, `'firmware'`),
`lib/models.dart:46,61` (mutable `deviceName`), `lib/screens.dart:726` (UI exposure).

A user who renames the band to their own name will include it in every JSON export. Today
`DataManagementScreen` is mounted without `onExport` (`lib/main.dart:145-146`), so nothing is
actually written or shared, and the 240-character preview (`data_features.dart:782-788`) is
local only — but the planned file/share wiring would leak it.

**Exact fix:** remove lines 89-90 from `HealthExporter.toJsonMap`, or gate them behind an
`includeDeviceMetadata` flag defaulting to `false`. Add a line to the export dialog warning
that the payload contains health data and should be shared only with trusted parties.

### P2-3 — Unbounded import input can freeze the UI (DoS)

**File:line:** `lib/data_features.dart:203-213` (`jsonDecode(raw)` on arbitrary length),
`:252-320` (unbounded loops over `hrHistory`/`days`/`sleep`), `_ImportDialog` at
`lib/data_features.dart:1024-1031` (`maxLines` limits height, not characters).

**Exact fix:** at the top of `importJson`, add
`if (raw.length > 5 * 1024 * 1024) return const ImportFailure('Export is too large.');`
and cap each structural list (e.g. 100 000 entries, emitting a warning rather than throwing)
before the loops at lines 252, 265 and 293.

### P2-4 — `baseUrl` is unrestricted, so key + summary can be redirected to any host

**File:line:** `lib/ai.dart:180-189` (setter and endpoint builder), `lib/ai.dart:342-347`
(key header sent to that endpoint).

No UI sets `baseUrl` today, but a tampered persisted/remote value would exfiltrate both the
API key and the health summary.

**Exact fix:** in the `baseUrl` setter, parse with `Uri.parse`, require `uri.isAbsolute`,
`uri.scheme == 'https'`, and a host of either `generativelanguage.googleapis.com` or a
compile-time approved proxy host; throw `ArgumentError` otherwise. Remove the documented
"point at your own proxy" example (`docs/AI_INTEGRATION.md:92-98`) unless the allowlist covers it.

### P2-5 — Prompt input is unbounded and delimiter injection is possible

**File:line:** `lib/ai.dart:278-305` (`buildHealthPrompt` interpolates `summary` verbatim),
`lib/data_features.dart:508-519` (user `notes` merged into the summary passed at
`data_features.dart:439-442`).

A caller-provided note containing PII is sent verbatim, and a note containing
`--- END SUMMARY ---` can break out of the delimiter and act as prompt injection.

**Exact fix:** in `analyze()` (`lib/ai.dart:328`), reject summaries over a fixed cap (e.g.
8 KB) with `AiFailureReason.badResponse`; in `buildHealthPrompt`, strip or escape the exact
delimiter strings from `summary` and document that `notes` must contain no personal data.

### P2-6 — Kotlin bridge still exposes a free-form `String payload`

**File:line:** `BandHapticBridge.kt:15` (`fun push(type: Int, payload: String)`),
`:23` (publicly mutable `var impl`), `:29` and `:44-45` (guards).

No present caller can pass anything but the constant, and the commented Phase-4 impl repeats
the `require` — but the *interface* still permits arbitrary text to cross the band boundary,
and any future implementation that forgets the guard would break the product promise.

**Exact fix:** remove the parameter entirely — change the interface to `fun push(type: Int)`
and move `HapticPayload.VALUE` inside each concrete bridge implementation immediately before
the `MessPushUtil.pushMsg` call (as the original plan §6.2 had it). This makes the leak
*unrepresentable* in bytecode rather than guarded by convention. Optionally make
`BandHaptics.impl` setter-only via an explicit `install()` function.

### P2-7 — API-level off-by-one in notification-access check

**File:line:** `NotificationPushPlugin.kt:132` uses `Build.VERSION_CODES.O` (API 26) but calls
`NotificationManager.isNotificationListenerAccessGranted()`, added in API 27 (`O_MR1`).

On an API-26 device this throws `NoSuchMethodError` instead of returning status. The plan
correctly says API 27+ (`NOTIFICATION_PUSH_PLAN.md:103`). Not a privacy leak, but a crash on a
supported API level.

**Exact fix:** change line 132 to `Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1` and
keep the `Settings.Secure` fallback for API 26 and below.

### P2-8 — Default `PushStatus.enabled = true` is misleading

**File:line:** `lib/push.dart:86`.

`status()` reports `enabled: true` on non-Android platforms or when the plugin is missing
(`push.dart:129,135-139`), so the UI can show capture as active when nothing is running.

**Exact fix:** default `enabled` to `false` and let the native `getStatus` response
(`NotificationPushPlugin.kt:88`) be authoritative; optionally add an explicit
`supported` field.

### P2-9 — Error path may echo reply details

**File:line:** `NotificationPushPlugin.kt:122` — `result.error("SMS_FAILED", e.message, null)`.

Some OEM `SmsManager` exceptions include recipient or message fragments in their message.

**Exact fix:** return a fixed message (`"Could not send SMS"`), and if details are needed,
log them only in debug builds with no number/text. Also validate the number with
`PhoneNumberUtils.isGlobalPhoneNumber(number)` before `sendTextMessage`, and keep the
invariant documented at `lib/push.dart:211-213` that the number is always user-entered —
no caller number is captured anywhere in this codebase today.

### P2-10 — Two independent AI clients / duplicated consent state

**File:line:** `lib/main.dart:136-139` + `lib/features.dart:2216-2234` vs
`lib/screens.dart:294` + `lib/features.dart:2250`.

`GeminiHealthAiService` and `InsightsScreen._ai` each own an `AiConfig`, so consent state and
key are duplicated and can diverge (this is what makes P0-1 possible). The `enabled` flag is
also in-memory only and resets on every navigation, which is safe for privacy but confusing
for users.

**Exact fix:** construct one `GeminiHealthAi`/`AiConfig` in `AppStore` or `_H59AppState`, inject
it into every AI screen, and expose a single `optedIn` flag with a single "Forget consent &
clear reports" control.

---

## Android 13–16 compliance notes

- `targetSdk`/runtime permission UX: `POST_NOTIFICATIONS`, `READ_PHONE_STATE`, `RECEIVE_SMS`
  and `SEND_SMS` are all dangerous/special on 13+ but none are requested by the audited code
  (P1-4). Declare-then-never-request is safe but leaves the feature inert.
- Android 14 (API 34): explicit `android:exported` on all components ✓; no dynamic receivers
  (so no `RECEIVER_NOT_EXPORTED` requirement) ✓; `NotificationListenerService` is
  system-bound and needs no FGS ✓.
- Notification-filter metadata (`AndroidManifest.xml:60-65`) correctly narrows callbacks to
  conversations/alerting and excludes ongoing/silent ✓.
- Rebind after reboot (`BootReceiver.kt:14-20`) is API-24 guarded and wrapped in `try/catch` ✓.
- Work-profile listeners are ignored by the system and DPC can block them — document as a
  known limitation (plan §11). DND suppression is implemented at
  `H59NotificationListenerService.kt:42-45,69` ✓.
- Play: notification access + `READ_PHONE_STATE`/`RECEIVE_SMS`/`SEND_SMS` require the
  Permissions Declaration Form and a Data Safety disclosure; privacy policy and reviewer
  demo are still outstanding (plan §9 Phase 6). Nothing in this code uploads notification
  text, which is the strongest review argument — **provided P0-1 is fixed**, since the AI path
  *does* upload health data.

## Graceful-degradation summary

All failure paths are non-crashing: `push.dart` no-ops off-Android and on channel errors;
`AppPersistence` and `AiReportStore` fall back to memory (`persistence.dart:179-191`,
`data_features.dart:654-718`); `HealthImporter` never throws (`data_features.dart:163-213`);
`analyzeSafe` maps every failure to `AiUnavailable` (`ai.dart:404-416`); cancellation closes
the socket (`ai.dart:213-218`); `AiConfig` never logs the key. No unbounded queue exists in
the native push stack. The only unbounded-input risks are import (P2-3) and prompt size (P2-5).

**Final score: 6/10** — data minimisation in the native capture path is excellent (would be
9/10 on its own); the ungated AI request, extractable key and over-broad permissions cap the
overall rating until P0-1 and P1-1…P1-3 are fixed.
