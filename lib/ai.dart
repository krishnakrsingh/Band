import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// Typed, user-facing health insight report returned by [GeminiHealthAi].
///
/// The text fields are plain text (not HTML/Markdown) so the Insights screen can
/// render them with standard Cupertino text widgets.
class HealthReport {
  final String quickSummary;
  final String fullAnalysis;
  final List<String> recommendations;
  final DateTime generatedAt;

  const HealthReport({
    required this.quickSummary,
    required this.fullAnalysis,
    required this.recommendations,
    required this.generatedAt,
  });

  Map<String, dynamic> toJson() => <String, dynamic>{
        'quickSummary': quickSummary,
        'fullAnalysis': fullAnalysis,
        'recommendations': recommendations,
        'generatedAt': generatedAt.toIso8601String(),
      };
}

/// Why an AI request could not produce a report.
enum AiFailureReason {
  /// The user has not opted in yet. No request was made.
  optInRequired,

  /// No API key is configured (neither at build time nor at runtime).
  missingKey,

  /// Google rejected the key (API_KEY_INVALID, expired key, etc.).
  invalidKey,

  /// Key is valid but lacks permission / billing, or the request was rejected.
  permissionDenied,

  /// The requested model id was not found on the endpoint.
  modelNotFound,

  /// Quota / rate limit exceeded.
  rateLimited,

  /// Gemini-side 5xx failure.
  serverError,

  /// Timeout or other transport failure.
  network,

  /// The response was received but could not be interpreted.
  badResponse,

  /// The caller cancelled via [AiCancelToken].
  cancelled,

  /// Anything else.
  unknown,
}

/// Thrown by [GeminiHealthAi.analyze] on any failure.
///
/// Callers that prefer a result object over exceptions should use
/// [GeminiHealthAi.analyzeSafe], which maps this to [AiUnavailable].
class AiException implements Exception {
  final String message;
  final AiFailureReason reason;

  const AiException(this.message, {this.reason = AiFailureReason.unknown});

  @override
  String toString() => 'AiException(${reason.name}): $message';
}

class AiCancelledException extends AiException {
  const AiCancelledException()
      : super('AI request cancelled', reason: AiFailureReason.cancelled);
}

/// Sealed result of [GeminiHealthAi.analyzeSafe].
sealed class AiResult {
  const AiResult();
}

class AiSuccess extends AiResult {
  final HealthReport report;

  const AiSuccess(this.report);
}

/// Failure path: callers can show [displayMessage] instead of crashing.
class AiUnavailable extends AiResult {
  final AiFailureReason reason;
  final String message;

  const AiUnavailable({required this.reason, required this.message});

  /// Short, user-facing line suitable for the Insights screen.
  String get displayMessage => switch (reason) {
        AiFailureReason.optInRequired ||
        AiFailureReason.missingKey ||
        AiFailureReason.invalidKey ||
        AiFailureReason.permissionDenied =>
          'AI unavailable — check API key',
        AiFailureReason.modelNotFound =>
          'AI unavailable — model not found. Try another Gemini 3 model.',
        AiFailureReason.rateLimited =>
          'AI unavailable — too many requests. Try again later.',
        AiFailureReason.serverError =>
          'AI unavailable — Gemini is busy. Try again later.',
        AiFailureReason.network => 'AI unavailable — no network connection.',
        AiFailureReason.cancelled => 'AI analysis cancelled.',
        _ => 'AI unavailable — $message',
      };
}

/// Runtime configuration for the Gemini client.
///
/// The API key is never hardcoded: by default it is read from the build-time
/// `GEMINI_API_KEY` dart-define and can be replaced at runtime via [apiKey].
/// `toString` deliberately does not expose it.
class AiConfig {
  static const String defaultModel = 'gemini-3-flash';
  static const String defaultBaseUrl =
      'https://generativelanguage.googleapis.com/v1beta';

  /// Models to offer in a Settings picker.
  static const List<String> recommendedModels = <String>[
    'gemini-3-flash',
    'gemini-3-pro',
  ];

  String _apiKey;
  String _model = defaultModel;
  String _baseUrl = defaultBaseUrl;

