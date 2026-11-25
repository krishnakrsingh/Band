import 'package:flutter_test/flutter_test.dart';
import 'package:h59/ecg.dart';
import 'package:h59/gps_tracking.dart';

void main() {
  group('ECG pure maths and honesty', () {
    test('empty intervals produce no derived values', () {
      final m = EcgDerivedMetrics.fromRrIntervalsMs(const <double>[]);
      expect(m.qtcMs, isNull);
      expect(m.rmssdMs, isNull);
      expect(m.sdnnMs, isNull);
    });

    test('RMSSD and SDNN are computed, QTc stays null (no invented metric)', () {
      final m =
          EcgDerivedMetrics.fromRrIntervalsMs(const <double>[800, 810, 790, 805]);
      expect(m.qtcMs, isNull);
      expect(m.rmssdMs, greaterThan(0));
      expect(m.sdnnMs, greaterThan(0));
    });

    test('single interval yields SDNN zero and no RMSSD', () {
      final m = EcgDerivedMetrics.fromRrIntervalsMs(const <double>[900]);
      expect(m.sdnnMs, closeTo(0, 1e-9));
      expect(m.rmssdMs, isNull);
    });

    test('session derives duration from sample rate and defaults to unavailable risk', () {
      final session = EcgSession(
        id: 'test',
        startedAt: DateTime.utc(2026, 1, 1),
        samples: List<double>.filled(250, 0.1),
        sampleRateHz: 250,
      );
      expect(session.duration, const Duration(seconds: 1));
      expect(session.sampleCount, 250);
      expect(session.risk, EcgRiskStatus.unavailable);
      expect(session.qtc, isNull);
      expect(ecgRiskLabel(session.risk).toLowerCase(), isNot(contains('diagnos')));
    });
  });

  group('GPS maths and TCX', () {
    test('Haversine distance for one degree of latitude is ~111.2 km', () {
      final a = GpsPoint(latitude: 0, longitude: 0, time: DateTime.utc(2026));
      final b = GpsPoint(latitude: 1, longitude: 0, time: DateTime.utc(2026));
      expect(haversineMeters(a, b), closeTo(111195, 200));
    });

    test('identical points have zero distance and no pace', () {
      final t = GpsPoint(latitude: 28.6, longitude: 77.2, time: DateTime.utc(2026));
      final track = GpsTrack(
        points: <GpsPoint>[t, t],
        duration: const Duration(seconds: 60),
      );
      expect(track.distanceMeters, closeTo(0, 1e-9));
      expect(track.paceSecondsPerKm, isNull);
    });

    test('two-point track computes positive distance and pace', () {
      final start = GpsPoint(latitude: 0, longitude: 0, time: DateTime.utc(2026));
      final end = GpsPoint(latitude: 0.001, longitude: 0, time: DateTime.utc(2026, 1, 1));
      final track = GpsTrack(
        points: <GpsPoint>[start, end],
        duration: const Duration(minutes: 5),
        sport: 'Trail & Run',
      );
      expect(track.distanceMeters, greaterThan(100));
      expect(track.paceSecondsPerKm, isNotNull);
      final tcx = gpsTrackToTcx(track);
      expect(tcx, contains('TrainingCenterDatabase'));
      expect(tcx, contains('Trackpoint'));
      // XML escaping of the sport name.
      expect(tcx, contains('Trail &amp; Run'));
    });

    test('empty track still produces valid TCX', () {
      final tcx = exportTcx(GpsTrack(points: const <GpsPoint>[]));
      expect(tcx, contains('TrainingCenterDatabase'));
      expect(tcx, contains('</TrainingCenterDatabase>'));
    });
  });
}
