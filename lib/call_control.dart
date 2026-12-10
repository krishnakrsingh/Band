// Band-button call control: when the band sends a call event (cmd 0x11
// PHONE_NOTIFY, or a 0x73 touch-gesture type 6), we answer/reject the phone
// call via the native `com.h59.h59/callcontrol` channel (TelecomManager,
// gated on ANSWER_PHONE_CALLS — same approach as QWatch Pro's `A9.e.c()`).
// The API is injectable so tests can fake it; results are always honest
// (false = no permission / no ringing call, surfaced as a toast).
import 'package:flutter/services.dart';

import 'protocol.dart';

abstract class CallControlApi {
  Future<bool> hasPermission();
  Future<int> callState(); // 0 idle, 1 ringing, 2 offhook
  Future<bool> answer();
  Future<bool> reject();
  Future<bool> openAppSettings();
}

/// Acts on a decoded band call action. Returns a human-readable result for
/// the toast, never silently. Top-level (not a default method) so test fakes
/// can implement the small interface with `implements`.
Future<String> actOnCallAction(
    CallControlApi api, PhoneCallAction action) async {
  switch (action) {
    case PhoneCallAction.answer:
      final ok = await api.answer();
      return ok
          ? 'Band button: answered the call'
          : 'Band button: answer failed (no ANSWER_PHONE_CALLS permission or no ringing call)';
    case PhoneCallAction.reject:
    case PhoneCallAction.endActive:
      final ok = await api.reject();
      return ok
          ? 'Band button: rejected/ended the call'
          : 'Band button: reject failed (no ANSWER_PHONE_CALLS permission or no active call)';
    case PhoneCallAction.unknown:
      return 'Band sent an unknown call action — ignored';
  }
}

class MethodChannelCallControl implements CallControlApi {
  MethodChannelCallControl([MethodChannel? channel])
      : _channel = channel ?? const MethodChannel('com.h59.h59/callcontrol');

  final MethodChannel _channel;

  Future<T> _safe<T>(Future<T?> Function() call, T fallback) async {
    try {
      return (await call()) ?? fallback;
    } on MissingPluginException {
      return fallback;
    } on PlatformException {
      return fallback;
    }
  }

  @override
  Future<bool> hasPermission() =>
      _safe(() => _channel.invokeMethod<bool>('hasPermission'), false);

  @override
  Future<int> callState() =>
      _safe(() => _channel.invokeMethod<int>('callState'), 0);

  @override
  Future<bool> answer() =>
      _safe(() => _channel.invokeMethod<bool>('answer'), false);

  @override
  Future<bool> reject() =>
      _safe(() => _channel.invokeMethod<bool>('reject'), false);

  @override
  Future<bool> openAppSettings() =>
      _safe(() => _channel.invokeMethod<bool>('openAppSettings'), false);
}
