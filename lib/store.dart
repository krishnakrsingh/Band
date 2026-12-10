import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'ble.dart';
import 'call_control.dart';
import 'models.dart';
import 'persistence.dart';
import 'protocol.dart';
import 'band_actions.dart';
import 'band_taps.dart';

/// Max retained live (cmd-105) heart-rate samples kept in memory. Real samples
/// are never fabricated; only the oldest are dropped when this bound is hit.
const int kMaxLiveHrSamples = 1440;

/// All app state in one place. Real transport readings are the only data shown;
/// no demo ticker or fabricated readings are generated.
class AppStore extends ChangeNotifier {
  AppStore(
      {BandSource? source,
      AppPersistence? persistence,
      CallControlApi? callControl,
      Duration? tapWindow}) {
    _source = source;
    _persistence = persistence;
    _callControl = callControl ?? MethodChannelCallControl();
    final int? windowOverride = tapWindow?.inMilliseconds;
    _tapWindowMs =
        windowOverride ?? (persistence?.tapWindowMs ?? 1500).clamp(400, 2000);
    _tapCounter = _newTapCounter();
    if (persistence != null) {
      _stepGoal = persistence.stepGoal;
      _sleepGoalMinutes = persistence.sleepGoalMinutes.clamp(60, 1440);
      _haptics = persistence.haptics;
      _autoSync = persistence.autoSync;
      _syncIntervalMinutes = persistence.syncIntervalMinutes;
      _hrAlerts = persistence.hrAlerts;
      _hrLow = persistence.hrLow.clamp(30, 219);
      _hrHigh = persistence.hrHigh.clamp(_hrLow + 1, 220);
      _reminders = persistence.reminders;
      _sedentaryReminder = persistence.sedentaryReminder;
      _drinkReminder = persistence.drinkReminder;
      _sitIntervalMinutes = persistence.sitIntervalMinutes.clamp(15, 180);
      _quietHours = persistence.quietHours;
      _hrIntervalMin = persistence.hrIntervalMin.clamp(1, 60);
      _batterySaver = persistence.batterySaver;
      // TouchApp.touchEventReport lives in device_features.dart, which imports
      // this file — the default is inlined here to keep the dependency acyclic.
      _touchAppType = persistence.touchAppType.clamp(0, 10);
      _onboarded = persistence.onboarded;
      _aiOptedIn = persistence.aiOptedIn;
      final savedTaps = persistence.loadTapActions();
      for (final TapBurst burst in TapBurst.values) {
        final String? raw = savedTaps[burst.name];
        if (raw != null) _tapActions[burst] = TapAction.decode(raw);
      }
      final cached = persistence.loadHealthData();
      if (cached != null) {
        _vitals = Vitals(
          heartRate: cached.heartRate,
          steps: cached.steps,
          battery: cached.battery,
          charging: cached.charging,
          lastSyncAt: cached.lastSyncAt,
          hrHistory: cached.hrHistory,
          hrSamples: List<TimedReading>.from(cached.hrSamples),
          stepSamples: List<TimedSteps>.from(cached.stepSamples),
          days: cached.days
              .map((d) => DayRecord(
                    date: d.date,
                    steps: d.steps,
                    activeMinutes: d.activeMinutes,
                    distanceKm: d.distanceKm,
                    calories: d.calories,
                  ))
              .toList(),
          sleep: cached.sleep
              .map((s) => SleepSession(
                    start: s.start,
                    end: s.end,
                    totalMinutes: s.totalMinutes,
                    deepMinutes: s.deepMinutes,
                    remMinutes: s.remMinutes,
                    stages: s.stages
                        .map((x) => SleepStageSlice(
                              stage: x.stage,
                              startMinute: x.startMinute,
                              minutes: x.minutes,
                            ))
                        .toList(),
                  ))
              .toList(),
          spo2: cached.spo2,
          restingHr: cached.restingHr,
          hrvSamples: cached.hrvSamples,
          stressSamples: cached.stressSamples,
          spo2Series: cached.spo2Series,
          spo2MinSeries: cached.spo2MinSeries,
          spo2HourKeys: cached.spo2HourKeys,
          spo2SeriesWithGaps: cached.spo2SeriesWithGaps,
          spo2MinSeriesWithGaps: cached.spo2MinSeriesWithGaps,
          stressSlots: cached.stressSlots,
          hrvSlots: cached.hrvSlots,
          dayHr: <DateTime, List<int>>{
            for (final entry in cached.dayHr.entries)
              if (DateTime.tryParse(entry.key) case final parsed?)
                parsed: List<int>.from(entry.value),
          },
          workouts: List<SportSession>.from(cached.workouts),
          naps: List<NapSession>.from(cached.naps),
          stress: cached.stress,
          hrvSpot: cached.hrvSpot,
          bpSystolic: cached.bpSystolic,
          bpDiastolic: cached.bpDiastolic,
          bpHeartRate: cached.bpHeartRate,
        );
      }
    }
    _statusSub = source?.status.listen(_onStatus);
    _readingSub = source?.readings.listen(_onReading);

    // Auto-reconnect from the persisted binding. Only a real transport is
    // started here.
    final savedName = persistence?.deviceName ?? '';
    if (savedName.isNotEmpty) _vitals.deviceName = savedName;
    // Apply persisted band-side HR sampling interval to a real transport.
    final s = _source;
    if (s is BleBandSource) s.hrIntervalMin = _hrIntervalMin;
    final bound = persistence?.selectedDeviceId ?? '';
    if (_source != null && bound.isNotEmpty) {
      _boundDeviceId = bound;
      _source!.preferredDeviceId = bound;
      Future<void>.microtask(() {
        if (!_disposed && !_connected && !_connecting) unawaited(connect());
      });
    }
    _restartSyncTimer();
    final retention = persistence?.retentionDays ?? 0;
    if (retention > 0) unawaited(pruneHealthData(retention));
  }

  /// Periodic health pull while connected. Only ever calls [sync]; the interval
  /// is a user setting and 0 disables it entirely.
  void _restartSyncTimer() {
    _syncTimer?.cancel();
    _syncTimer = null;
    if (_syncIntervalMinutes <= 0) return;
    _syncTimer = Timer.periodic(
      Duration(minutes: _syncIntervalMinutes),
      (_) {
        if (_autoSync && _connected && !_syncing) unawaited(sync());
      },
    );
  }

  BandSource? _source;
  AppPersistence? _persistence;
  late final CallControlApi _callControl;

  /// Band-button call control (answer/reject incoming calls from the band).
  CallControlApi get callControl => _callControl;
  StreamSubscription<BandStatus>? _statusSub;
  StreamSubscription<BandReading>? _readingSub;
  Timer? _persistTimer;
  Timer? _syncTimer;
  int _syncIntervalMinutes = 15;
  int _hrIntervalMin = 10;

  /// Interval (minutes) the band reported in its last HR-history header.
  int? _bandHrIntervalMin;

  Vitals _vitals = Vitals();
  int _stepGoal = 10000;
  int _sleepGoalMinutes = 480;
  bool _haptics = true;
  bool _autoSync = true;
  bool _hrAlerts = false;
  int _hrLow = 50;
  int _hrHigh = 120;
  bool _reminders = true;
  bool _sedentaryReminder = true;
  bool _drinkReminder = true;
  int _sitIntervalMinutes = 60;
  bool _quietHours = false;

  /// Saved battery-saver intent. The band gives no read-back for this opcode,
  /// so this is a local preference re-sent on connect — NOT confirmed hardware
  /// state. Payload layout inferred (see DeviceControl.setBatterySaver).
  bool _batterySaver = false;

