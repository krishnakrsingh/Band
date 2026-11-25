import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/services.dart';

/// Numeric push type bytes understood by the band protocol (mirrors Kotlin PushTypes).
/// Only the byte and the constant payload "h59" are ever sent to the band.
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

  const PushEvent({
    required this.kind,
    this.type,
    this.ts = 0,
    this.state,
    this.source,
    this.dnd = false,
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
    );
  }

  @override
  String toString() =>
      'PushEvent(kind: ${kind.name}, type: $type, ts: $ts, '
      'state: $state, source: $source, dnd: $dnd)';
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
    this.enabled = true,
  });

  factory PushStatus.fromMap(Map<Object?, Object?> map) {
    return PushStatus(
      notificationAccess: map['notificationAccess'] == true,
      phoneGranted: map['phoneGranted'] == true,
      smsGranted: map['smsGranted'] == true,
      sendSmsGranted: map['sendSmsGranted'] == true,
      listenerConnected: map['listenerConnected'] == true,
      enabled: map['enabled'] != false,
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
    return _events.receiveBroadcastStream().map<PushEvent>(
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
      return await _method.invokeMethod<bool>('openNotificationSettings') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Alias matching the native/plan naming.
  static Future<bool> openNotificationAccessSettings() =>
      openNotificationSettings();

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
      return await _method.invokeMethod<bool>('sendQuickReply', <String, Object?>{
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
