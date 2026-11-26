from pathlib import Path

root = Path(r"C:\Users\krish\Downloads\band\docs")

p = root / "TEST_PLAN.md"
t = p.read_text(encoding="utf-8")
replacements = {
    "`flutter test` — 40/40 passing (current baseline, ✅).": "`flutter test` — 114 passing across 11 files (current baseline, ✅).",
    "UNIT - 40 automated tests (healthy)": "UNIT - 114 automated tests (healthy)",
    "| Unit | Yes - 40 tests |": "| Unit | Yes - 114 tests |",
    "`test/protocol_test.dart`, `test/data_features_test.dart`": "`test/` (11 files, including widget and hardware-golden suites)",
    "## 4. Exact existing test inventory (40/40 passing)": "## 4. Test inventory (114 passing across 11 files)",
    "**Coverage blind spot:** none of these 40 tests execute a Flutter widget, a": "**Coverage:** widget tests now exercise cached-HR labels, export, and AI report history;",
    "[ ] flutter analyze — only the known ble.dart baseline warning, no new issues": "[x] flutter analyze — no issues found",
    "[ ] flutter test — 40/40 passed (evidence: console output saved)": "[x] flutter test — 114 passed (evidence: console output saved)",
}
for k, v in replacements.items():
    t = t.replace(k, v)
# Remove the stale "pre-existing unused_field" note (three lines).
lines = t.splitlines()
out = []
skip = 0
for line in lines:
    if "pre-existing warning" in line:
        skip = 4
    if skip > 0:
        skip -= 1
        continue
    out.append(line)
p.write_text("\n".join(out) + "\n", encoding="utf-8")

p = root / "DATA_FEATURES.md"
t = p.read_text(encoding="utf-8")
lines = t.splitlines()
out = []
skip = 0
for line in lines:
    if "abstract-member error at line 623" in line:
        skip = 4
    if skip > 0:
        skip -= 1
        continue
    out.append(line)
p.write_text("\n".join(out) + "\n", encoding="utf-8")

p = root / "PERSISTENCE.md"
t = p.read_text(encoding="utf-8")
lines = t.splitlines()
out = []
skip = 0
for line in lines:
    if "currently reports unrelated pre-existing warnings" in line:
        skip = 4
    if skip > 0:
        skip -= 1
        continue
    out.append(line)
p.write_text("\n".join(out) + "\n", encoding="utf-8")

p = root / "ARCHITECTURE.md"
t = p.read_text(encoding="utf-8")
t = t.replace("all 15 files in lib/", "all 19 files in lib/")
t = t.replace(
    "This document describes every module under `lib/`",
    "This document describes every module under `lib/` (including `ecg.dart`, `gps_tracking.dart`, `health_connect.dart` and `logging.dart`)",
)
p.write_text(t, encoding="utf-8")

for name in ["TEST_PLAN.md", "DATA_FEATURES.md", "PERSISTENCE.md", "ARCHITECTURE.md", "API_REFERENCE.md"]:
    text = (root / name).read_text(encoding="utf-8")
    print(name, "FFFD=", text.count("\ufffd"), "MB=", text.count("\u00e2\u20ac"))
