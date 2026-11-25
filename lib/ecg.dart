import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';

import 'theme.dart';
import 'ui.dart';

// ---------------------------------------------------------------------------
// ECG — acquisition UI, derived (never diagnostic) metrics, honest stubs.
//
// Protocol facts used here (see docs/WORK_ECG_GPS.md and docs/RE_VENDOR_SDK.md):
//   * QRing vendor SDK command bytes: ECG start 0x6C, ECG data 0x6D,
//     PPG data 0x6E, ECG status 0x6F, ECG measure time 0x70.
//   * QWatch Pro firmware instead drives ECG with command 0x78 (start /
//     status / stop). 0x78 is CMD_PHONE_SPORT_N0TIFY in the vendor table, so
//     the two protocol generations must not be conflated.
//   * Capability flag: action_support_ecg (plus action_ecg_contact_on_back).
//   * Device notify type 63 = ECG lead.
//
// None of those bytes are sent by this file. The transport is injected; the
// defaults deliberately fail closed with an honest message.
// ---------------------------------------------------------------------------

/// Shown whenever no ECG transport has been supplied by a native/BLE layer.
const String kEcgUnavailableMessage = 'ECG unavailable on this band/firmware';

/// Must be displayed anywhere an ECG-derived number or risk state is shown.
const String kEcgDisclaimer =
    'Wellness estimate only. This app and the band are not a medical device. '
    'Values are derived from a short, single-lead recording and are not for '
    'clinical decisions. Consult a qualified professional about symptoms.';

const String kEcgRuleVersionUnknown = 'unavailable';

/// Vendor ECG command bytes (HIGH confidence — see RE_VENDOR_SDK.md §4.5).
const int kEcgVendorStartCommand = 0x6C;
const int kEcgVendorDataCommand = 0x6D;
const int kEcgVendorPpgCommand = 0x6E;
const int kEcgVendorStatusCommand = 0x6F;
const int kEcgVendorMeasureTimeCommand = 0x70;

/// QWatch Pro ECG command (HIGH confidence — see RE_QWATCH_PROTOCOL.md §4).
/// Conflicts with the vendor SDK's CMD_PHONE_SPORT_N0TIFY (also 0x78).
const int kEcgQwatchCommand = 0x78;

/// Capability flag that gates ECG acquisition on the band.
const String kEcgCapabilityFlag = 'action_support_ecg';

/// Injected control channel: `true` starts, `false` stops a measurement.
typedef EcgControlCallback = Future<void> Function(bool start);

/// Default control channel. It never pretends to talk to hardware.
Future<void> unavailableEcgControl(bool start) async {
  throw UnsupportedError(kEcgUnavailableMessage);
}

/// Only two provider modes are representable: never a clinical result.
enum EcgRiskStatus { estimated, unavailable }

String ecgRiskLabel(EcgRiskStatus status) => switch (status) {
      EcgRiskStatus.estimated => 'estimated',
      EcgRiskStatus.unavailable => 'unavailable',
    };

/// A single captured ECG recording. Every derived field is nullable: a missing
/// value stays missing instead of being filled with a plausible-looking zero.
@immutable
class EcgSession {
  EcgSession({
    required this.id,
    required this.startedAt,
    required this.samples,
    required this.sampleRateHz,
    Duration? duration,
    this.qtcMs,
    this.rmssdMs,
    this.sdnnMs,
    this.risk = EcgRiskStatus.unavailable,
    this.ruleVersion = kEcgRuleVersionUnknown,
    this.source = kEcgUnavailableMessage,
  }) : duration = duration ??
            (sampleRateHz > 0
                ? Duration(
                    milliseconds: (samples.length * 1000 / sampleRateHz).round())
                : Duration.zero);

  final String id;
  final DateTime startedAt;

  /// Sample amplitudes in millivolts, in capture order.
  final List<double> samples;
  final double sampleRateHz;
  final Duration duration;

  /// Derived from measurements. Null means "not computed / not available".
  final double? qtcMs;
  final double? rmssdMs;
  final double? sdnnMs;

  final EcgRiskStatus risk;
  final String ruleVersion;
  final String source;

  int get sampleCount => samples.length;

