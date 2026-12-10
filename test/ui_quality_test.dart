// Product-quality sweep: every destination must survive a narrow phone and
// large Dynamic Type without overflow, and shared components must expose
// honest enabled/disabled and semantic states. These are layout/behavior
// tests only; no band hardware is involved.
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:h59/ai.dart';
import 'package:h59/data_features.dart';
import 'package:h59/features.dart';
import 'package:h59/device_settings.dart';
import 'package:h59/formatting.dart';
import 'package:h59/metric_detail.dart';
import 'package:h59/push.dart';
import 'package:h59/screens.dart';
import 'package:h59/store.dart';
import 'package:h59/ui.dart';

class _Gateway implements PushRulesGateway {
  @override
  Future<PushStatus> status() async => const PushStatus();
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

class _Ai implements HealthAiService {
  @override
  Future<HealthAiOutcome> analyze(String summary) async =>
      HealthAiOutcome.unavailable('test');
  @override
  void setEnabled(bool enabled) {}
}

void main() {
  late AppStore store;

  setUp(() {
    store = AppStore()..setSyncIntervalMinutes(0);
  });

  tearDown(() => store.dispose());

  Future<void> check(
    WidgetTester tester,
    String name,
    Widget child, {
    required double scale,
  }) async {
    await tester.pumpWidget(CupertinoApp(
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child,
        ),
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    expect(tester.takeException(), isNull,
        reason: '$name at 320x640, text x$scale');
  }

  List<(String, Widget)> destinations() => <(String, Widget)>[
        (
          'Today',
          TodayScreen(
            store: store,
            onInsights: () {},
            onReminders: () {},
            onWorkout: () {},
            onMetric: (_) {},
            onOpenBand: () {},
          )
        ),
        (
          'Insights',
          InsightsScreen(
            store: store,
            aiConfig: AiConfig(apiKey: '', enabled: false),
            reportStore: AiReportStore(),
          )
        ),
        ('Track', TrackScreen(store: store)),
        ('Band', BandScreen(store: store)),
        ('Settings', SettingsScreen(store: store, onFeature: (_) {})),
        (
          'Metric detail',
          MetricDetailScreen(metricId: 'heartRate', store: store)
        ),
        (
          'Metric detail (SpO2)',
          MetricDetailScreen(metricId: 'spo2', store: store)
        ),
        ('Sleep detail', SleepDetailScreen(store: store)),
        ('Sport', SportScreen(store: store)),
        ('Alarms', AlarmsScreen(store: store)),
        ('Reminders', RemindersScreen(store: store)),
        ('Band controls', BandControlsScreen(store: store)),
        ('Power & diagnostics', PowerDiagnosticsScreen(store: store)),
        (
          'Permissions & alerts',
          PermissionsAlertsScreen(store: store, gateway: _Gateway())
        ),
        ('Data management', DataScreen(store: store)),
        (
          'AI insights',
          AiInsightsScreen(
              store: store, service: _Ai(), reportStore: AiReportStore())
        ),
      ];

  testWidgets('every destination fits a narrow phone at normal text',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final (name, widget) in destinations()) {
      await check(tester, name, widget, scale: 1.0);
    }
  });

  testWidgets('every destination survives 2x Dynamic Type on a narrow phone',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final (name, widget) in destinations()) {
      await check(tester, name, widget, scale: 2.0);
    }
  });

  testWidgets('alarm editor fits and stays cancellable at 2x text',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await check(tester, 'Alarms', AlarmsScreen(store: store), scale: 2.0);
    await tester.tap(find.text('Add'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull, reason: 'alarm editor at 2x');
    // The editor must remain dismissible even when content is tall.
    await tester.tap(find.text('Cancel'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Today shows the date and a tappable connection status',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var openedBand = 0;
    await tester.pumpWidget(CupertinoApp(
      home: TodayScreen(
        store: store,
        onInsights: () {},
        onReminders: () {},
        onWorkout: () {},
        onMetric: (_) {},
        onOpenBand: () => openedBand++,
      ),
    ));
    await tester.pump();
    expect(find.text(friendlyDate(DateTime.now())), findsOneWidget);
    expect(find.text('Band not connected'), findsOneWidget);
    await tester.tap(find.text('Band not connected'));
    expect(openedBand, 1);
  });

  testWidgets('shared button has a real disabled state', (tester) async {
    var taps = 0;
    await tester.pumpWidget(CupertinoApp(
      home: Column(children: <Widget>[
        IosButton(label: 'Enabled', onPressed: () => taps++),
        IosButton(label: 'Disabled', onPressed: () => taps++, enabled: false),
      ]),
    ));
    await tester.tap(find.text('Enabled'));
    await tester.tap(find.text('Disabled'));
    expect(taps, 1);
  });

  testWidgets('switch rows expose their label to assistive tech',
      (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(CupertinoApp(
      home: IosSection(children: <Widget>[
        SwitchRow(
          title: 'Quiet mode',
          subtitle: 'Suppress app haptics',
          value: true,
          onChanged: (_) {},
          isLast: true,
        ),
      ]),
    ));
    expect(find.bySemanticsLabel(RegExp('Quiet mode')), findsWidgets);
    handle.dispose();
  });
}