  /// Saved firmware gesture (`TouchApp` appType 0..10). Same honesty: saved
  /// intent re-sent on connect; write payload byte order inferred; no read-back.
  int _touchAppType = 9;
  bool _onboarded = false;
  bool _aiOptedIn = false;
  bool _connected = false;
  bool _connecting = false;
  bool _syncing = false;
  LiveHrPhase _liveHrPhase = LiveHrPhase.idle;
  String? _toast;
  String? _lastError;
  DateTime? _lastErrorAt;
  DeviceCapabilities? _capabilities;
  String? _boundDeviceId;
  bool _deviceConfigSynced = false;

  /// Band button burst → phone action. Single tap defaults to the band's own
  /// gesture behaviour, so the verified on-air camera flow needs no setup.
  final Map<TapBurst, TapAction> _tapActions = _defaultTapActions();
  late TapCounter _tapCounter;

  /// Max gap between two presses of one burst, persisted. 1.5 s by default,
  /// from on-air frames: the band reported presses 662-1331 ms apart, and
  /// anything faster than roughly 0.6 s is swallowed by the firmware, so a
  /// shorter window only splits the double taps this hardware can actually
  /// send.
  int _tapWindowMs = 1500;
  int _pendingTapCount = 0;
  int _lastTapGapMs = 0;
  final List<int> _pendingGapsMs = <int>[];
  int? _lastTouchGesture;
  TapBurst? _lastBurst;
  List<int> _lastBurstGapsMs = const <int>[];
  TapAction? _lastBurstAction;
  DateTime? _lastBurstAt;

  /// Launchable apps, loaded lazily the first time the action picker opens.
  List<LaunchableApp> _actionApps = const <LaunchableApp>[];
  bool _actionAppsLoading = false;

  static Map<TapBurst, TapAction> _defaultTapActions() => <TapBurst, TapAction>{
        TapBurst.single: TapAction.followBand,
        TapBurst.double: TapAction.nothing,
        TapBurst.triple: TapAction.nothing,
      };
  HrAlertEvent? _activeHrAlert;
  DateTime? _lastHrAlertAt;
  final StreamController<HrAlertEvent> _hrAlertController =
      StreamController<HrAlertEvent>.broadcast();

  Vitals get vitals => _vitals;
  int get stepGoal => _stepGoal;

  /// App-side sleep goal in MINUTES. Honest local preference; NOT synced to
  /// the band (no recovered `TargetSettingReq` for sleep). Nothing invented.
  int get sleepGoalMinutes => _sleepGoalMinutes;
  bool get haptics => _haptics;
  bool get autoSync => _autoSync;
  bool get hrAlerts => _hrAlerts;
  bool get reminders => _reminders;
  bool get sedentaryReminder => _sedentaryReminder;
  bool get drinkReminder => _drinkReminder;
  int get sitIntervalMinutes => _sitIntervalMinutes;
  bool get quietHours => _quietHours;

  bool get batterySaver => _batterySaver;

  int get touchAppType => _touchAppType;
  bool get onboarded => _onboarded;

  /// Single persisted Gemini consent flag. `false` means no data may leave the
  /// device from any AI path. Survives restart and is shared by all screens.
  bool get aiOptedIn => _aiOptedIn;

  bool get connected => _connected;
  bool get connecting => _connecting;
  bool get syncing => _syncing;
  String? get toast => _toast;

  /// Optical live-HR lock state reported by the band. `idle` means no live HR
  /// session is running; no bpm is ever inferred from stored history here.
  LiveHrPhase get liveHrPhase => _liveHrPhase;

  String get liveHrStatus => switch (_liveHrPhase) {
        LiveHrPhase.searching => 'Searching for pulse',
        LiveHrPhase.locked => 'Live HR locked',
        LiveHrPhase.idle => 'Live HR not running',
      };

  /// Capability bitmap reported by the band on connect. Null until negotiated.
  DeviceCapabilities? get capabilities => _capabilities;

  /// Bound remote id (MAC on Android), or null when unbound.
  String? get boundDeviceId => _boundDeviceId;

  /// Mapping for one band-button burst.
  TapAction tapAction(TapBurst burst) =>
      _tapActions[burst] ?? TapAction.nothing;

  /// Max gap (ms) between two presses of the same burst.
  int get tapWindowMs => _tapWindowMs;

  /// Presses counted in the burst that is still waiting for the window.
  int get pendingTapCount => _pendingTapCount;

  /// Gap (ms) before the most recent press; 0 for the first press of a burst.
  int get lastTapGapMs => _lastTapGapMs;

  /// Last burst the phone actually recognised, or null before the first one.
  TapBurst? get lastBurst => _lastBurst;
  List<int> get lastBurstGapsMs => _lastBurstGapsMs;
  TapAction? get lastBurstAction => _lastBurstAction;
  DateTime? get lastBurstAt => _lastBurstAt;

  TapCounter _newTapCounter() => TapCounter(
        onBurst: _onTapBurst,
        onTap: _onTapHeard,
        window: Duration(milliseconds: _tapWindowMs),
      );

  /// One press was counted: keep the live UI and the calibration log honest.
  void _onTapHeard(int count, int gapMs) {
    _pendingTapCount = count;
    _lastTapGapMs = gapMs;
    if (count == 1) {
      _pendingGapsMs.clear();
    } else {
      _pendingGapsMs.add(gapMs);
    }
    debugPrint('[TAP] press=$count gap=${gapMs}ms '
        'window=${_tapWindowMs}ms');
    if (_haptics && !_quietHours) HapticFeedback.selectionClick();
    _emit();
  }

  /// Apps available for the `openApp` action (empty until loaded).
  List<LaunchableApp> get actionApps => _actionApps;

  int get hrLow => _hrLow;
  int get hrHigh => _hrHigh;

  /// In-app HR alert stream. Native notifications are deliberately NOT part
  /// of this build (no notification plugin dependency); an alert is surfaced
  /// as [activeHrAlert] plus a toast.
  Stream<HrAlertEvent> get hrAlertEvents => _hrAlertController.stream;
  void Function(HrAlertEvent)? onHrAlert;
  HrAlertEvent? get activeHrAlert => _activeHrAlert;
  String? get hrAlertMessage => _activeHrAlert?.message;

  /// Honest capability gate for optional device features. Unknown actions and
  /// a not-yet-negotiated band return false. Core verified features
  /// (`hr`, `battery`, `steps`) are always available.
  bool supports(String action) => deviceSupportsAction(_capabilities, action);

  void _emit() {
    if (!_disposed) notifyListeners();
  }

  /// Persisted Gemini key, if the user entered one. Never printed or toasted.
  String get apiKey => _persistence?.apiKey ?? '';
  bool get hasApiKey => apiKey.isNotEmpty;

  /// Returns whether secure persistence accepted the change. On Android failure
  /// leaves at most runtime memory; it never falls back to plaintext disk.
  Future<bool> setApiKey(String value) async =>
      await _persistence?.saveApiKey(value) ?? false;

  /// App-side copy of the band alarm list (survives restarts; the band is
  /// the source of truth once written).
  List<Map<String, dynamic>> loadAlarms() =>
      _persistence?.loadAlarms() ?? const <Map<String, dynamic>>[];
  Future<void> saveAlarms(List<Map<String, dynamic>> alarms) async {
    await _persistence?.saveAlarms(alarms);
  }

