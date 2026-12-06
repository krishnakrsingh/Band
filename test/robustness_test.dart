// Regression tests for error visibility, sleep-stage timeline capture and
// configurable sync cadence. No platform channels and no fabricated readings.
import 'dart:async';
import 'dart:typed_data';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:h59/ai.dart';
import 'package:h59/ble.dart';
import 'package:h59/data_features.dart';
import 'package:h59/persistence.dart';
import 'package:h59/protocol.dart';
import 'package:h59/features.dart';
import 'package:h59/models.dart';
import 'package:h59/screens.dart';
import 'package:h59/store.dart';

class ThrowingSource implements BandSource {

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

  void fail() => _status.add(const BandStatus(BandLinkState.error, 'Radio died'));
  void connected() =>
      _status.add(const BandStatus(BandLinkState.connected, 'Connected'));
  StreamController<BandStatus> get statusController => _status;

  @override
  Future<void> connect() async {}
  @override
  Future<void> disconnect() async {}
  @override
  Future<void> startLiveHr() async {}
  @override
  Future<void> stopHr() async {}
  @override
  Future<void> sync() async => throw StateError('GATT write failed');
  bool sendResult = false;
  @override
  Future<bool> sendRaw(List<int> bytes) async => sendResult;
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

class CountingSyncSource extends ThrowingSource {
  int syncCalls = 0;

  @override
  Future<void> sync() async {
    syncCalls++;
  }

  void markConnected() =>
      statusController.add(const BandStatus(BandLinkState.connected, 'Connected'));
}

class SuccessAiService implements HealthAiService {
  @override
  void setEnabled(bool enabled) {}

  @override
  Future<HealthAiOutcome> analyze(String summary) async => HealthAiOutcome.success(
        HealthReport(
          quickSummary: 'Looks steady',
          fullAnalysis: 'All recorded values are within your usual range.',
          recommendations: const <String>['Keep syncing'],
          generatedAt: DateTime(2026, 11, 26, 12),
        ),
      );
}

Future<void> pump() => Future<void>.delayed(Duration.zero);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('toSleepSession preserves the band stage sequence and awake minutes', () {
    final night = SleepDetail(
      DateTime(2026, 11, 26),
      Uint8List(0),
      const <SleepSegment>[
        SleepSegment('light', 120),
        SleepSegment('deep', 45),
        SleepSegment('rem', 30),
        SleepSegment('awake', 10),
        SleepSegment('light', 60),
      ],
      DateTime(2026, 11, 25, 23),
    );
    final session = toSleepSession(night);
    expect(session.stages.map((s) => s.stage),
        <String>['light', 'deep', 'rem', 'awake', 'light']);
    expect(session.stages.map((s) => s.startMinute), <int>[0, 120, 165, 195, 205]);
    expect(
      session.stages
          .where((s) => s.stage == 'awake')
          .fold<int>(0, (a, s) => a + s.minutes),
      10,
    );
  });

  test('sleep stages survive the persistence round-trip', () {
    final original = HealthSnapshot(
      sleep: <PersistedSleep>[
        PersistedSleep(
          start: DateTime(2026, 11, 25, 23),
          end: DateTime(2026, 11, 26, 7),
          totalMinutes: 480,
          deepMinutes: 90,
          remMinutes: 100,
          stages: const <PersistedSleepStage>[
            PersistedSleepStage(stage: 'deep', startMinute: 20, minutes: 90),
            PersistedSleepStage(stage: 'rem', startMinute: 110, minutes: 100),
          ],
        ),
      ],
    );
    final restored = HealthSnapshot.fromJson(original.toJson());
    expect(restored.sleep.single.stages.map((s) => s.stage), <String>['deep', 'rem']);
    expect(restored.sleep.single.stages.first.startMinute, 20);
  });

  test('sync failures surface the real error and are kept as lastError', () async {
    final source = ThrowingSource();
    final store = AppStore(source: source, demo: false);
    addTearDown(store.dispose);

    await store.sync();
    await pump();

    expect(store.lastError, contains('GATT write failed'));
    expect(store.lastErrorAt, isNotNull);
  });

  test('transport error status becomes a visible toast and lastError', () async {
    final source = ThrowingSource();
    final store = AppStore(source: source, demo: false);
    addTearDown(store.dispose);

    source.fail();
    await pump();

    expect(store.lastError, 'Radio died');
    expect(store.lastErrorAt, isNotNull);
  });

  test('successful connection clears the stale error', () async {
    final source = ThrowingSource();
    final store = AppStore(source: source, demo: false);
    addTearDown(store.dispose);

    source.fail();
    await pump();
    expect(store.lastError, 'Radio died');

    source.connected();
    await pump();
    expect(store.lastError, isNull);
  });

  test('sync interval is configurable and zero disables the timer', () async {
    final source = ThrowingSource();
    final store = AppStore(source: source, demo: false);
    addTearDown(store.dispose);

    expect(store.syncIntervalMinutes, greaterThan(0));
    store.setSyncIntervalMinutes(0);
    expect(store.syncIntervalMinutes, 0);
    store.setSyncIntervalMinutes(15);
    expect(store.syncIntervalMinutes, 15);
  });

  test('sendRaw reports write acceptance and fails loudly on rejection', () async {
    final source = ThrowingSource();
    final store = AppStore(source: source, demo: false);
    addTearDown(store.dispose);

    expect(await store.sendRaw(<int>[1]), isFalse);
    expect(store.lastError, contains('did not acknowledge'));

    source.sendResult = true;
    expect(await store.sendRaw(<int>[1]), isTrue);
  });

