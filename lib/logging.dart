import 'dart:convert';

/// Version of the manual-log JSON schema. Bump when the on-disk shape changes.
const int logSchemaVersion = 1;

/// The four kinds of entry the Track tab can record by hand.
enum LogKind {
  workout,
  water,
  sleep,
  mindfulness,
}

extension LogKindX on LogKind {
  /// Stable wire name — never rename these without a schema bump.
  String get wireName => switch (this) {
        LogKind.workout => 'workout',
        LogKind.water => 'water',
        LogKind.sleep => 'sleep',
        LogKind.mindfulness => 'mindfulness',
      };

  String get fallbackTitle => switch (this) {
        LogKind.workout => 'Workout',
        LogKind.water => 'Water',
        LogKind.sleep => 'Sleep',
        LogKind.mindfulness => 'Mindfulness',
      };

  static LogKind? fromWire(String value) {
    for (final kind in LogKind.values) {
      if (kind.wireName == value) return kind;
    }
    return null;
  }
}

/// One real, user-entered health log. No fabricated or demo values.
class LogEntry {
  const LogEntry({
    required this.id,
    required this.kind,
    required this.at,
    required this.title,
    required this.value,
    required this.unit,
    this.note = '',
  });

  final String id;
  final LogKind kind;

  /// When the user says the activity happened (not when it was typed in).
  final DateTime at;
  final String title;
  final double value;
  final String unit;
  final String note;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'kind': kind.wireName,
        'at': at.toIso8601String(),
        'title': title,
        'value': value,
        'unit': unit,
        'note': note,
      };

  /// Returns null for malformed records so one bad row cannot drop a whole log.
  static LogEntry? fromJson(Map<String, dynamic> json) {
    final kind = LogKindX.fromWire(json['kind'] as String? ?? '');
    final at = DateTime.tryParse(json['at'] as String? ?? '');
    if (kind == null || at == null) return null;
    final value = json['value'];
    if (value is! num) return null;
    final id = json['id'] as String?;
    if (id == null || id.isEmpty) return null;
    return LogEntry(
      id: id,
      kind: kind,
      at: at,
      title: json['title'] as String? ?? kind.fallbackTitle,
      value: value.toDouble(),
      unit: json['unit'] as String? ?? '',
      note: json['note'] as String? ?? '',
    );
  }
}

/// In-memory log with an explicit, versioned JSON representation.
///
/// Disk persistence lives in `AppPersistence`; this class deliberately depends
/// only on dart:core/dart:convert so it can be unit-tested without Flutter.
class WorkoutLog {
  WorkoutLog({List<LogEntry>? entries})
      : _entries = List<LogEntry>.from(entries ?? const <LogEntry>[]);

  /// Shared instance used by the Track screen for the life of the app.
  static final WorkoutLog shared = WorkoutLog();

  /// Optional persistence hook wired once at startup. Receives the encoded,
  /// versioned JSON blob. Never called when no persistence is available.
  static Future<void> Function(String encoded)? persistenceSink;

  /// Persists the current log through [persistenceSink], if configured.
  Future<void> persist() async {
    final sink = persistenceSink;
    if (sink != null) await sink(encode());
  }

  final List<LogEntry> _entries;
  int _sequence = 0;

  int get length => _entries.length;
  bool get isEmpty => _entries.isEmpty;

  /// Newest first. The backing list is never exposed for mutation.
  List<LogEntry> get entries => _sorted();

  List<LogEntry> recent([int limit = 20]) =>
      _sorted().take(limit).toList(growable: false);

  LogEntry add({
    required LogKind kind,
    required String title,
    required double value,
    required String unit,
    String note = '',
    DateTime? at,
  }) {
    final trimmedTitle = title.trim();
    final id = '${DateTime.now().microsecondsSinceEpoch}-${_sequence++}';
    final entry = LogEntry(
      id: id,
      kind: kind,
      at: at ?? DateTime.now(),
      title: trimmedTitle.isEmpty ? kind.fallbackTitle : trimmedTitle,
      value: value,
      unit: unit.trim(),
      note: note.trim(),
    );
    _entries.add(entry);
    return entry;
  }

  /// True when an entry with this id was found and removed.
  bool remove(String id) {
    final before = _entries.length;
    _entries.removeWhere((e) => e.id == id);
    return _entries.length < before;
  }

  void clear() => _entries.clear();

  Map<String, dynamic> toJson() => <String, dynamic>{
        'schemaVersion': logSchemaVersion,
        'entries': _entries.map((e) => e.toJson()).toList(),
      };

  String encode() => jsonEncode(toJson());

  /// Decodes a blob written by [encode]. Unknown/future schemas and corrupt
  /// rows are discarded rather than crashing the app.
  factory WorkoutLog.decode(String raw) {
    Map<String, dynamic>? decoded;
    try {
      final value = jsonDecode(raw);
      if (value is Map<String, dynamic>) decoded = value;
    } catch (_) {
      decoded = null;
    }
    if (decoded == null) return WorkoutLog();
    final version = decoded['schemaVersion'];
    final versionNumber = version is num ? version.round() : -1;
    if (versionNumber < 1 || versionNumber > logSchemaVersion) {
      return WorkoutLog();
    }
    final rows = decoded['entries'];
    if (rows is! List) return WorkoutLog();
    final entries = <LogEntry>[];
    for (final row in rows) {
      if (row is Map<String, dynamic>) {
        final entry = LogEntry.fromJson(row);
        if (entry != null) entries.add(entry);
      }
    }
    return WorkoutLog(entries: entries);
  }

  List<LogEntry> _sorted() {
    final sorted = List<LogEntry>.from(_entries)
      ..sort((a, b) => b.at.compareTo(a.at));
    return List.unmodifiable(sorted);
  }
}
