# AI health insights (Google Gemini 3)

Opt-in, privacy-preserving health insights for the Insights screen. Implemented in
`lib/ai.dart` (`GeminiHealthAi`, `AiConfig`, `HealthReport`, `AiResult` /
`AiUnavailable`) and using the `http` package (`http: ^1.2.0` in `pubspec.yaml`).

**Status:** the layer is complete and analysed cleanly. It is deliberately not
wired into any screen yet — see [Wiring the Insights button](#wiring-the-insights-button).

---

## 1. Why it is built this way

- **Opt-in only.** `AiConfig.enabled` defaults to `false`. No HTTP request is made
  until the caller sets it to `true` (after the user explicitly taps the action
  and consents). There is no background or automatic analysis.
- **Aggregated data only.** `GeminiHealthAi.analyze` accepts a single `String
  summary`. This class never reads BLE data, raw samples, identifiers or profile
  fields. Build the summary yourself from already-aggregated values (daily
  totals, averages, sleep minutes, etc.) — see §6. Do not pass raw sample lists.
- **No hardcoded key.** The key is read from
  `String.fromEnvironment('GEMINI_API_KEY')` by default and can be replaced at
  runtime. It is sent as the `x-goog-api-key` header (not in the URL), never
  logged, and `AiConfig.toString()` deliberately omits it.
- **Graceful degradation.** Every failure maps to `AiUnavailable`, so the UI
  shows "AI unavailable — check API key" instead of crashing. Nothing throws
  out of `analyzeSafe`.

> ⚠️ The API key currently supplied by Google is rejected with `API_KEY_INVALID`.
> With that key the app will show the "check API key" message — this is expected
> and is handled without a crash. Supply a valid key as described below.

---

## 2. Supplying a valid API key

### Build-time (recommended for release builds)

```powershell
flutter run --dart-define=GEMINI_API_KEY=AIza...your_key_here
flutter build apk --release --dart-define=GEMINI_API_KEY=AIza...your_key_here
```

In Android Studio / VS Code, add `GEMINI_API_KEY` to the run configuration's
"Additional arguments" / `dartDefineArgs`.

Never commit the key. Keep it in an environment variable and expand it in the
shell when building:

```powershell
flutter run --dart-define=GEMINI_API_KEY=$env:GEMINI_API_KEY
```

### Runtime (useful while testing keys)

```dart
final ai = GeminiHealthAi();
ai.config.apiKey = 'paste_key_here'; // trimmed; not persisted, not logged
ai.config.enabled = true;            // user has opted in
```

`AiConfig.apiKey` has a setter, `clearApiKey()` removes it, and `hasApiKey`
reports whether one is present. The runtime value wins over the dart-define
value. Keys are held in memory only — nothing is written to disk by this layer.

**Enabling the API:** in Google AI Studio / Google Cloud, enable the
*Generative Language API* for the project that owns the key and make sure billing
is active; otherwise Google returns `403 PERMISSION_DENIED` even for a real key.

---

## 3. Models and endpoint

| Setting | Value |
|---|---|
| Default model | `gemini-3-flash` |
| Alternative | `gemini-3-pro` |
| Endpoint (default) | `https://generativelanguage.googleapis.com/v1beta/models/<model>:generateContent` |

```dart
final config = AiConfig(model: 'gemini-3-pro'); // or: ai.config.model = 'gemini-3-pro';
final ai = GeminiHealthAi(config: config);
```

`AiConfig.recommendedModels` is the list to show in a Settings picker:
`['gemini-3-flash', 'gemini-3-pro']`. The `model` setter accepts any non-empty id
so a preview suffix (for example `gemini-3-flash-preview` or
`gemini-3-pro-preview`) can be tried without a rebuild — Google often publishes
new Gemini 3 variants behind a `-preview` name. If a model id is wrong, the
result is `AiFailureReason.modelNotFound` with a readable message.

The endpoint is configurable too:

```dart
ai.config.baseUrl = 'https://generativelanguage.googleapis.com/v1beta';
// or point at your own proxy:
ai.config.baseUrl = 'https://my-proxy.example.com/v1beta';
```

Changing `model` or `baseUrl` updates `config.generateContentEndpoint`
automatically.

---

## 4. API usage

```dart
import 'ai.dart';

final config = AiConfig();              // key from --dart-define
config.enabled = true;                  // after the user opts in
final ai = GeminiHealthAi(config: config);

final AiResult result = await ai.analyzeSafe(summary);

switch (result) {
  case AiSuccess(:final report):
    // report.quickSummary, report.fullAnalysis,
    // report.recommendations, report.generatedAt
    break;
  case AiUnavailable(:final displayMessage):
    // show displayMessage (e.g. "AI unavailable — check API key")
    break;
}
```

- `Future<HealthReport> analyze(String summary, {AiCancelToken? cancelToken})`
  returns the typed report and throws `AiException` on failure. Use it when you
  already have a `try/catch`.
- `Future<AiResult> analyzeSafe(...)` never throws and returns either
  `AiSuccess(report)` or `AiUnavailable(reason, message, displayMessage)`.
- `HealthReport` fields: `quickSummary`, `fullAnalysis`, `recommendations`
  (`List<String>`), `generatedAt` (`DateTime`). All text is plain text (no
  Markdown/HTML), so standard `Text` widgets are enough.
- `buildHealthPrompt(String summary)` is public if you want to preview/debug
  the exact prompt. It frames the task as *wellbeing insight only — not a
  diagnosis*, forbids invented numbers and requires use of only the supplied
  aggregate. The request also uses `responseMimeType: application/json` with a
  structured `responseSchema`.

### Cancellation and timeouts

```dart
final token = AiCancelToken();
final future = ai.analyzeSafe(summary, cancelToken: token);
token.cancel(); // closes the in-flight socket; result or throw is cancelled
```

Default timeout is 60 s (`GeminiHealthAi(timeout: Duration(seconds: 30))` to
change). Cancelling yields `AiFailureReason.cancelled`.

### Failure mapping

| Reason | Typical trigger | `displayMessage` |
|---|---|---|
| `optInRequired` | `AiConfig.enabled == false` | "AI unavailable — check API key" |
| `missingKey` | no dart-define / runtime key | "AI unavailable — check API key" |
| `invalidKey` | `API_KEY_INVALID`, expired key | "AI unavailable — check API key" |
| `permissionDenied` | 401/403, API/billing disabled | "AI unavailable — check API key" |
| `modelNotFound` | 404 / `NOT_FOUND` | "model not found — try another Gemini 3 model" |
| `rateLimited` | 429 / `RESOURCE_EXHAUSTED` | "too many requests — try again later" |
| `serverError` | 5xx | "Gemini is busy — try again later" |
| `network` | timeout, socket error | "no network connection" |
| `badResponse` | empty/blocked/unparseable reply | raw message |
| `cancelled` | `AiCancelToken.cancel()` | "AI analysis cancelled" |

Google error JSON (`error.message`, `error.status`, `error.details[].reason`) is
parsed into readable text — for `API_KEY_INVALID` the message points directly at
`--dart-define=GEMINI_API_KEY=...`.

---

## 5. Files and dependency

- `lib/ai.dart` — entire AI layer (no changes to `main.dart`, `store.dart`,
  `screens.dart`, `ble.dart`, `ui.dart`, `protocol.dart` or `android/`).
- `pubspec.yaml` — `http: ^1.2.0` (added with `flutter pub add http`; the resolved
  version in `pubspec.lock` is 1.6.0, which satisfies that constraint).
- `docs/AI_INTEGRATION.md` — this file.

---

## 6. Wiring the Insights button (you do this)

The steps below are a recipe, not applied changes. They follow the H59 UI
strategy: a quiet, text-labelled control — no FAB, no neon chrome.

1. Import `ai.dart` in the Insights screen and keep one client and one config for
   the life of the widget (e.g. `late final GeminiHealthAi _ai = GeminiHealthAi();`).
2. Add a small `CupertinoButton` in the Insights section with the label
   **"AI insights"**. On tap: set `_ai.config.enabled = true` (that tap is the
   opt-in), build an aggregated summary, call `analyzeSafe`, then `setState`.
3. Show a "Generating insights…" label while awaiting. On `AiSuccess`, render
   `report.quickSummary`, then a disclosure button "Read full analysis" that
   reveals `report.fullAnalysis` and the `recommendations` list. On
   `AiUnavailable`, show `displayMessage` inline — no exception, no snackbar
   crash.

Build the summary from aggregates only — never from raw sample buffers:

```dart
String buildAggregatedSummary(AppStore store) {
  final v = store.vitals;
  final days = v.days;
  final avgSteps = days.isEmpty
      ? 0
      : (days.fold<int>(0, (s, d) => s + d.steps) / days.length).round();
  final avgHr = v.hrHistory.isEmpty
      ? 0
      : (v.hrHistory.fold<int>(0, (s, h) => s + h) / v.hrHistory.length).round();
  final sleep = v.lastSleep;
  final buffer = StringBuffer()
    ..writeln('Period: last ${days.length} days of band data.')
    ..writeln('Average daily steps: $avgSteps.')
    ..writeln('Resting heart rate: ${v.restingHr} bpm.')
    ..writeln('Average recent heart rate: $avgHr bpm.')
    ..writeln('Latest SpO2: ${v.spo2}%.')
    ..writeln('Battery: ${v.battery}%.');
  if (sleep != null) {
    buffer
      ..writeln('Last sleep: ${sleep.totalMinutes} min total, '
          '${sleep.deepMinutes} min deep, ${sleep.remMinutes} min REM.')
      ..writeln('Last sleep ended: ${sleep.end.toIso8601String()}.');
  }
  buffer.writeln('Missing metrics were not provided.');
  return buffer.toString();
}
```

If a metric is unavailable, omit the line or say "not provided" — the prompt
explicitly tells the model not to invent numbers.

Button handler sketch:

```dart
Future<void> onAiTap() async {
  setState(() => _aiBusy = true);
  _ai.config.enabled = true;            // explicit user opt-in
  final result = await _ai.analyzeSafe(buildAggregatedSummary(store));
  if (!mounted) return;
  setState(() {
    _aiBusy = false;
    if (result case AiSuccess(:final report)) {
      _report = report;
      _aiError = null;
    } else if (result case AiUnavailable(:final displayMessage)) {
      _aiError = displayMessage;
      _report = null;
    }
  });
}
```

Use a `CupertinoAlertDialog` or an inline grouped card for the error; keep text
at 15–17 pt per `docs/UI_STRATEGY.md`.

---

## 7. Verification

```powershell
$env:Path='C:\src\flutter\bin;'+$env:Path
flutter analyze lib/ai.dart   # No issues found!
flutter analyze               # ai.dart clean; see note below
```

An invalid build-time key is a valid test: the button should show
"AI unavailable — check API key" and the app should keep running.

> Note: the final full-project `flutter analyze` reported a single pre-existing
> warning in `lib/ble.dart` (`_sppTx` unused) — a file outside this task's scope.
> `lib/ai.dart` itself analyses with **No issues found!**