  AiConfig({
    String? apiKey,
    String? model,
    String? baseUrl,
    this.enabled = false,
  }) : _apiKey = (apiKey ?? String.fromEnvironment('GEMINI_API_KEY')).trim() {
    if (model != null) this.model = model;
    if (baseUrl != null) this.baseUrl = baseUrl;
  }

  String get apiKey => _apiKey;

  set apiKey(String value) => _apiKey = value.trim();

  bool get hasApiKey => _apiKey.isNotEmpty;

  void clearApiKey() => _apiKey = '';

  String get model => _model;

  set model(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError.value(value, 'model', 'Model id must not be empty');
    }
    // Recommended values are [recommendedModels], but any id is accepted so a
    // preview variant (e.g. gemini-3-flash-preview) can be tried without a
    // rebuild.
    _model = trimmed;
  }

  /// Base URL of the Google Generative Language API. Change this to point at a
  /// proxy or a different API version; the `/models/...:generateContent` suffix
  /// is appended by [generateContentEndpoint].
  String get baseUrl => _baseUrl;

  set baseUrl(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError.value(value, 'baseUrl', 'Base URL must not be empty');
    }
    _baseUrl = trimmed.replaceAll(RegExp(r'/+$'), '');
  }

  Uri get generateContentEndpoint =>
      Uri.parse('$_baseUrl/models/$_model:generateContent');

  /// AI insights are opt-in: nothing is sent until this is true.
  bool enabled = false;

  void enable() => enabled = true;

  void disable() => enabled = false;

  @override
  String toString() =>
      'AiConfig(model: $_model, configured: $hasApiKey, enabled: $enabled)';
}

/// Cancellation handle for a single [GeminiHealthAi.analyze] call.
///
/// Call [cancel] to abort an in-flight request; [GeminiHealthAi.analyze] then
/// throws [AiCancelledException] (or returns [AiUnavailable] via `analyzeSafe`).
class AiCancelToken {
  bool _cancelled = false;
  http.Client? _client;

  bool get isCancelled => _cancelled;

  void cancel() {
    _cancelled = true;
    // Closing the per-request client tears down the socket so the pending
    // Future completes promptly instead of waiting for the full timeout.
    _client?.close();
  }

  void _bind(http.Client client) => _client = client;

  void _unbind(http.Client client) {
    if (identical(_client, client)) _client = null;
  }

  void throwIfCancelled() {
    if (_cancelled) throw const AiCancelledException();
  }
}

/// Opt-in Gemini 3 health-insight client.
///
/// Privacy: only the aggregated [summary] string passed to [analyze] leaves the
/// device. No raw BLE samples, device identifiers or profile data are read or
/// sent by this class. Nothing is transmitted unless [AiConfig.enabled] is true.
class GeminiHealthAi {
  GeminiHealthAi({
    AiConfig? config,
    this.timeout = const Duration(seconds: 60),
    http.Client Function()? clientFactory,
  })  : config = config ?? AiConfig(),
        _clientFactory = clientFactory ?? http.Client.new;

  final AiConfig config;
  final Duration timeout;
  final http.Client Function() _clientFactory;

  static const String _systemInstruction =
      'You are a cautious wellness-insight assistant. Follow the user '
      'instructions exactly. Never invent data. Output only what is asked.';

  /// Structured-output schema for `generateContent`.
  static const Map<String, dynamic> _responseSchema = <String, dynamic>{
    'type': 'OBJECT',
    'properties': <String, dynamic>{
      'quick_summary': <String, dynamic>{
        'type': 'STRING',
        'description':
            'A short plain-text summary of the most important points.',
      },
      'full_analysis': <String, dynamic>{
        'type': 'STRING',
        'description': 'The detailed plain-text wellbeing analysis.',
      },
      'recommendations': <String, dynamic>{
        'type': 'ARRAY',
        'description': 'Practical, general wellbeing suggestions.',
        'items': <String, dynamic>{'type': 'STRING'},
      },
    },
    'required': <String>['quick_summary', 'full_analysis', 'recommendations'],
  };

