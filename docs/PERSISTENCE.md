# Local persistence API contract

`lib/persistence.dart` adds real on-device persistence via
`shared_preferences`. It stores two explicit, versioned JSON blobs
(`h59.settings` and `h59.health`) plus an integer schema marker
(`h59.schemaVersion`). Current `schemaVersion` is **1**.

Design guarantees:

- **In-memory fallback** — if `SharedPreferences.getInstance()`, a read, or a
  write throws (plugin unavailable, restricted platform, tests), the failure is
  swallowed. Writes still update the in-memory cache, so the running session
  stays correct; only durability across restarts is lost. Nothing throws at
  the call site.
- **Explicit JSON** — no `toJson`/`fromJson` code generation. Every field is
  written and read by hand, with tolerant readers for numbers, bools and ISO
  dates.
- **Versioned** — both blobs carry a `schemaVersion` key and the store keeps a
  top-level version marker. On startup a newer-than-understood version is
  cleared, an older one is handed to `_migrate()` (currently a no-op hook).
  Bump `persistenceSchemaVersion` when changing the shape.

You own the wiring in `AppStore` / `main.dart`; below is exactly how to call it.

---

## 1. Types

| Type | Purpose |
| --- | --- |
| `AppPersistence` | The store. Construct once, call `init()` once. |
| `HealthSnapshot` | Mutable value object holding every cached health field. |
| `PersistedDay` | `{ DateTime date, int steps, int activeMinutes, double distanceKm }` |
| `PersistedSleep` | `{ DateTime start, DateTime end, int totalMinutes, int deepMinutes, int remMinutes }` |

`HealthSnapshot` fields (all have defaults, so you can fill only what you have):

```dart
double heartRate;       int steps;          int battery;
bool charging;          DateTime? lastSyncAt;
List<int> hrHistory;    List<PersistedDay> days;
List<PersistedSleep> sleep;
int spo2;               int stress;         int hrv;
double temperature;     int restingHr;
```

Construct it like:

```dart
HealthSnapshot(
  heartRate: vitals.heartRate,
  steps: vitals.steps,
  battery: vitals.battery,
  charging: vitals.charging,
  lastSyncAt: vitals.lastSyncAt,
  hrHistory: vitals.hrHistory,
  days: vitals.days
      .map((d) => PersistedDay(
            date: d.date,
            steps: d.steps,
            activeMinutes: d.activeMinutes,
            distanceKm: d.distanceKm,
          ))
      .toList(),
  sleep: vitals.sleep
      .map((s) => PersistedSleep(
            start: s.start,
            end: s.end,
            totalMinutes: s.totalMinutes,
            deepMinutes: s.deepMinutes,
            remMinutes: s.remMinutes,
          ))
      .toList(),
  spo2: vitals.spo2,
  restingHr: vitals.restingHr,
  // stress / hrv / temperature: pass whatever your model exposes (default 0).
)
```

---

## 2. Method reference

### Lifecycle

| Method | Returns | Notes |
| --- | --- | --- |
| `AppPersistence({SharedPreferences? prefs})` | — | Optional injection for tests; omit in the app. |
| `Future<void> init()` | — | Loads version, settings and health into memory. **Must be awaited before any getter.** Safe to call twice (second call is a no-op). |
| `bool get initialized` | `bool` | Diagnostic. |
| `bool get usingFallback` | `bool` | `true` when the platform store failed and writes are memory-only. |
| `static int get schemaVersion` | `int` | `1`. |
| `Future<void> clearAll()` | — | Removes only `h59.*` keys and resets the in-memory cache. |

### Settings getters (sync, available after `init()`)

| Getter | Type | Default |
| --- | --- | --- |
| `stepGoal` | `int` | `10000` |
| `haptics` | `bool` | `true` |
| `autoSync` | `bool` | `true` |
| `hrAlerts` | `bool` | `false` |
| `reminders` | `bool` | `true` |
| `quietHours` | `bool` | `false` |
| `appearance` | `int` | `0` (0 system / 1 light / 2 dark) |
| `onboarded` | `bool` | `false` |
| `apiKey` | `String` | `''` (Gemini key) |
| `selectedDeviceId` | `String` | `''` |

### Settings setters (fire-and-forget friendly; never throw)

| Method | Writes getter |
| --- | --- |
| `Future<void> saveStepGoal(int value)` | `stepGoal` |
| `Future<void> saveHaptics(bool value)` | `haptics` |
| `Future<void> saveAutoSync(bool value)` | `autoSync` |
| `Future<void> saveHrAlerts(bool value)` | `hrAlerts` |
| `Future<void> saveReminders(bool value)` | `reminders` |
| `Future<void> saveQuietHours(bool value)` | `quietHours` |
| `Future<void> saveAppearance(int value)` | `appearance` |
| `Future<void> saveOnboarded(bool value)` | `onboarded` |
| `Future<void> saveApiKey(String value)` | `apiKey` |
| `Future<void> saveSelectedDeviceId(String value)` | `selectedDeviceId` |

### Health cache

| Method | Returns | Notes |
| --- | --- | --- |
| `HealthSnapshot? loadHealthData()` | snapshot or `null` | Returns the snapshot loaded during `init()`. `null` on a fresh install. |
| `Future<void> saveHealthData(HealthSnapshot data)` | — | Writes the entire cache (one JSON blob). Call after every sync and on teardown. |

---

## 3. Wiring recipe (you implement this)

### a) Startup — `main.dart`

Persistence must be awaited before the first frame that reads settings
(otherwise onboarding/appearance flash their defaults):

