// Final architecture regressions: one shared metric architecture, one
// Permissions & Alerts destination, three real device-management destinations,
// row-level Settings search and persisted band preferences re-applied on
// reconnect. Honesty rules stay intact: no fabricated values, saved intent is
// never shown as confirmed hardware state.
import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:h59/ai.dart';
import 'package:h59/ble.dart';
import 'package:h59/data_features.dart';
import 'package:h59/device_features.dart';
import 'package:h59/device_settings.dart';
import 'package:h59/features.dart';
import 'package:h59/metric_detail.dart';
import 'package:h59/models.dart';
import 'package:h59/persistence.dart';
import 'package:h59/push.dart';
import 'package:h59/screens.dart';
import 'package:h59/store.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeSource implements BandSource {
  final _status = StreamController<BandStatus>.broadcast();
  final _readings = StreamController<BandReading>.broadcast();
  final sent = <List<int>>[];

  void pushStatus(BandStatus status) => _status.add(status);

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

class _Gateway implements PushRulesGateway {
  @override
  Future<PushStatus> status() async =>
      const PushStatus(notificationAccess: true, enabled: true);

  @override
  Future<Map<int, bool>> categories() async => const <int, bool>{};

  @override
  Future<void> setCategoryEnabled(int type, bool enabled) async {}

  @override
  Future<void> start() async {}

  @override
  Future<void> stop() async {}

  @override
  Future<bool> openNotificationSettings() async => true;

  @override
  Future<bool> requestPhonePermissions() async => false;

  @override
  Future<bool> openAppSettings() async => true;
}

AppStore _store() {
  final store = AppStore()..setSyncIntervalMinutes(0);
  addTearDown(store.dispose);
  return store;
}

