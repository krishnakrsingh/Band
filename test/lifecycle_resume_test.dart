// App lifecycle: returning to the app (resumed) pulls a fresh sync when
// connected and auto-sync is on; manual mode and disconnected states must NOT
// trigger a sync. Pausing keeps live HR streaming on purpose (alerts).
import 'dart:typed_data';
import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:h59/models.dart';
import 'package:h59/ai.dart';
import 'package:h59/ble.dart';
import 'package:h59/main.dart';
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
  Future<void> unbind({List<int>? bandFrame}) async {
    preferredDeviceId = null;
  }

  @override
  void dispose() {
    _status.close();
    _readings.close();
  }
}

Future<void> pumpShell(WidgetTester tester, AppStore store) async {
  await tester.pumpWidget(CupertinoApp(
    home: AppShell(
      store: store,
      aiConfig: AiConfig(apiKey: '', enabled: false),
      persistence: null,
    ),
  ));
  await tester.pump();
}

void main() {
  // No persistence on purpose: it would arm the store's periodic sync timer,
  // which flutter_test flags as pending at the end of a testWidgets body.
  testWidgets('resume triggers a sync when connected and autoSync is on',
      (tester) async {
    final fake = FakeSource();
    final store = AppStore(source: fake, demo: false);
    fake._status.add(const BandStatus(BandLinkState.connected));
    await pumpShell(tester, store);
    expect(store.connected, isTrue);
    expect(store.autoSync, isTrue);

    final state = tester.state(find.byType(AppShell));
    (state as dynamic).didChangeAppLifecycleState(AppLifecycleState.resumed);
    await tester.pump(const Duration(milliseconds: 50));
    expect(fake.syncCount, 1);

    (state as dynamic).didChangeAppLifecycleState(AppLifecycleState.resumed);
    await tester.pump(const Duration(milliseconds: 50));
    expect(fake.syncCount, 2);

    // paused / inactive must not sync
    (state as dynamic).didChangeAppLifecycleState(AppLifecycleState.paused);
    await tester.pump(const Duration(milliseconds: 50));
    expect(fake.syncCount, 2);

    store.dispose();
  });

  testWidgets('resume does NOT sync when autoSync is off (manual mode)',
      (tester) async {
    final fake = FakeSource();
    final store = AppStore(source: fake, demo: false);
    store.setAutoSync(false);
    fake._status.add(const BandStatus(BandLinkState.connected));
    await pumpShell(tester, store);

    final state = tester.state(find.byType(AppShell));
    (state as dynamic).didChangeAppLifecycleState(AppLifecycleState.resumed);
    await tester.pump(const Duration(milliseconds: 50));
    expect(fake.syncCount, 0);

    store.dispose();
  });

  testWidgets('resume does NOT sync when the band is disconnected',
      (tester) async {
    final fake = FakeSource();
    final store = AppStore(source: fake, demo: false);
    fake._status.add(const BandStatus(BandLinkState.idle));
    await pumpShell(tester, store);
    expect(store.connected, isFalse);

    final state = tester.state(find.byType(AppShell));
    (state as dynamic).didChangeAppLifecycleState(AppLifecycleState.resumed);
    await tester.pump(const Duration(milliseconds: 50));
    expect(fake.syncCount, 0);

    store.dispose();
  });
}