  String? get lastError => _lastError;
  DateTime? get lastErrorAt => _lastErrorAt;

  /// Label of the most recent band-side DEVICE_NOTIFY alert/reminder (0x73
  /// types 49/58/50/51). Real band events only; null until one arrives.
  String? _lastBandEvent;
  String? get lastBandEvent => _lastBandEvent;

  /// Every failed operation goes through here: visible toast + durable status
  /// row. Never swallow an exception into a generic "something went wrong".
  void _fail(String message) {
    _lastError = message;
    _lastErrorAt = DateTime.now();
    _setToast(message);
  }

  void tap() {
    // Quiet hours suppress local app haptic feedback; no scheduling invented.
    if (_haptics && !_quietHours) HapticFeedback.selectionClick();
  }

  void _onStatus(BandStatus status) {
    _connecting = status.state == BandLinkState.scanning ||
        status.state == BandLinkState.connecting;
    _connected = status.state == BandLinkState.connected;
    if (!_connected) {
      _capabilities = null;
      _deviceConfigSynced = false;
    }
    _liveHrPhase = status.liveHrPhase;
    // Live-HR phase reports are informational state, not toasts. Everything
    // else is a real transport event; failures are also kept for the status row.
    if (status.detail != null &&
        (status.liveHrPhase == LiveHrPhase.idle ||
            status.state == BandLinkState.error)) {
      _setToast(status.detail);
      if (status.state == BandLinkState.error) _fail(status.detail!);
    }
    if (status.state == BandLinkState.connected) {
      _lastError = null;
      _lastErrorAt = null;
      if (!_deviceConfigSynced) {
        _deviceConfigSynced = true;
        unawaited(_reapplyDeviceConfiguration());
      }
    }
    _emit();
  }

  /// Re-apply locally persisted, band-supported configuration once per link.
  /// Idempotent: reminder state is rewritten and every alarm slot is either
  /// restored or cleared; disconnected edits are not lost.
  Future<void> _reapplyDeviceConfiguration() async {
    final s = _source;
    if (s == null) return;
    if (!_quietHours) await _sendReminderFrames();
    await onReapplySavedAlarms?.call();
    await onReapplyBandPrefs?.call();
  }

