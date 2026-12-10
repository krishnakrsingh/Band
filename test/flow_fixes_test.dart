// Regression tests for production-level fixes verified end-to-end in code.
// No platform channels, no hardware, no network, no fabricated readings.
import 'package:flutter_test/flutter_test.dart';
import 'package:h59/models.dart';
import 'package:h59/persistence.dart';
import 'package:h59/push.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('DayRecord.goalFractionFor uses the real goal, clamps, guards <=0', () {
    final day = DayRecord(
        date: DateTime(2026, 12, 5),
        steps: 5000,
        activeMinutes: 30,
        distanceKm: 3.5);
    expect(day.goalFractionFor(10000), closeTo(0.5, 1e-9));
    expect(day.goalFractionFor(1000), 1.0); // 5000/1000 clamped to 1
    expect(day.goalFractionFor(50000), closeTo(0.1, 1e-9));
    expect(day.goalFractionFor(0), 0);
    expect(day.goalFractionFor(-5), 0);
    expect(day.goalFraction, closeTo(0.5, 1e-9)); // 10000 reference fallback
  });

  test('AppPersistence.clearAll removes saved AI reports too', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'h59.settings': '{"schemaVersion":1}',
      'h59.health': '{"schemaVersion":1}',
      'h59.schemaVersion': 1,
      AppPersistence.kAiReportsKey: '[{"x":1}]',
    });
    final prefs = await SharedPreferences.getInstance();
    final p = AppPersistence(prefs: prefs);
    await p.init();
    expect(prefs.getString(AppPersistence.kAiReportsKey), isNotNull);
    await p.clearAll();
    expect(prefs.getString(AppPersistence.kAiReportsKey), isNull);
    expect(prefs.getString('h59.settings'), isNull);
    expect(prefs.getString('h59.health'), isNull);
    expect(prefs.getInt('h59.schemaVersion'), isNull);
  });

  test('PushStatus defaults to not enabled when unknown', () {
    const s = PushStatus();
    expect(s.enabled, isFalse);
    expect(s.notificationAccess, isFalse);
    expect(s.listenerConnected, isFalse);
    // Native is authoritative; a missing field does not mean enabled.
    expect(PushStatus.fromMap(<Object?, Object?>{}).enabled, isFalse);
    expect(PushStatus.fromMap(<Object?, Object?>{'enabled': true}).enabled,
        isTrue);
  });
}
