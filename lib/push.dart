import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/services.dart';

/// Numeric push type bytes understood by the band protocol (mirrors Kotlin PushTypes).
/// Only the category byte is ever sent to the band (see [BandPushBridge]).
class PushType {
  static const int call = 0x00;
  static const int sms = 0x01;
  static const int qq = 0x02;
  static const int wechat = 0x03;
  static const int phoneAction = 0x04;
  static const int facebook = 0x05;
  static const int whatsapp = 0x06;
  static const int twitter = 0x07;
  static const int skype = 0x08;
  static const int line = 0x09;
  static const int linkedin = 0x0a;
  static const int instagram = 0x0b;
  static const int tim = 0x0c;
  static const int snapchat = 0x0d;
  static const int other = 0x0e;

  PushType._();
}

/// One band-notification category rule. [label] is a stable display name —
/// never a package name; no notification text is ever sent to the band, only
/// this category's type byte (see [BandPushBridge]).
class PushCategory {
  const PushCategory(this.type, this.label);
  final int type;
  final String label;
}

/// All categories the band can buzz for, in vendor order (`PushTypes.kt`).
const List<PushCategory> kPushCategories = <PushCategory>[
  PushCategory(PushType.call, 'Calls'),
  PushCategory(PushType.sms, 'SMS'),
  PushCategory(PushType.qq, 'QQ'),
  PushCategory(PushType.wechat, 'WeChat'),
  PushCategory(PushType.phoneAction, 'Phone actions'),
  PushCategory(PushType.facebook, 'Facebook'),
  PushCategory(PushType.whatsapp, 'WhatsApp'),
  PushCategory(PushType.twitter, 'Twitter'),
  PushCategory(PushType.skype, 'Skype'),
  PushCategory(PushType.line, 'LINE'),
  PushCategory(PushType.linkedin, 'LinkedIn'),
  PushCategory(PushType.instagram, 'Instagram'),
  PushCategory(PushType.tim, 'TIM'),
  PushCategory(PushType.snapchat, 'Snapchat'),
  PushCategory(PushType.other, 'Other apps'),
];

/// Categories on by default (mirrors `CategoryPrefs.DEFAULT_ENABLED`).
const Set<int> kPushDefaultEnabled = <int>{
  PushType.call,
  PushType.sms,
  PushType.qq,
  PushType.wechat,
  PushType.facebook,
  PushType.whatsapp,
  PushType.other,
};

/// Testable seam: everything the push-rules screen needs from the native side.
abstract class PushRulesGateway {
  Future<PushStatus> status();
  Future<Map<int, bool>> categories();
  Future<void> setCategoryEnabled(int type, bool enabled);
  Future<void> start();
  Future<void> stop();
  Future<bool> openNotificationSettings();
  Future<bool> requestPhonePermissions();
  Future<bool> openAppSettings();
}

/// Production gateway delegating to the static [PushApi] channel facade.
class NativePushGateway implements PushRulesGateway {
  const NativePushGateway();

  @override
  Future<PushStatus> status() => PushApi.status();

  @override
  Future<Map<int, bool>> categories() => PushApi.categories();

  @override
  Future<void> setCategoryEnabled(int type, bool enabled) =>
      PushApi.setCategoryEnabled(type, enabled: enabled);

  @override
  Future<void> start() => PushApi.start();

  @override
  Future<void> stop() => PushApi.stop();

  @override
  Future<bool> openNotificationSettings() => PushApi.openNotificationSettings();

  @override
  Future<bool> requestPhonePermissions() => PushApi.requestPhonePermissions();

  @override
  Future<bool> openAppSettings() => PushApi.openAppSettings();
}

/// Metadata-only mirror of a native capture event.
///
/// Never contains notification text, SMS bodies, caller numbers or raw package
/// names — [source] is a stable category label such as `whatsapp`.
enum PushKind { listener, notification, call, sms }

class PushEvent {
  final PushKind kind;
  final int? type;
  final int ts;
  final String? state;
  final String? source;
  final bool dnd;

  /// True when the band should buzz for this event: the master switch is on,
  /// the category is enabled and the phone is not in do-not-disturb. Decided
  /// natively, where those three facts live, so the Dart side never re-guesses.
  final bool buzz;

  const PushEvent({
    required this.kind,
    this.type,
    this.ts = 0,
    this.state,
    this.source,
    this.dnd = false,
    this.buzz = false,
  });

  factory PushEvent.fromMap(Map<Object?, Object?> map) {
    return PushEvent(
      kind: PushKind.values.firstWhere(
        (e) => e.name == map['kind'],
        orElse: () => PushKind.notification,
      ),
      type: (map['type'] as num?)?.toInt(),
      ts: (map['ts'] as num?)?.toInt() ?? 0,
      state: map['state'] as String?,
      source: map['source'] as String?,
      dnd: map['dnd'] as bool? ?? false,
      buzz: map['buzz'] == true,
    );
  }

  @override
  String toString() => 'PushEvent(kind: ${kind.name}, type: $type, ts: $ts, '
      'state: $state, source: $source, dnd: $dnd, buzz: $buzz)';
}

/// Turns captured push events into band haptics over the app's own BLE link.
///
/// The only value ever sent is [PushEvent.type] — a category byte. Text,
/// titles, senders and package names never exist in a [PushEvent], so they
/// cannot leak even by accident.
class BandPushBridge {
  BandPushBridge({required this.send});

  /// Writes the category frame over the band link; true when the write was
  /// accepted by the GATT stack.
  final Future<bool> Function(int type) send;

  Future<void> handle(PushEvent event) async {
    if (!event.buzz) return;
    final type = event.type;
    if (type == null) return;
    await send(type);
  }
}

