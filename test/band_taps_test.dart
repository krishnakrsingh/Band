// Band action button: tap-burst counting and action mapping.
import 'package:flutter_test/flutter_test.dart';

import 'package:h59/band_taps.dart';

void main() {
  group('TapCounter', () {
    test('single, double and triple bursts resolve after the window', () async {
      final List<String> bursts = <String>[];
      final TapCounter counter = TapCounter(
        onBurst: (TapBurst burst, int? gesture) =>
            bursts.add('${burst.name}:$gesture'),
        window: const Duration(milliseconds: 20),
      );
      addTearDown(counter.dispose);

      counter.tap(gesture: 5);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(bursts, <String>['single:5']);

      counter.tap(gesture: 5);
      counter.tap(gesture: 5);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(bursts.last, 'double:5');

      counter.tap();
      counter.tap();
      counter.tap();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(bursts.last, 'triple:null');
    });

    test('four or more taps report as triple', () async {
      final List<String> bursts = <String>[];
      final TapCounter counter = TapCounter(
        onBurst: (TapBurst burst, int? _) => bursts.add(burst.name),
        window: const Duration(milliseconds: 20),
      );
      addTearDown(counter.dispose);
      for (int i = 0; i < 5; i++) {
        counter.tap();
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(bursts, <String>['triple']);
    });

    test('a tap after the window starts a new burst', () async {
      final List<String> bursts = <String>[];
      final TapCounter counter = TapCounter(
        onBurst: (TapBurst burst, int? _) => bursts.add(burst.name),
        window: const Duration(milliseconds: 20),
      );
      addTearDown(counter.dispose);
      counter.tap();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      counter.tap();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(bursts, <String>['single', 'single']);
    });

    test('cancel drops a pending burst', () async {
      final List<String> bursts = <String>[];
      final TapCounter counter = TapCounter(
        onBurst: (TapBurst burst, int? _) => bursts.add(burst.name),
        window: const Duration(milliseconds: 20),
      );
      addTearDown(counter.dispose);
      counter.tap();
      counter.cancel();
      expect(counter.pendingTaps, 0);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(bursts, isEmpty);
    });

    test('reports each press and its gap so the UI can show the boundary', () {
      DateTime at = DateTime(2026, 12, 7, 20, 0);
      final List<String> heard = <String>[];
      final TapCounter counter = TapCounter(
        onBurst: (TapBurst _, int? __) {},
        onTap: (int count, int gapMs) => heard.add('$count:$gapMs'),
        window: const Duration(milliseconds: 20),
        now: () => at,
      );
      addTearDown(counter.dispose);
      counter.tap();
      at = at.add(const Duration(milliseconds: 170));
      counter.tap();
      expect(heard, <String>['1:0', '2:170']);
    });

    test('rapid taps count individually - no time-based merging', () {
      DateTime at = DateTime(2026, 12, 7, 22, 0);
      final TapCounter counter = TapCounter(
        onBurst: (TapBurst _, int? __) {},
        now: () => at,
      );
      addTearDown(counter.dispose);
      counter.tap();
      at = at.add(const Duration(milliseconds: 40));
      counter.tap();
      at = at.add(const Duration(milliseconds: 40));
      counter.tap();
      // Every press frame is one tap, however fast they arrive.
      expect(counter.pendingTaps, 3);
    });
  });

  group('TapAction', () {
    test('encodes and decodes arguments', () {
      const TapAction app =
          TapAction(TapActionKind.openApp, argument: 'com.instagram.android');
      expect(app.encode(), 'openApp:com.instagram.android');
      expect(TapAction.decode(app.encode()), app);

      const TapAction call =
          TapAction(TapActionKind.quickCall, argument: '+919999999999');
      expect(TapAction.decode(call.encode()), call);
      expect(TapAction.decode('flashlight'), TapAction.flashlight);
    });

    test('decode rejects unknown kinds and missing arguments', () {
      expect(TapAction.decode(null), TapAction.nothing);
      expect(TapAction.decode(''), TapAction.nothing);
      expect(TapAction.decode('teleport'), TapAction.nothing);
      expect(TapAction.decode('openApp'), TapAction.nothing);
      expect(TapAction.decode('quickCall:'), TapAction.nothing);
    });

    test('labels prefer installed app names', () {
      expect(TapBurst.double.label, 'Double tap');
      const TapAction app =
          TapAction(TapActionKind.openApp, argument: 'com.instagram.android');
      expect(app.label(), 'com.instagram.android');
      expect(
        app.label(<String, String>{
          'com.instagram.android': 'Instagram',
        }),
        'Instagram',
      );
      expect(TapAction.followBand.label(), 'Band default');
      expect(TapAction.decode('quickCall:112').label(), 'Call 112');
    });
  });
}