  void _onReading(BandReading reading) {
    if (reading.bandEvent != null) {
      _lastBandEvent = reading.bandEvent;
      // Quiet hours suppress the toast for band reminders too, matching the
      // setting's promise; the event itself is still recorded above.
      if (!_quietHours) _setToast(reading.bandEvent!);
    }
    // Band-button call control (cmd 0x11 / 0x73 type 6): act on the phone
    // call and report the honest result — never a silent no-op.
    if (reading.callAction != null) {
      final action = reading.callAction!;
      unawaited(actOnCallAction(_callControl, action).then((msg) {
        if (_disposed) return;
        if (!_quietHours) _setToast(msg);
        debugPrint('[CALL] $msg');
      }));
    }
    // Band-triggered phone actions (0x73 types 62/40, cmd 0x02 camera).
    if (reading.findPhone != null) {
      final on = reading.findPhone!;
      unawaited((on ? FindPhoneApi.start() : FindPhoneApi.stop()).then((_) {
        if (_disposed) return;
        if (!_quietHours) {
          _setToast(on ? 'Find phone: ringing' : 'Find phone: stopped');
        }
      }));
    }
    // The band's button press arrives as cmd 0x02 action 1 on the NUS channel.
    // On-air capture produced one such frame per press for gaps of 750 ms and
    // 988 ms; faster gaps were not captured, so if the firmware itself debounces
    // very fast taps the app cannot recover them from this channel alone. The
    // 0x73 type-40 "touch" frame is only a mirror of a press on the bulk
    // channel: it updates the gesture label and never the count, so counting
    // both would double every press and any same-channel time dedupe would
    // merge genuinely rapid taps into one.
    if (reading.touchGesture != null) {
      _lastTouchGesture = reading.touchGesture;
    }
    if (reading.cameraAction != null) {
      final int action = reading.cameraAction!;
      if (action == CameraAction.intoCameraUi) {
        _tapCounter.tap(gesture: _lastTouchGesture ?? TouchAppState.camera);
      } else {
        // 2 = shoot, 3 = finish from the band's own camera mode. The phone's
        // camera app owns its shutter now, so there is no in-app page to drive.
        debugPrint('[CAM] band camera action=$action ignored '
            '(the phone camera app owns the shutter)');
      }
    }
    if (reading.capabilities != null) _capabilities = reading.capabilities;
    if (reading.deviceId != null && reading.deviceId!.isNotEmpty) {
      _boundDeviceId = reading.deviceId;
      _source?.preferredDeviceId = _boundDeviceId;
      _persistence?.saveSelectedDeviceId(_boundDeviceId!);
    }
    if (reading.deviceName != null && reading.deviceName!.isNotEmpty) {
      _vitals.deviceName = reading.deviceName!;
      _persistence?.saveDeviceName(reading.deviceName!);
    }

    final hr = reading.heartRate;
    if (hr != null && hr > 0) {
      _vitals.heartRate = hr.toDouble();
      // Real timestamped LIVE sample; kept SEPARATE from history. Live
      // samples are NOT appended to `hrHistory`: that list is the band's
      // logged history (5-min-ish slots) and mixing live samples into it
      // made the "latest recorded" value and the graph disagree with the
      // band. No fabricated spacing; no reconstruction.
      // Bound retained live samples (keep most recent) to avoid unbounded
      // memory growth in long sessions; no samples are fabricated.
      final next = <TimedReading>[
        ..._vitals.liveHr,
        TimedReading(value: hr, time: DateTime.now()),
      ];
      _vitals.liveHr = next.length > kMaxLiveHrSamples
          ? next.sublist(next.length - kMaxLiveHrSamples)
          : next;
      _checkHrAlert(hr);
    }
    if (reading.rriMs != null) _vitals.latestRriMs = reading.rriMs;
    if (reading.battery != null) _vitals.battery = reading.battery!;
    if (reading.charging != null) _vitals.charging = reading.charging!;
    if (reading.hrBatch != null) _vitals.hrHistory = reading.hrBatch!;
    // Timestamped history REPLACES prior history samples; no invented times.
    if (reading.hrSamples != null && reading.hrSamples!.isNotEmpty) {
      _vitals.hrSamples = List<TimedReading>.unmodifiable(reading.hrSamples!);
    }
    // The band told us which interval it logged with (cmd 21 header).
    if (reading.hrIntervalMin != null) {
      _bandHrIntervalMin = reading.hrIntervalMin!.clamp(1, 60);
    }
    if (reading.steps != null) _vitals.steps = reading.steps!;
    if (reading.days != null && reading.days!.isNotEmpty) {
      // A partial sync must not throw away cached older days: merge by local
      // date, newest reading wins for a date the band just resent.
      final byDate = <DateTime, DayRecord>{};
      for (final d in _vitals.days) {
        byDate[DateTime(d.date.year, d.date.month, d.date.day)] = d;
      }
      for (final d in reading.days!) {
        byDate[DateTime(d.date.year, d.date.month, d.date.day)] = d;
      }
      _vitals.days = byDate.values.toList()
        ..sort((a, b) => a.date.compareTo(b.date));
    }
    if (reading.stepSamples != null && reading.stepSamples!.isNotEmpty) {
      // Merge real 15-minute records by timestamp (resent slots replace,
      // older days kept), chronological — powers the intraday graph.
      final byTime = <int, TimedSteps>{
        for (final s in _vitals.stepSamples) s.time.millisecondsSinceEpoch: s,
      };
      for (final s in reading.stepSamples!) {
        byTime[s.time.millisecondsSinceEpoch] = TimedSteps(
          time: s.time,
          steps: s.steps,
          calories: s.calories,
          distanceMeters: s.distanceMeters,
        );
      }
      _vitals.stepSamples = byTime.values.toList()
        ..sort((a, b) => a.time.compareTo(b.time));
    }
    if (reading.sleep != null && reading.sleep!.isNotEmpty) {
      // Same for nights: replace a night the band resent, keep older nights.
      final byStart = <DateTime, SleepSession>{};
      for (final s in _vitals.sleep) {
        byStart[s.start] = s;
      }
      for (final s in reading.sleep!) {
        byStart[s.start] = s;
      }
      _vitals.sleep = byStart.values.toList()
        ..sort((a, b) => a.start.compareTo(b.start));
    }
    // cmd-13 best-effort, separate; doesn't override bc-0x27.
    if (reading.cmd13Sleep != null) {
      _vitals.cmd13Sleep = reading.cmd13Sleep!;
    }
    // Spot/max value and the hourly history are different data. Keep the
    // existing single-value path intact and never route SpO2 into hrHistory.
    if (reading.spo2 != null && reading.spo2! > 0) {
      _vitals.spo2 = reading.spo2!;
    }
    if (reading.spo2Series != null && reading.spo2Series!.isNotEmpty) {
      _vitals.spo2Series = List<int>.unmodifiable(reading.spo2Series!);
    }
    if (reading.spo2MinSeries != null && reading.spo2MinSeries!.isNotEmpty) {
      _vitals.spo2MinSeries = List<int>.unmodifiable(reading.spo2MinSeries!);
    }
    if (reading.spo2HourKeys != null && reading.spo2HourKeys!.isNotEmpty) {
      _vitals.spo2HourKeys = List<int>.unmodifiable(reading.spo2HourKeys!);
    }
    if (reading.spo2SeriesWithGaps != null &&
        reading.spo2SeriesWithGaps!.isNotEmpty) {
      _vitals.spo2SeriesWithGaps =
          List<int>.unmodifiable(reading.spo2SeriesWithGaps!);
    }
    if (reading.spo2MinSeriesWithGaps != null &&
        reading.spo2MinSeriesWithGaps!.isNotEmpty) {
      _vitals.spo2MinSeriesWithGaps =
          List<int>.unmodifiable(reading.spo2MinSeriesWithGaps!);
    }
    if (reading.hrv != null && reading.hrv!.isNotEmpty) {
      _vitals.hrvSamples = reading.hrv!;
    }
    if (reading.hrvSlots != null && reading.hrvSlots!.isNotEmpty) {
      _vitals.hrvSlots = List<int>.unmodifiable(reading.hrvSlots!);
    }
    if (reading.stressSamples != null && reading.stressSamples!.isNotEmpty) {
      _vitals.stressSamples = reading.stressSamples!;
    }
    if (reading.stressSlots != null && reading.stressSlots!.isNotEmpty) {
      _vitals.stressSlots = List<int>.unmodifiable(reading.stressSlots!);
    }
    // Past-day heart-rate history (cmd 21 day!=0), keyed by local midnight.
    final hrDay = reading.hrDay;
    if (hrDay != null && reading.hrDaySamples != null) {
      final key = h59MidnightForOffset(hrDay);
      _vitals.dayHr[key] = List<int>.unmodifiable(reading.hrDaySamples!);
      unawaited(persistVitals());
    }
    if (reading.stress != null && reading.stress! > 0) {
      _vitals.stress = reading.stress!;
    }
    if (reading.hrvSpot != null && reading.hrvSpot! > 0) {
      _vitals.hrvSpot = reading.hrvSpot!;
    }
    if (reading.bpSystolic != null && reading.bpSystolic! > 0) {
      _vitals.bpSystolic = reading.bpSystolic!;
    }
    if (reading.bpDiastolic != null && reading.bpDiastolic! > 0) {
      _vitals.bpDiastolic = reading.bpDiastolic!;
    }
    if (reading.bpHeartRate != null && reading.bpHeartRate! > 0) {
      _vitals.bpHeartRate = reading.bpHeartRate!;
    }
    // Band-recorded workouts (sport-plus). Real band data only; persisted.
    if (reading.workouts != null) {
      _vitals.workouts = List<SportSession>.unmodifiable(reading.workouts!);
      unawaited(persistVitals());
    }
    // Band-recorded naps (bc 0x3E). Real band data only; persisted.
    if (reading.naps != null && reading.naps!.isNotEmpty) {
      _vitals.naps = List<NapSession>.unmodifiable(reading.naps!);
      unawaited(persistVitals());
    }
    // History arriving on connect must survive a restart; batch the disk
    // write so a burst of 24 history frames doesn't rewrite prefs 24 times.
    if (reading.steps != null ||
        reading.hrBatch != null ||
        reading.hrSamples != null ||
        reading.stressSamples != null ||
        reading.hrv != null ||
        reading.sleep != null ||
        reading.spo2Series != null) {
      // The band just sent real history: the cached data is fresh now. The
      // connect-time history pull does not go through `sync()`, so without
      // this the UI kept showing the old "last sync" time for fresh data.
      _vitals.lastSyncAt = DateTime.now();
      _persistTimer?.cancel();
      _persistTimer = Timer(const Duration(milliseconds: 800), () {
        if (!_disposed) unawaited(persistVitals());
      });
    }
    _emit();
  }

  void _checkHrAlert(int hr) {
    if (!_hrAlerts) {
      _activeHrAlert = null;
      return;
    }
    final level = hr < _hrLow
        ? HrAlertLevel.low
        : hr > _hrHigh
            ? HrAlertLevel.high
            : HrAlertLevel.none;
    if (level == HrAlertLevel.none) {
      _activeHrAlert = null;
      return;
    }
    final now = DateTime.now();
    final threshold = level == HrAlertLevel.low ? _hrLow : _hrHigh;
    final previous = _activeHrAlert;
    final changed =
        previous?.level != level || previous?.threshold != threshold;
    final cooled = _lastHrAlertAt == null ||
        now.difference(_lastHrAlertAt!).inSeconds >= 60;
    if (!changed && !cooled) return;
    final event = HrAlertEvent(
      level: level,
      bpm: hr,
      time: now,
      threshold: threshold,
    );
    _activeHrAlert = event;
    _lastHrAlertAt = now;
    _setToast(event.message);
    if (!_disposed && !_hrAlertController.isClosed) {
      _hrAlertController.add(event);
    }
    onHrAlert?.call(event);
  }

  Future<void> connect() async {
    if (_connected || _connecting) return;
    tap();
    _connecting = true;
    _emit();
    if (_source != null) {
      try {
        await _source!.connect();
      } catch (e) {
        if (_disposed) return;
        _connecting = false;
        _fail('Connect failed: $e');
        _emit();
      }
      return;
    }
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    if (_disposed || !_connecting) return;
    _connecting = false;
    _connected = true;
    _setToast('Band connected');
    _emit();
  }

  Future<void> disconnect() async {
    tap();
    if (_source != null) {
      await _source!.disconnect();
      return;
    }
    _connected = false;
    _setToast('Band disconnected');
    _emit();
  }

  /// Single connect/disconnect implementation for Connect toggles.
  Future<void> toggleConnection() async {
    if (_connected) return disconnect();
    return connect();
  }

