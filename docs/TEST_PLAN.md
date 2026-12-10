# Test plan — current state

Run:

```powershell
flutter analyze --no-pub
flutter test --no-pub
flutter build apk --debug --no-pub
```

Target Flutter 3.35.7 / Dart 3.9.2. **No test count is quoted here; read the
`flutter test` output. Flutter SDK was not available in this docs session.**

## Coverage areas

- **Protocol golden frames:** exact bytes pinned to recovered vendor frames;
  CRC8 / CRC16; NUS + bc; alarms; set time; HR; steps; sleep; SpO₂; stress;
  HRV; BP; sport-plus; naps; capability; reminders; HR alerts; touch; call;
  find; sport. New protocol code requires golden-frame tests pinned to vendor
  AAR / captured bytes.
- **Transport:** scan / pick; connect; disconnect; reconnect; capabilities;
  history; sync truth; no history vs empty history; real vs no reading; live
  HR phases; spot measure; sport-plus; SPP / NUS routing; frame retention;
  errors; no fabricated data.
- **Store:** persistence; cached vitals; realistic data honesty; sync; alerts;
  quiet mode; reminders; calls; AI consent; key; wipe; retention; alarm
  persistence; band taps / actions; find-phone; gesture; lifecycle.
- **Screens:** Today; Insights; Track; Band; Settings; Sleep; Sport; Alarms;
  Vitals; Data; AI; permissions; push; DeviceControl; onboarding;
  empty states; no invented values; no stale removed features; my current UX
  changes (navigation, confirmations, AI relocation, Find band, reminders,
  sport picker, disabled blank summary, rendering bug).
- **Data features:** JSON / CSV round trip; strict import; invalid records;
  schema versions; retention; replace confirmation; AI report persistence;
  clear; no invented restoration.
- **Push:** category mapping; master; per-category; quiet; call/SMS;
  notification access; no message content; only category byte to band.
- **AI:** opt-in; key; aggregated only; no raw samples; no notification
  content; output validation; saved reports; failure; consent revocation.
- **Robustness:** malformed persisted JSON; invalid imports; missing fields;
  empty history; disconnected; throwing source; failure honesty.

## Hardware verification (not replaceable by unit tests)

1. Connect real phone + H59; stop `com.qcwireless.qcwatch`.
2. Connect / reconnect; sync known real history; verify no invented readings.
3. Verify inferred commands on band per `REALNESS.md`, one at a time.
4. Verify action button single / double / triple; calls; find band; find
   phone; HR; reminders; touch; power; alarms; sport; push category buzz.
5. Verify screens on narrow phone; scrolling; tab clearance; text scaling;
   accessibility; real screenshots.
6. Run release checks; Android permissions; privacy; AI key; backup policy;
   release signing; minify when enabled.

## Realness rules
No fabricated data; no "done"; sent ≠ confirmed; unverified stays unverified;
no tests weakened to match incorrect output; fix incorrect output or fix a
clearly wrong test openly.