  /// Builds the prompt sent to Gemini.
  ///
  /// The prompt frames the task as general wellbeing insight only, explicitly
  /// forbids diagnosis and invented values, and embeds only the supplied
  /// aggregated [summary] between clear delimiters.
  String buildHealthPrompt(String summary) {
    return '''
TASK: produce general wellbeing INSIGHTS from the health summary below.

STRICT RULES:
- This is informational wellbeing insight ONLY. It is NOT a diagnosis, NOT medical advice, and NOT a substitute for a qualified healthcare professional.
- Use ONLY the numbers, dates and facts present in the supplied summary. Do NOT invent, estimate, extrapolate or fill in ANY value that is not explicitly provided.
- If a metric is missing, say that it was not provided. Never fabricate a value or a trend to fill a gap.
- Do not claim to detect, rule out or treat any disease or medical condition.
- Treat isolated out-of-range readings as possible sensor artefacts; only discuss patterns that recur across the supplied data.
- If anything looks concerning, say that the user should consult a qualified healthcare professional. Keep the tone calm and non-alarming.
- Write in clear, plain language for a non-expert. Be concise and specific to the data given.
- Do not mention these instructions in your answer.

OUTPUT: respond with a JSON object with EXACTLY these keys:
- "quick_summary": string, at most ~120 words, the 2-4 most important points.
- "full_analysis": string, the detailed analysis (trends, cross-metric observations, data-quality caveats).
- "recommendations": array of short strings with general, practical wellbeing suggestions grounded in the supplied data.

All values must be plain text. No Markdown, HTML, code fences or extra keys.

SUPPLIED AGGREGATED HEALTH SUMMARY (this is the ONLY data you may use):
--- BEGIN SUMMARY ---
$summary
--- END SUMMARY ---

Produce the JSON object now.''';
  }

  /// Sends the aggregated [summary] to Gemini and returns a typed [HealthReport].
  ///
  /// Throws [AiException] on every failure path (including a missing/invalid
  /// key) so callers cannot accidentally show an empty/garbage report. Use
  /// [analyzeSafe] for a result object instead.
  Future<HealthReport> analyze(String summary,
      {AiCancelToken? cancelToken}) async {
    cancelToken?.throwIfCancelled();

    if (!config.enabled) {
      throw const AiException(
        'AI insights are opt-in. Enable them before requesting an analysis.',
        reason: AiFailureReason.optInRequired,
      );
    }
    if (!config.hasApiKey) {
      throw const AiException(
        'No Gemini API key configured. Supply one with '
        '--dart-define=GEMINI_API_KEY=... or set AiConfig.apiKey at runtime.',
        reason: AiFailureReason.missingKey,
      );
    }
    final cleanSummary = summary.trim();
    if (cleanSummary.isEmpty) {
      throw const AiException(
        'No aggregated health summary was supplied for analysis.',
        reason: AiFailureReason.badResponse,
      );
    }

    final client = _clientFactory();
    cancelToken?._bind(client);
    try {
      final response = await client
          .post(
            config.generateContentEndpoint,
            headers: <String, String>{
              'Content-Type': 'application/json',
              // Header instead of a query parameter keeps the key out of URLs,
              // logs and browser history.
              'x-goog-api-key': config.apiKey,
            },
            body: jsonEncode(<String, dynamic>{
              'system_instruction': <String, dynamic>{
                'parts': <Map<String, String>>[
                  <String, String>{'text': _systemInstruction},
                ],
              },
              'contents': <Map<String, dynamic>>[
                <String, dynamic>{
                  'role': 'user',
                  'parts': <Map<String, String>>[
                    <String, String>{
                      'text': buildHealthPrompt(cleanSummary),
                    },
                  ],
                },
              ],
              'generationConfig': <String, dynamic>{
                'temperature': 0.2,
                'maxOutputTokens': 2048,
                'responseMimeType': 'application/json',
                'responseSchema': _responseSchema,
              },
            }),
          )
          .timeout(timeout);

      cancelToken?.throwIfCancelled();
      return _parseResponse(response);
    } on AiException {
      rethrow;
    } on TimeoutException {
      cancelToken?.throwIfCancelled();
      throw const AiException(
        'Gemini request timed out. Check your connection and try again.',
        reason: AiFailureReason.network,
      );
    } on http.ClientException catch (e) {
      cancelToken?.throwIfCancelled();
      throw AiException(
        'Network error contacting Gemini: ${e.message}',
        reason: AiFailureReason.network,
      );
    } catch (e) {
      // SocketException and other transport errors land here. Cancellation
      // wins over a transport error caused by closing the client above.
      cancelToken?.throwIfCancelled();
      throw AiException(
        'Could not reach Gemini: $e',
        reason: AiFailureReason.network,
      );
    } finally {
      cancelToken?._unbind(client);
      client.close();
    }
  }