  /// Aliases for callers that use the short metric names.
  double? get qtc => qtcMs;
  double? get rmssd => rmssdMs;
  double? get sdnn => sdnnMs;
  double get sampleRate => sampleRateHz;
  String get riskLabel => ecgRiskLabel(risk);
}

/// Pure-Dart statistics over R–R intervals (ms).
///
/// RMSSD and SDNN are computed honestly from supplied intervals. QTc stays
/// null because a reliable QT interval cannot be measured from a stub feed;
/// inventing one would be a false clinical-looking claim.
@immutable
class EcgDerivedMetrics {
  const EcgDerivedMetrics({this.qtcMs, this.rmssdMs, this.sdnnMs});

  final double? qtcMs;
  final double? rmssdMs;
  final double? sdnnMs;

  static EcgDerivedMetrics fromRrIntervalsMs(List<double> rrMs) {
    if (rrMs.isEmpty) return const EcgDerivedMetrics();
    final mean = rrMs.reduce((a, b) => a + b) / rrMs.length;
    final sdnn = math.sqrt(
        rrMs.map((v) => (v - mean) * (v - mean)).reduce((a, b) => a + b) /
            rrMs.length);
    double? rmssd;
    if (rrMs.length >= 2) {
      final diffs = <double>[];
      for (var i = 1; i < rrMs.length; i++) {
        final d = rrMs[i] - rrMs[i - 1];
        diffs.add(d * d);
      }
      rmssd = math.sqrt(diffs.reduce((a, b) => a + b) / diffs.length);
    }
    return EcgDerivedMetrics(rmssdMs: rmssd, sdnnMs: sdnn);
  }
}

// ---------------------------------------------------------------------------
// Waveform
// ---------------------------------------------------------------------------

class EcgWaveformPainter extends CustomPainter {
  const EcgWaveformPainter({required this.samples, this.color = IosColor.red});

  final List<double> samples;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()
      ..color = const Color(0x1A8E8E93)
      ..strokeWidth = 1;
    for (var i = 1; i < 4; i++) {
      final y = size.height * i / 4;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    if (samples.length < 2) return;

    var lo = samples.first;
    var hi = samples.first;
    for (final s in samples) {
      if (s < lo) lo = s;
      if (s > hi) hi = s;
    }
    final range = (hi - lo).abs() < 1e-6 ? 1.0 : hi - lo;
    const pad = 4.0;
    final plot = size.height - pad * 2;
    final step = size.width / (samples.length - 1);
    final path = Path();
    for (var i = 0; i < samples.length; i++) {
      final y = pad + plot - ((samples[i] - lo) / range) * plot;
      if (i == 0) {
        path.moveTo(0, y);
      } else {
        path.lineTo(i * step, y);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(covariant EcgWaveformPainter old) =>
      old.samples != samples || old.color != color;
}

class EcgWaveform extends StatelessWidget {
  const EcgWaveform({super.key, required this.samples, this.height = 150});

  final List<double> samples;
  final double height;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: Stack(
        alignment: Alignment.center,
        children: <Widget>[
          CustomPaint(
            size: Size.fromHeight(height),
            painter: EcgWaveformPainter(samples: samples),
          ),
          if (samples.length < 2)
            Text('No waveform captured',
                style: IosType.footnote
                    .copyWith(color: IosColor.secondary(context))),
        ],
      ),
    );
  }
}

class _EcgFootnote extends StatelessWidget {
  const _EcgFootnote(this.text);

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

// ---------------------------------------------------------------------------
// Guide
// ---------------------------------------------------------------------------

class EcgGuideScreen extends StatelessWidget {
  const EcgGuideScreen({
    super.key,
    this.supportsEcg = false,
    this.onBegin,
    this.onHistory,
    this.onStartStop,
    this.sampleStream,
    this.sampleRateHz = 0,
    this.ruleVersion = kEcgRuleVersionUnknown,
  });

  /// Defaults to false: absence of a capability read must not imply support.
  final bool supportsEcg;
  final VoidCallback? onBegin;
  final VoidCallback? onHistory;
  final EcgControlCallback? onStartStop;
  final Stream<List<double>>? sampleStream;
  final double sampleRateHz;
  final String ruleVersion;

