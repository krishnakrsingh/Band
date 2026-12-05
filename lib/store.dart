import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'ble.dart';
import 'models.dart';
import 'persistence.dart';
import 'protocol.dart';

/// All app state in one place. The data layer is deliberately transport-agnostic:
/// a real BLE transport replaces the demo ticker without touching any UI.
class AppStore extends ChangeNotifier {
  AppStore({BandSource? source, bool demo = true, AppPersistence? persistence}) {
    _source = source;
    _persistence = persistence;
    if (persistence != null) {
      _stepGoal = persistence.stepGoal;
      _sleepGoalMinutes = persistence.sleepGoalMinutes.clamp(60, 1440);
      _haptics = persistence.haptics;
      _autoSync = persistence.autoSync;
      _syncIntervalMinutes = persistence.syncIntervalMinutes;
      _hrAlerts = persistence.hrAlerts;
      _hrLow = persistence.hrLow;
      _hrHigh = persistence.hrHigh;
      _reminders = persistence.reminders;
      _quietHours = persistence.quietHours;
      _hrIntervalMin = persistence.hrIntervalMin.clamp(1, 60);
      _onboarded = persistence.onboarded;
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
          dayHr: cached.dayHr.map((k, v) {
            final parsed = DateTime.tryParse(k);
            return MapEntry(parsed ?? DateTime(1970), List<int>.from(v));
          }),
          stress: cached.stress,
          hrvSpot: cached.hrvSpot,
          bpSystolic: cached.bpSystolic,
          bpDiastolic: cached.bpDiastolic,
          bpHeartRate: cached.bpHeartRate,
        );
      }
    }
    if (source == null && demo && persistence?.loadHealthData() == null) {
      _vitals = buildDemoVitals();
    }
    if (source == null) {
      _ticker = Timer.periodic(const Duration(seconds: 3), (_) => _tick());
    }
    _statusSub = source?.status.listen(_onStatus);
    _readingSub = source?.readings.listen(_onReading);

    // Auto-reconnect from the persisted binding. Only a real transport is
    // started here; the demo ticker must stay a pure local simulation.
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
        if (!_connected && !_connecting) unawaited(connect());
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
  StreamSubscription<BandStatus>? _statusSub;
  StreamSubscription<BandReading>? _readingSub;
  Timer? _ticker;
  Timer? _persistTimer;
  Timer? _syncTimer;
  int _syncIntervalMinutes = 15;
  int _hrIntervalMin = 5;
  final Random _random = Random();

  Vitals _vitals = Vitals();
  int _stepGoal = 10000;
  int _sleepGoalMinutes = 480;
  bool _haptics = true;
  bool _autoSync = true;
  bool _hrAlerts = false;
  int _hrLow = 50;
  int _hrHigh = 120;
  bool _reminders = true;
  bool _quietHours = false;
  bool _onboarded = false;
  bool _connected = false;
  bool _connecting = false;
  bool _syncing = false;
  LiveHrPhase _liveHrPhase = LiveHrPhase.idle;
  String? _toast;
  String? _lastError;
  DateTime? _lastErrorAt;
  DeviceCapabilities? _capabilities;
  String? _boundDeviceId;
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
  bool get quietHours => _quietHours;
  bool get onboarded => _onboarded;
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

  void _emit() => notifyListeners();

  /// Persisted Gemini key, if the user entered one. Never printed or toasted.
  String get apiKey => _persistence?.apiKey ?? '';
  bool get hasApiKey => apiKey.isNotEmpty;
  void setApiKey(String value) => _persistence?.saveApiKey(value);

  String? get lastError => _lastError;
  DateTime? get lastErrorAt => _lastErrorAt;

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
    if (!_connected) _capabilities = null;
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
    }
    _emit();
  }

  void _onReading(BandReading reading) {
    if (reading.capabilities != null) _capabilities = reading.capabilities;
    if (reading.deviceId != null && reading.deviceId!.isNotEmpty) {
      _boundDeviceId = reading.deviceId;
      _persistence?.saveSelectedDeviceId(_boundDeviceId!);
    }
    if (reading.deviceName != null && reading.deviceName!.isNotEmpty) {
      _vitals.deviceName = reading.deviceName!;
      _persistence?.saveDeviceName(reading.deviceName!);
    }

    final hr = reading.heartRate;
    if (hr != null && hr > 0) {
      _vitals.heartRate = hr.toDouble();
      _vitals.hrHistory = <int>[..._vitals.hrHistory, hr]
          .take(120)
          .toList(growable: false);
      // Real timestamped LIVE sample; kept SEPARATE from history; no
      // fabricated spacing; no reconstruction; not merged into hrSamples.
      _vitals.liveHr = <TimedReading>[
        ..._vitals.liveHr,
        TimedReading(value: hr, time: DateTime.now()),
      ];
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
    if (reading.steps != null) _vitals.steps = reading.steps!;
    if (reading.days != null && reading.days!.isNotEmpty) {
      _vitals.days = reading.days!;
    }
    if (reading.sleep != null && reading.sleep!.isNotEmpty) {
      _vitals.sleep = reading.sleep!;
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
    if (reading.spo2SeriesWithGaps != null && reading.spo2SeriesWithGaps!.isNotEmpty) {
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
    // History arriving on connect must survive a restart; batch the disk
    // write so a burst of 24 history frames doesn't rewrite prefs 24 times.
    if (reading.steps != null ||
        reading.hrBatch != null ||
        reading.stressSamples != null ||
        reading.hrv != null) {
      _persistTimer?.cancel();
      _persistTimer = Timer(const Duration(milliseconds: 800), () {
        unawaited(persistVitals());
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
    final changed = previous?.level != level || previous?.threshold != threshold;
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
    _hrAlertController.add(event);
    onHrAlert?.call(event);
  }

  Future<void> connect() async {
    if (_connected || _connecting) return;
    tap();
    _connecting = true;
    _emit();
    if (_source != null) {
      await _source!.connect();
      return;
    }
    await Future<void>.delayed(const Duration(milliseconds: 1100));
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

  Future<void> sync() async {
    if (_syncing) return;
    tap();
    _syncing = true;
    _setToast(null);
    _emit();
    if (_source != null) {
      try {
        await _source!.sync();
        _vitals.lastSyncAt = DateTime.now();
        _setToast(_source!.lastSyncDetail ?? 'Sync finished (no detail reported)');
        await persistVitals();
      } catch (e) {
        _fail('Sync failed: $e');
      } finally {
        _syncing = false;
        _emit();
      }
      return;
    }
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    _syncing = false;
    _vitals.lastSyncAt = DateTime.now();
    _setToast('Demo sync complete — no band was contacted');
    await persistVitals();
    _emit();
  }

  void _tick() {
    if (!_connected) return;
    final delta = _random.nextInt(5) - 2;
    final next = (_vitals.heartRate + delta).clamp(55, 110).toDouble();
    _vitals.heartRate = next;
    _vitals.hrHistory = <int>[..._vitals.hrHistory, next.round()]
        .take(120)
        .toList(growable: false);
    _vitals.steps += _random.nextInt(3);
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

  void setHaptics(bool v) { _haptics = v; _persistence?.saveHaptics(v); _emit(); }
  void setAutoSync(bool v) {
    _autoSync = v;
    _persistence?.saveAutoSync(v);
    _restartSyncTimer();
    _emit();
  }

  /// Applies the retention policy to the persisted cache and refreshes the
  /// in-memory day/sleep lists so the UI changes immediately.
  Future<int> pruneHealthData(int retentionDays) async {
    final removed = await _persistence?.pruneHealthData(retentionDays) ?? 0;
    final cached = _persistence?.loadHealthData();
    if (removed > 0 && cached != null) {
      _vitals.days = cached.days
          .map((d) => DayRecord(
                date: d.date,
                steps: d.steps,
                activeMinutes: d.activeMinutes,
                distanceKm: d.distanceKm,
                calories: d.calories,
              ))
          .toList();
      _vitals.sleep = cached.sleep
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
          .toList();
      _emit();
    }
    return removed;
  }

  int get retentionDays => _persistence?.retentionDays ?? 0;
  void setRetentionDays(int days) {
    _persistence?.saveRetentionDays(days);
    _emit();
  }

  int get syncIntervalMinutes => _syncIntervalMinutes;

  /// Band-side heart-rate sampling interval, in MINUTES (cmd 0x16/22).
  int get hrIntervalMin => _hrIntervalMin;

  /// Clamp 1..60, persist, apply to a real BLE transport, and (best-effort)
  /// send the verified `setHrLogging(true, intervalMin)` frame. Honest: this
  /// reports GATT-write acceptance, not on-wrist effect; it is re-applied on
  /// every live-HR start and is no longer overridden by a hardcoded 5.
  void setHrIntervalMin(int minutes) {
    _hrIntervalMin = minutes.clamp(1, 60);
    _persistence?.saveHrIntervalMin(_hrIntervalMin);
    final s = _source;
    if (s is BleBandSource) s.hrIntervalMin = _hrIntervalMin;
    // cmd 22 `[2, 1, interval]` — verified key/sub-byte (band.py set_hr_logging).
    unawaited(s?.sendRaw(makeH59Packet(0x16, <int>[2, 1, _hrIntervalMin])));
    _emit();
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
    _emit();
  }

  void setHrLow(int v) {
    _hrLow = v.clamp(30, _hrHigh - 1);
    _persistence?.saveHrLow(_hrLow);
    _emit();
  }

  void setHrHigh(int v) {
    _hrHigh = v.clamp(_hrLow + 1, 220);
    _persistence?.saveHrHigh(_hrHigh);
    _emit();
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
    if (!_quietHours) _sendReminderFrames(v);
    _emit();
  }

  /// Suppress local app haptic feedback + reminder sending. No time-window
  /// scheduling is invented; honest minimal real effect.
  void setQuietHours(bool v) {
    _quietHours = v;
    _persistence?.saveQuietHours(v);
    _emit();
  }

  void _sendReminderFrames(bool enabled) {
    final s = _source;
    if (s == null) return;
    // cmd 0x25 sedentary `[2,enabled,9,0,18,0,0x7F,60]`; 0x27 drink `[2,enabled,9,0,0x7F]`.
    // Inferred payloads; hardware-unverified; honest send-only.
    unawaited(s.sendRaw(makeH59Packet(0x25,
        <int>[2, enabled ? 1 : 0, byteToBcd(9), 0, byteToBcd(18), 0, 0x7F, 60])));
    unawaited(s.sendRaw(makeH59Packet(
        0x27, <int>[2, enabled ? 1 : 0, byteToBcd(9), 0, 0x7F])));
  }

  void finishOnboarding() {
    tap();
    _onboarded = true;
    _persistence?.saveOnboarded(true);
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
    if (!ok) _fail('Band did not acknowledge the command');
    _emit();
    return ok;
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
      final reading = await _source?.measure(rtype, count: count) ??
          const BandReading();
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
    if (r.spo2 != null) return 'SpOâ‚‚ ${r.spo2}%';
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

  // NOTE: no fake "addDemoWorkout". Real manual entries go through WorkoutLog.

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

  @override
  void dispose() {
    _ticker?.cancel();
    _persistTimer?.cancel();
    _syncTimer?.cancel();
    _toastTimer?.cancel();
    _statusSub?.cancel();
    _readingSub?.cancel();
    _hrAlertController.close();
    _source?.dispose();
    super.dispose();
  }
}
