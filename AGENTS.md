# AGENTS.md — H59 band companion

**Start with `docs/HANDOVER.md`** — it has the objective, current green state
(analyze clean / 227 tests / debug APK builds), architecture map, verified-vs-unverified
lists, on-air verification recipe, and pending user inputs.

Quick commands:
```
flutter analyze --no-pub
flutter test --no-pub
flutter build apk --debug --no-pub
```

Hard rules: never fabricate band data; label unverified claims; toasts say "sent" not
"done"; only notification category bytes go to the band (never message text); new protocol
code needs golden-frame tests pinned to vendor AAR bytes; keep `docs/REALNESS.md` honest.
