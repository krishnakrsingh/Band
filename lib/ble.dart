import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import 'models.dart';
import 'protocol.dart';

/// Real BLE transport for the H59 band.
///
/// Wire protocol is the verified OpenH59 port in lib/protocol.dart:
/// NUS 6e40fff0/6e400002/6e400003 and bulk SPP de5bf728/29/2a.
const String kService = '6e40fff0-b5a3-f393-e0a9-e50e24dcca9e';
const String kWrite = '6e400002-b5a3-f393-e0a9-e50e24dcca9e';
const String kNotify = '6e400003-b5a3-f393-e0a9-e50e24dcca9e';
const String kSppService = 'de5bf728-d711-4e47-af26-65e3012a5dc7';
const String kSppNotify = 'de5bf729-d711-4e47-af26-65e3012a5dc7';
const String kSppWrite = 'de5bf72a-d711-4e47-af26-65e3012a5dc7';

enum BandLinkState { idle, scanning, connecting, connected, disconnecting, error }

/// Honest state of the optical live-HR lock. A cmd 105 frame with byte3 == 0
/// means the sensor has not locked — it is NOT a bpm value (RE: aggancio
/// ballerino, APPUNTI-TECNICI.md §"Real-time").
enum LiveHrPhase { idle, searching, locked }

/// Tracks transitions of the live-HR lock without ever inferring a value.
/// Only genuine cmd 105 heart-rate frames may be observed.
class LiveHrLockTracker {
  LiveHrPhase _phase = LiveHrPhase.idle;

  LiveHrPhase get phase => _phase;

  /// Observe one real HR realtime frame. [hasValue] must be true only when the
  /// band actually reported a usable bpm. Returns true on a state change so
  /// the caller can publish one status update, not one per 0.5 s frame.
  bool observeHrFrame({required bool hasValue}) {
    final next = hasValue ? LiveHrPhase.locked : LiveHrPhase.searching;
    if (next == _phase) return false;
    _phase = next;
    return true;
  }

  void reset() => _phase = LiveHrPhase.idle;
}

class BandStatus {
  const BandStatus(this.state, [this.detail, this.liveHrPhase = LiveHrPhase.idle]);
  final BandLinkState state;
  final String? detail;

  /// Optical lock state carried alongside [detail]. Statuses that report a
  /// live-HR phase are informational, not toasts.
  final LiveHrPhase liveHrPhase;
}

/// Decode one bc 0x2A reply into the typed reading published by the transport.
/// The hourly series carries the verified hourly maxima; [spo2] keeps the
/// existing single-value (max) behaviour for callers that only need a spot.
/// Nothing is returned when the band sent no usable hour.
BandReading? spo2ReadingFromBcBody(Uint8List body, OpenH59Protocol protocol) {
  // Existing contract preserved: hourly MAXIMA of measured hours (nonzero).
  final hours = protocol.parseSpo2Response(body);
  if (hours.isEmpty) return null;
  final series = hours.map((h) => h.max).toList(growable: false);
  // NEW: real hourly MINIMA + real hour keys parallel to `spo2Series`;
  // nothing invented. No-compaction variant available via
  // `protocol.parseSpo2Response(body, includeGaps: true)`.
  final mins = hours.map((h) => h.min).toList(growable: false);
  final keys = hours.map((h) => h.hour).toList(growable: false);
  // No-compaction full-day arrays (empty hours `0`, nothing invented).
  final full = protocol.parseSpo2Response(body, includeGaps: true);
  final fullMax = full.map((h) => h.max).toList(growable: false);
  final fullMin = full.map((h) => h.min).toList(growable: false);
  return BandReading(
    spo2: series.reduce((a, b) => a > b ? a : b),
    spo2Series: series,
    spo2MinSeries: mins,
    spo2HourKeys: keys,
    spo2SeriesWithGaps: fullMax,
    spo2MinSeriesWithGaps: fullMin,
  );
}

/// One decoded reading. Null means "no new value" — never invent data.
class BandReading {
  const BandReading({
    this.heartRate,
    this.rriMs,
    this.battery,
    this.charging,
    this.hrBatch,
    this.steps,
    this.firmware,
    this.hrv,
    this.spo2,
    this.spo2Series,
    this.spo2MinSeries,
    this.spo2HourKeys,
    this.spo2SeriesWithGaps,
    this.spo2MinSeriesWithGaps,
    this.capabilities,
    this.deviceId,
    this.deviceName,
    this.stressSamples,
    this.stressSlots,
    this.hrvSlots,
    this.hrSamples,
    this.stress,
    this.hrvSpot,
    this.bpSystolic,
    this.bpDiastolic,
    this.bpHeartRate,
    this.days,
    this.sleep,
    this.hrDay,
    this.hrDaySamples,
    this.cmd13Sleep,
  });
  final int? heartRate;
  final int? rriMs;
  final int? battery;
  final bool? charging;
  final List<int>? hrBatch;

