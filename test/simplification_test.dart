import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:h59/ble.dart';
import 'package:h59/features.dart';
import 'package:h59/models.dart';
import 'package:h59/onboarding.dart';
import 'package:h59/store.dart';
import 'package:h59/ui.dart';

void main() {
  group('sport catalog', () {
    test('kSportTypeCount is computed from uniquely named real vendor ids', () {
      expect(kSportTypeCount, kUniqueSportIds.length);
      expect(kSportTypeCount, greaterThan(0));

      final names = kUniqueSportIds
          .map((id) => (kSportTypes[id] ?? '').toLowerCase())
          .toSet();
      expect(names.length, kUniqueSportIds.length);
      // Raw vendor catalog contains duplicate display names; shipped picker
      // exposes only the first real id for each unique name.
      expect(kSportTypes.length, greaterThanOrEqualTo(kSportTypeCount));
    });
  });

  group('onboarding', () {
    testWidgets('three pages reuse shared permissions; no extra Continue page',
        (tester) async {
      final store = AppStore(source: _FakeSource())..setSyncIntervalMinutes(0);
      addTearDown(store.dispose);

      await tester
          .pumpWidget(CupertinoApp(home: OnboardingScreen(store: store)));
      await tester.binding.setSurfaceSize(const Size(500, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pump();

      expect(find.text('Meet your H59'), findsOneWidget);
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();

      expect(find.text('A few permissions'), findsOneWidget);
      expect(find.text('Grant Bluetooth access'), findsOneWidget);
      expect(find.text('Grant call & SMS access'), findsOneWidget);
      expect(find.text('Open notification access'), findsOneWidget);
      expect(find.text('Review permissions'), findsNothing);

      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(find.text('Find your band'), findsOneWidget);
      expect(find.text('Connect band'), findsOneWidget);
      expect(find.text('Get started'), findsOneWidget);
      expect(find.text('You’re ready'), findsNothing);

      // Completing the last page finishes onboarding (the shell gate reads
      // this one persisted flag).
      await tester.tap(find.text('Get started'));
      await tester.pumpAndSettle();
      expect(store.onboarded, isTrue);
    });
  });

  group('reminders single source of truth', () {
    test('master + sedentary + drink + sit interval compose effective frames',
        () async {
      final fake = _FakeSource();
      final store = AppStore(source: fake)..setSyncIntervalMinutes(0);
      addTearDown(store.dispose);

      store
        ..setReminders(true)
        ..setSedentaryReminder(true)
        ..setDrinkReminder(false);
      fake.sent.clear();

      store.setSitIntervalMinutes(45);
      final sedentary = fake.sent.singleWhere(
          (f) => f.isNotEmpty && f[0] == 0x25,
          orElse: () => const <int>[]);
      expect(sedentary, isNotEmpty);
      expect(sedentary[1], 2);
      expect(sedentary[2], 1); // master && individual sedentary
      expect(sedentary[8], 45); // interval minutes
      expect(fake.sent.where((f) => f.isNotEmpty && f[0] == 0x27), isEmpty,
          reason: 'sit interval only rewrites sedentary reminder');

      store.setReminders(false);
      fake.sent.clear();
      store.setDrinkReminder(true);
      final drink = fake.sent.singleWhere((f) => f.isNotEmpty && f[0] == 0x27,
          orElse: () => const <int>[]);
      expect(drink, isNotEmpty);
      expect(drink[2], 0); // master false keeps drink disabled

      final beforeQuiet = fake.sent.length;
      store
        ..setQuietHours(true)
        ..setSedentaryReminder(false);
      expect(fake.sent.length, beforeQuiet,
          reason: 'quiet mode suppresses reminder sending');
    });
  });

  group('shared controls', () {
    testWidgets('ConnectToggle + SyncButton one implementation',
        (tester) async {
      var toggles = 0;
      var syncs = 0;
      var blocked = 0;

      await tester.pumpWidget(CupertinoApp(
        home: Column(
          children: <Widget>[
            ConnectToggle(
              connected: false,
              connecting: false,
              onToggle: () => toggles++,
            ),
            SyncButton(
              connected: true,
              syncing: false,
              onSync: () => syncs++,
              onBlocked: () => blocked++,
            ),
          ],
        ),
      ));

      await tester.tap(find.text('Connect band'));
      await tester.tap(find.text('Sync'));
      expect(toggles, 1);
      expect(syncs, 1);
      expect(blocked, 0);
    });
  });
}

class _FakeSource implements BandSource {
  final _status = StreamController<BandStatus>.broadcast();
  final _readings = StreamController<BandReading>.broadcast();
  final sent = <List<int>>[];

  @override
  Stream<BandStatus> get status => _status.stream;

  @override
  Stream<BandReading> get readings => _readings.stream;

  @override
  String? preferredDeviceId;

  @override
  String? get lastSyncDetail => null;

  @override
  bool get lastSyncHadData => false;

  @override
  Future<void> connect() async {}

  @override
  Future<void> disconnect() async {}

  @override
  Future<void> startLiveHr() async {}

  @override
  Future<void> stopHr() async {}

  @override
  Future<void> sync() async {}

  @override
  Future<bool> sendRaw(List<int> bytes) async {
    sent.add(List<int>.from(bytes));
    return true;
  }

  @override
  Future<BandReading> measure(int rtype, {int count = 10}) async =>
      const BandReading();

  @override
  Future<List<SportSession>> syncSportPlus({
    Duration timeout = const Duration(seconds: 45),
  }) async =>
      const <SportSession>[];

  @override
  Future<void> unbind({List<int>? bandFrame}) async {}

  @override
  void dispose() {
    _status.close();
    _readings.close();
  }
}
