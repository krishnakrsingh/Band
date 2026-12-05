# Gemini AI integration — current state (26 Nov 2026)

The app has **one real AI path**: an opt-in, on-request Gemini 3 health report.
There is no background analysis, no chat, and no other provider wired up.
Implementation: `lib/ai.dart`, `lib/data_features.dart:404-565,621-757`,
`lib/features.dart:2613-2654,2672-2845`.

## Configuration

`AiConfig` (`ai.dart:129-201`):

- `defaultModel = 'gemini-3-flash'` (`:130`); `recommendedModels` offers
  `gemini-3-flash` and `gemini-3-pro` (`:135-138`); any non-empty model id is
  accepted so preview variants can be tried without a rebuild (`:164-173`).
- `defaultBaseUrl = 'https://generativelanguage.googleapis.com/v1beta'`
  (`:131-132`); endpoint is `<baseUrl>/models/<model>:generateContent`
  (`:188-189`).
- The key comes from the build-time `GEMINI_API_KEY` dart-define when no runtime
  key is supplied (`:144-152`), e.g.
  `flutter run --dart-define=GEMINI_API_KEY=<key>`. It is never hardcoded and
  `toString()` does not expose it (`:198-200`).
- At startup the saved key is copied into `AiConfig`
  (`main.dart:61-62`); the Data screen can store/clear it through
  `AppPersistence.saveApiKey` (`features.dart:2286-2325`,
  `persistence.dart:290,315`).
- `enabled` starts **false** and must be turned on explicitly (`:191-196`).

`INTERNET` permission is declared for this path
(`android/app/src/main/AndroidManifest.xml:2-3`).

## Opt-in flow

1. The AI Insights switch "Enable AI insights" is off by default; turning it
   on calls `HealthAiService.setEnabled(true)`
   (`features.dart:2725-2735`, `features.dart:2642-2644`).
2. "Generate report" builds the prompt with `AiSummaryBuilder(enabled: true)`
   (`features.dart:2677-2681`) and calls the service (`:2691`).
3. A successful `HealthReport` is cached through `AiReportStore.save`
   (`features.dart:2692-2699`, `data_features.dart:717-729`).
4. Failures render as an honest "No report was generated" message
   (`features.dart:2822-2831`) using typed reasons (below).

No request is made when the switch is off (`ai.dart:315-320`) or no key exists
(`ai.dart:321-327`).

## Data sent

`AiSummaryBuilder` (`data_features.dart:429-565`) produces the `summary`: only
per-day aggregates — steps/calories/distance, sleep stage totals, HR values,
hourly SpO₂ maxima, 30-minute stress/HRV slots and any real BP spot.
Timestamps for slot families are a stable ordering device anchored at
`lastSyncAt`, explicitly not a claim about measurement time
(`data_features.dart:527-540`); a note distinguishes real `awake` sleep-stage
minutes from missing stage data (`:519-524`, `lib/models.dart`
`SleepSession.awakeMinutes`, `docs/REALNESS.md`). No raw BLE bytes, device
identifiers or profile data are read or sent (`data_features.dart:422-428`,
`ai.dart:231-235`).

`GeminiHealthAi.buildHealthPrompt` wraps that summary in an **English**
instruction (`ai.dart:273-305`) asking for a structured JSON object. The summary
itself begins with a hardcoded Italian `_aiHeader` from `protocol.dart`
`buildAiSummary`; `_aiHeader` no longer issues a competing output contract
(`_systemInstruction`, `_responseSchema`, `buildHealthPrompt` are the single
source; `_aiHeader` no longer claims "SEI UN MEDICO", no `Rispondi in italiano`,
no `FORMATO`/`analisi_*`/HTML block). `analyze` sets
`system_instruction`, `temperature: 0.2`, `maxOutputTokens: 2048`,
`responseMimeType: application/json` and a response schema for
`quick_summary`, `full_analysis` and `recommendations`
(`ai.dart:248-260,339-372`). The key is sent as the `x-goog-api-key` header,
not in the URL (`ai.dart:342-347`). Default timeout is 60 seconds
(`ai.dart:239`).

## Typed results and failures

`analyze()` throws `AiException` on any failure; `analyzeSafe()` returns
`AiSuccess(HealthReport)` or `AiUnavailable(reason, message)` with a short
user-facing `displayMessage` (`ai.dart:67-122,307-312`). Reasons include opt-in
required, missing/invalid key, permission denied, model not found, rate limit,
server error, network, bad response and cancellation (`ai.dart:32-65`).

Status mapping is explicit: `API_KEY_INVALID` tells the user to supply a valid
key; HTTP 403 says the key must be enabled for the Generative Language API with
billing; 404 suggests another Gemini 3 model; 429 is a quota message; 5xx is a
server message (`ai.dart:553-580`). **A valid, enabled key is therefore
required** — with no key the report cannot be generated (`ai.dart:321-327`).

`AiCancelToken.cancel()` closes the per-request HTTP client so an in-flight call
aborts promptly and reports `AiCancelledException` / `AiUnavailable(cancelled)`
(`ai.dart:203-229,312-313,378-379`).

## Non-network fallback and test seams

`StubHealthAiService` always returns "AI analysis is not configured in this
build" (`features.dart:2620-2632`). `GeminiHealthAiService` is the real adapter
(`features.dart:2635-2654`) used by `AppShell` (`main.dart:178-182`). Tests
inject fake clients/storages; no test performs a live Gemini call
(`docs/TEST_PLAN.md`).

AI output is general wellbeing information, not a diagnosis
(`features.dart:2837-2842`). Reports are cached locally under `h59.aiReports`
(`data_features.dart:642-662`, `docs/PERSISTENCE.md`).