  /// Real timestamped HR samples (5-min history + real time); per-point time
  /// preserved, no reconstruction. See `Vitals.hrSamples`.
  final List<TimedReading>? hrSamples;
  final int? steps;
  final String? firmware;
  final List<int>? hrv;
  final int? spo2;

  /// Hourly SpO2 maxima from the bc 0x2A history (one value per hour).
  /// Distinct from [spo2], which is a single spot/max value.
  final List<int>? spo2Series;

  /// Hourly SpO2 MINIMA from bc 0x2A (real second byte; previously dropped).
  final List<int>? spo2MinSeries;

  /// Real `hour` for each [spo2Series]/[spo2MinSeries] entry (0..23), so
  /// position == real hour even when empty hours are kept. Nothing invented.
  final List<int>? spo2HourKeys;

  /// No-compaction full-day hourly arrays (24 incl. empty `0`); honest no
  /// reading; parallel to `spo2HourKeys` when full. Existing `spo2Series`
  /// (nonzero hours) contract preserved.
  final List<int>? spo2SeriesWithGaps;
  final List<int>? spo2MinSeriesWithGaps;

  /// Parsed from the cmd 1 (set_time) response on connect.
  final DeviceCapabilities? capabilities;

  /// Remote id of a successfully connected band, so the store can bind it.
  final String? deviceId;

  /// The name the band actually advertises (e.g. `H59_1234`). Never a
  /// hardcoded app-side label. Null until a device is discovered.
  final String? deviceName;

  /// 30-minute stress history from cmd 55.
  final List<int>? stressSamples;

  /// Real 30-min slot index per [stressSamples] (cmd 55); nothing invented.
  final List<int>? stressSlots;

  /// Real 30-min slot index per [hrv] entry (cmd 57); nothing invented.
  final List<int>? hrvSlots;

  /// On-demand spot results; null means "no reading".
  final int? stress;
  final int? hrvSpot;
  final int? bpSystolic;
  final int? bpDiastolic;
  final int? bpHeartRate;

  /// Per-day aggregates decoded from cmd 67 steps history.
  final List<DayRecord>? days;

  /// Sleep nights decoded from the bc channel (type 0x27).
  final List<SleepSession>? sleep;

  /// Past-day heart-rate history (cmd 21 `day` != 0). [hrDay] is the requested
  /// day offset (0=today,1=yesterday,…); [hrDaySamples] are real 5-minute bpm
  /// values from that day (gaps not compacted-claimed; only what the band sent).
  final int? hrDay;
  final List<int>? hrDaySamples;

  /// Best-effort staged sleep parsed from raw cmd-13 (`parseCmd13Sleep`),
  /// clearly-labeled + hardware-unverified; SEPARATE, does NOT override
  /// bc-0x27 `sleep`. No recovered `ReadSleepDetailsReq`/`SleepNewProtoResp`.
  final List<SleepSession>? cmd13Sleep;
}

abstract class BandSource {
  Stream<BandStatus> get status;
  Stream<BandReading> get readings;
  Future<void> connect();
  Future<void> disconnect();
  Future<void> startLiveHr();
  Future<void> stopHr();
  Future<void> sync();

  /// What the last sync actually received, e.g. "4/5 history families".
  /// Null when the transport does not track it. Never a fabricated success.
  String? get lastSyncDetail => null;
  /// Sends a frame and returns true only when the GATT stack accepted the
  /// write locally. This is NOT band-side acknowledgement: the firmware sends
  /// no response for these opcodes. Callers must not claim the band acted.
  Future<bool> sendRaw(List<int> bytes);

  /// Preferred remote id (MAC on Android). Set by the store on startup so a
  /// bound band is reconnected instead of whichever device advertises first.
  String? get preferredDeviceId;
  set preferredDeviceId(String? value);

  /// On-demand measurement. Default keeps non-BLE sources compiling; a real
  /// transport overrides it and returns only genuinely received samples.
  Future<BandReading> measure(int rtype, {int count = 10}) async =>
      const BandReading();