  Future<void> sync() async {
    if (_syncing) return;
    tap();
    _syncing = true;
    _setToast(null);
    _emit();
    if (_source != null) {
      final gen = _wipeGeneration;
      try {
        await _source!.sync();
        if (_disposed || _wipeGeneration != gen) return;
        // Sport-plus workout history rides the bc/SPP channel after the NUS
        // history pull. Failure/empty is honest: nothing is fabricated.
        try {
          await _source!.syncSportPlus();
        } catch (e) {
          debugPrint('sport-plus sync failed: $e');
        }
        if (_disposed || _wipeGeneration != gen) return;
        final hadData = _source!.lastSyncHadData;
        final detail = _source!.lastSyncDetail;
        if (hadData) {
          // Only real history makes the cache fresh. A sync that received
          // nothing must not move the timestamp or claim success.
          _vitals.lastSyncAt = DateTime.now();
          await persistVitals();
          _setToast(detail ?? 'Sync finished');
        } else {
          _setToast(detail == null
              ? 'Sync finished — the band sent no history'
              : 'Sync finished — the band sent no new history ($detail)');
        }
      } catch (e) {
        if (!_disposed) _fail('Sync failed: $e');
      } finally {
        _syncing = false;
        _emit();
      }
      return;
    }
    _syncing = false;
    _setToast('No band connected — nothing to sync');
    _emit();
  }

  void setStepGoal(int value) {
    _stepGoal = value.clamp(1000, 30000);
    _persistence?.saveStepGoal(_stepGoal);
    _emit();
  }

  /// App-side sleep goal minutes clamp 60..1440; persisted; NOT band-synced.
  void setSleepGoalMinutes(int value) {
    _sleepGoalMinutes = value.clamp(60, 1440);
    _persistence?.saveSleepGoalMinutes(_sleepGoalMinutes);
    _emit();
  }

  void setHaptics(bool v) {
    _haptics = v;
    _persistence?.saveHaptics(v);
    _emit();
  }

  void setAutoSync(bool v) {
    _autoSync = v;
    _persistence?.saveAutoSync(v);
    _restartSyncTimer();
    _emit();
  }

  /// Applies the retention policy to the persisted cache and refreshes the
  /// in-memory day/sleep lists so the UI changes immediately.
  Future<int> pruneHealthData(int retentionDays) async {
    if (retentionDays <= 0) return 0;
    final removed = await _persistence?.pruneHealthData(retentionDays) ?? 0;
    if (_disposed) return removed;
    final now = DateTime.now();
    final cutoff = DateTime(now.year, now.month, now.day)
        .subtract(Duration(days: retentionDays));
    final cutoffSec = cutoff.millisecondsSinceEpoch ~/ 1000;
    final inMemRemoved = _vitals.days
            .where((d) => d.date.isBefore(cutoff))
            .length +
        _vitals.sleep.where((s) => s.end.isBefore(cutoff)).length +
        _vitals.hrSamples.where((s) => s.time.isBefore(cutoff)).length +
        _vitals.naps.where((n) => n.end.isBefore(cutoff)).length +
        _vitals.workouts
            .where((w) => w.startTimeUnix > 0 && w.startTimeUnix < cutoffSec)
            .length +
        _vitals.dayHr.keys.where((k) => k.isBefore(cutoff)).length;
    if (removed > 0 || inMemRemoved > 0) {
      _vitals.days =
          _vitals.days.where((d) => !d.date.isBefore(cutoff)).toList();
      _vitals.sleep =
          _vitals.sleep.where((s) => !s.end.isBefore(cutoff)).toList();
      _vitals.hrSamples =
          _vitals.hrSamples.where((s) => !s.time.isBefore(cutoff)).toList();
      _vitals.naps =
          _vitals.naps.where((n) => !n.end.isBefore(cutoff)).toList();
      _vitals.workouts = _vitals.workouts
          .where((w) => w.startTimeUnix <= 0 || w.startTimeUnix >= cutoffSec)
          .toList();
      _vitals.dayHr.removeWhere((k, _) => k.isBefore(cutoff));
      _emit();
    }
    return removed > 0 ? removed : inMemRemoved;
  }

  int get retentionDays => _persistence?.retentionDays ?? 0;
  void setRetentionDays(int days) {
    _persistence?.saveRetentionDays(days);
    _emit();
  }

  int get syncIntervalMinutes => _syncIntervalMinutes;

  /// Band-side heart-rate sampling interval, in MINUTES (cmd 0x16/22).
  int get hrIntervalMin => _hrIntervalMin;

  /// The interval the BAND reported in its last HR-history header (cmd 21),
  /// i.e. the band's own read-back of the sampling interval it actually used.
  /// Null until the band sends a history header. This is what the app uses to
  /// place history samples on the time axis.
  int? get bandHrIntervalMin => _bandHrIntervalMin;

  /// The SDK candidate intervals (minutes) offered in the UI. The band
  /// measures on its own schedule at this cadence and stores samples; the
  /// app reads them at sync instead of polling. Default 10 (vendor example).
  static const List<int> hrIntervalPresets = <int>[5, 10, 15, 30, 60];

  /// Clamp 1..60, persist, apply to a real BLE transport, and send the band
  /// its new logging interval (verified cmd 0x16/22 `[2,1,N]` — the same
  /// bytes as `DeviceControl.setHrInterval` / protocol `setHrLogging`).
  /// Honest: this reports the write was taken, not on-wrist effect; the
  /// band's next history sync read-back (`bandHrIntervalMin`) confirms it.
  /// Re-applied on every connect via the transport's logging apply.
  void setHrIntervalMin(int minutes) {
    _hrIntervalMin = minutes.clamp(1, 60);
    _persistence?.saveHrIntervalMin(_hrIntervalMin);
    final s = _source;
    if (s is BleBandSource) s.hrIntervalMin = _hrIntervalMin;
    unawaited(s?.sendRaw(
        OpenH59Protocol().setHrLogging(true, intervalMin: _hrIntervalMin)));
    _emit();
  }

  /// Start realtime HR streaming (cmd 105) — only meaningful while the user
  /// is viewing heart rate. No-op without a connected transport; the
  /// transport bounds the session and auto-stops it.
  Future<void> startLiveHr() async {
    if (!_connected) return;
    await _source?.startLiveHr();
  }

  /// Stop realtime HR streaming. Never disables the band's own interval
  /// logging — background samples keep accumulating for the next sync.
  Future<void> stopLiveHr() async {
    await _source?.stopHr();
  }

  void setSyncIntervalMinutes(int minutes) {
    _syncIntervalMinutes = minutes.clamp(0, 720);
    _persistence?.saveSyncIntervalMinutes(_syncIntervalMinutes);
    _restartSyncTimer();
    _emit();
  }

  void setHrAlerts(bool v) {
    _hrAlerts = v;
    if (!v) _activeHrAlert = null;
    _persistence?.saveHrAlerts(v);
    _writeHrThresholds();
    _emit();
  }

  void setHrLow(int v, {bool push = true}) {
    _hrLow = v.clamp(30, _hrHigh - 1);
    _persistence?.saveHrLow(_hrLow);
    if (push) _writeHrThresholds();
    _emit();
  }

  void setHrHigh(int v, {bool push = true}) {
    _hrHigh = v.clamp(_hrLow + 1, 220);
    _persistence?.saveHrHigh(_hrHigh);
    if (push) _writeHrThresholds();
    _emit();
  }

  void pushHrThresholds() => _writeHrThresholds();

