import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';

import 'ble.dart';
import 'data_features.dart';
import 'device_features.dart';
import 'features.dart';
import 'logging.dart';
import 'onboarding.dart';
import 'persistence.dart';
import 'push.dart';
import 'screens.dart';
import 'store.dart';
import 'theme.dart';
import 'ui.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarBrightness: Brightness.light,
    statusBarIconBrightness: Brightness.dark,
  ));
  final persistence = AppPersistence();
  await persistence.init();
  if (persistence.manualLog.isNotEmpty) {
    final saved = WorkoutLog.decode(persistence.manualLog);
    WorkoutLog.shared.clear();
    for (final e in saved.entries) {
      WorkoutLog.shared.add(
        kind: e.kind,
        title: e.title,
        value: e.value,
        unit: e.unit,
        note: e.note,
        at: e.at,
      );
    }
  }
  WorkoutLog.persistenceSink = persistence.saveManualLog;
  runApp(H59App(persistence: persistence));
}

class H59App extends StatefulWidget {
  const H59App({super.key, this.persistence});
  final AppPersistence? persistence;

  @override
  State<H59App> createState() => _H59AppState();
}

class _H59AppState extends State<H59App> {
  // Real hardware transport. Set to true only for UI-only screenshot sessions.
  static const bool demoMode = false;
  late final AppStore store = demoMode
      ? AppStore(persistence: widget.persistence)
      : AppStore(
          source: BleBandSource(), persistence: widget.persistence);

  Brightness get _brightness {
    if (store.appearance == 1) return Brightness.light;
    if (store.appearance == 2) return Brightness.dark;
    return WidgetsBinding.instance.platformDispatcher.platformBrightness;
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: store,
      builder: (context, _) {
        return CupertinoApp(
          debugShowCheckedModeBanner: false,
          theme: CupertinoThemeData(
            brightness: _brightness,
            primaryColor: CupertinoColors.black,
            primaryContrastingColor: CupertinoColors.white,
            scaffoldBackgroundColor: CupertinoColors.white,
            textTheme: const CupertinoTextThemeData(
              primaryColor: CupertinoColors.black,
              textStyle: IosType.body,
              actionTextStyle: IosType.body,
              navTitleTextStyle: IosType.headline,
              navLargeTitleTextStyle: IosType.largeTitle,
            ),
          ),
          home: store.onboarded
              ? AppShell(store: store)
              : OnboardingScreen(store: store),
        );
      },
    );
  }
}

class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.store});
  final AppStore store;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _index = 0;
  StreamSubscription<PushEvent>? _pushSub;
  final AiReportStore _reportStore = AiReportStore();
  final OtaManager _otaManager = OtaManager();
  final WatchfaceManager _watchfaceManager = WatchfaceManager();

  @override
  void initState() {
    super.initState();
    _reportStore.init();
    PushApi.start();
    _pushSub = PushApi.events.listen((event) {
      widget.store.showMessage('Notification event received (band haptics pending)');
    });
  }

  @override
  void dispose() {
    _pushSub?.cancel();
    PushApi.stop();
    super.dispose();
  }

  void _openMetric(String metric) {
    Navigator.of(context).push(
      CupertinoPageRoute<void>(
        builder: (_) => DetailScreen(metric: metric, store: widget.store),
      ),
    );
  }

  void _openFeature(String key) {
    Widget screen;
    switch (key) {
      case 'sleep':
        screen = SleepDetailScreen(store: widget.store);
      case 'sport':
        screen = SportScreen(store: widget.store);
      case 'rings':
        screen = ActivityRingsScreen(store: widget.store);
      case 'alarms':
        screen = AlarmsScreen(store: widget.store);
      case 'vitals':
        screen = VitalsDetailScreen(store: widget.store);
      case 'find':
        screen = FindBandScreen(store: widget.store);
      case 'data':
        screen = DataScreen(store: widget.store);
      case 'device':
        screen = DeviceSettingsScreen(store: widget.store);
      case 'ai':
        screen = AiInsightsScreen(
            store: widget.store,
            service: GeminiHealthAiService());
      case 'permissions':
        screen = OnboardingPermissionsScreen(
            store: widget.store,
            onContinue: () => Navigator.pop(context));
      case 'datamgmt':
        screen = DataManagementScreen(
            vitals: widget.store.vitals, reportStore: _reportStore);
      case 'devicectl':
        screen = DeviceControlScreen(
            store: widget.store,
            otaManager: _otaManager,
            watchfaceManager: _watchfaceManager,
            onCommand: (frame, label) {
              widget.store.sendRaw(frame);
              widget.store.showMessage('Sent: $label');
            });
      default:
        return;
    }
    Navigator.of(context).push(
      CupertinoPageRoute<void>(builder: (_) => screen),
    );
  }

  void _openFocus() {
    showCupertinoModalPopup<void>(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: const Text('Focus'),
        content: Text(
          'A 25-minute focus session gently silences nudges and lets the band '
          'buzz only for what matters.',
          style: IosType.subhead,
        ),
        actions: <Widget>[
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () {
              Navigator.pop(context);
              widget.store.showMessage('Focus session started');
            },
            child: const Text('Start'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).padding.bottom;

    return CupertinoPageScaffold(
      backgroundColor: IosColor.background(context),
      child: Stack(
        children: <Widget>[
          Positioned.fill(
            child: IndexedStack(
              index: _index,
              children: <Widget>[
                TodayScreen(
                  store: widget.store,
                  onInsights: () => setState(() => _index = 1),
                  onReminders: () => setState(() => _index = 4),
                  onFocus: _openFocus,
                  onWorkout: () => setState(() => _index = 2),
                  onMetric: _openMetric,
                ),
                InsightsScreen(store: widget.store),
                TrackScreen(
                    store: widget.store, onFeature: _openFeature),
                BandScreen(store: widget.store),
                SettingsScreen(
                    store: widget.store, onFeature: _openFeature),
              ],
            ),
          ),
          FloatingTabBar(
            index: _index,
            bottomInset: bottom,
            onChanged: (i) => setState(() => _index = i),
          ),
          if (widget.store.toast != null)
            ToastPill(message: widget.store.toast!),
        ],
      ),
    );
  }
}