  void _begin(BuildContext context) {
    final callback = onBegin;
    if (callback != null) {
      callback();
      return;
    }
    Navigator.of(context).push(CupertinoPageRoute<void>(
      builder: (_) => EcgMeasureScreen(
        onStartStop: onStartStop ?? unavailableEcgControl,
        sampleStream: sampleStream,
        sampleRateHz: sampleRateHz,
        ruleVersion: ruleVersion,
      ),
    ));
  }

  void _history(BuildContext context) {
    final callback = onHistory;
    if (callback != null) {
      callback();
      return;
    }
    Navigator.of(context).push(
        CupertinoPageRoute<void>(builder: (_) => const EcgHistoryScreen()));
  }

  @override
  Widget build(BuildContext context) {
    return IosPage(
      title: 'ECG',
      slivers: <Widget>[
        if (!supportsEcg)
          SliverToBoxAdapter(
            child: IosSection(
              title: 'Capability',
              child: Text(
                '$kEcgCapabilityFlag was not reported by this band/firmware. '
                'You can read the guide, but measurement requires a supported '
                'band and a connected acquisition transport.',
                style: IosType.subhead.copyWith(color: IosColor.secondary(context)),
              ),
            ),
          ),
        SliverToBoxAdapter(
          child: IosSection(
            title: 'Before you begin',
            children: <Widget>[
              const IosRow(
                  title: 'Wear the band',
                  subtitle: 'Snug, centred on the wrist, skin in contact'),
              const IosRow(
                  title: 'Calibrate the sensors',
                  subtitle: 'Complete calibration in Settings → Band first'),
              const IosRow(
                  title: 'Keep still',
                  subtitle: 'Stay still and quiet during the short recording'),
              const IosRow(
                  title: 'Electrode position',
                  subtitle: 'Some bands sense through contacts on the back',
                  isLast: true),
            ],
          ),
        ),
        SliverToBoxAdapter(
          child: IosSection(
            title: 'What you get',
            children: <Widget>[
              const IosRow(
                  title: 'Waveform',
                  subtitle: 'Sampled amplitude over time, when a source exists'),
              IosRow(
                title: 'Derived metrics',
                subtitle: 'QTC / RMSSD / SDNN stay blank if not measured',
                value: '—',
                isLast: true,
              ),
            ],
          ),
        ),
        SliverToBoxAdapter(
          child: IosSection(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                IosButton(
                    expanded: true,
                    label: 'Start measurement',
                    onPressed: () => _begin(context)),
                const SizedBox(height: IosSpace.sm),
                SizedBox(
                  height: 50,
                  child: CupertinoButton(
                    onPressed: () => _history(context),
                    child: Text('ECG history',
                        style: IosType.headline
                            .copyWith(color: IosColor.label(context))),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SliverToBoxAdapter(child: _EcgFootnote(kEcgDisclaimer)),
        const SliverToBoxAdapter(
          child: _EcgFootnote(
            'This screen gives no clinical result and makes no claim about '
            'your heart. A blank value means the measurement was not supplied.',
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Measure
// ---------------------------------------------------------------------------

class EcgMeasureScreen extends StatefulWidget {
  const EcgMeasureScreen({
    super.key,
    this.onStartStop = unavailableEcgControl,
    this.sampleStream,
    this.sampleRateHz = 0,
    this.targetSeconds = 30,
    this.ruleVersion = kEcgRuleVersionUnknown,
    this.onFinished,
  });

  /// `true` starts, `false` stops. Defaults to an honest failure.
  final EcgControlCallback onStartStop;

  /// Batched samples in millivolts emitted by the native/BLE layer.
  final Stream<List<double>>? sampleStream;
  final double sampleRateHz;
  final int targetSeconds;
  final String ruleVersion;
  final ValueChanged<EcgSession>? onFinished;

  @override
  State<EcgMeasureScreen> createState() => _EcgMeasureScreenState();
}

class _EcgMeasureScreenState extends State<EcgMeasureScreen> {
  final List<double> _samples = <double>[];
  StreamSubscription<List<double>>? _subscription;
  bool _running = false;
  bool _busy = false;
  bool _hasStream = false;
  String? _message;
  EcgSession? _lastSession;

  @override
  void initState() {
    super.initState();
    final stream = widget.sampleStream;
    if (stream != null) {
      _hasStream = true;
      _subscription = stream.listen(_onSamples, onError: (Object error) {
        if (mounted) setState(() => _message = 'Sample stream error: $error');
      });
    }
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  void _onSamples(List<double> batch) {
    if (!mounted || !_running) return;
    if (batch.isEmpty) return;
    setState(() => _samples.addAll(batch));
  }

  double get _progress {
    final target = widget.sampleRateHz * widget.targetSeconds;
    if (target <= 0 || _samples.isEmpty) return 0;
    return (_samples.length / target).clamp(0.0, 1.0);
  }

  Future<void> _toggle() async {
    if (_busy) return;
    final start = !_running;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await widget.onStartStop(start);
      if (!mounted) return;
      setState(() {
        _running = start;
        if (start) {
          _samples.clear();
        } else {
          _lastSession = EcgSession(
            id: DateTime.now().microsecondsSinceEpoch.toString(),
            startedAt: DateTime.now(),
            samples: List<double>.unmodifiable(_samples),
            sampleRateHz: widget.sampleRateHz,
            ruleVersion: widget.ruleVersion,
            source: _hasStream ? 'injected sample stream' : kEcgUnavailableMessage,
          );
        }
      });
      final finished = _lastSession;
      if (!start && finished != null) {
        final callback = widget.onFinished;
        if (callback != null) {
          callback(finished);
        } else if (mounted) {
          Navigator.of(context).push(CupertinoPageRoute<void>(
            builder: (_) => EcgResultScreen(session: finished),
          ));
        }
      }
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _running = false;
        _message = error is UnsupportedError
            ? error.message
            : 'ECG control failed: $error';
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = _busy
        ? 'Contacting band…'
        : _running
            ? 'Recording'
            : _lastSession != null
                ? 'Finished'
                : 'Ready';
    return IosPage(
      title: 'ECG measure',
      slivers: <Widget>[
        SliverToBoxAdapter(
          child: IosSection(
            title: 'Live waveform',
            child: EcgWaveform(samples: _samples),
          ),
        ),
        SliverToBoxAdapter(
          child: IosSection(
            title: 'Progress',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                ClipRRect(
                  borderRadius: BorderRadius.circular(IosRadius.pill),
                  child: SizedBox(
                    height: 6,
                    child: Container(
                      color: IosColor.fill(context),
                      alignment: Alignment.centerLeft,
                      child: FractionallySizedBox(
                        widthFactor: _progress,
                        child: Container(color: IosColor.red),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: IosSpace.xs),
                Text(
                  _samples.isEmpty
                      ? 'No samples received'
                      : '${_samples.length} samples · ${_progress.roundPercent()}% captured',
                  style: IosType.footnote
                      .copyWith(color: IosColor.secondary(context)),
                ),
              ],
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: IosSection(
            title: 'Session',
            children: <Widget>[
              IosRow(title: 'Status', value: status),
              IosRow(
                  title: 'Sample rate',
                  value: widget.sampleRateHz > 0
                      ? '${widget.sampleRateHz.toStringAsFixed(0)} Hz'
                      : '—',
                  subtitle: 'Set by the acquisition transport'),
              IosRow(
                  title: 'Source',
                  value: _hasStream ? 'Injected stream' : 'None',
                  subtitle: _hasStream
                      ? null
                      : kEcgUnavailableMessage,
                  isLast: true),
            ],
          ),
        ),
        if (_message != null)
          SliverToBoxAdapter(
            child: IosSection(
              child: Text(_message!,
                  style: IosType.body.copyWith(color: IosColor.red)),
            ),
          ),
        SliverToBoxAdapter(
          child: IosSection(
            child: IosButton(
              expanded: true,
              label: _busy
                  ? 'Please wait…'
                  : _running
                      ? 'Stop measurement'
                      : 'Start measurement',
              onPressed: _busy ? () {} : _toggle,
            ),
          ),
        ),
        const SliverToBoxAdapter(child: _EcgFootnote(kEcgDisclaimer)),
      ],
    );
  }
}

extension on double {
  int roundPercent() => (this * 100).round();
}

// ---------------------------------------------------------------------------
// Result
// ---------------------------------------------------------------------------

class EcgResultScreen extends StatelessWidget {
  const EcgResultScreen({super.key, required this.session, this.onHistory});

  final EcgSession session;
  final VoidCallback? onHistory;

  @override
  Widget build(BuildContext context) {
    return IosPage(
      title: 'ECG result',
      slivers: <Widget>[
        SliverToBoxAdapter(
          child: IosSection(
            title: 'Waveform',
            child: EcgWaveform(samples: session.samples),
          ),
        ),
        SliverToBoxAdapter(
          child: IosSection(
            title: 'Derived values',
            children: <Widget>[
              IosRow(
                title: 'Recording length',
                value: '${session.duration.inSeconds} s',
                subtitle: '${session.sampleCount} samples',
              ),
              IosRow(
                title: 'QTC',
                value: session.qtcMs == null ? '—' : '${session.qtcMs!.round()} ms',
                subtitle: 'Not computed without a validated QT interval',
              ),
              IosRow(
                title: 'RMSSD',
                value:
                    session.rmssdMs == null ? '—' : '${session.rmssdMs!.round()} ms',
                subtitle: 'Derived from R–R intervals, estimated',
              ),
              IosRow(
                title: 'SDNN',
                value:
                    session.sdnnMs == null ? '—' : '${session.sdnnMs!.round()} ms',
                subtitle: 'Derived from R–R intervals, estimated',
                isLast: true,
              ),
            ],
          ),
        ),
        SliverToBoxAdapter(
          child: IosSection(
            title: 'Risk state',
            children: <Widget>[
              IosRow(
                title: 'Estimate',
                value: session.riskLabel,
                subtitle: 'Provider mode · never a clinical result',
                valueColor: session.risk == EcgRiskStatus.estimated
                    ? IosColor.orange
                    : IosColor.secondary(context),
              ),
              IosRow(
                title: 'Rule version',
                value: session.ruleVersion,
                subtitle: 'Version of the estimation rules, if any',
              ),
              IosRow(
                title: 'Source',
                value: session.source,
                isLast: true,
              ),
            ],
          ),
        ),
        const SliverToBoxAdapter(child: _EcgFootnote(kEcgDisclaimer)),
        if (onHistory != null)
          SliverToBoxAdapter(
            child: IosSection(
              child: SizedBox(
                height: 50,
                child: CupertinoButton(
                  onPressed: onHistory,
                  child: Text('ECG history',
                      style: IosType.headline
                          .copyWith(color: IosColor.label(context))),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// History
// ---------------------------------------------------------------------------

class EcgHistoryScreen extends StatelessWidget {
  const EcgHistoryScreen({super.key, this.sessions = const <EcgSession>[], this.onOpen});

  final List<EcgSession> sessions;
  final ValueChanged<EcgSession>? onOpen;

  void _open(BuildContext context, EcgSession session) {
    final callback = onOpen;
    if (callback != null) {
      callback(session);
      return;
    }
    Navigator.of(context).push(CupertinoPageRoute<void>(
      builder: (_) => EcgResultScreen(session: session),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return IosPage(
      title: 'ECG history',
      slivers: <Widget>[
        SliverToBoxAdapter(
          child: IosSection(
            title: 'Recordings',
            child: sessions.isEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(vertical: IosSpace.lg),
                    child: Text(
                      'No ECG sessions recorded on this device. '
                      'Captured recordings appear here when an acquisition '
                      'source is connected.',
                      textAlign: TextAlign.center,
                      style: IosType.subhead
                          .copyWith(color: IosColor.secondary(context)),
                    ),
                  )
                : Column(
                    children: <Widget>[
                      for (var i = 0; i < sessions.length; i++)
                        IosRow(
                          title: '${sessions[i].startedAt}',
                          subtitle:
                              '${sessions[i].duration.inSeconds} s · ${sessions[i].sampleCount} samples',
                          value: sessions[i].riskLabel,
                          showChevron: true,
                          isLast: i == sessions.length - 1,
                          onTap: () => _open(context, sessions[i]),
                        ),
                    ],
                  ),
          ),
        ),
        const SliverToBoxAdapter(child: _EcgFootnote(kEcgDisclaimer)),
      ],
    );
  }
}
