# Device control — current state

**Date:** 10 Dec 2026
`lib/device_features.dart`, `lib/device_settings.dart`, `lib/protocol.dart`,
`lib/store.dart`.
Pure frame builders (`DeviceControl`) plus the three device-management
destinations in `device_settings.dart` (Reminders, Band controls, Power &
diagnostics); callers write frames over BLE. No transport inside frame-builder
classes.

## Frame honesty

- **Verified:** recovered command key + payload from vendor bytecode /
  captured frames; golden-frame tests required for protocol changes.
- **Inferred:** verified key + inferred payload; requires on-air validation;
  user-facing copy says hardware not verified where applicable.
- **Send-only:** `onCommand` / `sendRaw` returns phone GATT write acceptance;
  not band acknowledgement. Never invent ACK.
- Nothing claims band-side success; toasts say **sent**, never done.
- No unrecovered opcodes; no stubs pretending success.
- Screenless H59: no watchface, OTA, brightness, display, music, weather,
  contacts, ECG, phone GPS, power-off without verified opcode.

## Commands / controls

- **Clock:** `setTime`; app sets band time on connect; no redundant manual
  set-time row.
- **Alarms:** `setAlarm`; `clearAlarm`; up to 5; slot; BCD time; repeat mask;
  enabled. `AlarmsScreen`.
- **Reminders:** `store.reminders`; sedentary reminder + interval; drink
  reminder; alarms; quiet mode; `setSedentaryReminder`; `setDrinkReminder`.
- **Heart rate:** `setHrInterval`; `setHrAlerts`; `buildHrAlertPacket`;
  interval; band-reported interval; app alert low / high; enabled.
- **Action button:** `setTouchConfig`; `TouchApp`; single / double / triple;
  actions; tap window; `band_taps.dart`, `band_actions.dart`.
- **Firmware gesture** app type; separate from phone-side mapped actions.
- **Calls:** answer / reject; incoming calls; quick call; SMS where permitted.
- **Find:** `findBand`; `FindPhoneApi.start/stop`.
- **Sport:** `startSport`; `stopSport`; `pauseSport` / `resumeSport` frame
  builders (pause/resume not currently exposed in UI); sport type.
- **Power:** `setBatterySaver`; `reboot`; `closeBluetooth`; `factoryReset`
  confirmation; no power-off.

## Find phone
Band find-phone event → native ringtone + vibration. **Test find-phone
alert**; stop. Band-side trigger verification separate from phone alert test.

## Factory reset / destructive actions
Close Bluetooth confirmation; reboot confirmation; factory reset explicit
destructive confirmation; local delete-all-data separate from band reset.
Factory reset may require hardware verification; no claim band data erased
unless verified.

## Removed
Clock duplicate; find band duplicate; duplicate alarm slot; duplicate add
CTA; removed-feature controls; protocol-heavy copy in consumer UI. Technical
protocol references remain in `docs/RE_*` + code comments.

## Verification
Unit / golden protocol tests; widget tests; `flutter analyze --no-pub`;
`flutter test --no-pub`; on-air per `docs/REALNESS.md`. Flutter SDK unavailable
in this session.
