// Auto-reconnect after a band drop uses bounded exponential backoff, and
// never fires when the user never had a session, unbound, or disconnected
// manually. Pure-policy tests; no BLE hardware involved.
import 'package:flutter_test/flutter_test.dart';
import 'package:h59/ble.dart';

void main() {
  group('ReconnectBackoff', () {
    test('doubles from first delay and caps at max', () {
      final b = ReconnectBackoff(
        firstDelay: const Duration(seconds: 5),
        maxDelay: const Duration(seconds: 60),
      );
      expect(b.next(), const Duration(seconds: 5));
      expect(b.next(), const Duration(seconds: 10));
      expect(b.next(), const Duration(seconds: 20));
      expect(b.next(), const Duration(seconds: 40));
      expect(b.next(), const Duration(seconds: 60));
      expect(b.next(), const Duration(seconds: 60)); // capped
      expect(b.attempts, 6);
    });

    test('reset restarts the sequence', () {
      final b = ReconnectBackoff(
        firstDelay: const Duration(seconds: 5),
        maxDelay: const Duration(seconds: 60),
      );
      b.next();
      b.next();
      b.next();
      expect(b.attempts, 3);
      b.reset();
      expect(b.attempts, 0);
      expect(b.next(), const Duration(seconds: 5));
    });

    test('huge attempt counts stay capped without overflowing', () {
      final b = ReconnectBackoff(
        firstDelay: const Duration(seconds: 5),
        maxDelay: const Duration(seconds: 60),
      );
      for (var i = 0; i < 100; i++) {
        expect(b.next(), lessThanOrEqualTo(const Duration(seconds: 60)));
      }
      expect(b.next(), const Duration(seconds: 60));
    });

    test('custom first/max are respected', () {
      final b = ReconnectBackoff(
        firstDelay: const Duration(seconds: 2),
        maxDelay: const Duration(seconds: 7),
      );
      expect(b.next(), const Duration(seconds: 2));
      expect(b.next(), const Duration(seconds: 4));
      expect(b.next(), const Duration(seconds: 7));
      expect(b.next(), const Duration(seconds: 7));
    });
  });

  group('BleBandSource.scheduleReconnect', () {
    test('null before any successful connection, even with a bound id', () {
      final s = BleBandSource();
      addTearDown(s.dispose);
      s.preferredDeviceId = 'AA:BB:CC:DD:EE:FF';
      expect(s.scheduleReconnect(), isNull);
      expect(s.backoff.attempts, 0); // no attempt consumed
    });

    test('null after unbind (no preferred id)', () {
      final s = BleBandSource();
      addTearDown(s.dispose);
      s.everConnectedForTest = true;
      s.preferredDeviceId = null;
      expect(s.scheduleReconnect(), isNull);
    });

    test('null after a manual disconnect', () {
      final s = BleBandSource();
      addTearDown(s.dispose);
      s.everConnectedForTest = true;
      s.preferredDeviceId = 'AA:BB:CC:DD:EE:FF';
      s.manualDisconnectForTest = true;
      expect(s.scheduleReconnect(), isNull);
      expect(s.backoff.attempts, 0);
    });

    test('returns growing delays after a real session with a bound band', () {
      final s = BleBandSource();
      addTearDown(s.dispose);
      s.everConnectedForTest = true;
      s.preferredDeviceId = 'AA:BB:CC:DD:EE:FF';
      expect(s.scheduleReconnect(), const Duration(seconds: 5));
      expect(s.scheduleReconnect(), const Duration(seconds: 10));
      expect(s.scheduleReconnect(), const Duration(seconds: 20));
      expect(s.backoff.attempts, 3);
    });
  });
}
