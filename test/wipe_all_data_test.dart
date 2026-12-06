// "Delete all data on this phone" wipes every persisted blob and resets
// in-memory state to defaults — and states honestly that the band's own data
// is not touched. Widget test drives the real Settings row + confirm dialog.
import 'dart:typed_data';
import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:h59/models.dart';
import 'package:h59/ble.dart';
import 'package:h59/persistence.dart';
import 'package:h59/screens.dart';
import 'package:h59/store.dart';

class FakeSource implements BandSource {

  @override
  Future<List<SportSession>> syncSportPlus({
    Duration timeout = const Duration(seconds: 45),
  }) async =>
      const <SportSession>[];

  @override
  Future<FileTransferResult> sendFile(String name, Uint8List bytes,
      {void Function(int sent, int total)? onProgress}) async {
    onProgress?.call(0, bytes.length);
    return FileTransferResult(0, bytes.length, false, 'no file transport');
  }
  final _status = StreamController<BandStatus>.broadcast();
  final _readings = StreamController<BandReading>.broadcast();

  @override
  Stream<BandStatus> get status => _status.stream;

  @override
  Stream<BandReading> get readings => _readings.stream;

  @override
  String? preferredDeviceId;

  @override
  String? get lastSyncDetail => null;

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
  Future<bool> sendRaw(List<int> bytes) async => true;

  @override
  Future<BandReading> measure(int rtype, {int count = 10}) async =>
      const BandReading();

  @override
  Future<void> unbind({List<int>? bandFrame}) async {
    preferredDeviceId = null;
  }

  @override
  void dispose() {
    _status.close();
    _readings.close();
  }
}

void main() {
  test('wipeAllData clears persistence and resets store state to defaults',
      () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'h59.settings':
          '{"schemaVersion":1,"stepGoal":25000,"aiOptedIn":true,"onboarded":true,'
          '"selectedDeviceId":"AA:BB:CC:DD:EE:FF","alarms":[{"slot":0,"hour":7,'
          '"minute":0,"repeat":0,"enabled":true}]}',
      'h59.schemaVersion': 1,
      'h59.health':
          '{"schemaVersion":1,"steps":9999,"battery":88,"heartRate":77.0,'
          '"hrHistory":[60,70],"days":[],"sleep":[],"hrSamples":[],"hrvSamples":[],'
          '"stressSamples":[],"spo2Series":[],"spo2MinSeries":[],"spo2HourKeys":[],'
          '"spo2SeriesWithGaps":[],"spo2MinSeriesWithGaps":[],"stressSlots":[],'
          '"hrvSlots":[],"dayHr":{}}',
    });
    final p = AppPersistence(prefs: await SharedPreferences.getInstance());
    await p.init();
    final fake = FakeSource()..preferredDeviceId = 'AA:BB:CC:DD:EE:FF';
    final store = AppStore(source: fake, persistence: p, demo: false);
    addTearDown(store.dispose);

    expect(store.stepGoal, 25000);
    expect(store.aiOptedIn, isTrue);
    expect(store.vitals.steps, 9999);
    expect(store.loadAlarms().length, 1);

    var revoked = 0;
    store.onAiConsentRevoked = () => revoked++;

    await store.wipeAllData();

    // In-memory state reset to defaults.
    expect(store.stepGoal, 10000);
    expect(store.aiOptedIn, isFalse);
    expect(store.onboarded, isFalse);
    expect(store.vitals.steps, 0);
    expect(store.boundDeviceId, isNull);
    expect(fake.preferredDeviceId, isNull); // no auto-reconnect after wipe
    expect(revoked, 1); // AI consent revocation hook fired
    expect(store.toast, 'All data on this phone deleted');

    // Persistence really is empty after a reload.
    final reloaded = AppPersistence(prefs: await SharedPreferences.getInstance());
    await reloaded.init();
    expect(reloaded.loadHealthData(), isNull);
    expect(reloaded.loadAlarms(), isEmpty);
    expect(reloaded.aiOptedIn, isFalse);
    expect(reloaded.stepGoal, 10000);
    expect(reloaded.selectedDeviceId, '');
  });

  testWidgets('Settings row opens the confirm dialog and Delete wipes',
      (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'h59.settings': '{"schemaVersion":1,"stepGoal":20000,"onboarded":true}',
      'h59.schemaVersion': 1,
    });
    final p = AppPersistence(prefs: await SharedPreferences.getInstance());
    await p.init();
    final fake = FakeSource();
    final store = AppStore(source: fake, persistence: p, demo: false);
    expect(store.stepGoal, 20000);

    await tester.pumpWidget(CupertinoApp(home: SettingsScreen(store: store)));
    await tester.binding.setSurfaceSize(const Size(800, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pump();

    await tester.tap(find.text('Delete all data on this phone'));
    await tester.pumpAndSettle();
    expect(find.text('Delete all data on this phone?'), findsOneWidget);
    // The dialog states the honest scope.
    expect(find.textContaining("The band itself keeps"), findsOneWidget);

    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();

    expect(store.stepGoal, 10000);
    expect(store.toast, 'All data on this phone deleted');
    final reloaded = AppPersistence(prefs: await SharedPreferences.getInstance());
    await reloaded.init();
    expect(reloaded.stepGoal, 10000); // 20000 is gone from disk

    store.dispose();
  });

  testWidgets('Cancel in the dialog wipes nothing', (tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'h59.settings': '{"schemaVersion":1,"stepGoal":20000,"onboarded":true}',
      'h59.schemaVersion': 1,
    });
    final p = AppPersistence(prefs: await SharedPreferences.getInstance());
    await p.init();
    final fake = FakeSource();
    final store = AppStore(source: fake, persistence: p, demo: false);

    await tester.pumpWidget(CupertinoApp(home: SettingsScreen(store: store)));
    await tester.binding.setSurfaceSize(const Size(800, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pump();

    await tester.tap(find.text('Delete all data on this phone'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(store.stepGoal, 20000); // untouched
    final reloaded = AppPersistence(prefs: await SharedPreferences.getInstance());
    await reloaded.init();
    expect(reloaded.stepGoal, 20000); // still on disk

    store.dispose();
  });
}