```dart
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final persistence = AppPersistence();
  await persistence.init();

  // Pass `persistence` into AppStore (you decide the constructor shape),
  // or hand the store a hydrated snapshot as shown below.
  runApp(H59App(persistence: persistence));
}
```

### b) Hydrate in the `AppStore` constructor / an async init on the store

```dart
final AppPersistence _persistence;

AppStore({BandSource? source, bool demo = true,
          required AppPersistence persistence})
    : _persistence = persistence {
  // ...existing BLE/demo setup...

  // Settings
  _stepGoal    = persistence.stepGoal;
  _haptics     = persistence.haptics;
  _autoSync    = persistence.autoSync;
  _hrAlerts    = persistence.hrAlerts;
  _reminders   = persistence.reminders;
  _quietHours  = persistence.quietHours;
  _appearance  = persistence.appearance;
  _onboarded   = persistence.onboarded;

  // Gemini key (if you keep a copy in the store)
  _apiKey = persistence.apiKey;             // optional
  aiConfig.apiKey = persistence.apiKey;     // wire into AiConfig

  // Last selected band
  _selectedDeviceId = persistence.selectedDeviceId; // optional

  // Health cache
  final cached = persistence.loadHealthData();
  if (cached != null) {
    _vitals = Vitals(
      heartRate: cached.heartRate,
      steps: cached.steps,
      battery: cached.battery,
      charging: cached.charging,
      lastSyncAt: cached.lastSyncAt,
      hrHistory: cached.hrHistory,
      days: cached.days.map((d) => DayRecord(
            date: d.date, steps: d.steps,
            activeMinutes: d.activeMinutes,
            distanceKm: d.distanceKm,
          )).toList(),
      sleep: cached.sleep.map((s) => SleepSession(
            start: s.start, end: s.end,
            totalMinutes: s.totalMinutes,
            deepMinutes: s.deepMinutes,
            remMinutes: s.remMinutes,
          )).toList(),
      spo2: cached.spo2,
      restingHr: cached.restingHr,
      // map stress / hrv / temperature once your Vitals model has them
    );
  }
}
```

> Note: `demoMode` currently replaces `_vitals` with `buildDemoVitals()` in the
> constructor. Only apply the cached snapshot when you want real persisted
> data (e.g. in the non-demo / hardware path), otherwise demo data will win.

### c) Settings setters — add one fire-and-forget call to each

The setters are `void` today, so use `unawaited(...)` (import `dart:async`)
rather than making them async. This keeps the UI snappy; writes are queued by
the platform channel and never throw.

```dart
import 'dart:async';

void setStepGoal(int value) {
  _stepGoal = value.clamp(1000, 30000);
  unawaited(_persistence.saveStepGoal(_stepGoal));
  _emit();
}

void setHaptics(bool v) {
  _haptics = v;
  unawaited(_persistence.saveHaptics(v));
  _emit();
}
// ...same pattern for saveAutoSync, saveHrAlerts, saveReminders,
//    saveQuietHours, saveAppearance.

void finishOnboarding() {
  _onboarded = true;
  unawaited(_persistence.saveOnboarded(true));
  _emit();
}

void restartOnboarding() {
  _onboarded = false;
  unawaited(_persistence.saveOnboarded(false));
  _emit();
}

void setApiKey(String value) => unawaited(_persistence.saveApiKey(value));
void setSelectedDeviceId(String id) =>
    unawaited(_persistence.saveSelectedDeviceId(id));
```

### d) Health data — save after sync and on teardown

```dart
Future<void> persistVitals() => _persistence.saveHealthData(HealthSnapshot(
      heartRate: _vitals.heartRate,
      steps: _vitals.steps,
      battery: _vitals.battery,
      charging: _vitals.charging,
      lastSyncAt: _vitals.lastSyncAt,
      hrHistory: _vitals.hrHistory,
      days: _vitals.days.map((d) => PersistedDay(
            date: d.date, steps: d.steps,
            activeMinutes: d.activeMinutes, distanceKm: d.distanceKm,
          )).toList(),
      sleep: _vitals.sleep.map((s) => PersistedSleep(
            start: s.start, end: s.end, totalMinutes: s.totalMinutes,
            deepMinutes: s.deepMinutes, remMinutes: s.remMinutes,
          )).toList(),
      spo2: _vitals.spo2,
      restingHr: _vitals.restingHr,
    ));
```

- Call `unawaited(persistVitals());` at the end of `sync()` (both the real and
  demo branches) and whenever readings arrive if you want near-live caching.
- `dispose()` is synchronous. Fire-and-forget there too:

```dart
@override
void dispose() {
  unawaited(persistVitals());
  unawaited(_persistence.saveSelectedDeviceId(_selectedDeviceId));
  // ...existing timer/subscription/source cleanup
  super.dispose();
}
```

Because writes are memory-first, even a failed or racing disk write cannot
corrupt the in-memory state.

### e) Clear / reset

Wire `clearAll()` to your "reset app data" action, and also reset the store's
fields to their defaults + `notifyListeners()`:

```dart
Future<void> resetEverything() async {
  await _persistence.clearAll();
  // reset _stepGoal, _haptics, ... _onboarded, _vitals here, then _emit();
}
```

---

## 4. Verification

Run:

```powershell
$env:Path='C:\src\flutter\bin;'+$env:Path
flutter analyze
```

The intended result is **no issues found** for `lib/persistence.dart`
(verified with `flutter analyze lib/persistence.dart`). Note that a full-project
`flutter analyze` currently reports unrelated pre-existing warnings in
`lib/ble.dart` and `lib/protocol.dart`; none originate from the persistence
layer.
