// Device control UI: the action-button picker and the firmware gesture picker
// must open as opaque, named sheets and persist the chosen mapping.
import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:h59/ble.dart';
import 'package:h59/band_taps.dart';
import 'package:h59/device_features.dart';
import 'package:h59/models.dart';
import 'package:h59/store.dart';

class _FakeSource implements BandSource {
  final _status = StreamController<BandStatus>.broadcast();
  final _readings = StreamController<BandReading>.broadcast();
  final List<List<int>> sent = <List<int>>[];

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
    sent.add(bytes);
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

Future<AppStore> _pumpScreen(WidgetTester tester) async {
  final store = AppStore(source: _FakeSource(), demo: false);
  addTearDown(store.dispose);
  store.setSyncIntervalMinutes(0);

  await tester.binding.setSurfaceSize(const Size(420, 1600));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(CupertinoApp(
    home: AnimatedBuilder(
      animation: store,
      builder: (context, _) => DeviceControlScreen(store: store),
    ),
  ));
  await tester.pumpAndSettle();
  return store;
}

void main() {
  testWidgets('action picker maps a burst and closes',
      (WidgetTester tester) async {
    final store = await _pumpScreen(tester);

    await tester.scrollUntilVisible(find.text('Single tap'), 200,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(find.text('Band default'), findsWidgets);

    await tester.tap(find.text('Single tap'));
    await tester.pumpAndSettle();

    // Named, dismissible sheet with the real options.
    expect(find.text('Single tap action'), findsOneWidget);
    expect(find.text('Done'), findsOneWidget);
    expect(find.text('Flashlight'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Emergency call…'), 60,
        scrollable: find.byType(Scrollable).last);
    expect(find.text('Emergency call…'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Flashlight'), -60,
        scrollable: find.byType(Scrollable).last);

    await tester.tap(find.text('Flashlight'));
    await tester.pumpAndSettle();

    expect(store.tapAction(TapBurst.single), TapAction.flashlight);
    expect(find.text('Single tap action'), findsNothing);
    expect(find.text('Flashlight'), findsOneWidget);

    // Re-opening marks the current choice.
    await tester.tap(find.text('Single tap'));
    await tester.pumpAndSettle();
    expect(find.byIcon(CupertinoIcons.check_mark), findsOneWidget);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
  });

  testWidgets('firmware gesture picker opens as an opaque, named sheet',
      (WidgetTester tester) async {
    await _pumpScreen(tester);

    await tester.scrollUntilVisible(find.text('Firmware gesture'), 200,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(find.text('Touch report'), findsOneWidget);

    await tester.tap(find.text('Firmware gesture'));
    await tester.pumpAndSettle();

    // The sheet is up, titled, dismissible and opaque.
    expect(find.byType(CupertinoPicker), findsOneWidget);
    expect(find.text('Firmware gesture'), findsWidgets);
    expect(find.text('Done'), findsOneWidget);
    expect(find.text('Manual heart rate'), findsWidgets);

    final sheet = tester.widget<Container>(
      find
          .ancestor(
            of: find.byType(CupertinoPicker),
            matching: find.byType(Container),
          )
          .first,
    );
    expect(sheet.color, isNotNull,
        reason: 'the picker sheet must not be transparent over the page');

    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.byType(CupertinoPicker), findsNothing);
  });
}