  /// Push the user's alert thresholds **and** enabled state to the band. Same
  /// inferred cmd 0x16 payload the Device-control toggle uses, so the two
  /// screens can no longer disagree.
  void _writeHrThresholds() {
    unawaited(_source?.sendRaw(buildHrAlertPacket(
      lowBpm: _hrLow,
      highBpm: _hrHigh,
      intervalMinutes: _hrIntervalMin,
      enabled: _hrAlerts,
    )));
  }

  /// Real effect, not theater. `reminders` toggles app-level nudges AND sends
  /// band-side sedentary + drink reminders (cmd 0x25 / 0x27). NOTE: band
  /// payloads are `ProtocolConfidence.inferred` + hardware-UNVERIFIED; this
  /// reports GATT-write acceptance, NOT confirmed on-wrist nudges. No native
  /// notification scheduling exists in this build; nothing fabricated. Quiet
  /// hours suppress local app haptics + reminder sending (see [_quietHours]).
  void setReminders(bool v) {
    _reminders = v;
    _persistence?.saveReminders(v);
    if (!_quietHours) unawaited(_sendReminderFrames());
    _emit();
  }

  void setSedentaryReminder(bool v) {
    _sedentaryReminder = v;
    _persistence?.saveSedentaryReminder(v);
    if (!_quietHours) unawaited(_sendSedentaryReminder());
    _emit();
  }

  void setDrinkReminder(bool v) {
    _drinkReminder = v;
    _persistence?.saveDrinkReminder(v);
    if (!_quietHours) unawaited(_sendDrinkReminder());
    _emit();
  }

  void setSitIntervalMinutes(int minutes) {
    _sitIntervalMinutes = minutes.clamp(15, 180);
    _persistence?.saveSitIntervalMinutes(_sitIntervalMinutes);
    if (!_quietHours && _reminders && _sedentaryReminder) {
      unawaited(_sendSedentaryReminder());
    }
    _emit();
  }

  /// Suppress local app haptic feedback + reminder sending. No time-window
  /// scheduling is invented; honest minimal real effect.
  void setQuietHours(bool v) {
    _quietHours = v;
    _persistence?.saveQuietHours(v);
    _emit();
  }

  /// Persist the battery-saver intent. No band read-back exists for this
  /// opcode, so the persisted value is saved intent (re-sent on connect via
  /// [onReapplyBandPrefs]), never displayed as confirmed hardware state.
  void setBatterySaver(bool v) {
    _batterySaver = v;
    _persistence?.saveBatterySaver(v);
    _emit();
  }

  /// Persist the firmware gesture (appType). Same honesty as [setBatterySaver].
  void setTouchAppType(int appType) {
    _touchAppType = appType.clamp(0, 10);
    _persistence?.saveTouchAppType(_touchAppType);
    _emit();
  }

  Future<bool> _sendSedentaryReminder() {
    final s = _source;
    if (s == null) return Future<bool>.value(false);
    return s.sendRaw(buildSedentaryReminderPacket(
      enabled: _reminders && _sedentaryReminder,
      intervalMinutes: _sitIntervalMinutes,
    ));
  }

  Future<bool> _sendDrinkReminder() {
    final s = _source;
    if (s == null) return Future<bool>.value(false);
    return s.sendRaw(buildDrinkReminderPacket(
      enabled: _reminders && _drinkReminder,
    ));
  }

  Future<void> _sendReminderFrames() async {
    // Inferred 0x25/0x27 payloads (see docs/RE_*); hardware-unverified and
    // honest send-only. Builders live in protocol.dart so the Device-control
    // screen and this store path can never drift apart.
    await _sendSedentaryReminder();
    await _sendDrinkReminder();
  }

  void finishOnboarding() {
    tap();
    _onboarded = true;
    _persistence?.saveOnboarded(true);
    _emit();
  }

  /// Invoked when the user revokes AI consent, so the owner can clear saved
  /// health-derived reports. Kept as a callback to avoid a store → UI/AI
  /// dependency; wired in `main.dart` to `AiReportStore.clear()`.
  void Function()? onAiConsentRevoked;

  /// Invoked after [wipeAllData] so the owner can clear secrets that live
  /// outside persistence (the in-memory Gemini API key).
  void Function()? onDataWiped;

  /// Reapply saved alarms on a fresh link. Wired by the app layer, which owns
  /// the verified `DeviceControl` frame builders; null in minimal embeddings.
  Future<void> Function()? onReapplySavedAlarms;

  /// Reapply saved band preferences (battery saver, firmware gesture) on a
  /// fresh link. Wired by the app layer for the same reason as
  /// [onReapplySavedAlarms] (store cannot import the UI-layer frame builders).
  /// These are saved intents, not read-back-confirmed hardware state.
  Future<void> Function()? onReapplyBandPrefs;

  /// Persist the single AI opt-in flag. All AI screens read [aiOptedIn]
  /// instead of keeping their own in-memory copy. Revoking consent also asks
  /// the owner to delete cached AI reports.
  void setAiOptedIn(bool value) {
    final revoked = !value && _aiOptedIn;
    _aiOptedIn = value;
    _persistence?.saveAiOptedIn(value);
    if (revoked) onAiConsentRevoked?.call();
    _emit();
  }

  void restartOnboarding() {
    _onboarded = false;
    _persistence?.saveOnboarded(false);
    _emit();
  }

  /// Returns true only when the GATT stack accepted the write. That is not a
  /// band-side acknowledgement; toasts must say "sent", never "done".
  Future<bool> sendRaw(List<int> bytes) async {
    final source = _source;
    if (source == null) {
      _fail('No band connected — command not sent');
      return false;
    }
    final ok = await source.sendRaw(bytes);
    if (!ok) {
      // A failed local write is NOT a band rejection: this firmware never acks
      // these opcodes, so the only true statement is that nothing was sent.
      _fail('Command was not sent — the phone rejected the Bluetooth write '
          '(the band does not acknowledge these opcodes)');
    }
    _emit();
    return ok;
  }

  Map<String, String> get _appLabels => <String, String>{
        for (final LaunchableApp app in _actionApps) app.package: app.label,
      };

  /// A burst window closed: run the mapped phone action.
  void _onTapBurst(TapBurst burst, int? gesture) {
    final TapAction action = tapAction(burst);
    final List<int> gaps = List<int>.unmodifiable(_pendingGapsMs);
    _lastBurst = burst;
    _lastBurstGapsMs = gaps;
    _lastBurstAction = action;
    _lastBurstAt = DateTime.now();
    _pendingTapCount = 0;
    _pendingGapsMs.clear();
    debugPrint('[TAP] burst=${burst.name} presses=${gaps.length + 1} '
        'gaps=${gaps.join(',')}ms action=${action.encode()}');
    _emit();
    unawaited(_runTapAction(action, burst, gesture));
  }

