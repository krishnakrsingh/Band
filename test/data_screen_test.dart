// Redesigned Data screen: the sync state is a hero card up top (device,
// connection, last sync, big Sync now), auto-sync toggle + interval pills sit
// together, and the old misleading "Incremental cursor / Pending changes" rows
// are gone — their honesty now lives in the footnote.
import 'dart:typed_data';
import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:h59/models.dart';
import 'package:h59/ble.dart';
import 'package:h59/features.dart';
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
  int syncCount = 0;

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
  Future<void> sync() async {
    syncCount++;
  }

  @override
  Future<bool> sendRaw(List<int> bytes) async => true;

  @override
  Future<BandReading> measure(int rtype, {int count = 10}) async =>
      const BandReading();

  @override
  Future<void> unbind({List<int>? bandFrame}) async {}

  @override
  void dispose() {
    _status.close();
    _readings.close();
  }
}

void main() {
  testWidgets('hero card shows device, state, last sync and Sync now works',
      (tester) async {
    final fake = FakeSource();
    final store = AppStore(source: fake, demo: false);
    store.vitals.deviceName = 'H59_BA06';
    store.vitals.lastSyncAt = DateTime.now().subtract(const Duration(minutes: 2));
    fake._status.add(const BandStatus(BandLinkState.connected));

    await tester.pumpWidget(CupertinoApp(home: DataScreen(store: store)));
    await tester.binding.setSurfaceSize(const Size(800, 2600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pump();

    // Hero card content.
    expect(find.text('H59_BA06'), findsOneWidget);
    expect(find.text('Connected'), findsOneWidget);
    expect(find.text('Last synced 2 min ago'), findsOneWidget);
    expect(find.text('Sync now'), findsOneWidget);

    // The misleading legacy rows are gone.
    expect(find.text('Incremental cursor'), findsNothing);
    expect(find.text('Pending changes'), findsNothing);
    // Honesty moved to the footnote.
    expect(find.textContaining('not tracked yet'), findsOneWidget);

    // Primary action fires a real sync.
    await tester.tap(find.text('Sync now'));
    await tester.pump();
    expect(fake.syncCount, 1);

    store.dispose(); // cancel the store's timers before the test ends
  });

  testWidgets('disconnected + never synced shows honest empty state',
      (tester) async {
    final fake = FakeSource();
    final store = AppStore(source: fake, demo: false);

    await tester.pumpWidget(CupertinoApp(home: DataScreen(store: store)));
    await tester.binding.setSurfaceSize(const Size(800, 2600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pump();

    expect(find.text('Unknown band'), findsOneWidget);
    // "Not connected" also labels Health Connect/Strava, so at-least-one.
    expect(find.text('Not connected'), findsAtLeastNWidgets(1));
    expect(find.text('Never synced yet'), findsOneWidget);
    // Auto sync section keeps toggle + interval pills together (section
    // titles render uppercased).
    expect(find.text('AUTOMATIC SYNC'), findsOneWidget);
    expect(find.text('Auto sync'), findsOneWidget);
    expect(find.text('15 min'), findsOneWidget);
    // Retention moved out of Integrations into its own section.
    expect(find.text('RETENTION'), findsOneWidget);
    expect(find.text('Retention policy'), findsNothing);

    store.dispose();
  });
}
