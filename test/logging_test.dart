import 'package:flutter_test/flutter_test.dart';
import 'package:h59/logging.dart';

void main() {
  group('manual logging', () {
    test('empty log has honest state', () {
      final log = WorkoutLog();
      expect(log.isEmpty, isTrue);
      expect(log.entries, isEmpty);
      expect(log.recent(), isEmpty);
    });

    test('entries are stored newest first and can be removed', () {
      final log = WorkoutLog();
      final older = log.add(
          kind: LogKind.water,
          title: 'Water',
          value: 250,
          unit: 'ml',
          at: DateTime.utc(2026, 1, 1));
      final newer = log.add(
          kind: LogKind.workout,
          title: 'Run',
          value: 34,
          unit: 'min',
          at: DateTime.utc(2026, 1, 2));
      expect(log.entries.first.id, newer.id);
      expect(log.entries.last.id, older.id);
      expect(log.remove(newer.id), isTrue);
      expect(log.length, 1);
      expect(log.remove('missing'), isFalse);
    });

    test('empty title falls back to a kind label', () {
      final log = WorkoutLog();
      final e = log.add(
          kind: LogKind.mindfulness,
          title: '   ',
          value: 10,
          unit: 'min');
      expect(e.title, isNotEmpty);
      expect(e.title, isNot(equals('   ')));
    });

    test('versioned JSON round-trips all fields', () {
      final log = WorkoutLog();
      log.add(
          kind: LogKind.sleep,
          title: 'Nap',
          value: 45,
          unit: 'min',
          note: 'short nap',
          at: DateTime.utc(2026, 2, 3, 4, 5));
      final decoded = WorkoutLog.decode(log.encode());
      expect(decoded.length, 1);
      final e = decoded.entries.single;
      expect(e.kind, LogKind.sleep);
      expect(e.title, 'Nap');
      expect(e.value, 45);
      expect(e.unit, 'min');
      expect(e.note, 'short nap');
    });

    test('corrupt blobs and future schemas degrade to empty', () {
      expect(WorkoutLog.decode('not json').isEmpty, isTrue);
      expect(WorkoutLog.decode('{"schemaVersion":999,"entries":[]}').isEmpty,
          isTrue);
      expect(WorkoutLog.decode('{"schemaVersion":1,"entries":"bad"}').isEmpty,
          isTrue);
    });
  });
}
