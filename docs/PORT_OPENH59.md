# OpenH59 Python protocol → Dart port

**Status:** implemented and unit-tested (24/24 passing).

## Source of truth

`C:\Users\krish\AppData\Local\Temp\openh59\band.py` (working Python client for the
user's exact band), plus `collect.py`, `index.php` (AI prompt) and
`docs\APPUNTI-TECNICI.md` (verified byte examples). Where the older SDK teardown
in `docs/RE_H59_PROTOCOL.md` disagrees with the Python client, **the Python
client wins**.

## Files created (only these)

- `lib/protocol.dart` — pure protocol library (no `flutter_blue_plus`, no
  Flutter imports; only `dart:typed_data`, `dart:math`, `models.dart`).
- `test/protocol_test.dart` — 24 unit tests with frames/values taken from the
  Python repo and its docs.
- `docs/PORT_OPENH59.md` — this file.

Nothing else in the app was modified.

## What is implemented

### Constants and framing

- NUS UUIDs (`6E400002`/`6E400003`), bc/SPP UUIDs (`de5bf72a`/`de5bf729`),
  all opcodes (1, 3, 13, 21, 22, 55, 57, 67, 105, 106), bc types
  (`0x4A` login, `0x30` init, `0x27` sleep, `0x2A` SpO2), RT types
  (1 HR, 2 BP, 3 SpO2, 8 stress, 10 HRV) and sleep-stage map (2/3/4/5).
- `openH59Checksum()` = `sum(bytes[0..14]) & 0xFF` and `makeH59Packet()` →
  exact 16-byte frames (`[cmd][14-byte payload][checksum]`).
- `crc16Modbus()` — CRC-16/MODBUS, init `0xFFFF`, poly `0xA001` — matches
  Python `crc16_modbus` exactly. ⚠️ The old SDK doc quotes poly `0x1021`;
  that is *not* what the working Python client uses.
- `bcFrame()` = `BC | type | len(u16 LE) | crc16(body,u16 LE) | body`
  (no padding, exactly like Python `bc_frame`).
- `H59FrameDecoder` and `BcFrameDecoder` reassemble split notifications and
  resynchronise on garbage; the bc decoder can optionally enforce CRC.

### Parsers (all pure, `Uint8List` in → typed values out)

| Data | Command | Parser |
|---|---|---|
| Device capabilities | cmd 1 response | `parseCapabilities()` |
| Battery | cmd 3 | `parseBattery()` |
| Real-time HR/SpO2/stress/BP | cmd 105 | `parseRealtimeSample()`, `summarizeScalarMeasure()`, `summarizeBpMeasure()` (Python `statistics.median` + `int`) |
| HR history, 5 min | cmd 21 | `parseHrHistory()` |
| Stress / HRV, 30 min slots | cmd 55 / 57 | `parseSlotHistory()` |
| Steps/calories/distance, 15 min | cmd 67 | `parseStepsHistory()` |
| Raw sleep days | cmd 13 | `parseSleepHistory()` |
| Hourly SpO2 min/max | bc `0x2A` | `parseSpo2History()` |
| Staged sleep (light/deep/REM/awake) | bc `0x27` | `parseSleepBlob()` |

Also: BCD conversions, UTC/naive-midnight timestamp helpers, bc login body
(`01 01 00 FF FE` + UTF-16LE account) and `toDayRecords()` /
`toSleepSession()` converters into the app's existing `models.dart` types.

### High-level facade

`OpenH59Protocol` exposes command builders (`setTime`, `battery`,
`setHrLogging`, `startMeasure`/`stopMeasure`, `requestHrHistory`,
`requestStressHistory`, `requestHrvHistory`, `requestSteps`,
`requestSleepHistory`, `bindBcChannel`, `requestSpo2History`,
`requestSleepNights`) and matching `parse*` methods. It is stateless apart
from a `now` clock and an optional bc account; the transport owns GATT I/O.

### AI summary

`buildAiSummary(AiSamples, {now})` reproduces `index.php?action=ai_prompt`:
6-month window, robust 5th/95th-percentile daily HR/SpO2/stress edges (raw
values below 12 samples), daily grouping, period roll-up, **last 7 days in
full CSV detail**, **older days as a lighter daily recap**, personal notes,
and the verbatim Italian instructions/units/data-quality text. Returns an
`AiSummary` whose `prompt` string is ready to pass to Gemini.
`AiSamples.fromProtocol(...)` builds the input from the typed parser outputs.

## Verification

```
flutter analyze lib/protocol.dart test/protocol_test.dart   # No issues found
flutter test test/protocol_test.dart                        # 24/24 passed
```

Full-project `flutter analyze` still exits non-zero because of **pre-existing,
sibling-owned files that this task forbids editing** (at the time of writing:
`lib/store.dart` `Undefined name '_persistence'` and an unused parameter in
`lib/features.dart`; earlier `lib/ai.dart`/`lib/onboarding.dart` errors were
also present and were likewise left untouched). Neither new file contributes
any analyzer issue.

## Integration notes for a transport

1. Subscribe to NUS notify (`nusNotifyUuid`) → `H59FrameDecoder.add()`; route
   frames with `frame[0] & 0x7F` to the matching parser. High bit `0x80` means
   error/unsupported.
2. Subscribe to bc notify (`bcNotifyUuid`) → `BcFrameDecoder.add()`; send bc
   requests on `bcWriteUuid` (20-byte SPP chunks if the transport requires it).
3. Call `bindBcChannel(account)` before any bc `0x27`/`0x2A` request.
4. Stop live streaming before bc collection to avoid foreign bytes entering
   the large-data buffer (documented bug in the SDK teardown).
5. `band.py` hardcodes `Europe/Rome`; these helpers use the host local zone.
   For devices in other zones, inject the `midnight` callback into
   `parseSleepBlob()` (and pass an explicit `now`/`base`) to emulate Rome.
