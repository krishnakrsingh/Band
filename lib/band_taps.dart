import 'dart:async';

/// How many taps the band reported inside one burst window.
enum TapBurst { single, double, triple }

extension TapBurstLabel on TapBurst {
  String get label => switch (this) {
        TapBurst.single => 'Single tap',
        TapBurst.double => 'Double tap',
        TapBurst.triple => 'Triple tap',
      };
}

/// What the phone does when a tap burst is recognised.
enum TapActionKind {
  /// Do whatever the band's own gesture state asked for (camera, manual
  /// heart rate, …). This is the default for a single tap so the verified
  /// on-air behaviour is preserved without configuration.
  followBand,

  /// Do nothing (explicitly off).
  nothing,

  /// Launch the phone's own camera app.
  camera,

  /// One spot heart-rate measurement through the band.
  manualHeartRate,

  /// Toggle the phone's torch.
  flashlight,

  /// Play/pause whatever media is active on the phone.
  mediaPlayPause,

  /// Launch an installed app by package name.
  openApp,

  /// Call a number (direct call when allowed, otherwise the dialer).
  quickCall,
}

/// One mapped action: a kind plus the argument it needs (package or number).
class TapAction {
  const TapAction(this.kind, {this.argument = ''});

  final TapActionKind kind;
  final String argument;

  static const TapAction followBand = TapAction(TapActionKind.followBand);
  static const TapAction nothing = TapAction(TapActionKind.nothing);
  static const TapAction camera = TapAction(TapActionKind.camera);
  static const TapAction flashlight = TapAction(TapActionKind.flashlight);
  static const TapAction manualHeartRate =
      TapAction(TapActionKind.manualHeartRate);
  static const TapAction mediaPlayPause =
      TapAction(TapActionKind.mediaPlayPause);

  bool get isNothing => kind == TapActionKind.nothing;

  /// Stable key used by the settings map.
  String get storageKey => kind.name;

  /// Stored form: `kind` or `kind:argument`, e.g. `openApp:com.instagram.android`.
  String encode() {
    switch (kind) {
      case TapActionKind.openApp:
      case TapActionKind.quickCall:
        return '${kind.name}:$argument';
      default:
        return kind.name;
    }
  }

  static TapAction decode(String? raw) {
    if (raw == null || raw.isEmpty) return nothing;
    final int colon = raw.indexOf(':');
    final String name = colon < 0 ? raw : raw.substring(0, colon);
    final String argument = colon < 0 ? '' : raw.substring(colon + 1);
    for (final kind in TapActionKind.values) {
      if (kind.name != name) continue;
      if (kind == TapActionKind.openApp || kind == TapActionKind.quickCall) {
        if (argument.isEmpty) return nothing;
        return TapAction(kind, argument: argument);
      }
      return TapAction(kind);
    }
    return nothing;
  }

  /// Human label for the UI. [apps] maps package name → display label.
  String label([Map<String, String> apps = const <String, String>{}]) {
    switch (kind) {
      case TapActionKind.followBand:
        return 'Band default';
      case TapActionKind.nothing:
        return 'Nothing';
      case TapActionKind.camera:
        return 'Camera app';
      case TapActionKind.manualHeartRate:
        return 'Manual heart rate';
      case TapActionKind.flashlight:
        return 'Flashlight';
      case TapActionKind.mediaPlayPause:
        return 'Play / pause media';
      case TapActionKind.openApp:
        return apps[argument] ?? argument;
      case TapActionKind.quickCall:
        return 'Call $argument';
    }
  }

  @override
  bool operator ==(Object other) =>
      other is TapAction && other.kind == kind && other.argument == argument;

  @override
  int get hashCode => Object.hash(kind, argument);
}

/// Turns the band's per-press frames into a burst count.
///
/// Observed on air: cmd 0x02 action-1 frames arrived one per press for gaps of
/// 750 ms and 988 ms; faster gaps were not captured. Every [tap] call is one
/// press — the caller feeds only the NUS camera-action channel and never a
/// same-channel time dedupe, which would merge genuinely rapid taps. A burst
/// ends after [window] with no further tap; more than three taps report as
/// triple. There is no count-down or per-burst metadata in the protocol, so
/// the window is the only boundary the phone can offer.
class TapCounter {
  TapCounter({
    required this.onBurst,
    this.onTap,
    this.window = const Duration(milliseconds: 800),
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final void Function(TapBurst burst, int? gesture) onBurst;

  /// Called for each counted press with the running count and the gap since
  /// the previous press (0 for the first). Lets the UI show the burst forming
  /// instead of only announcing it after the window closes.
  final void Function(int count, int gapMs)? onTap;
  final Duration window;
  final DateTime Function() _now;

  int _taps = 0;
  int? _gesture;
  DateTime? _lastTapAt;
  Timer? _timer;

  /// Taps seen in the burst that has not been reported yet.
  int get pendingTaps => _taps;

  /// Records one band press. [gesture] is the band's own gesture state when it
  /// sent one (null for a plain press).
  void tap({int? gesture}) {
    final DateTime at = _now();
    final DateTime? last = _lastTapAt;
    final int gapMs = last == null ? 0 : at.difference(last).inMilliseconds;
    _taps = _taps >= 3 ? 3 : _taps + 1;
    _lastTapAt = at;
    if (gesture != null) _gesture = gesture;
    _timer?.cancel();
    _timer = Timer(window, _resolve);
    onTap?.call(_taps, gapMs);
  }

  void _resolve() {
    final int taps = _taps;
    final int? gesture = _gesture;
    _taps = 0;
    _gesture = null;
    _lastTapAt = null;
    if (taps <= 0) return;
    onBurst(
      switch (taps) {
        1 => TapBurst.single,
        2 => TapBurst.double,
        _ => TapBurst.triple,
      },
      gesture,
    );
  }

  /// Drop an un-reported burst (e.g. the band disconnected mid-burst).
  void cancel() {
    _timer?.cancel();
    _timer = null;
    _taps = 0;
    _gesture = null;
    _lastTapAt = null;
  }

  void dispose() {
    _timer?.cancel();
    _timer = null;
    _taps = 0;
    _gesture = null;
    _lastTapAt = null;
  }
}
