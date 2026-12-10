import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';

import 'ai.dart';
import 'ble.dart';
import 'data_features.dart';
import 'device_features.dart';
import 'device_settings.dart';
import 'features.dart';
import 'metric_detail.dart';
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
  // Manual logging was removed with the Track-page rebuild: everything shown
  // is band-derived. clearAll() still wipes the legacy `manualLog` blob.
  runApp(H59App(persistence: persistence));
}

class H59App extends StatefulWidget {
  const H59App({super.key, this.persistence});
  final AppPersistence? persistence;

  @override
  State<H59App> createState() => _H59AppState();
}

class _H59AppState extends State<H59App> {
  // Real hardware transport; no fabricated/demo data path.
  late final AppStore store =
      AppStore(source: BleBandSource(), persistence: widget.persistence);
  late final AiConfig _aiConfig = AiConfig(
      apiKey: widget.persistence?.apiKey ?? '',
      enabled: widget.persistence?.aiOptedIn ?? false);

  @override
  void initState() {
    super.initState();
    store.addListener(_syncAiConsent);
  }

  /// Keep the shared transport config aligned with the single persisted
  /// consent flag, so enabling/disabling AI in Settings takes effect and a
  /// per-tap consent dialog can no longer leave the config out of sync.
  void _syncAiConsent() {
    final wanted = store.aiOptedIn;
    if (_aiConfig.enabled != wanted) _aiConfig.enabled = wanted;
  }

  @override
  void dispose() {
    store.removeListener(_syncAiConsent);
    store.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: store,
      builder: (context, _) {
        return CupertinoApp(
          debugShowCheckedModeBanner: false,
          theme: h59Theme(),
          builder: (context, child) => Stack(
            children: [
              if (child != null) child,
              if (store.toast != null) ToastPill(message: store.toast!),
            ],
          ),
          home: store.onboarded
              ? AppShell(
                  store: store,
                  aiConfig: _aiConfig,
                  persistence: widget.persistence)
              : OnboardingScreen(store: store),
        );
      },
    );
  }
}

