// App-shell runtime QA without hardware: the real AppShell widget (the same
// one main() mounts) driven with a fake transport. Verifies five-tab
// navigation, a secondary destination push, back navigation and the settings
// tab. No band, no Android device.
import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:h59/ai.dart';
import 'package:h59/ble.dart';
import 'package:h59/main.dart';
import 'package:h59/models.dart';
import 'package:h59/screens.dart';
import 'package:h59/store.dart';
import 'package:h59/theme.dart';
import 'package:h59/ui.dart';

class _FakeSource implements BandSource {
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
  Future<bool> sendRaw(List<int> bytes) async => true;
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

void main() {
  testWidgets('shell: five tabs, device destination, back, settings',
      (tester) async {
    final store = AppStore(source: _FakeSource())..setSyncIntervalMinutes(0);
    addTearDown(store.dispose);
    await tester.binding.setSurfaceSize(const Size(400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(CupertinoApp(
      theme: h59Theme(),
      home: AppShell(
        store: store,
        aiConfig: AiConfig(apiKey: '', enabled: false),
        persistence: null,
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    Finder tab(String label) => find.descendant(
        of: find.byType(FloatingTabBar), matching: find.text(label));

    // Today is the landing tab.
    expect(find.text('FAVORITES'), findsOneWidget);

    // Insights.
    await tester.tap(tab('Insights'));
    await tester.pumpAndSettle();
    expect(find.text('EXPLORE'), findsOneWidget);

    // Track.
    await tester.tap(tab('Track'));
    await tester.pumpAndSettle();
    expect(find.text('WORKOUTS'), findsOneWidget);

    // Band, then a real secondary destination (Reminders & alarms).
    await tester.tap(tab('Band'));
    await tester.pumpAndSettle();
    expect(find.text('MANAGE BAND'), findsOneWidget);
    await tester.tap(find.text('Reminders & alarms'));
    await tester.pumpAndSettle();
    expect(find.text('Band alarms'), findsOneWidget);
    expect(find.text('Effective band reminders'), findsOneWidget);

    // Back navigation returns to the Band tab.
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('MANAGE BAND'), findsOneWidget);

    // Settings (slivers are lazy, so scroll as a user would).
    await tester.tap(tab('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('BAND'), findsOneWidget);
    final settingsScroll = find
        .descendant(
            of: find.byType(SettingsScreen), matching: find.byType(Scrollable))
        .first;
    await tester.scrollUntilVisible(find.text('DATA & PRIVACY'), 300,
        scrollable: settingsScroll);
    await tester.scrollUntilVisible(find.text('ALERTS & PERMISSIONS'), 300,
        scrollable: settingsScroll);
    expect(find.text('ALERTS & PERMISSIONS'), findsOneWidget);
  });
}
