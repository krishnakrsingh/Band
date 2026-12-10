// Band alarms survive an app restart via the app-side persisted copy.
// (The band itself is the source of truth once written; read-back of the
// band's alarm slots is not implemented and is never faked.)
import 'package:flutter_test/flutter_test.dart';
import 'package:h59/persistence.dart';
import 'package:h59/store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('alarm list round-trips through SharedPreferences across restart',
      () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final first = AppPersistence(prefs: await SharedPreferences.getInstance());
    await first.init();
    expect(first.loadAlarms(), isEmpty);

    await first.saveAlarms(<Map<String, dynamic>>[
      <String, dynamic>{
        'slot': 0,
        'hour': 7,
        'minute': 30,
        'repeat': 127,
        'enabled': true,
      },
      <String, dynamic>{
        'slot': 3,
        'hour': 22,
        'minute': 15,
        'repeat': 0,
        'enabled': false,
      },
    ]);

    final second = AppPersistence(prefs: await SharedPreferences.getInstance());
    await second.init();
    final loaded = second.loadAlarms();
    expect(loaded.length, 2);
    expect(loaded[0]['slot'], 0);
    expect(loaded[0]['hour'], 7);
    expect(loaded[0]['minute'], 30);
    expect(loaded[0]['repeat'], 127);
    expect(loaded[0]['enabled'], isTrue);
    expect(loaded[1]['slot'], 3);
    expect(loaded[1]['enabled'], isFalse);
  });

  test('AppStore exposes the alarm list and persists it', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final p = AppPersistence(prefs: await SharedPreferences.getInstance());
    await p.init();
    final store = AppStore(
      persistence: p,
    );
    addTearDown(store.dispose);
    expect(store.loadAlarms(), isEmpty);

    store.saveAlarms(<Map<String, dynamic>>[
      <String, dynamic>{
        'slot': 1,
        'hour': 6,
        'minute': 45,
        'repeat': 31,
        'enabled': true,
      },
    ]);

    final reloaded =
        AppPersistence(prefs: await SharedPreferences.getInstance());
    await reloaded.init();
    expect(reloaded.loadAlarms().single['slot'], 1);
    expect(reloaded.loadAlarms().single['repeat'], 31);
  });

  test('missing or corrupt alarm blobs load as an empty list', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'h59.settings': '{"schemaVersion":1,"alarms":"not-a-list"}',
      'h59.schemaVersion': 1,
    });
    final p = AppPersistence(prefs: await SharedPreferences.getInstance());
    await p.init();
    expect(p.loadAlarms(), isEmpty);

    SharedPreferences.setMockInitialValues(<String, Object>{
      'h59.settings':
          '{"schemaVersion":1,"alarms":[{"slot":0},{"slot":"x","hour":1,"minute":2},42]}',
      'h59.schemaVersion': 1,
    });
    final p2 = AppPersistence(prefs: await SharedPreferences.getInstance());
    await p2.init();
    // Entries are returned as maps; field-level validation happens in the
    // screen. Non-map entries are dropped here.
    final loaded = p2.loadAlarms();
    expect(loaded.length, 2); // the non-map entry 42 is dropped
  });

  test('clearAll wipes the saved alarms too', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final p = AppPersistence(prefs: await SharedPreferences.getInstance());
    await p.init();
    await p.saveAlarms(<Map<String, dynamic>>[
      <String, dynamic>{
        'slot': 0,
        'hour': 7,
        'minute': 0,
        'repeat': 0,
        'enabled': true,
      },
    ]);
    await p.clearAll();
    final reloaded =
        AppPersistence(prefs: await SharedPreferences.getInstance());
    await reloaded.init();
    expect(reloaded.loadAlarms(), isEmpty);
  });
}
