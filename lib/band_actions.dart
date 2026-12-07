import 'package:flutter/services.dart';

/// Phone-side actions the band can trigger.
///
/// Each API is a thin, graceful facade over a native MethodChannel: on a
/// platform without the plugin the call reports failure instead of throwing,
/// so band events can never crash the app.
class FindPhoneApi {
  FindPhoneApi._();

  static const MethodChannel _channel = MethodChannel('com.h59.h59/findphone');

  /// Ring the phone (alarm ringtone + vibration) until [stop].
  static Future<bool> start() async {
    try {
      return await _channel.invokeMethod<bool>('start') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  static Future<void> stop() async {
    try {
      await _channel.invokeMethod<void>('stop');
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
  }
}

/// One launchable app on the phone, as reported by the native side.
class LaunchableApp {
  const LaunchableApp({required this.package, required this.label});

  final String package;
  final String label;
}

/// Phone actions an action-button burst can run. Every call reports the real
/// result (or a graceful failure on a platform without the plugin); nothing
/// here pretends an action happened.
class ActionButtonApi {
  ActionButtonApi._();

  static const MethodChannel _channel =
      MethodChannel('com.h59.h59/actionbutton');

  /// Toggle the torch. Returns the new state, or null when the phone has no
  /// flash unit or the camera service refused.
  static Future<bool?> toggleFlashlight() async {
    try {
      return await _channel.invokeMethod<bool>('toggleFlashlight');
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// Launch [package]. True only when the launcher intent was actually sent.
  static Future<bool> openApp(String package) async {
    try {
      return await _channel
              .invokeMethod<bool>('openApp', <String, Object?>{
            'package': package,
          }) ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Play/pause the active media session. True when the key events were sent.
  static Future<bool> mediaPlayPause() async {
    try {
      return await _channel.invokeMethod<bool>('mediaPlayPause') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Place a call to [number]. Result: `called` (direct call), `dialer`
  /// (dialer opened instead, permission missing), `no-number`, or `failed`.
  static Future<String> quickCall(String number) async {
    try {
      return await _channel.invokeMethod<String>('quickCall', <String, Object?>{
            'number': number,
          }) ??
          'failed';
    } on MissingPluginException {
      return 'failed';
    } on PlatformException {
      return 'failed';
    }
  }

  /// Installed apps that expose a launcher activity, sorted by label.
  static Future<List<LaunchableApp>> launchableApps() async {
    try {
      final List<Object?>? raw =
          await _channel.invokeMethod<List<Object?>>('listApps');
      if (raw == null) return const <LaunchableApp>[];
      return raw
          .whereType<Map<Object?, Object?>>()
          .map((Map<Object?, Object?> m) => LaunchableApp(
                package: '${m['package'] ?? ''}',
                label: '${m['label'] ?? ''}',
              ))
          .where((LaunchableApp a) =>
              a.package.isNotEmpty && a.label.isNotEmpty)
          .toList();
    } on MissingPluginException {
      return const <LaunchableApp>[];
    } on PlatformException {
      return const <LaunchableApp>[];
    }
  }

  /// Launch the phone's own camera app (still-image mode). True when an
  /// activity accepted the intent; no in-app preview or shutter exists.
  static Future<bool> openCamera() async {
    try {
      return await _channel.invokeMethod<bool>('openCamera') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Ask for CALL_PHONE so [quickCall] can place the call without a second
  /// tap. Returns true when the permission is already granted.
  static Future<bool> ensureCallPermission() async {
    try {
      return await _channel.invokeMethod<bool>('ensureCallPermission') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }
}
