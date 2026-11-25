import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart'
    show EventChannel, MethodChannel, MissingPluginException, PlatformException;

import 'theme.dart';
import 'ui.dart';

// ---------------------------------------------------------------------------
// GPS run tracking — real maths over real fixes, honest fallback.
//
// Protocol facts used here (see docs/WORK_ECG_GPS.md):
//   * QWatch Pro stores tracks in `gps_detail` / `strava_gps_export` and has
//     `GpsRunActivity` + a foreground `TrackingService` (HIGH).
//   * Device-notify data type 32 is GPS; large-data action 0x20 is
//     ACTION_Location_Protocol (HIGH).
//   * CMD_GPS_ONLINE is 0x54 in the vendor command table (HIGH).
//   * TCX is exported as TrainingCenterDatabase with Sport="Running" (HIGH).
//
// This file does not read the sensor itself. It prefers the Android foreground
// service through GpsApi (see docs/WORK_GPS_SERVICE.md) and falls back to an
// injected point stream with an explicit "Dart-only" label. A permission denial
// fails closed: no run is started and no coordinate is invented.
// ---------------------------------------------------------------------------

/// Honest copy shown when no native location source has been injected.
const String kGpsUnavailableMessage =
    'GPS requires location permission / native service';

/// Vendor command byte for GPS online (RE_VENDOR_SDK.md §4.5).
const int kGpsVendorOnlineCommand = 0x54;
/// Device notification type for GPS (RE_VENDOR_SDK.md §5.8).
const int kGpsDeviceNotifyType = 32;
/// Large-data action code for location protocol (RE_VENDOR_SDK.md §3.5).
const int kGpsLocationAction = 0x20;
/// Capability flag gating band GPS features (FEATURE_PARITY.md §1.2).
const String kGpsCapabilityFlag = 'Action_GPSSupport';

// Channel names and error codes mirrored by GpsPlugin.kt.
const String kGpsMethodChannel = 'com.h59.h59/gps';
const String kGpsEventChannel = 'com.h59.h59/gps_events';
const String kGpsPermissionRequestedCode = 'PERMISSION_REQUESTED';
const String kGpsPermissionDeniedCode = 'PERMISSION_DENIED';
const String kGpsNotificationDeniedCode = 'NOTIFICATION_PERMISSION_DENIED';

// Honest source labels. "Dart-only" never claims screen-off recording.
const String kGpsNativeSourceLabel = 'Foreground service';
const String kGpsDartOnlySourceLabel = 'Dart-only (no background)';
const String kGpsNoSourceLabel = 'No location source';

/// Which location source a run will use. Native is preferred whenever its
/// channel answers; an injected stream is only a test/debug seam.
enum GpsSource { foregroundService, dartOnly, unavailable }

/// Pure source selection — no platform channels, no network, no I/O.
GpsSource gpsBridgeStatus({
  required bool nativeAvailable,
  required bool hasInjectedStream,
}) {
  if (nativeAvailable) return GpsSource.foregroundService;
  if (hasInjectedStream) return GpsSource.dartOnly;
  return GpsSource.unavailable;
}

String gpsSourceLabel(GpsSource source) {
  switch (source) {
    case GpsSource.foregroundService:
      return kGpsNativeSourceLabel;
    case GpsSource.dartOnly:
      return kGpsDartOnlySourceLabel;
    case GpsSource.unavailable:
      return kGpsNoSourceLabel;
  }
}

/// Combines run state with the source so the UI never says plain "Tracking"
/// when the fixes come from an injected stream or from nothing at all.
String gpsStatusLabel(
  GpsSource source, {
  required bool running,
  required bool paused,
}) {
  if (source == GpsSource.unavailable) return kGpsNoSourceLabel;
  final state = !running ? 'Ready' : paused ? 'Paused' : 'Tracking';
  return '$state · ${gpsSourceLabel(source)}';
}

const double _earthRadiusMeters = 6371000.0;

/// A timestamped position. Latitudes are degrees in [-90, 90], longitudes
/// degrees in [-180, 180].
@immutable
class GpsPoint {
  const GpsPoint({
    required this.latitude,
    required this.longitude,
    required this.time,
  });

