// Band-side sport sessions (cmd 0x77, payload [sub, sportType]) — frame
// layout recovered from the QWatch Pro decompile (V6.a + SportRunningActivity:
// sub 1=start, 2=pause, 3=resume, 4=stop). ACK semantics unverified on air;
// tests pin the exact bytes so the on-device check has a golden frame.
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:h59/models.dart';
import 'package:h59/ble.dart';
import 'package:h59/device_features.dart';
import 'package:h59/features.dart';
import 'package:h59/store.dart';

Uint8List frame(int cmd, List<int> payload) {
  final f = <int>[
    cmd,
    ...payload,
    ...List<int>.filled(14 - payload.length, 0)
  ];
  f.add(f.fold<int>(0, (a, b) => a + b) & 0xFF);
  return Uint8List.fromList(f);
}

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
  Future<void> unbind({List<int>? bandFrame}) async {}

  @override
  void dispose() {
    _status.close();
    _readings.close();
  }
}

void main() {
  test('sport session frames match the vendor layout exactly', () {
    final c = DeviceControl();
    // start run (type 7): 77 01 07 00…00 crc
    expect(c.startSport(7), frame(0x77, <int>[1, 7]));
    expect(c.pauseSport(7), frame(0x77, <int>[2, 7]));
    expect(c.resumeSport(7), frame(0x77, <int>[3, 7]));
    expect(c.stopSport(7), frame(0x77, <int>[4, 7]));
    // type is masked to one byte, never overflows the payload slot
    expect(c.startSport(300)[2], 300 & 0xFF);
    expect(c.startSport(7)[0], 0x77);
    expect(c.startSport(7)[15], (0x77 + 1 + 7) & 0xFF);
  });

  testWidgets('starting a session sends cmd 0x77 start to the band when connected',
      (tester) async {
    final fake = FakeSource();
    final store = AppStore(source: fake, demo: false);
    fake._status.add(const BandStatus(BandLinkState.connected));

    await tester.pumpWidget(CupertinoApp(home: SportScreen(store: store)));
    await tester.binding.setSurfaceSize(const Size(800, 2600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pump();
    expect(store.connected, isTrue);

    await tester.tap(find.text('Start session'));
    await tester.pumpAndSettle();

    expect(fake.sent.length, 1);
    expect(fake.sent.first[0], 0x77);
    expect(fake.sent.first[1], 1); // sub = start
    expect(fake.sent.first[2], 4); // default picker selection is id 4 (Walk)
    expect(find.textContaining('Band session'), findsOneWidget);

    // Stopping sends sub 4 with the same type.
    await tester.tap(find.text('Stop session'));
    await tester.pumpAndSettle();
    expect(fake.sent.length, 2);
    expect(fake.sent.last[0], 0x77);
    expect(fake.sent.last[1], 4); // sub = stop
    expect(fake.sent.last[2], 4);

    store.dispose();
  });

  testWidgets('no band command is sent when disconnected (phone stopwatch only)',
      (tester) async {
    final fake = FakeSource();
    final store = AppStore(source: fake, demo: false);
    fake._status.add(const BandStatus(BandLinkState.idle));

    await tester.pumpWidget(CupertinoApp(home: SportScreen(store: store)));
    await tester.binding.setSurfaceSize(const Size(800, 2600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pump();
    expect(store.connected, isFalse);

    await tester.tap(find.text('Start session'));
    await tester.pumpAndSettle();
    expect(fake.sent, isEmpty); // honest: nothing written to the band
    expect(find.textContaining('not connected'), findsOneWidget);

    store.dispose();
  });
}