  /// Stop band-side sessions and forget the preferred device. [bandFrame] is
  /// an optional captured unbind frame; no opcode is invented by this client.
  Future<void> unbind({List<int>? bandFrame}) async {
    preferredDeviceId = null;
  }

  void dispose();
}

class BleBandSource implements BandSource {
  BleBandSource() {
    FlutterBluePlus.setLogLevel(LogLevel.info, color: false).catchError((_) {});
    _logSub = FlutterBluePlus.logs.listen(
      (line) => debugPrint('[FBP] $line'),
      onError: (Object e) => debugPrint('[FBP] $e'),
    );
  }

  static const String _bandAccount = 'h59';
  final OpenH59Protocol _protocol =
      OpenH59Protocol(account: _bandAccount);
  final _status = StreamController<BandStatus>.broadcast();
  final _readings = StreamController<BandReading>.broadcast();
  late final StreamSubscription<String> _logSub;

  String? _preferredDeviceId;

  @override
  String? get preferredDeviceId => _preferredDeviceId;

  @override
  set preferredDeviceId(String? value) => _preferredDeviceId = value;

  BluetoothDevice? _device;
  BluetoothCharacteristic? _tx;
  BluetoothCharacteristic? _rx;
  BluetoothCharacteristic? _sppTx;
  BluetoothCharacteristic? _sppRx;
  StreamSubscription<List<int>>? _rxSub;
  StreamSubscription<List<int>>? _sppSub;
  StreamSubscription<BluetoothConnectionState>? _connSub;
  Timer? _hrPoll;
  final LiveHrLockTracker _hrLock = LiveHrLockTracker();
  late final H59FrameDecoder _frames =
      H59FrameDecoder(onFrame: _onFrame);
  late final BcFrameDecoder _bulk =
      BcFrameDecoder(onFrame: _onBc, verifyCrc: true);
  final Map<int, List<Uint8List>> _historyFrames =
      <int, List<Uint8List>>{};

  /// Separate capture for on-demand past-day HR (cmd 21 day!=0) so those
  /// frames never collide with today's `_historyFrames[cmdHrHistoryH59]`.
  int? _capturingDay;
  final Map<int, List<Uint8List>> _dayHrFrames = <int, List<Uint8List>>{};

  BandLinkState _state = BandLinkState.idle;
  bool _liveHr = false;
  bool _stopping = false;

  /// Band-side heart-rate sampling interval in MINUTES (cmd 0x16/22).
  /// NOT overridden to a hardcoded 5 anymore; applied on every live-HR start.
  int _hrIntervalMin = 5;
  int get hrIntervalMin => _hrIntervalMin;
  set hrIntervalMin(int value) => _hrIntervalMin = value.clamp(1, 60);

  /// Capability bitmap from the verified set_time response. Null until the
  /// band answers; callers must not present unsupported features as available.
  DeviceCapabilities? _capabilities;
  DeviceCapabilities? get capabilities => _capabilities;

  int? _measuringRtype;
  final List<RealtimeSample> _measureSamples = <RealtimeSample>[];

  @override
  Stream<BandStatus> get status => _status.stream;
  @override
  Stream<BandReading> get readings => _readings.stream;

  void _emit([
    String? detail,
    LiveHrPhase liveHrPhase = LiveHrPhase.idle,
  ]) {
    if (!_status.isClosed) {
      _status.add(BandStatus(_state, detail, liveHrPhase));
    }
  }

  /// Publish an honest live-HR phase only when it actually changes. The
  /// 5-second retry timer keeps asking; these statuses report what the band
  /// really returned, never a guessed bpm.
  void _reportLiveHrPhase(bool hasValue) {
    if (!_hrLock.observeHrFrame(hasValue: hasValue)) return;
    final detail = switch (_hrLock.phase) {
      LiveHrPhase.searching => 'Searching for pulse',
      LiveHrPhase.locked => 'Live HR locked',
      LiveHrPhase.idle => null,
    };
    _emit(detail, _hrLock.phase);
  }

  /// The band advertises names like `H59_xxxx` (RE: APPUNTI-TECNICI.md §1).
  /// Only these are auto-connected; unrelated nearby BLE devices are never
  /// grabbed just because they have a strong signal.
  bool _looksLikeBand(String name) {
    final n = name.toUpperCase().replaceAll(' ', '');
    return n.startsWith('H59') ||
        n.contains('H59_') ||
        n.startsWith('QWATCH') ||
        n.startsWith('COLMI') ||
        n.contains('PUBU');
  }

