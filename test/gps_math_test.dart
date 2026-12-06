import 'package:flutter_test/flutter_test.dart';
import 'package:h59/gps_tracking.dart';

void main() {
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