  Future<void> _runTapAction(
      TapAction action, TapBurst burst, int? gesture) async {
    switch (action.kind) {
      case TapActionKind.followBand:
        await _handleTouchGesture(gesture ?? TouchAppState.camera, burst);
        return;
      case TapActionKind.nothing:
        if (_quietHours) return;
        _setToast('${burst.label} → nothing mapped');
        _emit();
        return;
      case TapActionKind.camera:
        await _openCamera(burst);
        return;
      case TapActionKind.manualHeartRate:
        await _measureFromBand(burst);
        return;
      case TapActionKind.flashlight:
        final bool? on = await ActionButtonApi.toggleFlashlight();
        if (_quietHours) return;
        _setToast(on == null
            ? '${burst.label} → flashlight unavailable on this phone'
            : '${burst.label} → flashlight ${on ? 'on' : 'off'}');
        _emit();
        return;
      case TapActionKind.mediaPlayPause:
        final bool ok = await ActionButtonApi.mediaPlayPause();
        if (_quietHours) return;
        _setToast(ok
            ? '${burst.label} → play/pause sent'
            : '${burst.label} → media control unavailable');
        _emit();
        return;
      case TapActionKind.openApp:
        final bool ok = await ActionButtonApi.openApp(action.argument);
        if (_quietHours) return;
        _setToast(ok
            ? '${burst.label} → opening ${action.label(_appLabels)}'
            : '${burst.label} → ${action.label(_appLabels)} is not installed');
        _emit();
        return;
      case TapActionKind.quickCall:
        final String result = await ActionButtonApi.quickCall(action.argument);
        if (_quietHours) return;
        _setToast(switch (result) {
          'called' => '${burst.label} → calling ${action.argument}',
          'dialer' => '${burst.label} → dialer opened for ${action.argument}',
          'no-number' => '${burst.label} → no number saved for this action',
          _ => '${burst.label} → call failed',
        });
        _emit();
        return;
    }
  }

  /// Gesture app state (0x73 type 40) → phone action. Reached through the
  /// "Band default" mapping, so an explicit user mapping always wins.
  Future<void> _handleTouchGesture(int state, TapBurst burst) async {
    if (state == TouchAppState.camera) {
      await _openCamera(burst);
      return;
    }
    if (state == TouchAppState.manualHeartRate) {
      await _measureFromBand(burst);
      return;
    }
    // Call gestures already run through cmd 0x11 / the type-6 path.
    if (state == TouchAppState.answerCall) return;
    if (!_quietHours) {
      _setToast('${burst.label} → ${_touchStateLabel(state)}');
      _emit();
    }
  }

  static String _touchStateLabel(int state) => switch (state) {
        TouchAppState.close => 'touch off',
        TouchAppState.music => 'music control',
        TouchAppState.shortVideo => 'short video',
        TouchAppState.muslimPraise => 'tasbih',
        TouchAppState.ebook => 'ebook',
        TouchAppState.camera => 'camera',
        TouchAppState.answerCall => 'call',
        TouchAppState.game => 'game',
        TouchAppState.manualHeartRate => 'manual heart rate',
        TouchAppState.touchReport => 'touch',
        TouchAppState.lover => 'couple',
        _ => 'state $state',
      };

  /// Opens the phone's own camera app. The band gesture is only a launcher
  /// now: the system camera owns preview, shutter and gallery.
  Future<void> _openCamera(TapBurst burst) async {
    final bool ok = await ActionButtonApi.openCamera();
    if (!ok) _fail('${burst.label} → no camera app found on this phone');
  }

  /// Manual heart-rate action: one spot measurement, reported honestly.
  Future<void> _measureFromBand(TapBurst burst) async {
    if (!_connected) {
      if (!_quietHours) {
        _setToast('${burst.label} → connect the band to measure heart rate');
        _emit();
      }
      return;
    }
    if (!_quietHours) {
      _setToast('${burst.label} → measuring heart rate…');
      _emit();
    }
    final reading = await measure(OpenH59Rt.heartRate);
    final bpm = reading.heartRate;
    if (_quietHours) return;
    _setToast(bpm != null && bpm > 0
        ? '${burst.label} → heart rate $bpm bpm'
        : '${burst.label} → no heart rate received');
    _emit();
  }

  /// "Delete all data on this phone": wipes every persisted blob (settings,
  /// health cache, saved AI reports, schema version, legacy manualLog key)
  /// via [AppPersistence.clearAll] and resets the in-memory state to defaults.
  /// Does NOT touch the band — its own data and alarms stay on the device;
  /// clearing band-side state needs a live link and stays on the
  /// Disconnect/Unbind path. The UI states this scope honestly.
  Future<void> wipeAllData() async {
    _wipeGeneration++;
    _persistTimer?.cancel();
    _persistTimer = null;
    final p = _persistence;
    final wasAiOptedIn = _aiOptedIn;
    // A wipe must also stop the live link, otherwise GATT + live HR keep
    // running after the user asked for all local data to be deleted.
    try {
      await _source?.disconnect();
    } catch (_) {
      // The wipe still proceeds if the radio is already gone.
    }
    _connected = false;
    _connecting = false;
    await p?.clearAll();
    // Re-read defaults from the now-empty persistence (same defaults as the
    // constructor would use on a fresh install).
    _vitals = Vitals();
    _stepGoal = p?.stepGoal ?? 10000;
    _sleepGoalMinutes = (p?.sleepGoalMinutes ?? 480).clamp(60, 1440);
    _haptics = p?.haptics ?? true;
    _autoSync = p?.autoSync ?? true;
    _syncIntervalMinutes = p?.syncIntervalMinutes ?? 15;
    _hrIntervalMin = (p?.hrIntervalMin ?? 10).clamp(1, 60);
    final s = _source;
    if (s is BleBandSource) s.hrIntervalMin = _hrIntervalMin;
    _hrAlerts = p?.hrAlerts ?? false;
    _hrLow = (p?.hrLow ?? 50).clamp(30, 219);
    _hrHigh = (p?.hrHigh ?? 120).clamp(_hrLow + 1, 220);
    _reminders = p?.reminders ?? true;
    _sedentaryReminder = p?.sedentaryReminder ?? true;
    _drinkReminder = p?.drinkReminder ?? true;
    _sitIntervalMinutes = (p?.sitIntervalMinutes ?? 60).clamp(15, 180);
    _quietHours = p?.quietHours ?? false;
    _batterySaver = p?.batterySaver ?? false;
    _touchAppType = (p?.touchAppType ?? 9).clamp(0, 10);
    _deviceConfigSynced = false;
    _onboarded = p?.onboarded ?? false;
    _aiOptedIn = p?.aiOptedIn ?? false;
    _tapActions
      ..clear()
      ..addAll(_defaultTapActions());
    _actionApps = const <LaunchableApp>[];
    _tapCounter.cancel();
    _boundDeviceId = null;
    _source?.preferredDeviceId = null; // wiped binding must not auto-reconnect
    _capabilities = null;
    _lastError = null;
    _lastErrorAt = null;
    _activeHrAlert = null;
    _liveHrPhase = LiveHrPhase.idle;
    _restartSyncTimer();
    if (wasAiOptedIn) onAiConsentRevoked?.call();
    onDataWiped?.call();
    _setToast('All data on this phone deleted');
    _emit();
  }

  /// Forget the bound band: stop band-side sessions, drop the BLE link and
  /// clear the persisted remote id so the next launch does not auto-reconnect.
  Future<void> unbind() async {
    tap();
    final previous = _boundDeviceId;
    try {
      await _source?.unbind();
    } catch (_) {
      // A transport failure must not leave a stale binding behind.
    }
    await _persistence?.saveSelectedDeviceId('');
    _boundDeviceId = null;
    _capabilities = null;
    _connected = false;
    _connecting = false;
    _setToast(previous == null ? 'Band unbound' : 'Band unbound ($previous)');
    _emit();
  }

  /// On-demand past-day heart-rate history (cmd 21 `day`). `day`=1 yesterday,
  /// etc. Real BLE transport only; honest no-op otherwise. Result lands in
  /// `vitals.dayHr` keyed by that day's local midnight; nothing is fabricated.
  Future<void> requestHrDay(int day) async {
    final s = _source;
    if (s is BleBandSource) await s.requestHrDay(day);
  }