  /// Non-throwing wrapper around [analyze].
  Future<AiResult> analyzeSafe(String summary,
      {AiCancelToken? cancelToken}) async {
    try {
      return AiSuccess(await analyze(summary, cancelToken: cancelToken));
    } on AiException catch (e) {
      return AiUnavailable(reason: e.reason, message: e.message);
    } catch (e) {
      return AiUnavailable(
        reason: AiFailureReason.unknown,
        message: e.toString(),
      );
    }
  }

  HealthReport _parseResponse(http.Response response) {
    final status = response.statusCode;
    Map<String, dynamic>? body;
    try {
      body = jsonDecode(response.body) as Map<String, dynamic>?;
    } catch (_) {
      // A 200 containing HTML (captive portal/proxy page) or arbitrary prose is
      // not a valid generated report. Fail honestly instead of presenting the
      // response body as wellness insight.
      throw AiException(
        'Gemini returned HTTP $status with an unreadable response.',
        reason: AiFailureReason.badResponse,
      );
    }

    if (status < 200 || status >= 300) {
      final error = body?['error'];
      throw AiException(
        _readableGoogleError(status, error),
        reason: _reasonForStatus(status, error),
      );
    }

    final candidates = body?['candidates'] as List<dynamic>?;
    if (candidates == null || candidates.isEmpty) {
      final blockReason = body?['promptFeedback']?['blockReason']?.toString();
      throw AiException(
        blockReason != null && blockReason.isNotEmpty
            ? 'Gemini blocked the request: $blockReason'
            : 'Gemini returned no analysis for the supplied summary.',
        reason: AiFailureReason.badResponse,
      );
    }

    final candidate = candidates.first;
    final content =
        candidate is Map ? candidate['content'] as Map<String, dynamic>? : null;
    final parts = content?['parts'] as List<dynamic>?;
    final text = parts
            ?.whereType<Map>()
            .map((p) => p['text']?.toString() ?? '')
            .join()
            .trim() ??
        '';
    if (text.isEmpty) {
      throw const AiException(
        'Gemini returned an empty analysis.',
        reason: AiFailureReason.badResponse,
      );
    }
    return _parseModelText(text);
  }

  HealthReport _parseModelText(String rawText) {
    final cleaned = _stripCodeFences(rawText);
    Map<String, dynamic>? data;
    try {
      final decoded = jsonDecode(cleaned);
      if (decoded is Map<String, dynamic>) data = decoded;
    } catch (_) {
      // Fall through to structured-output validation. A 200 containing HTML
      // (captive portal/proxy page), arbitrary prose or malformed JSON is not a
      // wellness report and must never be shown as one.
    }

    if (data == null) {
      throw const AiException(
        'Gemini returned a non-JSON response instead of health insights.',
        reason: AiFailureReason.badResponse,
      );
    }
    // Validate the promised schema; a random JSON object is not an insight.
    final hasQuick =
        data.containsKey('quick_summary') || data.containsKey('quickSummary');
    final hasFull =
        data.containsKey('full_analysis') || data.containsKey('fullAnalysis');
    if (!hasQuick || !hasFull || !data.containsKey('recommendations')) {
      throw const AiException(
        'Gemini returned JSON without the required health-report fields.',
        reason: AiFailureReason.badResponse,
      );
    }

    final quick =
        (data['quick_summary'] ?? data['quickSummary'] ?? '').toString().trim();
    final full =
        (data['full_analysis'] ?? data['fullAnalysis'] ?? '').toString().trim();
    final rawRecommendations = data['recommendations'];
    final recommendations = <String>[];
    if (rawRecommendations is List) {
      for (final item in rawRecommendations) {
        if (item is String && item.trim().isNotEmpty) {
          recommendations.add(item.trim());
        } else if (item is Map) {
          final value =
              (item['text'] ?? item['title'] ?? item['recommendation'] ?? '')
                  .toString()
                  .trim();
          if (value.isNotEmpty) recommendations.add(value);
        }
      }
    }

    return HealthReport(
      quickSummary: quick.isEmpty ? _ellipsize(cleaned, 240) : quick,
      fullAnalysis: full.isEmpty ? cleaned : full,
      recommendations: List<String>.unmodifiable(recommendations),
      generatedAt: DateTime.now(),
    );
  }