  final double latitude;
  final double longitude;
  final DateTime time;

  double get lat => latitude;
  double get lng => longitude;

  @override
  String toString() =>
      'GpsPoint($latitude, $longitude, ${time.toIso8601String()})';
}

double? _finiteDouble(Object? value) {
  if (value is! num) return null;
  final number = value.toDouble();
  return number.isFinite ? number : null;
}

int? _positiveInt(Object? value) {
  if (value is int) return value > 0 ? value : null;
  final number = _finiteDouble(value);
  if (number == null || number <= 0) return null;
  return number.toInt();
}

/// One native fix. [latitude], [longitude] and [timestampMs] are mandatory and
/// validated: a malformed or out-of-range map becomes `null`, never (0, 0).
/// Optional measurements stay `null` when the device did not report them.
@immutable
class GpsFix {
  const GpsFix({
    required this.latitude,
    required this.longitude,
    required this.timestampMs,
    this.altitude,
    this.accuracy,
    this.speed,
  });

  static GpsFix? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final latitude = _finiteDouble(raw['lat']);
    final longitude = _finiteDouble(raw['lon']);
    final timestampMs = _positiveInt(raw['timestampMs']);
    if (latitude == null || longitude == null || timestampMs == null) return null;
    if (latitude < -90 || latitude > 90) return null;
    if (longitude < -180 || longitude > 180) return null;
    return GpsFix(
      latitude: latitude,
      longitude: longitude,
      timestampMs: timestampMs,
      altitude: _finiteDouble(raw['altitude']),
      accuracy: _finiteDouble(raw['accuracy']),
      speed: _finiteDouble(raw['speed']),
    );
  }

  final double latitude;
  final double longitude;
  final int timestampMs;
  final double? altitude;
  final double? accuracy;
  final double? speed;

  /// The device clock is UTC epoch milliseconds; no "now" is substituted.
  GpsPoint? toPoint() => GpsPoint(
        latitude: latitude,
        longitude: longitude,
        time: DateTime.fromMillisecondsSinceEpoch(timestampMs, isUtc: true),
      );

  @override
  String toString() =>
      'GpsFix($latitude, $longitude, $timestampMs, accuracy: $accuracy)';
}

/// Pure event-map parser. Invalid events produce `null` ("no fix"), which the
/// screen ignores. Safe to call from tests without any platform channel.
GpsPoint? parseGpsEvent(Object? event) => GpsFix.fromMap(event)?.toPoint();

/// Outcome of a native `start`. A failed call never implies a running service.
@immutable
class GpsStartResult {
  const GpsStartResult._({required this.ok, this.code});

  static const GpsStartResult accepted = GpsStartResult._(ok: true);
  static GpsStartResult failed(String? code) => GpsStartResult._(ok: false, code: code);

  final bool ok;
  final String? code;
}

String gpsStartMessage(GpsStartResult result) {
  if (result.ok) return '';
  switch (result.code) {
    case kGpsPermissionRequestedCode:
      return 'Permission dialog shown. Grant it, then tap Start again. '
          'No tracking started yet.';
    case kGpsPermissionDeniedCode:
      return 'Location permission denied — grant it in system settings. '
          'No tracking started.';
    case kGpsNotificationDeniedCode:
      return 'Notification permission denied — a foreground service needs a '
          'visible notification. No tracking started.';
    default:
      return 'Foreground GPS service unavailable. No tracking started.';
  }
}

/// Dart facade over GpsPlugin.kt. Every method degrades to a safe default when
/// the plugin is absent or the platform is not Android.
class GpsApi {
  GpsApi._();

  static const MethodChannel _method = MethodChannel(kGpsMethodChannel);
  static const EventChannel _events = EventChannel(kGpsEventChannel);

  static bool get isSupported {
    try {
      return Platform.isAndroid;
    } catch (_) {
      return false;
    }
  }

