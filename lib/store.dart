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
      _haptics = persistence.haptics;
      _autoSync = persistence.autoSync;
      _hrAlerts = persistence.hrAlerts;
      _hrLow = persistence.hrLow;
      _hrHigh = persistence.hrHigh;
      _reminders = persistence.reminders;
      _quietHours = persistence.quietHours;
      _appearance = persistence.appearance == 0 ? 1 : persistence.appearance;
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
          days: cached.days
              .map((d) => DayRecord(
                    date: d.date,
                    steps: d.steps,
                    activeMinutes: d.activeMinutes,
                    distanceKm: d.distanceKm,
                  ))
              .toList(),
          sleep: cached.sleep
              .map((s) => SleepSession(
                    start: s.start,
                    end: s.end,
                    totalMinutes: s.totalMinutes,
                    deepMinutes: s.deepMinutes,
                    remMinutes: s.remMinutes,
                  ))
              .toList(),
          spo2: cached.spo2,
          restingHr: cached.restingHr,
          hrvSamples: cached.hrvSamples,
          stressSamples: cached.stressSamples,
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
    final bound = persistence?.selectedDeviceId ?? '';
    if (_source != null && bound.isNotEmpty) {
      _boundDeviceId = bound;
      _source!.preferredDeviceId = bound;
      Future<void>.microtask(() {
        if (!_connected && !_connecting) unawaited(connect());
      });
    }
  }

  BandSource? _source;
  AppPersistence? _persistence;
  StreamSubscription<BandStatus>? _statusSub;
  StreamSubscription<BandReading>? _readingSub;
  Timer? _ticker;
  final Random _random = Random();

  Vitals _vitals = Vitals();
  int _stepGoal = 10000;
  bool _haptics = true;
  bool _autoSync = true;
  bool _hrAlerts = false;
  int _hrLow = 50;
  int _hrHigh = 120;
  bool _reminders = true;
  bool _quietHours = false;
  int _appearance = 1; // 0 = system, 1 = light, 2 = dark (light is the default)
  bool _onboarded = false;
  bool _connected = false;
  bool _connecting = false;
  bool _syncing = false;
  String? _toast;
  DeviceCapabilities? _capabilities;
  String? _boundDeviceId;
  HrAlertEvent? _activeHrAlert;
  DateTime? _lastHrAlertAt;
  final StreamController<HrAlertEvent> _hrAlertController =
      StreamController<HrAlertEvent>.broadcast();

  Vitals get vitals => _vitals;
  int get stepGoal => _stepGoal;
  bool get haptics => _haptics;
  bool get autoSync => _autoSync;
  bool get hrAlerts => _hrAlerts;
  bool get reminders => _reminders;
  bool get quietHours => _quietHours;
  int get appearance => _appearance;
  bool get onboarded => _onboarded;
  bool get connected => _connected;
  bool get connecting => _connecting;
  bool get syncing => _syncing;
  String? get toast => _toast;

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

  void tap() {
    if (_haptics) HapticFeedback.selectionClick();
  }

  void _onStatus(BandStatus status) {
    _connecting = status.state == BandLinkState.scanning ||
        status.state == BandLinkState.connecting;
    _connected = status.state == BandLinkState.connected;
    if (!_connected) _capabilities = null;
    if (status.detail != null) _toast = status.detail;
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
      _checkHrAlert(hr);
    }
    if (reading.rriMs != null) _vitals.latestRriMs = reading.rriMs;
    if (reading.battery != null) _vitals.battery = reading.battery!;
    if (reading.charging != null) _vitals.charging = reading.charging!;
    if (reading.hrBatch != null) _vitals.hrHistory = reading.hrBatch!;
    if (reading.steps != null) _vitals.steps = reading.steps!;
    if (reading.spo2 != null && reading.spo2! > 0) {
      _vitals.spo2 = reading.spo2!;
    }
    if (reading.hrv != null && reading.hrv!.isNotEmpty) {
      _vitals.hrvSamples = reading.hrv!;
    }
    if (reading.stressSamples != null && reading.stressSamples!.isNotEmpty) {
      _vitals.stressSamples = reading.stressSamples!;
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
    _toast = event.message;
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
    _toast = 'Band connected';
    _emit();
  }

  Future<void> disconnect() async {
    tap();
    if (_source != null) {
      await _source!.disconnect();
      return;
    }
    _connected = false;
    _toast = 'Band disconnected';
    _emit();
  }

  Future<void> sync() async {
    if (_syncing) return;
    tap();
    _syncing = true;
    _toast = null;
    _emit();
    if (_source != null) {
      try {
        await _source!.sync();
        _vitals.lastSyncAt = DateTime.now();
        _toast = 'Sync complete';
        persistVitals();
      } catch (_) {
        _toast = 'Sync failed — showing saved data';
      } finally {
        _syncing = false;
        _emit();
      }
      return;
    }
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    _syncing = false;
    _vitals.lastSyncAt = DateTime.now();
    _toast = 'Sync complete';
    persistVitals();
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

  void setHaptics(bool v) { _haptics = v; _persistence?.saveHaptics(v); _emit(); }
  void setAutoSync(bool v) { _autoSync = v; _persistence?.saveAutoSync(v); _emit(); }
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

  void setReminders(bool v) { _reminders = v; _persistence?.saveReminders(v); _emit(); }
  void setQuietHours(bool v) { _quietHours = v; _persistence?.saveQuietHours(v); _emit(); }
  void setAppearance(int v) { _appearance = v; _persistence?.saveAppearance(v); _emit(); }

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

  Future<void> sendRaw(List<int> bytes) async {
    await _source?.sendRaw(bytes);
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
    _toast = previous == null ? 'Band unbound' : 'Band unbound ($previous)';
    _emit();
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
      _toast = 'Measurement unavailable — band capability not confirmed';
      _emit();
      return const BandReading();
    }
    try {
      final reading = await _source?.measure(rtype, count: count) ??
          const BandReading();
      _onReading(reading);
      final label = _measurementLabel(reading);
      _toast = label == null
          ? 'No measurement received — showing saved data'
          : 'Measured $label';
      await persistVitals();
      _emit();
      return reading;
    } catch (_) {
      _toast = 'Measurement failed';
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
      days: _vitals.days
          .map((d) => PersistedDay(
                date: d.date,
                steps: d.steps,
                activeMinutes: d.activeMinutes,
                distanceKm: d.distanceKm,
              ))
          .toList(),
      sleep: _vitals.sleep
          .map((s) => PersistedSleep(
                start: s.start,
                end: s.end,
                totalMinutes: s.totalMinutes,
                deepMinutes: s.deepMinutes,
                remMinutes: s.remMinutes,
              ))
          .toList(),
      spo2: _vitals.spo2,
      restingHr: _vitals.restingHr,
      hrvSamples: _vitals.hrvSamples,
      stressSamples: _vitals.stressSamples,
      stress: _vitals.stress,
      hrvSpot: _vitals.hrvSpot,
      bpSystolic: _vitals.bpSystolic,
      bpDiastolic: _vitals.bpDiastolic,
      bpHeartRate: _vitals.bpHeartRate,
    ));
  }

  void clearToast() {
    if (_toast == null) return;
    _toast = null;
    _emit();
  }

  void addDemoWorkout() {
    tap();
    _toast = 'Workout saved';
    _emit();
  }

  void showMessage(String message) {
    tap();
    _toast = message;
    _emit();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _statusSub?.cancel();
    _readingSub?.cancel();
    _hrAlertController.close();
    _source?.dispose();
    super.dispose();
  }
}
