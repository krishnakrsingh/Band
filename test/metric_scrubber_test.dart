// Time-based interactive charts + goal placement + icon colour:
// - every Insights/detail BarChart scrubs by time (slider and chart drag),
//   reading back that point's real value and timestamp;
// - metricSeries carries real per-point times for steps/sleep and real
//   slot/hour labels for SpO2/stress/HRV;
// - step goal lives on the Steps page, sleep goal on the Sleep page, and
//   neither remains in Settings;
// - heart/moon/battery/steps glyphs carry their metric colours;
// - the Sleep page shows the detailed stage graph (axis labels, legend,
//   scrubber, recent nights), not a bare bar.
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:h59/features.dart';
import 'package:h59/formatting.dart';
import 'package:h59/metric_detail.dart';
import 'package:h59/models.dart';
import 'package:h59/screens.dart';
import 'package:h59/store.dart';
import 'package:h59/theme.dart';
import 'package:h59/ui.dart';

void main() {
  late AppStore store;

  setUp(() {
    store = AppStore()..setSyncIntervalMinutes(0);
  });

  tearDown(() => store.dispose());

  final day1 = DateTime(2026, 12, 9);
  final day2 = DateTime(2026, 12, 10);
  final day3 = DateTime(2026, 12, 11);

  SleepSession session(DateTime start, int total) => SleepSession(
        start: start,
        end: start.add(Duration(minutes: total)),
        totalMinutes: total,
        deepMinutes: 80,
        remMinutes: 60,
        stages: <SleepStageSlice>[
          SleepStageSlice(stage: 'light', startMinute: 0, minutes: total - 140),
          const SleepStageSlice(stage: 'deep', startMinute: 200, minutes: 80),
          const SleepStageSlice(stage: 'rem', startMinute: 280, minutes: 60),
        ],
      );

  test('metricSeries carries real times for steps and sleep', () {
    final v = Vitals(
      days: <DayRecord>[
        DayRecord(date: day1, steps: 100, activeMinutes: 1, distanceKm: 0),
        DayRecord(date: day2, steps: 200, activeMinutes: 2, distanceKm: 0),
      ],
      sleep: <SleepSession>[session(day1, 400), session(day2, 420)],
    );
    // Range 1 = 7 whole days, each bar at its real date.
    final steps = metricSeries('steps', v, 1);
    expect(steps.times, <DateTime>[day1, day2]);
    final sleep = metricSeries('sleep', v, 0);
    expect(sleep.times?.first, day1);
    expect(sleep.times?.length, 2);
  });

  test('steps Today range is intraday 15-min slots with real times', () {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final v = Vitals(
      steps: 500,
      days: <DayRecord>[
        DayRecord(date: today, steps: 800, activeMinutes: 5, distanceKm: 0),
      ],
      stepSamples: <TimedSteps>[
        TimedSteps(time: today.add(const Duration(hours: 9)), steps: 320),
        TimedSteps(
            time: today.add(const Duration(hours: 9, minutes: 15)), steps: 180),
        TimedSteps(
            time: today.subtract(const Duration(days: 1, hours: -8)),
            steps: 9999),
      ],
    );
    // Hero total prefers the larger band-reported today number.
    expect(todaySteps(v), 800);
    final s = metricSeries('steps', v, 0);
    expect(s.values, <double>[320, 180]);
    expect(s.times?.first, today.add(const Duration(hours: 9)));
    expect(s.labels, <String>['09:00', '09:15']);
  });

  test('metricSeries gives SpO2/stress real clock labels, never dates', () {
    final v = Vitals(
      spo2Series: <int>[97, 98],
      spo2HourKeys: <int>[14, 15],
      stressSamples: <int>[40, 55],
      stressSlots: <int>[20, 21],
    );
    expect(metricSeries('spo2', v, 0).timeLabels, <String>['14:00', '15:00']);
    // Slot 20 = 10:00, slot 21 = 10:30 (30-min slots).
    expect(metricSeries('stress', v, 2).timeLabels, <String>['10:00', '10:30']);
    // No aligned slots -> no invented clock.
    final bare = Vitals(stressSamples: <int>[1, 2]);
    expect(metricSeries('stress', bare, 2).timeLabels, isNull);
  });

  test('date pills data: options + per-day series for steps/HR/sleep', () {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final yest = today.subtract(const Duration(days: 1));
    final v = Vitals(
      stepSamples: <TimedSteps>[
        TimedSteps(time: yest.add(const Duration(hours: 8)), steps: 111),
        TimedSteps(time: today.add(const Duration(hours: 9)), steps: 222),
      ],
      hrSamples: <TimedReading>[
        TimedReading(value: 70, time: yest.add(const Duration(hours: 7))),
        TimedReading(value: 80, time: today.add(const Duration(hours: 7))),
      ],
      sleep: <SleepSession>[session(yest, 400), session(today, 420)],
    );
    expect(metricDayOptions('steps', v), <DateTime>[yest, today]);
    expect(metricDayOptions('heartRate', v), <DateTime>[yest, today]);
    expect(metricDayOptions('sleep', v), <DateTime>[yest, today]);
    // No calendar dates in slot/hour-based band data: no invented pills.
    expect(metricDayOptions('spo2', v), isEmpty);
    expect(metricDayOptions('stress', v), isEmpty);

    final stepsYest = metricDaySeries('steps', v, yest);
    expect(stepsYest.values, <double>[111]);
    expect(stepsYest.times, <DateTime>[yest.add(const Duration(hours: 8))]);
    final hrToday = metricDaySeries('heartRate', v, today);
    expect(hrToday.values, <double>[80]);
    final sleepYest = metricDaySeries('sleep', v, yest);
    expect(sleepYest.values, <double>[400]);
  });

  testWidgets('Steps page date picker switches chart to that day',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(400, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final yest = today.subtract(const Duration(days: 1));
    store.vitals
      ..steps = 222
      ..stepSamples = <TimedSteps>[
        TimedSteps(time: yest.add(const Duration(hours: 8)), steps: 111),
        TimedSteps(time: today.add(const Duration(hours: 9)), steps: 222),
      ]
      ..days = <DayRecord>[
        DayRecord(date: yest, steps: 111, activeMinutes: 1, distanceKm: 0),
        DayRecord(date: today, steps: 222, activeMinutes: 2, distanceKm: 0),
      ];
    await tester.pumpWidget(CupertinoApp(
      home: MetricDetailScreen(metricId: 'steps', store: store),
    ));
    await tester.pump();
    // Canonical date-picker row defaults to the latest day (today).
    expect(find.byType(MetricDateRow), findsOneWidget);
    expect(find.text(formatMetricDay(today)), findsOneWidget);

    // Open the wheel picker and choose yesterday, then Done.
    await tester.tap(find.byType(MetricDateRow));
    await tester.pumpAndSettle();
    expect(find.byType(CupertinoDatePicker), findsOneWidget);
    final picker =
        tester.widget<CupertinoDatePicker>(find.byType(CupertinoDatePicker));
    picker.onDateTimeChanged(yest);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    // Yesterday is now selected: row title + hero stamp follow the day.
    expect(find.text(formatMetricDay(yest)), findsOneWidget);
    expect(find.textContaining('${shortDate(yest)} 08:00'), findsOneWidget);
    expect(find.textContaining('111 steps'), findsWidgets);
  });

  testWidgets('BarChart time slider reads back value + timestamp per point',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(400, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(CupertinoApp(
      home: BarChart(
        values: const <double>[72, 86, 64],
        color: IosColor.red,
        unitLabel: 'bpm',
        times: <DateTime>[
          DateTime(2026, 12, 11, 8, 0),
          DateTime(2026, 12, 11, 9, 30),
          DateTime(2026, 12, 11, 11, 15),
        ],
      ),
    ));
    await tester.pump();
    // Default readout is the latest real point.
    expect(
        find.textContaining('Latest · 12/11 11:15 · 64 bpm'), findsOneWidget);

    // No slider bar under the graph: the graph itself is scrubbed by drag.
    expect(find.byType(CupertinoSlider), findsNothing);
    final chart = find.descendant(
        of: find.byType(BarChart), matching: find.byType(CustomPaint));
    final chartBox = tester.getSize(chart);
    final chartTopLeft = tester.getTopLeft(chart);
    await tester.dragFrom(
      chartTopLeft + Offset(chartBox.width - 8, chartBox.height / 2),
      const Offset(-320, 0),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('12/11 08:00 · 72 bpm'), findsOneWidget);

    // Tapping the left of the chart selects the first bar too.
    await tester.tapAt(chartTopLeft + const Offset(6, 10));
    await tester.pump();
    expect(find.textContaining('72 bpm'), findsOneWidget);
  });

  testWidgets('MetricCard glyph carries its metric colour (battery by charge)',
      (tester) async {
    await tester.pumpWidget(const CupertinoApp(
      home: Column(
        children: <Widget>[
          MetricCard(
            icon: CupertinoIcons.heart_fill,
            label: 'Heart rate',
            value: '80',
            color: IosColor.red,
          ),
          MetricCard(
            icon: CupertinoIcons.battery_100,
            label: 'Battery',
            value: '30',
            color: IosColor.green,
            iconColor: Color(0xFFFF9500),
          ),
        ],
      ),
    ));
    await tester.pump();
    final heart = tester.widget<Icon>(find.byIcon(CupertinoIcons.heart_fill));
    expect(heart.color, IosColor.red);
    final battery =
        tester.widget<Icon>(find.byIcon(CupertinoIcons.battery_100));
    expect(battery.color, IosColor.orange);

    // Battery token: green while charge is fine (no amber tier), red only
    // at a genuinely low charge where the label says so too.
    final el = tester.element(find.byType(MetricCard).first);
    expect(IosIcon.batteryFor(el, 23), IosColor.green);
    expect(IosIcon.batteryFor(el, 80), IosColor.green);
    expect(IosIcon.batteryFor(el, 10), IosColor.red);
  });

  testWidgets('step goal is on the Steps page, not in Settings',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(400, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    store.vitals.days = <DayRecord>[
      DayRecord(date: day1, steps: 5000, activeMinutes: 10, distanceKm: 3),
      DayRecord(date: day3, steps: 8000, activeMinutes: 20, distanceKm: 5),
    ];

    await tester.pumpWidget(CupertinoApp(
      home: MetricDetailScreen(metricId: 'steps', store: store),
    ));
    await tester.pump();
    expect(find.text('Daily step goal'), findsOneWidget);
    expect(find.byType(CupertinoSlider), findsWidgets);

    await tester.pumpWidget(CupertinoApp(
      home: SettingsScreen(store: store, onFeature: (_) {}),
    ));
    await tester.pump();
    expect(find.text('Daily step goal'), findsNothing);
    expect(find.text('Sleep goal'), findsNothing);
  });

  testWidgets('Sleep page: detailed scrubbable graph and goal, one graph only',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(400, 2600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    store.vitals.sleep = <SleepSession>[
      session(day2.subtract(const Duration(hours: 8)), 340),
      session(day3.subtract(const Duration(hours: 8)), 340),
    ];

    await tester.pumpWidget(CupertinoApp(
      home: SleepDetailScreen(store: store),
    ));
    await tester.pump();

    // Detailed graph: the shared scrubber (legend, drag-scrubbed).
    expect(find.byType(SleepStageScrubber), findsOneWidget);
    expect(find.byType(SleepStageBar), findsWidgets);
    expect(find.textContaining('Deep 1h 20m'), findsWidgets);
    // One graph on this page, no slider bars anywhere (goal is a roller).
    expect(find.byType(BarChart), findsNothing);
    expect(find.byType(CupertinoSlider), findsNothing);
    expect(find.text('RECENT NIGHTS'), findsNothing);
    // The fake extra-details button is gone.
    expect(find.text('Check extra sleep details'), findsNothing);

    // Goal lives here as a roller row; tapping opens the wheel picker.
    expect(find.text('Sleep goal'), findsOneWidget);
    await tester.tap(find.text('Sleep goal'));
    await tester.pumpAndSettle();
    expect(find.byType(CupertinoPicker), findsNWidgets(2));
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('Sleep goal'), findsOneWidget);
  });
}