  /// `readSleepDetails` (recoverable-only). Real cmd-13 + `parseCmd13Sleep`;
  /// results in `vitals.cmd13Sleep`, separate + unverified; no recovered
  /// `ReadSleepDetailsReq`/`SleepNewProtoResp` invented; no-op without BLE.
  Future<void> readSleepDetails() async {
    final s = _source;
    if (s is BleBandSource) await s.readSleepDetails();
  }

  /// On-demand spot measurement. Returns a reading containing only values
  /// actually received from the band; an empty reading means "no data".
  Future<BandReading> measure(int rtype, {int count = 10}) async {
    tap();
    String? action;
    if (rtype == OpenH59Rt.spo2) {
      action = 'spo2';
    } else if (rtype == OpenH59Rt.bloodPressure) {
      action = 'bloodPressure';
    } else if (rtype == OpenH59Rt.stress) {
      action = 'stress';
    } else if (rtype == OpenH59Rt.hrv) {
      action = 'hrv';
    } else if (rtype == OpenH59Rt.heartRate) {
      action = 'hr';
    }
    if (action == null || !supports(action)) {
      _setToast('Measurement unavailable — band capability not confirmed');
      _emit();
      return const BandReading();
    }
    try {
      final reading =
          await _source?.measure(rtype, count: count) ?? const BandReading();
      _onReading(reading);
      final label = _measurementLabel(reading);
      _setToast(label == null
          ? 'No measurement received — showing saved data'
          : 'Measured $label');
      await persistVitals();
      _emit();
      return reading;
    } catch (_) {
      _setToast('Measurement failed');
      _emit();
      return const BandReading();
    }
  }

  String? _measurementLabel(BandReading r) {
    if (r.spo2 != null) return 'SpO₂ ${r.spo2}%';
    if (r.bpSystolic != null && r.bpDiastolic != null) {
      return 'BP ${r.bpSystolic}/${r.bpDiastolic}';
    }
    if (r.stress != null) return 'stress ${r.stress}';
    if (r.hrvSpot != null) return 'HRV ${r.hrvSpot} ms';
    if (r.heartRate != null) return 'HR ${r.heartRate} bpm';
    return null;
  }

  Future<void> persistVitals() async {
    await _persistence?.saveHealthData(HealthSnapshot(
      heartRate: _vitals.heartRate,
      steps: _vitals.steps,
      battery: _vitals.battery,
      charging: _vitals.charging,
      lastSyncAt: _vitals.lastSyncAt,
      hrHistory: _vitals.hrHistory,
      hrSamples: List<TimedReading>.from(_vitals.hrSamples),
      stepSamples: List<TimedSteps>.from(_vitals.stepSamples),
      days: _vitals.days
          .map((d) => PersistedDay(
                date: d.date,
                steps: d.steps,
                activeMinutes: d.activeMinutes,
                distanceKm: d.distanceKm,
                calories: d.calories,
              ))
          .toList(),
      sleep: _vitals.sleep
          .map((s) => PersistedSleep(
                start: s.start,
                end: s.end,
                totalMinutes: s.totalMinutes,
                deepMinutes: s.deepMinutes,
                remMinutes: s.remMinutes,
                stages: s.stages
                    .map((x) => PersistedSleepStage(
                          stage: x.stage,
                          startMinute: x.startMinute,
                          minutes: x.minutes,
                        ))
                    .toList(),
              ))
          .toList(),
      spo2: _vitals.spo2,
      restingHr: _vitals.restingHr,
      hrvSamples: _vitals.hrvSamples,
      stressSamples: _vitals.stressSamples,
      spo2Series: _vitals.spo2Series,
      spo2MinSeries: _vitals.spo2MinSeries,
      spo2HourKeys: _vitals.spo2HourKeys,
      spo2SeriesWithGaps: _vitals.spo2SeriesWithGaps,
      spo2MinSeriesWithGaps: _vitals.spo2MinSeriesWithGaps,
      stressSlots: _vitals.stressSlots,
      hrvSlots: _vitals.hrvSlots,
      dayHr: _vitals.dayHr
          .map((k, v) => MapEntry(k.toIso8601String(), List<int>.from(v))),
      workouts: List<SportSession>.from(_vitals.workouts),
      naps: List<NapSession>.from(_vitals.naps),
      stress: _vitals.stress,
      hrvSpot: _vitals.hrvSpot,
      bpSystolic: _vitals.bpSystolic,
      bpDiastolic: _vitals.bpDiastolic,
      bpHeartRate: _vitals.bpHeartRate,
    ));
  }

  /// Replaces cached vitals with a validated import. Only call from an
  /// explicit user import action; the new values are persisted immediately.
  Future<void> replaceVitals(Vitals next) async {
    _vitals = next;
    await persistVitals();
    _emit();
  }

  void clearToast() {
    if (_toast == null) return;
    _setToast(null);
    _emit();
  }

  // NOTE: no fake "addDemoWorkout" and no manual log at all — the Track page
  // shows band-derived data only (manual logging was removed).

  Timer? _toastTimer;

  /// Single funnel for every toast write, so status/alert/error messages get
  /// the same auto-clear behaviour as [showMessage] and cannot leave a stale
  /// timer that clears a newer toast.
  void _setToast(String? message) {
    _toastTimer?.cancel();
    _toast = message;
    if (message != null) {
      _toastTimer = Timer(const Duration(seconds: 4), clearToast);
    }
  }

  void showMessage(String message) {
    tap();
    _setToast(message);
    _emit();
  }

  /// Persist one burst → action mapping.
  void setTapAction(TapBurst burst, TapAction action) {
    _tapActions[burst] = action;
    _persistence?.saveTapActions(<String, String>{
      for (final MapEntry<TapBurst, TapAction> entry in _tapActions.entries)
        entry.key.name: entry.value.encode(),
    });
    _emit();
  }

  /// Change the burst window. Anything still waiting is dropped: it was
  /// measured against the old boundary, so resolving it under the new one
  /// would be a guess.
  void setTapWindowMs(int milliseconds) {
    final int next = milliseconds.clamp(400, 2000);
    if (next == _tapWindowMs) return;
    _tapWindowMs = next;
    _tapCounter.dispose();
    _tapCounter = _newTapCounter();
    _pendingTapCount = 0;
    _pendingGapsMs.clear();
    _persistence?.saveTapWindowMs(next);
    debugPrint('[TAP] window=${next}ms');
    _emit();
  }

  /// Load the launchable-app list once (or force a refresh). Never throws:
  /// an unavailable plugin yields an empty list.
  Future<void> loadActionApps({bool force = false}) async {
    if (_actionAppsLoading) return;
    if (_actionApps.isNotEmpty && !force) return;
    _actionAppsLoading = true;
    _actionApps = await ActionButtonApi.launchableApps();
    _actionAppsLoading = false;
    _emit();
  }

  /// Label for an action, using the loaded app names when available.
  String actionLabel(TapAction action) => action.label(_appLabels);

  bool _disposed = false;
  int _wipeGeneration = 0;

  @override
  void dispose() {
    _disposed = true;
    _persistTimer?.cancel();
    _syncTimer?.cancel();
    _toastTimer?.cancel();
    _tapCounter.dispose();
    _statusSub?.cancel();
    _readingSub?.cancel();
    _hrAlertController.close();
    _source?.dispose();
    super.dispose();
  }
}
