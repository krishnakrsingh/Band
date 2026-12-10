# Architecture — current state

**Date:** 10 Dec 2026

Flutter + native Android companion for screenless H59. Transport-agnostic
Dart state layer; Cupertino UI; local SharedPreferences persistence; optional
Gemini. Honesty boundaries in [`REALNESS.md`](REALNESS.md).

## Layering

```text
H59 band
  NUS service 6e40fff0… + write 6e400002 + notify 6e400003
  SPP service de5bf728 + notify de5bf729 + write de5bf72a
        │
        ▼
lib/ble.dart       BleBandSource: scan/connect/GATT, decode, history,
                   live HR, measurements, reconnect, raw writes
        │ BandSource → BandStatus + BandReading
        ▼
lib/store.dart     AppStore (ChangeNotifier): vitals, settings, sync,
                   persistence, alerts, call actions, capability checks
        │ notifyListeners
        ▼
lib/screens.dart + lib/features.dart + lib/device_features.dart
+ lib/data_features.dart + lib/onboarding.dart
        │ lib/ui.dart + lib/theme.dart
        ▼
Phone UI (5 tabs + pushed pages)

lib/persistence.dart   SharedPreferences JSON + settings
lib/push.dart          metadata-only phone alerts → band category bytes
lib/call_control.dart  native call control facade
lib/ai.dart            opt-in Gemini + aggregated prompts
```

## Dart modules

- `main.dart` — startup; light Cupertino theme; onboarding; 5-tab `AppShell`;
  routing; push bridge; AI wiring; data callbacks.
- `protocol.dart` — pure protocol: NUS framing/CRC; bc CRC16; builders;
  parsers; capability bitmap; sleep; sport-plus; naps; call; HR; reminders;
  HR alerts; touch; sport session; AI summary.
- `models.dart` — vitals, days, sleep, naps, sport, readings, capability
  models; zero / empty means no reading.
- `screens.dart` — Today, Insights, Track, Band, Settings, Detail; shared
  metric / sleep rendering where already consolidated.
- `features.dart` — Sleep, Sport, Alarms, Vitals, Find band (registered;
  linked from Band inline action), Data, AI, Permissions, Push rules; sport
  catalog; import/export UI; confirmations.
- `device_features.dart` — `DeviceControl` frame builders; Device control;
  reminders; calls; action button; HR; touch; find phone; power.
- `data_features.dart` — versioned JSON + CSV export; strict import; retention
  helpers; AI report store; AI summary adapters.
- `ui.dart` — IosPage / IosSection / IosRow / MetricCard / IosButton;
  BarChart / StepsChart / SparkBars / SleepStageBar / BatteryRing; tabs;
  toast; shared spacing-oriented primitives.
- `theme.dart` — type / color / spacing tokens.
- `push.dart` — `PushEvent`, `PushStatus`, `PushCategory`, `PushApi`,
  `BandPushBridge`; only category byte sent.
- `band_taps.dart`, `band_actions.dart`, `call_control.dart` — band press /
  phone action handling.

## Connect + sync

1. Bind saved band remote id; otherwise scan; pick H59 match; scan name /
   bound id; connect; discover GATT.
2. Negotiate capabilities; set band time; request available history.
3. Decode real frames; publish `BandReading`s; merge into `Vitals`; persist.
4. Pull sport-plus; sync optional / manual; sync only claims history when band
   sent it; `sendRaw` = phone write accepted only.
5. Reconnect policy + auto-sync as configured; cached vitals remain honest.

## Persistence + data

SharedPreferences keys / JSON in `persistence.dart`. Settings + cached vitals;
alarms app-side copy; AI key + consent; saved reports; retention pruning.
Explicit JSON / CSV; validated import; retention; full wipe. No cloud server;
AI opt-in sends aggregated health data to Gemini only on request.

## Native Android

`android/app/src/main/kotlin/com/h59/h59/`:

- `push/NotificationPushPlugin.kt` + `H59NotificationListenerService` —
  metadata-only notifications / calls / SMS; per-category switches; master;
  DND / quiet logic; no notification body forwarding.
- `call/CallControlPlugin.kt` — answer / reject calls.
- Find-phone ringtone / vibration; action-button handling; flashlight; media;
  camera app launch; app launching; related helpers.
- `MainActivity.kt` — plugin registration.

## UI contract

Forced light / white canvas with an iOS-blue accent (tab selection, switches,
sliders, primary buttons, nav back buttons); settings/list rows use coloured
icon tiles; bare glyph colour marks data (heart rate red, steps blue, …).
No fabricated zeros; `kNoData = '—'`; shared honesty; no claims of band-side
success without evidence; unverified inferred protocols labelled.

## Removed

Watchface; OTA / DFU; brightness; display; music; weather; contacts; camera
in-app; ECG; phone GPS; Health Connect; band file transfer; manual health
logging; Focus timer; duplicate screens / hubs already removed. See
[`UX_AUDIT.md`](UX_AUDIT.md) for current remaining consolidation.