  String _advName(ScanResult r) {
    final adv = r.advertisementData.advName;
    if (adv.isNotEmpty) return adv;
    try {
      return r.device.platformName;
    } catch (_) {
      return '';
    }
  }

  DateTime _todayKey() {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day);
  }

  ScanResult? _pickBand(List<ScanResult> results) {
    final bound = preferredDeviceId;
    if (bound != null && bound.isNotEmpty) {
      for (final r in results) {
        if (r.device.remoteId.str.toLowerCase() == bound.toLowerCase()) {
          return r;
        }
      }
    }
    ScanResult? best;
    for (final r in results) {
      if (!_looksLikeBand(_advName(r))) continue;
      if (best == null || r.rssi > best.rssi) best = r;
    }
    return best;
  }

  @override
  Future<void> connect() async {
    if (_state == BandLinkState.connected ||
        _state == BandLinkState.connecting ||
        _state == BandLinkState.scanning) {
      return;
    }

    // Bound-device fast path: reconnect directly to the saved remote id before
    // falling back to a scan. FBP can only reconnect to a previously discovered
    // device, so a failure here is expected after a fresh install/clear.
    final bound = preferredDeviceId;
    if (bound != null && bound.isNotEmpty) {
      final device = BluetoothDevice.fromId(bound);
      _device = device;
      await _connect(device);
      if (_state == BandLinkState.connected) return;
      _device = null;
      _capabilities = null;
      _emit('Saved band unreachable — scanning for a band');
    }

    _state = BandLinkState.scanning;
    _emit();
    StreamSubscription<List<ScanResult>>? scanSub;
    try {
      // Do NOT filter by service UUID: the band does not advertise kService in
      // its advertisement, so that filter made discovery find nothing at all.
      // Scan everything, then select by advertised name / bound MAC.
      await FlutterBluePlus.startScan(
        timeout: const Duration(seconds: 15),
        androidUsesFineLocation: false,
        androidCheckLocationServices: false,
        androidScanMode: AndroidScanMode.lowLatency,
      );
      scanSub = FlutterBluePlus.onScanResults.listen((results) {
        if (results.isEmpty || _device != null) return;
        final chosen = _pickBand(results);
        if (chosen == null) return;
        scanSub?.cancel();
        _device = chosen.device;
        _connect(chosen.device);
      });
      FlutterBluePlus.cancelWhenScanComplete(scanSub);
      await Future<void>.delayed(const Duration(seconds: 16));
      if (_device == null) {
        final all = FlutterBluePlus.lastScanResults;
        if (all.isNotEmpty) {
          final best = _pickBand(all);
          if (best != null) {
            _device = best.device;
            await _connect(best.device);
          } else {
            final seen = all
                .map((r) {
                  final n = _advName(r);
                  return '${n.isEmpty ? r.device.remoteId.str : n} (${r.rssi})';
                })
                .take(5)
                .join(', ');
            _state = BandLinkState.error;
            _emit('No H59 band found. Saw: $seen');
          }
        } else {
          _state = BandLinkState.error;
          _emit('No BLE devices seen — is Bluetooth on and the band nearby?');
        }
      }
    } catch (e) {
      _state = BandLinkState.error;
      _emit('Scan failed: $e');
    } finally {
      await scanSub?.cancel();
      if (FlutterBluePlus.isScanningNow) {
        await FlutterBluePlus.stopScan().catchError((_) {});
      }
    }
  }

  Future<void> _connect(BluetoothDevice d) async {
    _state = BandLinkState.connecting;
    _emit();
    try {
      await d.connect(
        license: License.nonprofit,
        mtu: 247,
        timeout: const Duration(seconds: 35),
      );
      _connSub?.cancel();
      _connSub = d.connectionState.listen((state) {
        if (state == BluetoothConnectionState.disconnected) {
          _liveHr = false;
          _hrPoll?.cancel();
          _hrLock.reset();
          _frames.clear();
          _bulk.clear();
          _capabilities = null;
          _measureSamples.clear();
          _measuringRtype = null;
          _rxSub?.cancel();
          _sppSub?.cancel();
          _device = null;
          _state = BandLinkState.idle;
          _emit();
        }
      });
      d.cancelWhenDisconnected(_connSub!, delayed: true);

      final services = await d.discoverServices();
      for (final s in services) {
        for (final c in s.characteristics) {
          final u = c.uuid.str.toLowerCase().replaceAll('-', '');
          if (u.endsWith(kWrite.replaceAll('-', ''))) _tx = c;
          if (u.endsWith(kNotify.replaceAll('-', ''))) _rx = c;
          if (u.endsWith(kSppWrite.replaceAll('-', ''))) _sppTx = c;
          if (u.endsWith(kSppNotify.replaceAll('-', ''))) _sppRx = c;
        }
      }
      if (_tx == null || _rx == null) {
        throw StateError('Vendor GATT characteristics not found');
      }

      await _rx!.setNotifyValue(true);
      _rxSub = _rx!.onValueReceived.listen(_frames.add);
      d.cancelWhenDisconnected(_rxSub!, delayed: true);
      if (_sppRx != null) {
        await _sppRx!.setNotifyValue(true);
        _sppSub = _sppRx!.onValueReceived.listen(_bulk.add);
        d.cancelWhenDisconnected(_sppSub!, delayed: true);
      }

      // The remote id is the only stable bind identity on Android (MAC).
      // The advertised name is reported for display — never a hardcoded label.
      final advertised = d.platformName;
      _readings.add(BandReading(
        deviceId: d.remoteId.str,
        deviceName: advertised.isNotEmpty ? advertised : null,
      ));

      // set_time's reply carries the verified capability bitmap (band.py
      // lines 228-232). _onFrame parses it into BandReading.capabilities.
      await _send(_protocol.setTime());
      await _send(_protocol.battery());

      _state = BandLinkState.connected;
      _warnedMissingTx = false;
      _warnedMissingSpp = false;
      _emit();

      // Pull today's history immediately so Today is never empty after a
      // connect. Previously only the manual Sync button called this, so the
      // steps/HR frames the band already sent were parsed-then-discarded.
      await _requestHistory(settle: const Duration(milliseconds: 3000));
      await startLiveHr();
    } catch (e) {
      _state = BandLinkState.error;
      _emit('Connect failed: $e');
    }
  }

  Future<bool> _send(Uint8List bytes) async {
    final c = _tx;
    if (c == null || !c.device.isConnected) {
      // Periodic HR retries call this often; surface the first real failure
      // only, otherwise the UI would be flooded with identical toasts.
      if (!_warnedMissingTx && _state == BandLinkState.connected) {
        _warnedMissingTx = true;
        _state = BandLinkState.error;
        _emit('Band link lost — command could not be sent');
      }
      return false;
    }
    debugPrint('[BLE] TX $bytes');
    try {
      await c.write(bytes, withoutResponse: c.properties.writeWithoutResponse);
      return true;
    } catch (e) {
      _state = BandLinkState.error;
      _emit('Band command failed: $e');
      return false;
    }
  }

  bool _warnedMissingTx = false;

  @override
  Future<void> startLiveHr() async {
    if (_liveHr) return;
    _liveHr = true;
    // No value has arrived yet: say so explicitly instead of showing a bpm.
    _reportLiveHrPhase(false);
    // Apply the user's persisted interval; do NOT hardcode 5-min.
    await _send(_protocol.setHrLogging(true, intervalMin: _hrIntervalMin));
    await _send(_protocol.startMeasure(OpenH59Rt.heartRate));
    _hrPoll?.cancel();
    _hrPoll = Timer.periodic(const Duration(seconds: 5), (_) {
      if (_liveHr) _send(_protocol.startMeasure(OpenH59Rt.heartRate));
    });
  }

  @override
  Future<void> stopHr() async {
    if (_stopping) return;
    _stopping = true;
    try {
      if (_liveHr) {
        await _send(_protocol.stopMeasure(OpenH59Rt.heartRate));
        await _send(_protocol.setHrLogging(false));
      }
      _liveHr = false;
      _hrPoll?.cancel();
      _hrPoll = null;
      _hrLock.reset();
      _emit();
      await Future<void>.delayed(const Duration(milliseconds: 400));
    } finally {
      _stopping = false;
    }
  }

  bool _warnedMissingSpp = false;

  Future<bool> _sendBc(List<int> bytes) async {
    final c = _sppTx;
    if (c == null || !c.device.isConnected) {
      if (!_warnedMissingSpp) {
        _warnedMissingSpp = true;
        _state = BandLinkState.error;
        _emit('SPP channel unavailable — sleep and SpO2 history cannot be read');
      }
      debugPrint('[BLE] SPP write characteristic unavailable');
      return false;
    }
    debugPrint('[BLE] BC TX $bytes');
    try {
      await c.write(bytes, withoutResponse: c.properties.writeWithoutResponse);
      return true;
    } catch (e) {
      _state = BandLinkState.error;
      _emit('SPP write failed: $e');
      return false;
    }
  }

  /// Requests every history family the band exposes and publishes whatever
  /// actually arrived. Safe to call on connect and from the Sync button.
  Future<void> _requestHistory({
    Duration settle = const Duration(milliseconds: 2000),
  }) async {
    _historyFrames.clear();

    // NUS history requests (16-byte frames).
    await _send(_protocol.requestHrHistory(0));
    await _send(_protocol.requestSteps(0));
    await _send(_protocol.requestStressHistory(0));
    await _send(_protocol.requestHrvHistory(0));
    await _send(_protocol.requestSleepHistory());
    await Future<void>.delayed(settle);

    _publishHistory();

    // Bulk (bc/SPP) channel: login, init, then history requests on the
    // SEPARATE serial-port write characteristic — never through NUS.
    for (final frame in _protocol.bindBcChannel()) {
      await _sendBc(frame);
    }
    await _sendBc(bcFrame(bcInit));
    await _sendBc(_protocol.requestSpo2History(0));
    await _sendBc(_protocol.requestSleepNights());
    await Future<void>.delayed(const Duration(milliseconds: 1800));
  }

  /// On-demand past-day heart-rate history (cmd 21 `day`). `day`=0 today,
  /// 1=yesterday, etc. Real data only; emits a `BandReading(hrDay…)`; nothing
  /// fabricated; honest no-op shape if the band sends nothing. Past-day frames
  /// are captured separately and do NOT pollute today's history.
  Future<void> requestHrDay(int day,
      {Duration settle = const Duration(milliseconds: 2500)}) async {
    _capturingDay = day;
    _dayHrFrames[day] = <Uint8List>[];
    try {
      await _send(_protocol.requestHrHistory(day));
      await Future<void>.delayed(settle);
      final samples = _protocol
          .parseHrHistoryResponse(_dayHrFrames[day] ?? const <Uint8List>[],
              day: day)
          .map((s) => s.bpm)
          .toList(growable: false);
      _readings.add(BandReading(hrDay: day, hrDaySamples: samples));
    } finally {
      _capturingDay = null;
    }
  }

  /// `readSleepDetails` (recoverable-only): send verified cmd-13 (no payload),
  /// collect raw sleep frames, parse `SleepDayRaw` + `parseCmd13Sleep`
  /// (vendor map, flagged, unverified) + `toSleepSession`. Emits
  /// `BandReading.cmd13Sleep`, SEPARATE from bc-0x27 `sleep`. Nothing invented;
  /// does NOT claim recovered `ReadSleepDetailsReq` or `SleepNewProtoResp`.
  Future<void> readSleepDetails(
      {Duration settle = const Duration(milliseconds: 2500)}) async {
    await _send(_protocol.requestSleepHistory());
    await Future<void>.delayed(settle);
    final raw = _protocol
        .parseSleepHistoryResponse(_historyFrames[cmdSleepHistoryH59] ?? const <Uint8List>[]);
    final nights = <SleepSession>[];
    for (final d in raw) {
      final s = parseCmd13Sleep(d);
      if (s != null) nights.add(toSleepSession(s));
    }
    _readings.add(BandReading(cmd13Sleep: nights));
  }

  @override
  Future<void> sync() async {
    final wasLiveHr = _liveHr;
    if (wasLiveHr) await stopHr();
    await _requestHistory(settle: const Duration(milliseconds: 2500));
    // Sync must not silently kill live HR for the rest of the session.
    if (wasLiveHr) await startLiveHr();
  }

  String? _lastSyncDetail;

  @override
  String? get lastSyncDetail => _lastSyncDetail;

  void _publishHistory() {
    final watched = <int>[cmdHrHistoryH59, cmdStepsH59, cmdStressHistoryH59,
        cmdHrvHistoryH59, cmdSleepHistoryH59];
    final received = watched
        .where((cmd) => (_historyFrames[cmd] ?? const <Uint8List>[]).isNotEmpty)
        .length;
    // These are the NUS families; the two bc families (SpO2, sleep) arrive
    // later on the SPP channel and are not counted here.
    _lastSyncDetail =
        '$received/${watched.length} NUS history families received this sync';
    try {
      _decodePublishedHistory();
    } catch (e) {
      _state = BandLinkState.error;
      _emit('History decode failed: $e');
    }
  }

  void _decodePublishedHistory() {
    // No compaction: `hrSamples` keeps every real 5-min slot + real time,
    // empty slots `bpm=0` (no reading, nothing invented). `hrBatch` stays
    // nonzero-only for back-compat; live kept separate (`Vitals.liveHr`).
    final hr = _protocol.parseHrHistoryResponse(
        _historyFrames[cmdHrHistoryH59] ?? const <Uint8List>[],
        includeGaps: true);
    if (hr.isNotEmpty) {
      _readings.add(BandReading(
        hrBatch: hr
            .where((s) => s.bpm > 0)
            .map((s) => s.bpm)
            .toList(growable: false),
        // real per-point timestamps preserved; no reconstruction
        hrSamples: hr
            .map((s) => TimedReading(value: s.bpm, time: s.time))
            .toList(growable: false),
      ));
    }
    final steps = _protocol.parseStepsResponse(
        _historyFrames[cmdStepsH59] ?? const <Uint8List>[]);
    if (steps.isNotEmpty) {
      final days = toDayRecords(steps);
      final today = _todayKey();
      final todaySteps = days
          .where((d) => d.date.year == today.year &&
              d.date.month == today.month &&
              d.date.day == today.day)
          .fold<int>(0, (sum, d) => sum + d.steps);
      _readings.add(BandReading(
        // The band only answers day 0 here, so summing the whole response is
        // today's total. `days` keeps the per-slot aggregates for charts.
        steps: todaySteps > 0
            ? todaySteps
            : steps.fold<int>(0, (sum, s) => sum + s.steps),
        days: days,
      ));
    }
    final hrv = _protocol.parseSlotResponse(
        _historyFrames[cmdHrvHistoryH59] ?? const <Uint8List>[],
        includeGaps: true);
    if (hrv.isNotEmpty) {
      _readings.add(BandReading(
        hrv: hrv.map((s) => s.value).toList(),
        hrvSlots: hrv.map((s) => s.slot).toList(),
      ));
    }
    final stress = _protocol.parseSlotResponse(
        _historyFrames[cmdStressHistoryH59] ?? const <Uint8List>[],
        includeGaps: true);
    if (stress.isNotEmpty) {
      _readings.add(BandReading(
        stressSamples: stress.map((s) => s.value).toList(),
        stressSlots: stress.map((s) => s.slot).toList(),
      ));
    }
  }

  @override
  Future<bool> sendRaw(List<int> bytes) async {
    if (bytes.isEmpty) return false;
    if (bytes.first == 0xBC) {
      return _sendBc(bytes);
    }
    return _send(Uint8List.fromList(bytes));
  }

  @override
  Future<BandReading> measure(int rtype, {int count = 10}) async {
    // Only the five known real-time measurement types are requestable.
    if (!kAllRealtimeTypes.contains(rtype)) return const BandReading();
    final wasLiveHr = _liveHr;
    if (wasLiveHr) await stopHr();

    _measureSamples.clear();
    _measuringRtype = rtype;
    final wanted = count.clamp(1, 30);
    final deadline = DateTime.now().add(Duration(seconds: wanted + 4));
    try {
      await _send(_protocol.startMeasure(rtype));
      while (_measureSamples.length < wanted &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 120));
      }
    } finally {
      await _send(_protocol.stopMeasure(rtype));
      _measuringRtype = null;
      if (wasLiveHr) await startLiveHr();
    }

    final samples = List<RealtimeSample>.from(_measureSamples);
    _measureSamples.clear();
    if (samples.isEmpty) return const BandReading();

    if (rtype == OpenH59Rt.bloodPressure) {
      final bp = _protocol.parseBpMeasure(samples);
      if (bp == null) return const BandReading();
      return BandReading(
        bpSystolic: bp.systolic,
        bpDiastolic: bp.diastolic,
        bpHeartRate: bp.heartRate,
      );
    }
    final value = _protocol.parseScalarMeasure(samples);
    if (value == null) return const BandReading();
    switch (rtype) {
      case OpenH59Rt.spo2:
        return BandReading(spo2: value);
      case OpenH59Rt.stress:
        return BandReading(stress: value);
      case OpenH59Rt.hrv:
        return BandReading(hrvSpot: value);
      case OpenH59Rt.heartRate:
        return BandReading(heartRate: value);
      default:
        return const BandReading();
    }
  }

  @override
  Future<void> unbind({List<int>? bandFrame}) async {
    // No verified band-side unbind opcode was recovered. Send only the safe,
    // verified stop-session frames, then an optional captured frame supplied
    // by the caller, then drop the BLE link and the stored binding.
    for (final frame in _protocol.unbindFrames()) {
      await _send(frame);
    }
    if (bandFrame != null && bandFrame.isNotEmpty) {
      await sendRaw(bandFrame);
    }
    preferredDeviceId = null;
    await disconnect();
  }

  @override
  Future<void> disconnect() async {
    await stopHr();
    _state = BandLinkState.disconnecting;
    _emit();
    try {
      await _device?.disconnect();
    } catch (_) {}
  }

  void _onFrame(Uint8List f) {
    final cmd = f[0] & 0x7F;
    // Past-day HR capture (cmd 21 day!=0) is routed separately, never into
    // today's `_historyFrames`, so it can't corrupt the day-0 parse.
    if (cmd == cmdHrHistoryH59 && _capturingDay != null) {
      _dayHrFrames.putIfAbsent(_capturingDay!, () => <Uint8List>[]).add(f);
    } else {
      _historyFrames.putIfAbsent(cmd, () => <Uint8List>[]).add(f);
    }

    // set_time (cmd 1) reply: this is the capability bitmap on this band.
    if (cmd == cmdSetTimeH59) {
      final caps = _protocol.parseSetTimeResponse(f);
      if (_capabilities != caps) {
        _capabilities = caps;
        _readings.add(BandReading(capabilities: caps));
      }
    }

    // A spot measurement is in flight: keep only frames for its rtype that
    // the protocol accepts. Nothing is synthesised when the band is silent.
    final measuring = _measuringRtype;
    if (measuring != null) {
      final sample = _protocol.parseRealtimeResponse(f, measuring);
      if (sample.accepted &&
          (measuring == OpenH59Rt.bloodPressure
              ? sample.bp != null
              : sample.value != null)) {
        _measureSamples.add(sample);
      }
    }

    // Battery responses are opcode 0x03 only — never swallow HR frames.
    final battery = cmd == 3 ? _protocol.parseBatteryResponse(f) : null;
    if (battery != null) {
      _readings.add(BandReading(
          battery: battery.level, charging: battery.charging));
      return;
    }
    final sample = _protocol.parseRealtimeResponse(f, OpenH59Rt.heartRate);
    final hr = sample.value;
    final usableHr = hr != null && hr > 0 && hr < 220;
    // Only a genuine cmd 105 heart-rate reply can change the lock state.
    // byte3 == 0 (the "aggancio ballerino" capture) means still searching.
    if (_liveHr &&
        cmd == cmdRealtimeH59 &&
        f.length > 1 &&
        (f[1] & 0x7F) == OpenH59Rt.heartRate &&
        sample.accepted) {
      _reportLiveHrPhase(usableHr);
    }
    if (sample.accepted && usableHr) {
      _readings.add(BandReading(heartRate: hr));
    } else {
      debugPrint('[BLE] RX frame $f');
    }
  }

  void _onBc(BcFrame frame) {
    debugPrint('[BLE] BC type=0x${frame.type.toRadixString(16)} '
        'bytes=${frame.body.length}');
    try {
      if (frame.type == bcSpo2) {
        // One value per hour (bc 0x2A), plus the existing single max for the
        // spot-value field. Never write this into hrHistory.
        final reading = spo2ReadingFromBcBody(frame.body, _protocol);
        if (reading != null) _readings.add(reading);
      }
      if (frame.type == bcSleep) {
        final nights = _protocol.parseSleepBlobResponse(frame.body);
        if (nights.isNotEmpty) {
          _readings.add(BandReading(
            sleep: nights.map(toSleepSession).toList(growable: false),
          ));
        }
        debugPrint('[BLE] sleep nights=${nights.length}');
      }
    } catch (e) {
      _state = BandLinkState.error;
      _emit('Sleep / SpO2 decode failed: $e');
    }
  }

  @override
  void dispose() {
    _hrPoll?.cancel();
    _logSub.cancel();
    _rxSub?.cancel();
    _sppSub?.cancel();
    _connSub?.cancel();
    _status.close();
    _readings.close();
    if (FlutterBluePlus.isScanningNow) FlutterBluePlus.stopScan();
    _device?.disconnect();
  }
}
