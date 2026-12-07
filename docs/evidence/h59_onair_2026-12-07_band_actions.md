# On-air check — 07 Dec 2026, band-side actions

Device: `RZGL325K28P` (SM-S931B) · Band: `H59_BA06` on BLE · APK: debug build
`build/app/outputs/flutter-apk/app-debug.apk`.

## Connection and live data

App launched with the vendor app force-stopped; band connected on the first try and
the Band tab showed the real device:

- `H59_BA06` · Connected · Charge **43 %**
- Today tab: heart rate **87 bpm**, steps **6154**, sleep **5 h 8 m**
  (screenshot `img/app_home.png`, `img/app_band.png`)

These are live values from the band, not demo data.

## Find my phone (0x73 type 62 → native alert)

Triggered from **Settings → Device control → Phone alerts → Test find-phone alert**
(the same code path the band's type-62 event uses).

```
I H59FindPhone: find-phone start: alarm ringtone + vibration
I H59FindPhone: find-phone stop
```

While ringing, `dumpsys media.audio_flinger` reported `1 Tracks of which 1 are
active`; after the stop tap it reported `1 Tracks of which 0 are active`. So a real
audio stream was playing and was released by the stop call.

## Camera page (gesture appType 5 / cmd 0x02)

The page was launched on the device and tapped once to shoot. Result pulled from
the gallery:

```
/sdcard/Pictures/H59/H59_1796647890187.jpg   363,709 bytes
content query → _display_name=H59_1796647890187.jpg, relative_path=Pictures/H59/
PIL: size (4080, 3060), mean brightness 2.6, max 58
```

That is a real 12 MP JPEG written through MediaStore. It is dark because the phone
was face-down on a desk.

Caveats, stated honestly:

- The page is `exported="false"`, so for this one check the manifest was temporarily
  flipped to `true`, the page was started with `adb shell am start`, and the flag was
  set back to `false` and rebuilt before the APK that is currently installed.
- `adb exec-out screencap` returns a black frame for the camera surface, so the live
  preview could not be captured as an image. The preview is nonetheless running:
  the legacy `Camera` API refuses `takePicture` unless `startPreview` succeeded, and
  the shot above came back from it.

## Still not verified (needs the band to send the event)

- Band-initiated find-phone (`0x73` type 62 payload 1/0).
- Band touch gestures (`0x73` type 40): camera open, shutter, manual heart rate.
- Band camera actions on cmd `0x02` (1/2/3).
- Whether the touch-config write actually changes the band's gesture assignment
  (payload byte order is inferred, only the appType table is verified).