  /// Parses Google's `{ "error": { "code", "message", "status", "details" } }`
  /// shape into a readable, actionable sentence.
  String _readableGoogleError(int status, dynamic error) {
    final map = error is Map ? error : <dynamic, dynamic>{};
    final apiMessage = map['message']?.toString().trim() ?? '';
    final statusName = map['status']?.toString().trim() ?? '';
    var detailReason = '';
    final details = map['details'];
    if (details is List) {
      for (final detail in details) {
        if (detail is Map) {
          detailReason =
              (detail['reason'] ?? detail['@type'] ?? '').toString().trim();
          if (detailReason.isNotEmpty) break;
        }
      }
    }
    final haystack =
        '${apiMessage.toLowerCase()} ${detailReason.toLowerCase()} ${statusName.toLowerCase()}';
    final detail = apiMessage.isNotEmpty ? apiMessage : detailReason;

    if (haystack.contains('api_key_invalid') ||
        haystack.contains('api key not valid') ||
        haystack.contains('api key expired') ||
        haystack.contains('api_key_expired')) {
      return 'Invalid Gemini API key. Supply a valid key with '
          '--dart-define=GEMINI_API_KEY=... (Google: $detail).';
    }
    if (status == 403 || haystack.contains('permission_denied')) {
      return 'Gemini denied access. Check that the key is enabled for the '
          'Generative Language API and has billing (Google: $detail).';
    }
    if (status == 404 || haystack.contains('not_found')) {
      return 'Gemini model "${config.model}" was not found. Try another model '
          'such as gemini-3-pro (Google: $detail).';
    }
    if (status == 429 || haystack.contains('resource_exhausted')) {
      return 'Gemini quota/rate limit reached. Try again later '
          '(Google: $detail).';
    }
    if (status >= 500) {
      return 'Gemini server error (HTTP $status). Try again later '
          '${detail.isEmpty ? '' : '(Google: $detail)'}.';
    }
    if (detail.isNotEmpty) {
      return 'Gemini request failed (HTTP $status, $statusName): $detail';
    }
    return 'Gemini request failed with HTTP $status.';
  }

  AiFailureReason _reasonForStatus(int status, [dynamic error]) {
    final map = error is Map ? error : <dynamic, dynamic>{};
    final haystack = <String>[
      map['message']?.toString() ?? '',
      map['status']?.toString() ?? '',
      if (map['details'] is List)
        for (final d in (map['details'] as List))
          if (d is Map) (d['reason'] ?? '').toString(),
    ].join(' ').toLowerCase();

    if (haystack.contains('api_key_invalid') ||
        haystack.contains('api key not valid') ||
        haystack.contains('api_key_expired') ||
        haystack.contains('api key expired')) {
      return AiFailureReason.invalidKey;
    }
    if (status == 401 || status == 403) return AiFailureReason.permissionDenied;
    if (status == 404 || haystack.contains('not_found')) {
      return AiFailureReason.modelNotFound;
    }
    if (status == 429) return AiFailureReason.rateLimited;
    if (status >= 500) return AiFailureReason.serverError;
    return AiFailureReason.badResponse;
  }

  static String _stripCodeFences(String text) {
    var value = text.trim();
    final fence = RegExp(r'^```(?:json|html|text)?\s*', caseSensitive: false);
    if (fence.hasMatch(value)) value = value.replaceFirst(fence, '');
    if (value.endsWith('```')) {
      value = value.substring(0, value.length - 3).trimRight();
    }
    return value;
  }

  static String _ellipsize(String text, int max) =>
      text.length <= max ? text : '${text.substring(0, max - 1).trimRight()}…';
}
