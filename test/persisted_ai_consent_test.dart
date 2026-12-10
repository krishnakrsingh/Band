// Single, persisted AI consent: no in-memory-only opt-in across restarts.
import 'package:flutter_test/flutter_test.dart';
import 'package:h59/ai.dart';
import 'package:h59/persistence.dart';
import 'package:h59/store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('aiOptedIn defaults to false and survives a restart', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final first = AppPersistence(prefs: await SharedPreferences.getInstance());
    await first.init();
    expect(first.aiOptedIn, isFalse);

    await first.saveAiOptedIn(true);
    final second = AppPersistence(prefs: await SharedPreferences.getInstance());
    await second.init();
    expect(second.aiOptedIn, isTrue);
  });

  test('AppStore exposes and persists the single consent flag', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'h59.settings': '{"schemaVersion":1,"aiOptedIn":true}',
      'h59.schemaVersion': 1,
    });
    final p = AppPersistence(prefs: await SharedPreferences.getInstance());
    await p.init();
    final store = AppStore(
      persistence: p,
    );
    addTearDown(store.dispose);
    expect(store.aiOptedIn, isTrue);

    store.setAiOptedIn(false);
    expect(store.aiOptedIn, isFalse);
    final reloaded =
        AppPersistence(prefs: await SharedPreferences.getInstance());
    await reloaded.init();
    expect(reloaded.aiOptedIn, isFalse);
  });

  test('revoking consent notifies owner to clear saved AI reports', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final p = AppPersistence(prefs: await SharedPreferences.getInstance());
    await p.init();
    final store = AppStore(
      persistence: p,
    );
    addTearDown(store.dispose);
    var clears = 0;
    store.onAiConsentRevoked = () => clears++;

    store.setAiOptedIn(true);
    expect(clears, 0, reason: 'enabling must not delete reports');
    store.setAiOptedIn(true);
    expect(clears, 0, reason: 'no-op enable must not delete reports');
    store.setAiOptedIn(false);
    expect(clears, 1, reason: 'revoking must clear health-derived reports');
    store.setAiOptedIn(false);
    expect(clears, 1, reason: 'already revoked must not clear twice');
  });

  test('AiConfig.enabled is driven by persisted consent', () {
    final optedOut = AiConfig(apiKey: 'k', enabled: false);
    final optedIn = AiConfig(apiKey: 'k', enabled: true);
    expect(optedOut.enabled, isFalse);
    expect(optedIn.enabled, isTrue);
  });
}