  test('the periodic health sync actually fires while connected', () {
    fakeAsync((async) {
      final source = CountingSyncSource();
      final store = AppStore(source: source, demo: false);
      addTearDown(store.dispose);

      store.setSyncIntervalMinutes(1);
      source.markConnected();
      async.flushMicrotasks();
      async.elapse(const Duration(minutes: 1));
      async.flushMicrotasks();

      expect(source.syncCalls, 1);
      store.setSyncIntervalMinutes(0);
      async.elapse(const Duration(minutes: 2));
      async.flushMicrotasks();
      expect(source.syncCalls, 1, reason: 'zero must stop the timer');
    });
  });

  testWidgets('generated AI report is saved to durable history',
      (WidgetTester tester) async {
    final source = ThrowingSource();
    final store = AppStore(source: source, demo: false);
    addTearDown(store.dispose);
    store.setSyncIntervalMinutes(0);
    final reports = AiReportStore();
    await reports.init();

    await tester.pumpWidget(CupertinoApp(
      home: AiInsightsScreen(
        store: store,
        service: SuccessAiService(),
        reportStore: reports,
      ),
    ));

    await tester.tap(find.text('Enable & generate'));
    await tester.pumpAndSettle();

    expect(reports.history, hasLength(1));
    expect(reports.history.first.report.quickSummary, 'Looks steady');
  });

  testWidgets('saved reports render in data management and can be opened',
      (WidgetTester tester) async {
    final source = ThrowingSource();
    final store = AppStore(source: source, demo: false);
    addTearDown(store.dispose);
    store.setSyncIntervalMinutes(0);
    final reports = AiReportStore();
    await reports.save(HealthReport(
      quickSummary: 'Looks steady',
      fullAnalysis: 'All recorded values are within your usual range.',
      recommendations: const <String>['Keep syncing'],
      generatedAt: DateTime(2026, 11, 26, 12),
    ));

    await tester.pumpWidget(CupertinoApp(
      home: DataManagementScreen(store: store, reportStore: reports),
    ));

    // IosPage is a lazy CustomScrollView: give it a tall surface so all
    // slivers are built without needing a real scroll gesture.
    await tester.binding.setSurfaceSize(const Size(400, 2400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pump();
    // IosSection uppercases its section titles.
    expect(find.text('AI REPORT HISTORY'), findsOneWidget);
    expect(find.text('Looks steady'), findsOneWidget);
    await tester.tap(find.text('Looks steady'));
    await tester.pumpAndSettle();
    expect(find.text('AI report'), findsOneWidget);
  });

  testWidgets('export reads the live store, not a captured snapshot',
      (WidgetTester tester) async {
    final source = ThrowingSource();
    final store = AppStore(source: source, demo: false);
    addTearDown(store.dispose);
    store.setSyncIntervalMinutes(0);
    store.vitals.steps = 4321;

    String? exported;
    await tester.pumpWidget(CupertinoApp(
      home: DataManagementScreen(
        store: store,
        reportStore: AiReportStore(),
        onExport: (filename, content) async => exported = content,
      ),
    ));

    await tester.tap(find.text('Export JSON'));
    await tester.pumpAndSettle();

    expect(exported, isNotNull);
    expect(exported, contains('4321'));
  });

  testWidgets('sleep detail renders a stage bar graph with time axis',
      (WidgetTester tester) async {
    final source = ThrowingSource();
    final store = AppStore(source: source, demo: false);
    addTearDown(store.dispose);
    store.setSyncIntervalMinutes(0);
    store.vitals.sleep = <SleepSession>[
      SleepSession(
        start: DateTime(2026, 11, 25, 23),
        end: DateTime(2026, 11, 26, 7),
        totalMinutes: 480,
        deepMinutes: 90,
        remMinutes: 100,
        stages: const <SleepStageSlice>[
          SleepStageSlice(stage: 'light', startMinute: 0, minutes: 120),
          SleepStageSlice(stage: 'deep', startMinute: 120, minutes: 90),
          SleepStageSlice(stage: 'rem', startMinute: 210, minutes: 100),
          SleepStageSlice(stage: 'awake', startMinute: 310, minutes: 10),
          SleepStageSlice(stage: 'light', startMinute: 320, minutes: 160),
        ],
      ),
    ];

    await tester.binding.setSurfaceSize(const Size(400, 1800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(CupertinoApp(
      home: SleepDetailScreen(store: store),
    ));

    expect(find.text('Sleep stages through the night'), findsOneWidget);
    expect(find.byType(CustomPaint), findsWidgets);
    expect(find.text('1h 30m'), findsWidgets); // Deep slice in the legend
  });

  testWidgets('detail screen never labels a cached HR as live',
      (WidgetTester tester) async {
    final source = ThrowingSource();
    final store = AppStore(source: source, demo: false);
    addTearDown(store.dispose);
    // No periodic timer should be left pending in a widget test.
    store.setSyncIntervalMinutes(0);
    store.vitals.heartRate = 70;

    await tester.pumpWidget(CupertinoApp(
      home: DetailScreen(metric: 'Heart rate', store: store),
    ));

    expect(find.text('bpm · latest recorded'), findsOneWidget);
    expect(find.text('bpm right now'), findsNothing);
  });
}