  /// Probe by calling `isRunning`: succeeds only when the native plugin is
  /// registered. It is not a claim that a run is currently active.
  static Future<bool> isAvailable() async {
    if (!isSupported) return false;
    try {
      await _method.invokeMethod<bool>('isRunning');
      return true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Reads the service's live lifecycle flag, not merely plugin availability.
  static Future<bool> isRunningNow() async {
    if (!isSupported) return false;
    try {
      return await _method.invokeMethod<bool>('isRunning') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Real fixes only. Subscribe before calling [start].
  static Stream<GpsPoint?> get locations {
    if (!isSupported) return const Stream<GpsPoint?>.empty();
    return _events.receiveBroadcastStream().map<GpsPoint?>(parseGpsEvent);
  }

  static Future<GpsStartResult> start() async {
    if (!isSupported) return GpsStartResult.failed(null);
    try {
      final started = await _method.invokeMethod<bool>('start') ?? false;
      return started ? GpsStartResult.accepted : GpsStartResult.failed(null);
    } on PlatformException catch (e) {
      return GpsStartResult.failed(e.code);
    } on MissingPluginException {
      return GpsStartResult.failed(null);
    }
  }

  static Future<void> stop() async {
    if (!isSupported) return;
    try {
      await _method.invokeMethod<void>('stop');
    } on PlatformException {
      return;
    } on MissingPluginException {
      return;
    }
  }
}

/// Great-circle distance between two points (Haversine, metres).
double haversineMeters(GpsPoint a, GpsPoint b) {
  final lat1 = a.latitude * math.pi / 180;
  final lat2 = b.latitude * math.pi / 180;
  final dLat = lat2 - lat1;
  final dLng = (b.longitude - a.longitude) * math.pi / 180;
  final sinLat = math.sin(dLat / 2);
  final sinLng = math.sin(dLng / 2);
  final h = sinLat * sinLat +
      math.cos(lat1) * math.cos(lat2) * sinLng * sinLng;
  return 2 * _earthRadiusMeters * math.asin(math.sqrt(h.clamp(0.0, 1.0)));
}

/// One recorded run. All numbers are computed from [points]; nothing is
/// fabricated when the injected stream supplies no fixes.
@immutable
class GpsTrack {
  GpsTrack({
    required this.points,
    this.startedAt,
    this.finishedAt,
    this.duration = Duration.zero,
    this.sport = 'Running',
  })  : distanceMeters = _sumDistance(points),
        paceSecondsPerKm = _pace(points, duration);

  final List<GpsPoint> points;
  final DateTime? startedAt;
  final DateTime? finishedAt;
  final Duration duration;
  final String sport;

  final double distanceMeters;
  final double? paceSecondsPerKm;

  int get pointCount => points.length;

  Duration? get pace {
    final seconds = paceSecondsPerKm;
    return seconds == null ? null : Duration(seconds: seconds.round());
  }

  static double _sumDistance(List<GpsPoint> points) {
    var total = 0.0;
    for (var i = 1; i < points.length; i++) {
      total += haversineMeters(points[i - 1], points[i]);
    }
    return total;
  }

  static double? _pace(List<GpsPoint> points, Duration duration) {
    final distance = _sumDistance(points);
    if (distance < 1 || duration.inSeconds <= 0) return null;
    return duration.inSeconds / (distance / 1000);
  }
}

String _xml(String value) => value
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&apos;');

/// Produces a Garmin TrainingCenterDatabase TCX document for [track].
/// Empty tracks still produce a valid document with zero distance/time.
String gpsTrackToTcx(GpsTrack track) {
  final buffer = StringBuffer();
  final id = (track.startedAt ?? DateTime.now()).toUtc().toIso8601String();
  final lapStart = track.points.isEmpty
      ? id
      : track.points.first.time.toUtc().toIso8601String();
  buffer
    ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
    ..writeln('<TrainingCenterDatabase '
        'xmlns="http://www.garmin.com/xmlschemas/TrainingCenterDatabase/v2">')
    ..writeln('  <Activities>')
    ..writeln('    <Activity Sport="${_xml(track.sport)}">')
    ..writeln('      <Id>$id</Id>')
    ..writeln('      <Lap StartTime="$lapStart">')
    ..writeln(
        '        <TotalTimeSeconds>${track.duration.inSeconds}</TotalTimeSeconds>')
    ..writeln(
        '        <DistanceMeters>${track.distanceMeters.toStringAsFixed(2)}</DistanceMeters>')
    ..writeln('        <Track>');
  for (final point in track.points) {
    buffer
      ..writeln('          <Trackpoint>')
      ..writeln(
          '            <Time>${point.time.toUtc().toIso8601String()}</Time>')
      ..writeln('            <Position>')
      ..writeln(
          '              <LatitudeDegrees>${point.latitude.toStringAsFixed(7)}</LatitudeDegrees>')
      ..writeln(
          '              <LongitudeDegrees>${point.longitude.toStringAsFixed(7)}</LongitudeDegrees>')
      ..writeln('            </Position>')
      ..writeln('          </Trackpoint>');
  }
  buffer
    ..writeln('        </Track>')
    ..writeln('      </Lap>')
    ..writeln('    </Activity>')
    ..writeln('  </Activities>')
    ..writeln('</TrainingCenterDatabase>');
  return buffer.toString();
}

/// Convenience alias for callers that prefer the verb-first name.
String exportTcx(GpsTrack track) => gpsTrackToTcx(track);

class _GpsFootnote extends StatelessWidget {
  const _GpsFootnote(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(
          horizontal: IosSpace.md, vertical: IosSpace.xs),
      child: Text(text,
          style: IosType.caption
              .copyWith(color: IosColor.tertiary(context), height: 1.45)),
    );
  }
}

class GpsTrackingScreen extends StatefulWidget {
  const GpsTrackingScreen({
    super.key,
    this.locationStream,
    this.initialTracks = const <GpsTrack>[],
    this.onTrackSaved,
  });

  /// Native layer injects fixes here. `null` values mean "no fix" and are
  /// ignored; the default is no stream at all.
  final Stream<GpsPoint?>? locationStream;
  final List<GpsTrack> initialTracks;
  final ValueChanged<GpsTrack>? onTrackSaved;

  @override
  State<GpsTrackingScreen> createState() => _GpsTrackingScreenState();
}

class _GpsTrackingScreenState extends State<GpsTrackingScreen> {
  final List<GpsPoint> _points = <GpsPoint>[];
  late final List<GpsTrack> _tracks = List<GpsTrack>.of(widget.initialTracks);
  StreamSubscription<GpsPoint?>? _subscription;
  StreamSubscription<GpsPoint?>? _nativeSubscription;
  Future<bool>? _nativeProbe;
  bool _hasStream = false;
  bool _nativeAvailable = false;
  bool _running = false;
  bool _paused = false;
  bool _busy = false;
  DateTime? _segmentStart;
  Duration _active = Duration.zero;
  GpsPoint? _lastFix;
  String? _notice;

  @override
  void initState() {
    super.initState();
    final stream = widget.locationStream;
    if (stream != null) {
      _hasStream = true;
      _subscription = stream.listen(_onPoint, onError: (Object error) {
        if (mounted) setState(() => _notice = 'Location stream error: $error');
      });
    }
    // Subscribe before start: the service has no fix buffer of its own.
    if (GpsApi.isSupported) {
      _nativeSubscription = GpsApi.locations.listen(_onNativePoint,
          onError: (Object error) {
        if (!mounted) return;
        setState(() => _notice = 'Foreground service error: $error');
        // The service stops itself on permission loss / GPS off. Stop the run
        // too instead of showing "Tracking" with no source.
        if (_running) _stop();
      });
      _nativeProbe = GpsApi.isAvailable().then((available) {
        if (mounted) setState(() => _nativeAvailable = available);
        return available;
      });
    }
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _nativeSubscription?.cancel();
    super.dispose();
  }

  Duration get _elapsed {
    var value = _active;
    if (_running && !_paused && _segmentStart != null) {
      value += DateTime.now().difference(_segmentStart!);
    }
    return value;
  }

  GpsTrack get _currentTrack => GpsTrack(
        points: List<GpsPoint>.unmodifiable(_points),
        startedAt: _running ? _segmentStart : null,
        finishedAt: _running ? null : DateTime.now(),
        duration: _elapsed,
      );

  void _onPoint(GpsPoint? point, {bool fromNative = false}) {
    if (!mounted || point == null) return;
    // Prefer the foreground service when it is available; never record both.
    if (_nativeAvailable && !fromNative) return;
    if (!_nativeAvailable && fromNative) return;
    if (!_running || _paused) return;
    setState(() {
      _lastFix = point;
      _points.add(point);
    });
  }

  void _onNativePoint(GpsPoint? point) => _onPoint(point, fromNative: true);

  Future<void> _toggleRun() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _notice = null;
    });
    if (_running) {
      if (_nativeAvailable) await GpsApi.stop();
      if (mounted) _stop();
    } else {
      final native = await (_nativeProbe ?? Future<bool>.value(false));
      if (mounted) setState(() => _nativeAvailable = native);
      if (native) {
        final result = await GpsApi.start();
        if (!result.ok) {
          // Fail closed: permission/error means no run and no fabricated fix.
          if (mounted) {
            setState(() {
              _notice = gpsStartMessage(result);
              _busy = false;
            });
          }
          return;
        }
        // The MethodChannel returns before the service is created. Confirm the
        // real lifecycle flag before claiming "Tracking" in the UI.
        await Future<void>.delayed(const Duration(milliseconds: 900));
        if (!await GpsApi.isRunningNow()) {
          await GpsApi.stop();
          if (mounted) {
            setState(() {
              _notice = 'Foreground service did not start — no tracking';
              _busy = false;
            });
          }
          return;
        }
      } else if (!_hasStream) {
        if (mounted) setState(() => _notice = kGpsUnavailableMessage);
      }
      if (mounted) {
        setState(() {
          _nativeAvailable = native;
          _running = true;
          _paused = false;
          _points.clear();
          _active = Duration.zero;
          _segmentStart = DateTime.now();
          _lastFix = null;
        });
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  void _stop() {
    final now = DateTime.now();
    if (_running && !_paused && _segmentStart != null) {
      _active += now.difference(_segmentStart!);
    }
    final track = GpsTrack(
      points: List<GpsPoint>.unmodifiable(_points),
      startedAt: _points.isEmpty ? null : _points.first.time,
      finishedAt: now,
      duration: _active,
    );
    setState(() {
      _running = false;
      _paused = false;
      _segmentStart = null;
      _tracks.add(track);
    });
    widget.onTrackSaved?.call(track);
  }

  void _togglePause() {
    if (!_running) return;
    setState(() {
      if (_paused) {
        _paused = false;
        _segmentStart = DateTime.now();
      } else {
        if (_segmentStart != null) {
          _active += DateTime.now().difference(_segmentStart!);
        }
        _segmentStart = null;
        _paused = true;
      }
    });
  }

  void _showPermissionInfo() {
    showCupertinoDialog<void>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('GPS source'),
        content: Text(
          _nativeAvailable
              ? 'With the Android foreground service registered, Start asks it to '
                  'record real fixes with the screen off. Location and notification '
                  'permissions must be granted; a denial stops the run before it starts.'
              : '$kGpsUnavailableMessage. Without the native service this screen is '
                  'Dart-only: an injected stream may supply points while the app is '
                  'foregrounded, and distance stays blank until they arrive.',
          style: IosType.subhead,
        ),
        actions: <Widget>[
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  void _showTcx(GpsTrack track) {
    final tcx = gpsTrackToTcx(track);
    showCupertinoDialog<void>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('TCX export'),
        content: SizedBox(
          height: 260,
          child: SingleChildScrollView(
            child: Text(tcx, style: IosType.caption),
          ),
        ),
        actions: <Widget>[
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final track = _currentTrack;
    final distance = track.distanceMeters;
    final pace = track.paceSecondsPerKm;
    final source = gpsBridgeStatus(
      nativeAvailable: _nativeAvailable,
      hasInjectedStream: _hasStream,
    );
    final status = gpsStatusLabel(source, running: _running, paused: _paused);

    return IosPage(
      title: 'GPS run',
      slivers: <Widget>[
        SliverToBoxAdapter(
          child: IosSection(
            title: 'Session',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Text(_durationText(_elapsed),
                    style: IosType.metric
                        .copyWith(color: IosColor.label(context))),
                const SizedBox(height: IosSpace.sm),
                IosRow(
                  title: 'Distance',
                  value: distance > 0
                      ? '${(distance / 1000).toStringAsFixed(2)} km'
                      : '—',
                  subtitle: '${_points.length} points · haversine',
                ),
                IosRow(
                  title: 'Pace',
                  value: pace == null ? '—' : _durationText(Duration(seconds: pace.round())),
                  subtitle: 'Per kilometre, from recorded points',
                ),
                IosRow(title: 'Status', value: status, isLast: true),
                const SizedBox(height: IosSpace.md),
                IosButton(
                  expanded: true,
                  label: _running ? 'Stop run' : 'Start run',
                  onPressed: _toggleRun,
                ),
                if (_running) ...<Widget>[
                  const SizedBox(height: IosSpace.xs),
                  SizedBox(
                    height: 50,
                    child: CupertinoButton(
                      onPressed: _togglePause,
                      child: Text(_paused ? 'Resume' : 'Pause',
                          style: IosType.headline
                              .copyWith(color: IosColor.label(context))),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: IosSection(
            title: 'Source',
            children: <Widget>[
              IosRow(
                icon: CupertinoIcons.location,
                title: 'Location stream',
                subtitle: _nativeAvailable
                    ? 'Foreground service · records with screen off'
                    : _hasStream
                        ? 'Injected test stream · no background service'
                        : kGpsUnavailableMessage,
                value: gpsSourceLabel(source),
                showChevron: true,
                onTap: _showPermissionInfo,
              ),
              IosRow(
                title: 'Last fix',
                value: _lastFix == null ? '—' : '${_lastFix!.lat}, ${_lastFix!.lng}',
                subtitle: 'No position is invented',
                isLast: true,
              ),
            ],
          ),
        ),
        if (_notice != null)
          SliverToBoxAdapter(
            child: IosSection(
              child: Text(_notice!,
                  style: IosType.body.copyWith(color: IosColor.orange)),
            ),
          ),
        SliverToBoxAdapter(
          child: IosSection(
            title: 'Export',
            child: SizedBox(
              height: 50,
              child: CupertinoButton(
                onPressed: () => _showTcx(_tracks.isNotEmpty ? _tracks.last : track),
                child: Text('Preview TCX for last run',
                    style: IosType.headline
                        .copyWith(color: IosColor.label(context))),
              ),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: IosSection(
            title: 'History',
            child: _tracks.isEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(vertical: IosSpace.lg),
                    child: Text('No runs recorded on this device.',
                        textAlign: TextAlign.center,
                        style: IosType.subhead
                            .copyWith(color: IosColor.secondary(context))),
                  )
                : Column(
                    children: <Widget>[
                      for (var i = 0; i < _tracks.length; i++)
                        IosRow(
                          title: 'Run ${i + 1}',
                          subtitle:
                              '${_tracks[i].pointCount} points · ${_durationText(_tracks[i].duration)}',
                          value: _tracks[i].distanceMeters > 0
                              ? '${(_tracks[i].distanceMeters / 1000).toStringAsFixed(2)} km'
                              : '—',
                          isLast: i == _tracks.length - 1,
                          onTap: () => _showTcx(_tracks[i]),
                        ),
                    ],
                  ),
          ),
        ),
        const SliverToBoxAdapter(
          child: _GpsFootnote(
            'Elapsed time comes from the phone clock and is real. Distance and '
            'pace are computed only from real fixes (native service or injected '
            'stream); no route, fix or calorie figure is invented. Background '
            'recording requires the native foreground service and permissions; '
            'the Dart-only fallback stops with the app.',
          ),
        ),
      ],
    );
  }
}

String _durationText(Duration d) {
  final hours = d.inHours;
  final minutes = d.inMinutes.remainder(60);
  final seconds = d.inSeconds.remainder(60);
  if (hours > 0) {
    return '${hours}h ${minutes.toString().padLeft(2, '0')}m ${seconds.toString().padLeft(2, '0')}s';
  }
  return '${minutes.toString().padLeft(2, '0')}m ${seconds.toString().padLeft(2, '0')}s';
}
