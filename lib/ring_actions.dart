import 'package:flutter/services.dart';

/// Phone-side actions the ring can trigger.
///
/// Each API is a thin, graceful facade over a native MethodChannel: on a
/// platform without the plugin the call reports failure instead of throwing,
/// so ring events can never crash the app.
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

/// Camera page the ring's shutter gesture drives. The native side owns the
/// preview; the ring only asks to open, shoot and close.
class CameraApi {
  CameraApi._();

  static const MethodChannel _channel = MethodChannel('com.h59.h59/camera');

  /// Open the in-app camera page. False when the phone has no camera or the
  /// user denied the permission.
  static Future<bool> open() async {
    try {
      return await _channel.invokeMethod<bool>('open') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Take one photo with the open camera.
  static Future<bool> capture() async {
    try {
      return await _channel.invokeMethod<bool>('capture') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Close the camera page.
  static Future<void> finish() async {
    try {
      await _channel.invokeMethod<void>('finish');
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
  }
}
