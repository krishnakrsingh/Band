import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';

import 'theme.dart';
import 'ui.dart';

// ---------------------------------------------------------------------------
// GPS run tracking — real maths over injected points, honest native stubs.
//
// Protocol facts used here (see docs/WORK_ECG_GPS.md):
//   * QWatch Pro stores tracks in `gps_detail` / `strava_gps_export` and has
//     `GpsRunActivity` + a foreground `TrackingService` (HIGH).
//   * Device-notify data type 32 is GPS; large-data action 0x20 is
//     ACTION_Location_Protocol (HIGH).
//   * CMD_GPS_ONLINE is 0x54 in the vendor command table (HIGH).
//   * TCX is exported as TrainingCenterDatabase with Sport="Running" (HIGH).
//
// No location permission is requested and no foreground service is started by
// this file. The point stream is injected; the default emits nothing.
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
  bool _hasStream = false;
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
  }

  @override
  void dispose() {
    _subscription?.cancel();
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

  void _onPoint(GpsPoint? point) {
    if (!mounted || point == null) return;
    if (!_running || _paused) return;
    setState(() {
      _lastFix = point;
      _points.add(point);
    });
  }

  Future<void> _toggleRun() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _notice = null;
    });
    // The clock is real, but no native service is contacted: document that.
    if (!_hasStream) {
      _notice = kGpsUnavailableMessage;
    }
    if (_running) {
      _stop();
    } else {
      setState(() {
        _running = true;
        _paused = false;
        _points.clear();
        _active = Duration.zero;
        _segmentStart = DateTime.now();
        _lastFix = null;
      });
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
          '$kGpsUnavailableMessage. Live positions must be supplied by a '
          'foreground location service and a location permission grant. '
          'This build injects a stream instead of reading the sensor, so '
          'distance stays blank until points arrive.',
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
    final status = !_hasStream
        ? 'No location source'
        : !_running
            ? 'Ready'
            : _paused
                ? 'Paused'
                : 'Tracking';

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
                subtitle: _hasStream
                    ? 'Injected by the native layer'
                    : kGpsUnavailableMessage,
                value: _hasStream ? 'Connected' : 'None',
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
            'pace are computed only from injected fixes; no route, fix or '
            'calorie figure is invented. Background tracking needs a native '
            'foreground service and a location permission grant.',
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
