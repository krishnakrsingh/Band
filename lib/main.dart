import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';

import 'ai.dart';
import 'ble.dart';
import 'data_features.dart';
import 'device_features.dart';
import 'features.dart';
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
  // Real hardware transport. Set to true only for UI-only screenshot sessions.
  static const bool demoMode = false;
  late final AppStore store = demoMode
      ? AppStore(demo: true, persistence: widget.persistence)
      : AppStore(source: BleBandSource(), persistence: widget.persistence);
  late final AiConfig _aiConfig = AiConfig(
      apiKey: widget.persistence?.apiKey ?? '',
      enabled: widget.persistence?.aiOptedIn ?? false);

  /// The brief fixes a white canvas with black text, so the theme must stay
  /// light regardless of the OS setting or any stale stored preference.
  Brightness get _brightness => Brightness.light;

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
          theme: CupertinoThemeData(
            brightness: _brightness,
            primaryColor: CupertinoColors.black,
            primaryContrastingColor: CupertinoColors.white,
            scaffoldBackgroundColor: CupertinoColors.white,
            textTheme: CupertinoTextThemeData(
              primaryColor: CupertinoColors.black,
              // Without an explicit colour the inherited default is white,
              // which is invisible on the forced-white canvas. All rows that
              // do not set a colour (Settings titles etc.) depend on this.
              textStyle: IosType.body.copyWith(color: CupertinoColors.black),
              actionTextStyle:
                  IosType.body.copyWith(color: CupertinoColors.black),
              navTitleTextStyle: IosType.headline,
              navLargeTitleTextStyle: IosType.largeTitle,
            ),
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
  late final AiReportStore _reportStore = AiReportStore(
    storage: widget.persistence?.prefs == null
        ? null
        : SharedPreferencesAiReportStorage(widget.persistence!.prefs!),
  );
  Timer? _focusTimer;
  DateTime? _focusUntil;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _reportStore.init();
    // Revoking AI consent must delete saved health-derived reports too.
    widget.store.onAiConsentRevoked = () => unawaited(_reportStore.clear());
    // A full wipe also clears the in-memory Gemini key (persistence is gone).
    widget.store.onDataWiped = widget.aiConfig.clearApiKey;
    PushApi.start();
    _pushSub = PushApi.events.listen((event) {
      // Only a category byte is ever sent; the native side decided whether to
      // buzz (master switch, category, do-not-disturb).
      if (!widget.store.connected) return;
      unawaited(_pushBridge.handle(event));
    });
  }

  late final BandPushBridge _pushBridge = BandPushBridge(
    send: (type) => widget.store.sendRaw(DeviceControl().notifyCategory(type)),
  );

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _focusTimer?.cancel();
    _pushSub?.cancel();
    widget.store.onAiConsentRevoked = null;
    widget.store.onDataWiped = null;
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

  void _openMetric(String metric) {
    // Sleep has a richer destination than the generic bar chart: staged
    // sleep graph + category breakdown. Everything else uses DetailScreen.
    if (metric == 'Sleep') {
      Navigator.of(context).push(
        CupertinoPageRoute<void>(
          builder: (_) => SleepDetailScreen(store: widget.store),
        ),
      );
      return;
    }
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
      case 'alarms':
        screen = AlarmsScreen(store: widget.store);
      case 'vitals':
        screen = VitalsDetailScreen(store: widget.store);
      case 'find':
        screen = FindBandScreen(store: widget.store);
      case 'push':
        screen = PushRulesScreen(onMessage: widget.store.showMessage);
      case 'data':
        screen = DataScreen(
          store: widget.store,
          reportStore: _reportStore,
          onExport: (filename, content) async {
            await Clipboard.setData(ClipboardData(text: content));
            widget.store.showMessage('Copied $filename to clipboard');
          },
          onImported: (vitals) {
            widget.store.replaceVitals(vitals);
          },
          onApiKeyChanged: (value) => widget.aiConfig.apiKey = value,
        );
      case 'ai':
        screen = AiInsightsScreen(
            store: widget.store,
            service: GeminiHealthAiService(config: widget.aiConfig),
            reportStore: _reportStore);
      case 'permissions':
        screen = OnboardingPermissionsScreen(
            store: widget.store, onContinue: () => Navigator.pop(context));
      case 'devicectl':
        screen = DeviceControlScreen(
            store: widget.store,
            onCommand: (frame, label) async {
              final ok = await widget.store.sendRaw(frame);
              if (ok) widget.store.showMessage('Sent: $label');
              return ok;
            });
      default:
        return;
    }
    Navigator.of(context).push(
      CupertinoPageRoute<void>(builder: (_) => screen),
    );
  }

  int get _focusMinutesLeft {
    final until = _focusUntil;
    if (until == null) return 0;
    return until.difference(DateTime.now()).inMinutes.clamp(0, 25);
  }

  void _startFocus() {
    _focusUntil = DateTime.now().add(const Duration(minutes: 25));
    _focusTimer?.cancel();
    _focusTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      final until = _focusUntil;
      if (until == null) return;
      if (DateTime.now().isAfter(until)) {
        _focusTimer?.cancel();
        _focusTimer = null;
        _focusUntil = null;
        if (mounted) setState(() {});
        widget.store.showMessage('Focus session complete — 25 minutes elapsed');
        return;
      }
      if (mounted) setState(() {});
    });
    if (mounted) setState(() {});
    widget.store.showMessage('Focus timer started — 25 minutes');
  }

  void _openFocus() {
    final active = _focusUntil != null;
    showCupertinoModalPopup<void>(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: const Text('Focus timer'),
        content: Text(
          active
              ? 'A local 25-minute countdown is running — $_focusMinutesLeft min left. '
                  'This does not mute notifications or control the band.'
              : 'A local 25-minute countdown. It does not mute notifications '
                  'or control the band.',
          style: IosType.subhead,
        ),
        actions: <Widget>[
          if (active)
            CupertinoDialogAction(
              isDestructiveAction: true,
              onPressed: () {
                _focusTimer?.cancel();
                _focusTimer = null;
                _focusUntil = null;
                Navigator.pop(context);
                setState(() {});
                widget.store.showMessage('Focus timer stopped');
              },
              child: const Text('Stop'),
            ),
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          if (!active)
            CupertinoDialogAction(
              isDefaultAction: true,
              onPressed: () {
                Navigator.pop(context);
                _startFocus();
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
                InsightsScreen(
                    store: widget.store,
                    aiConfig: widget.aiConfig,
                    reportStore: _reportStore),
                TrackScreen(store: widget.store, onFeature: _openFeature),
                BandScreen(store: widget.store),
                SettingsScreen(store: widget.store, onFeature: _openFeature),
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