void main() {
  group('metric architecture', () {
    test('ids and titles are unique and resolvable', () {
      final ids = kMetricDefinitions.map((d) => d.id).toList();
      expect(ids.toSet().length, ids.length);
      final titles =
          kMetricDefinitions.map((d) => d.title.toLowerCase()).toList();
      expect(titles.toSet().length, titles.length);
      for (final d in kMetricDefinitions) {
        expect(metricById(d.id), same(d));
        expect(metricByName(d.title), same(d));
      }
      expect(metricByName('Heart rate')!.id, 'heartRate');
      expect(metricByName('nope'), isNull);
    });

    test('sleep stays specialized; numeric metrics share the generic page', () {
      expect(metricById('sleep')!.specialized, isTrue);
      for (final id in <String>[
        'heartRate',
        'steps',
        'spo2',
        'bloodPressure',
        'stress',
        'hrv',
      ]) {
        expect(metricById(id)!.specialized, isFalse, reason: id);
      }
    });

    test('statistics and formatting are honest for empty and real series', () {
      expect(metricStats('steps', const <double>[]), isEmpty);
      final stats = metricStats('steps', <double>[10, 20, 30]);
      expect(stats.map((s) => s.value), <String>['20', '30', '10', '60']);
      expect(metricStats('sleep', <double>[90]).last.label, 'Total time');
      expect(metricValueFormat('sleep')(90), '1h 30m');
      expect(metricValueFormat('spo2')(97), '97%');
    });

    test('capability gating follows the band bitmap', () {
      final store = _store();
      final before = supportedMetrics(store).map((d) => d.id).toList();
      // Core metrics show before negotiation; optional ones do not.
      expect(before, containsAll(<String>['heartRate', 'steps', 'sleep']));
      expect(before, isNot(contains('spo2')));
    });

    testWidgets('insights Explore opens the shared metric detail',
        (tester) async {
      final store = _store();
      await tester.binding.setSurfaceSize(const Size(800, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final opened = <String>[];
      await tester.pumpWidget(CupertinoApp(
        home: InsightsScreen(
          store: store,
          aiConfig: AiConfig(apiKey: '', enabled: false),
          reportStore: AiReportStore(),
          onMetric: opened.add,
        ),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open heart rate detail'));
      expect(opened, <String>['heartRate']);
    });

    testWidgets('shared metric page renders real data and honest empty states',
        (tester) async {
      final store = _store();
      final now = DateTime.now();
      store.vitals.hrSamples = <TimedReading>[
        TimedReading(value: 70, time: now),
        TimedReading(value: 72, time: now),
      ];
      await tester.binding.setSurfaceSize(const Size(500, 1800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(CupertinoApp(
        home: MetricDetailScreen(metricId: 'heartRate', store: store),
      ));
      await tester.pump();
      expect(find.text('Heart rate'), findsWidgets);
      expect(find.text('Average'), findsOneWidget);
      // One control layer: dated metrics browse by day (today's pill),
      // never stacked range pills as well.
      expect(find.text('3h'), findsNothing);
      expect(find.text('24h'), findsNothing);

      await tester.pumpWidget(CupertinoApp(
        home: MetricDetailScreen(metricId: 'steps', store: store),
      ));
      await tester.pump();
      expect(find.text('No steps recorded yet'), findsOneWidget);
      expect(find.textContaining('No data yet'), findsOneWidget);
    });
  });

  group('permissions & alerts consolidation', () {
    testWidgets('one destination holds every required section', (tester) async {
      final store = _store();
      await tester.binding.setSurfaceSize(const Size(800, 2600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(CupertinoApp(
        home: PermissionsAlertsScreen(store: store, gateway: _Gateway()),
      ));
      await tester.pumpAndSettle();

      for (final title in <String>[
        'WHAT WE ASK FOR',
        'PHONE NOTIFICATIONS',
        'CATEGORIES',
        'CALLS & SMS',
        'ADVANCED ANDROID ACCESS',
        'BAND CALL BUTTON',
      ]) {
        expect(find.text(title), findsOneWidget, reason: title);
      }
      // The grant actions exist exactly once (no second permissions page).
      expect(find.text('Grant Bluetooth access'), findsOneWidget);
      expect(find.text('Grant call & SMS access'), findsOneWidget);
      expect(find.text('Open notification access'), findsOneWidget);
      // Master + one switch per notification category, nothing duplicated.
      expect(find.byType(CupertinoSwitch),
          findsNWidgets(1 + kPushCategories.length));
    });
  });

  group('device management destinations', () {
    testWidgets('reminders, band controls and power are separate pages',
        (tester) async {
      final store = _store();
      await tester.binding.setSurfaceSize(const Size(500, 2000));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester
          .pumpWidget(CupertinoApp(home: RemindersScreen(store: store)));
      await tester.pumpAndSettle();
      expect(find.text('Band alarms'), findsOneWidget);
      expect(find.text('Sit interval'), findsOneWidget);
      expect(find.text('Drink reminder'), findsOneWidget);

      await tester
          .pumpWidget(CupertinoApp(home: BandControlsScreen(store: store)));
      await tester.pumpAndSettle();
      expect(find.text('ACTION BUTTON'), findsOneWidget);
      expect(find.text('BAND FIRMWARE BUTTON'), findsOneWidget);
      // HR sampling interval lives on the Heart rate page now (canonical
      // home posited by hr_sampling_test), not buried in device controls.
      expect(find.text('Band sampling interval'), findsNothing);

      final frames = <List<int>>[];
      await tester.pumpWidget(CupertinoApp(
        home: PowerDiagnosticsScreen(
          store: store,
          onCommand: (frame, label) async {
            frames.add(List<int>.from(frame));
            return true;
          },
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('POWER'), findsOneWidget);
      expect(find.text('DIAGNOSTICS'), findsOneWidget);

      // Battery saver is persisted intent + a real frame write.
      await tester.tap(find.byType(CupertinoSwitch));
      await tester.pumpAndSettle();
      expect(store.batterySaver, isTrue);
      expect(frames.single[0], DeviceCmd.batterySaving);

      // Destructive actions still confirm; nothing is sent on Cancel.
      await tester.tap(find.text('Factory reset'));
      await tester.pumpAndSettle();
      expect(find.text('Reset'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(frames.length, 1);
    });
  });

  group('persistence & reconnection', () {
    test('band preferences persist and reload as saved intent', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final p = AppPersistence(prefs: await SharedPreferences.getInstance());
      await p.init();
      final store = AppStore(persistence: p)..setSyncIntervalMinutes(0);
      addTearDown(store.dispose);
      expect(store.batterySaver, isFalse);
      expect(store.touchAppType, TouchApp.touchEventReport);

      store.setBatterySaver(true);
      store.setTouchAppType(TouchApp.camera);
      await pumpEventQueue();

      final reloaded =
          AppPersistence(prefs: await SharedPreferences.getInstance());
      await reloaded.init();
      expect(reloaded.batterySaver, isTrue);
      expect(reloaded.touchAppType, TouchApp.camera);

      final restored = AppStore(persistence: reloaded)
        ..setSyncIntervalMinutes(0);
      addTearDown(restored.dispose);
      expect(restored.batterySaver, isTrue);
      expect(restored.touchAppType, TouchApp.camera);
    });

    test('saved configuration is re-applied once per fresh link', () async {
      final fake = _FakeSource();
      final store = AppStore(source: fake)..setSyncIntervalMinutes(0);
      addTearDown(store.dispose);

      var alarms = 0;
      var prefs = 0;
      store.onReapplySavedAlarms = () async {
        alarms++;
      };
      store.onReapplyBandPrefs = () async {
        prefs++;
      };

      fake.pushStatus(const BandStatus(BandLinkState.connected));
      await pumpEventQueue();
      expect(alarms, 1);
      expect(prefs, 1);

      // Same link: repeated connected status must not re-send.
      fake.pushStatus(const BandStatus(BandLinkState.connected));
      await pumpEventQueue();
      expect(alarms, 1);
      expect(prefs, 1);

      // A fresh link after a disconnect re-applies both.
      fake.pushStatus(const BandStatus(BandLinkState.idle));
      await pumpEventQueue();
      fake.pushStatus(const BandStatus(BandLinkState.connected));
      await pumpEventQueue();
      expect(alarms, 2);
      expect(prefs, 2);
    });
  });

  group('interaction polish', () {
    testWidgets('settings search filters individual rows with empty state',
        (tester) async {
      final store = _store();
      await tester.binding.setSurfaceSize(const Size(800, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(CupertinoApp(
        home: SettingsScreen(store: store, onFeature: (_) {}),
      ));
      await tester.pumpAndSettle();
      expect(find.text('AI insights'), findsOneWidget);

      await tester.enterText(find.byType(CupertinoTextField), 'alarms');
      await tester.pumpAndSettle();
      expect(find.text('Reminders'), findsOneWidget);
      expect(find.text('AI insights'), findsNothing);
      expect(find.text('Version'), findsNothing);

      await tester.enterText(find.byType(CupertinoTextField), 'zzz-no-match');
      await tester.pumpAndSettle();
      expect(find.textContaining('No settings match'), findsOneWidget);
    });

    testWidgets('large dynamic type does not overflow shared pages',
        (tester) async {
      final store = _store();
      await tester.binding.setSurfaceSize(const Size(340, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      Widget scaled(Widget child) => CupertinoApp(
            home: Builder(
              builder: (context) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(2.0)),
                child: child,
              ),
            ),
          );

      await tester.pumpWidget(scaled(
        MetricDetailScreen(metricId: 'heartRate', store: store),
      ));
      await tester.pump();
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(scaled(RemindersScreen(store: store)));
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });
}
