import 'package:flutter_test/flutter_test.dart';
import 'package:h59/gps_tracking.dart';

/// Pure bridge tests only: no MethodChannel, EventChannel, platform or network.
void main() {
  group('native fix parsing', () {
    test('valid map becomes a point at the device timestamp', () {
      final event = <Object?, Object?>{
        'lat': 28.6139,
        'lon': 77.2090,
        'altitude': 216.5,
        'accuracy': 4.0,
        'speed': 1.7,
        'timestampMs': 1764000000000,
      };
      final fix = GpsFix.fromMap(event);
      expect(fix, isNotNull);
      expect(fix!.altitude, 216.5);
      expect(fix.accuracy, 4.0);
      expect(fix.speed, 1.7);
      final point = parseGpsEvent(event);
      expect(point, isNotNull);
      expect(point!.latitude, closeTo(28.6139, 1e-9));
      expect(point.longitude, closeTo(77.209, 1e-9));
      expect(
        point.time.toUtc().toIso8601String(),
        '2025-11-24T16:00:00.000Z',
      );
    });

    test('integer coordinates and double timestamp are accepted', () {
      final point = parseGpsEvent(<String, dynamic>{
        'lat': 10,
        'lon': -20,
        'timestampMs': 1764000000000.0,
      });
      expect(point, isNotNull);
      expect(point!.latitude, 10);
      expect(point.longitude, -20);
    });

    test('missing optional measurements stay null, never zero', () {
      final fix = GpsFix.fromMap(<Object?, Object?>{
        'lat': 0.0,
        'lon': 0.0, // (0, 0) is a real fix, not a fabricated sentinel.
        'timestampMs': 1,
      });
      expect(fix, isNotNull);
      expect(fix!.altitude, isNull);
      expect(fix.accuracy, isNull);
      expect(fix.speed, isNull);
    });

    test('invalid maps produce null — no fix at (0, 0)', () {
      final invalid = <Object?>[
        null,
        'not a map',
        <Object?, Object?>{},
        <Object?, Object?>{'lat': 1.0, 'timestampMs': 2},
        <Object?, Object?>{'lon': 2.0, 'timestampMs': 2},
        <Object?, Object?>{'lat': 91.0, 'lon': 0.0, 'timestampMs': 2},
        <Object?, Object?>{'lat': 0.0, 'lon': -181.0, 'timestampMs': 2},
        <Object?, Object?>{'lat': 0.0, 'lon': 0.0, 'timestampMs': 0},
        <Object?, Object?>{'lat': double.nan, 'lon': 0.0, 'timestampMs': 2},
        <Object?, Object?>{'lat': 0.0, 'lon': 0.0, 'timestampMs': double.infinity},
      ];
      for (final event in invalid) {
        expect(parseGpsEvent(event), isNull, reason: 'event: $event');
      }
    });
  });

  group('source and status logic', () {
    test('native channel wins over an injected stream', () {
      expect(
        gpsBridgeStatus(nativeAvailable: true, hasInjectedStream: true),
        GpsSource.foregroundService,
      );
      expect(
        gpsBridgeStatus(nativeAvailable: false, hasInjectedStream: true),
        GpsSource.dartOnly,
      );
      expect(
        gpsBridgeStatus(nativeAvailable: false, hasInjectedStream: false),
        GpsSource.unavailable,
      );
    });

    test('labels never claim background recording for Dart-only', () {
      expect(gpsSourceLabel(GpsSource.foregroundService), contains('Foreground'));
      expect(
        gpsSourceLabel(GpsSource.dartOnly),
        kGpsDartOnlySourceLabel,
      );
      expect(gpsSourceLabel(GpsSource.dartOnly), contains('no background'));
      expect(gpsSourceLabel(GpsSource.unavailable), kGpsNoSourceLabel);
    });

    test('status combines run state and source', () {
      expect(
        gpsStatusLabel(GpsSource.foregroundService,
            running: true, paused: false),
        contains('Tracking · Foreground service'),
      );
      expect(
        gpsStatusLabel(GpsSource.dartOnly, running: true, paused: false),
        contains('Tracking · Dart-only'),
      );
      expect(
        gpsStatusLabel(GpsSource.dartOnly, running: true, paused: true),
        contains('Paused · Dart-only'),
      );
      expect(
        gpsStatusLabel(GpsSource.dartOnly, running: false, paused: false),
        contains('Ready · Dart-only'),
      );
      // With no source at all, the clock may run but the status stays honest.
      expect(
        gpsStatusLabel(GpsSource.unavailable, running: true, paused: false),
        kGpsNoSourceLabel,
      );
    });
  });

  group('start outcome', () {
    test('permission denial is distinct and fails closed', () {
      final denied = GpsStartResult.failed(kGpsPermissionDeniedCode);
      expect(denied.ok, isFalse);
      expect(gpsStartMessage(denied), contains('No tracking started'));
      expect(gpsStartMessage(denied), contains('permission denied'));
    });

    test('a requested permission dialog is not reported as a started service', () {
      final asked = GpsStartResult.failed(kGpsPermissionRequestedCode);
      expect(asked.ok, isFalse);
      expect(gpsStartMessage(asked), contains('tap Start again'));
      expect(gpsStartMessage(asked), contains('No tracking started'));
    });

    test('notification denial and unknown errors are honest', () {
      final noNotification = GpsStartResult.failed(kGpsNotificationDeniedCode);
      expect(gpsStartMessage(noNotification), contains('foreground service'));
      final unknown = GpsStartResult.failed('START_FAILED');
      expect(gpsStartMessage(unknown), contains('unavailable'));
      expect(gpsStartMessage(unknown), contains('No tracking started'));
    });

    test('accepted result has no error message', () {
      expect(GpsStartResult.accepted.ok, isTrue);
      expect(gpsStartMessage(GpsStartResult.accepted), isEmpty);
    });
  });
}