class AppShell extends StatefulWidget {
  const AppShell({
    super.key,
    required this.store,
    required this.aiConfig,
    required this.persistence,
  });
  final AppStore store;
  final AiConfig aiConfig;
  final AppPersistence? persistence;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> with WidgetsBindingObserver {
  int _index = 0;
  StreamSubscription<PushEvent>? _pushSub;
  final Set<String> _activePushedRoutes = <String>{};
  late final AiReportStore _reportStore = AiReportStore(
    storage: widget.persistence?.prefs == null
        ? null
        : SharedPreferencesAiReportStorage(widget.persistence!.prefs!),
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _reportStore.init();
    // Revoking AI consent must delete saved health-derived reports too.
    widget.store.onAiConsentRevoked = () => unawaited(_reportStore.clear());
    // A full wipe also clears the in-memory Gemini key (persistence is gone).
    widget.store.onDataWiped = widget.aiConfig.clearApiKey;
    widget.store.onReapplySavedAlarms = _reapplySavedAlarms;
    widget.store.onReapplyBandPrefs = _reapplyBandPrefs;
    // Respect the user's persisted master push switch instead of overriding it
    // on every launch.
    unawaited(PushApi.status().then((s) {
      if (mounted && s.enabled) {
        return PushApi.start();
      }
      return Future<void>.value();
    }));
    _pushSub = PushApi.events.listen(
      (event) {
        // Only a category byte is ever sent; the native side decided whether to
        // buzz (master switch, category, do-not-disturb).
        if (!widget.store.connected) return;
        unawaited(_pushBridge.handle(event));
      },
      onError: (Object error, StackTrace stack) {
        debugPrint('[PUSH] event stream error: $error');
      },
    );
  }

  late final BandPushBridge _pushBridge = BandPushBridge(
    send: (type) => widget.store.sendRaw(DeviceControl().notifyCategory(type)),
  );

  /// Re-apply app-side alarms and clear stale slots on each fresh link.
  /// Reapplying the full slot table is idempotent; disconnected edits persist.
  Future<void> _reapplySavedAlarms() async {
    const int maxSlots = 5;
    final control = DeviceControl();
    final saved = widget.store.loadAlarms();
    final bySlot = <int, Map<String, dynamic>>{};
    for (final m in saved) {
      final slot = m['slot'];
      if (slot is! int || slot < 0 || slot >= maxSlots) continue;
      if (bySlot.containsKey(slot)) continue;
      bySlot[slot] = m;
    }
    for (var slot = 0; slot < maxSlots; slot++) {
      final m = bySlot[slot];
      if (m == null) {
        await widget.store.sendRaw(control.clearAlarm(slot));
        continue;
      }
      final hour = m['hour'] is int ? (m['hour'] as int).clamp(0, 23) : 0;
      final minute = m['minute'] is int ? (m['minute'] as int).clamp(0, 59) : 0;
      final repeat = m['repeat'] is int ? m['repeat'] as int : 0;
      final enabled = m['enabled'] == true;
      await widget.store.sendRaw(control.setAlarm(
        slot: slot,
        hour: hour,
        minute: minute,
        repeatMask: repeat,
        enabled: enabled,
      ));
    }
  }

  /// Re-send saved battery-saver + firmware-gesture intent on each fresh link.
  /// The band never acknowledges these opcodes, so this is saved intent being
  /// re-applied, NOT confirmed hardware state.
  Future<void> _reapplyBandPrefs() async {
    final control = DeviceControl();
    await widget.store
        .sendRaw(control.setBatterySaver(widget.store.batterySaver));
    await widget.store
        .sendRaw(control.setTouchConfig(appType: widget.store.touchAppType));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pushSub?.cancel();
    widget.store.onAiConsentRevoked = null;
    widget.store.onDataWiped = null;
    widget.store.onReapplySavedAlarms = null;
    widget.store.onReapplyBandPrefs = null;
    PushApi.stop();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    // Fresh data when the user comes back — but only when auto-sync is on;
    // in manual mode the user asked to pull only via the Sync button.
    // On pause we deliberately keep live HR streaming so HR alerts keep
    // firing in the background; the band logs history at its own interval
    // regardless of what this app is doing.
    if (widget.store.autoSync && widget.store.connected) {
      unawaited(widget.store.sync());
    }
  }

  void _pushOnce(String name, Widget Function(BuildContext) builder) {
    if (_activePushedRoutes.contains(name)) return;
    _activePushedRoutes.add(name);
    unawaited(Navigator.of(context)
        .push(CupertinoPageRoute<void>(
          settings: RouteSettings(name: name),
          builder: builder,
        ))
        .whenComplete(() => _activePushedRoutes.remove(name)));
  }

  /// Opens the ONE shared metric detail page. Sleep keeps its specialized
  /// session/stage screen instead of the generic numeric layout.
  void _openMetric(String metric) {
    final def = metricByName(metric);
    if (def != null) _openMetricId(def.id);
  }

  void _openMetricId(String id) {
    final def = metricById(id);
    if (def == null) return;
    if (def.specialized) {
      _pushOnce('sleep', (_) => SleepDetailScreen(store: widget.store));
      return;
    }
    _pushOnce(
      'metric:$id',
      (_) => MetricDetailScreen(metricId: id, store: widget.store),
    );
  }

  /// One command path for the split device destinations: writes go through the
  /// store and report GATT acceptance, never band-side execution.
  Future<bool> _sendCommand(Uint8List frame, String label) async {
    final ok = await widget.store.sendRaw(frame);
    if (ok) widget.store.showMessage('Sent: $label');
    return ok;
  }

  void _openFeature(String key) {
    Widget screen;
    switch (key) {
      case 'sleep':
        screen = SleepDetailScreen(store: widget.store);
      case 'sport':
        screen = SportScreen(store: widget.store);
      case 'alarms':
        screen = AlarmsScreen(store: widget.store);
      case 'reminders':
        screen = RemindersScreen(
            store: widget.store, onOpenAlarms: () => _openFeature('alarms'));
      case 'bandctrl':
        screen =
            BandControlsScreen(store: widget.store, onCommand: _sendCommand);
      case 'power':
        screen = PowerDiagnosticsScreen(
            store: widget.store, onCommand: _sendCommand);
      case 'alerts':
        screen = PermissionsAlertsScreen(store: widget.store);
      case 'data':
        screen = DataScreen(
          store: widget.store,
          // Single feedback path: DataScreen reports the copy in-page.
          onExport: (filename, content) async {
            await Clipboard.setData(ClipboardData(text: content));
          },
          onImported: (vitals) {
            widget.store.replaceVitals(vitals);
          },
        );
      case 'ai':
        screen = AiInsightsScreen(
            store: widget.store,
            service: GeminiHealthAiService(config: widget.aiConfig),
            reportStore: _reportStore,
            onApiKeyChanged: (value) => widget.aiConfig.apiKey = value);
      default:
        return;
    }
    _pushOnce(key, (_) => screen);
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
                  onReminders: () => _openFeature('reminders'),
                  onWorkout: () => _openFeature('sport'),
                  onMetric: _openMetric,
                  onOpenBand: () => setState(() => _index = 3),
                ),
                InsightsScreen(
                    store: widget.store,
                    aiConfig: widget.aiConfig,
                    reportStore: _reportStore,
                    onAiInsights: () => _openFeature('ai'),
                    onMetric: _openMetricId),
                TrackScreen(store: widget.store, onFeature: _openFeature),
                BandScreen(store: widget.store, onFeature: _openFeature),
                SettingsScreen(store: widget.store, onFeature: _openFeature),
              ],
            ),
          ),
          FloatingTabBar(
            index: _index,
            bottomInset: bottom,
            onChanged: (i) => setState(() => _index = i),
          ),
        ],
      ),
    );
  }
}