/// Snapshot of native permission / listener state returned by `getStatus`.
class PushStatus {
  final bool notificationAccess;
  final bool phoneGranted;
  final bool smsGranted;
  final bool sendSmsGranted;
  final bool listenerConnected;
  final bool enabled;

  const PushStatus({
    this.notificationAccess = false,
    this.phoneGranted = false,
    this.smsGranted = false,
    this.sendSmsGranted = false,
    this.listenerConnected = false,
    this.enabled = false,
  });

  factory PushStatus.fromMap(Map<Object?, Object?> map) {
    return PushStatus(
      notificationAccess: map['notificationAccess'] == true,
      phoneGranted: map['phoneGranted'] == true,
      smsGranted: map['smsGranted'] == true,
      sendSmsGranted: map['sendSmsGranted'] == true,
      listenerConnected: map['listenerConnected'] == true,
      // Native is authoritative; a missing/false field must not mean enabled.
      enabled: map['enabled'] == true,
    );
  }
}

/// Dart facade over the native Android capture components.
///
/// All methods are graceful no-ops on non-Android platforms or when the native
/// plugin is not registered, so this file is safe to import from shared UI code.
class PushApi {
  PushApi._();

  static const MethodChannel _method = MethodChannel('com.h59.h59/push');
  static const EventChannel _events = EventChannel('com.h59.h59/push_events');

  static bool get isSupported {
    try {
      return Platform.isAndroid;
    } catch (_) {
      return false;
    }
  }

  /// Metadata-only event stream. Buffer flush is handled natively.
  static Stream<PushEvent> get events {
    if (!isSupported) return Stream<PushEvent>.empty();
    return _events
        .receiveBroadcastStream()
        .where((dynamic e) => e is Map<Object?, Object?>)
        .map<PushEvent>(
          (dynamic e) => PushEvent.fromMap(e as Map<Object?, Object?>),
        );
  }

  /// Full state snapshot (notification access, phone/SMS grants, listener, master switch).
  static Future<PushStatus> status() async {
    if (!isSupported) return const PushStatus();
    try {
      final dynamic value = await _method.invokeMethod<dynamic>('getStatus');
      return PushStatus.fromMap(
        (value as Map<Object?, Object?>?) ?? const <Object?, Object?>{},
      );
    } on MissingPluginException {
      return const PushStatus();
    } on PlatformException {
      return const PushStatus();
    }
  }

  /// `true` only if the user granted notification-listener access in Settings.
  static Future<bool> hasNotificationAccess() async {
    if (!isSupported) return false;
    try {
      return await _method.invokeMethod<bool>('hasNotificationAccess') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Opens the system notification-access screen (detail page on API 30+).
  static Future<bool> openNotificationSettings() async {
    if (!isSupported) return false;
    try {
      return await _method.invokeMethod<bool>('openNotificationSettings') ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Alias matching the native/plan naming.
  static Future<bool> openNotificationAccessSettings() =>
      openNotificationSettings();

  /// Shows the Android runtime dialog for the optional call/SMS permissions.
  /// Returns true only when everything was already granted; false means the
  /// dialog was shown (re-check [status] after the user answers).
  static Future<bool> requestPhonePermissions() async {
    if (!isSupported) return false;
    try {
      return await _method.invokeMethod<bool>('requestPhonePermissions') ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Opens this app's Android settings page (for permanently denied grants).
  static Future<bool> openAppSettings() async {
    if (!isSupported) return false;
    try {
      return await _method.invokeMethod<bool>('openAppSettings') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Enable capture + haptics and refresh call state.
  static Future<void> start() async {
    if (!isSupported) return;
    try {
      await _method.invokeMethod<void>('start');
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
  }

  /// Suspend capture haptics (metadata mirroring continues).
  static Future<void> stop() async {
    if (!isSupported) return;
    try {
      await _method.invokeMethod<void>('stop');
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
  }

  /// Current per-category switches from native `CategoryPrefs`, keyed by
  /// [PushType] byte. Empty map on non-Android / missing plugin — the UI then
  /// shows the documented defaults instead of guessing.
  static Future<Map<int, bool>> categories() async {
    if (!isSupported) return <int, bool>{};
    try {
      final dynamic value =
          await _method.invokeMethod<dynamic>('getCategories');
      final raw = (value as Map<Object?, Object?>?)?['categories']
          as Map<Object?, Object?>?;
      if (raw == null) return <int, bool>{};
      // Native currently sends string keys, but tolerate ints and skip any
      // malformed entry instead of throwing (which left the UI on a spinner).
      final out = <int, bool>{};
      for (final e in raw.entries) {
        final key = e.key;
        final type = key is int ? key : int.tryParse('$key');
        if (type == null) continue;
        out[type] = e.value == true;
      }
      return out;
    } on MissingPluginException {
      return <int, bool>{};
    } on PlatformException {
      return <int, bool>{};
    } catch (_) {
      // A bad payload must degrade to documented defaults, not a hang.
      return <int, bool>{};
    }
  }

  static Future<void> setCategoryEnabled(
    int type, {
    bool enabled = true,
  }) async {
    if (!isSupported) return;
    try {
      await _method.invokeMethod<void>('setCategoryEnabled', <String, Object?>{
        'type': type,
        'enabled': enabled,
      });
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
  }

  /// User-initiated quick reply. The text is sent by SmsManager; it is never
  /// pushed to the band.
  static Future<bool> sendQuickReply(String number, String text) async {
    if (!isSupported) return false;
    try {
      return await _method
              .invokeMethod<bool>('sendQuickReply', <String, Object?>{
            'number': number,
            'text': text,
          }) ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }
}
