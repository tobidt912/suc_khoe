import 'package:flutter_test/flutter_test.dart';
import 'package:suc_khoe/features/activity/tracking/gps_noise_filter.dart';

const double _lat0 = 10.7769; // TP.HCM
const double _lng0 = 106.7009;
const double _mPerDegLat = 111195.0;

GpsSample _north(
  double meters,
  DateTime t, {
  double acc = 8,
  double? speed,
  double eastMeters = 0,
}) => GpsSample(
  lat: _lat0 + meters / _mPerDegLat,
  lng: _lng0 + eastMeters / (_mPerDegLat * 0.982), // cos(10.78°) ≈ 0.982
  accuracyM: acc,
  time: t,
  speedMps: speed,
);

/// Chạy chuỗi mẫu với tốc độ [v] (m/s), mỗi [dtSec] giây, trong [seconds] giây.
({double distance, List<GpsUpdate> updates}) _run(
  GpsNoiseFilter f, {
  required DateTime t0,
  required double v,
  required int seconds,
  int dtSec = 3,
  double startM = 0,
  bool reportSpeed = true,
  double acc = 8,
}) {
  var dist = 0.0;
  final ups = <GpsUpdate>[];
  for (var s = 0; s <= seconds; s += dtSec) {
    final u = f.accept(
      _north(
        startM + v * s,
        t0.add(Duration(seconds: s)),
        acc: acc,
        speed: reportSpeed ? v : null,
      ),
    );
    if (u != null) {
      ups.add(u);
      dist += u.delta?.distanceM ?? 0;
    }
  }
  return (distance: dist, updates: ups);
}

void main() {
  final t0 = DateTime(2026, 3, 1, 8);

  test('Haversine: 0.001° vĩ độ ≈ 111 m', () {
    final d = GpsNoiseFilter.distanceMeters(_lat0, _lng0, _lat0 + 0.001, _lng0);
    expect(d, closeTo(111.2, 0.5));
  });

  test(
    'đứng yên dao động vài mét (không có tốc độ báo) → 0 m, không phải đi bộ',
    () {
      final f = GpsNoiseFilter();
      var dist = 0.0;
      for (var i = 0; i < 60; i++) {
        final jitterN = (i % 2 == 0 ? 3.0 : -3.0);
        final jitterE = (i % 3 == 0 ? 2.0 : -2.0);
        final u = f.accept(
          _north(
            jitterN,
            t0.add(Duration(seconds: 3 * i)),
            acc: 10,
            eastMeters: jitterE,
          ),
        );
        dist += u?.delta?.distanceM ?? 0;
      }
      expect(dist, 0);
      expect(f.motion, MotionClass.stationary);
      expect(f.inVehicle, isFalse);
    },
  );

  test('đi bộ 1.3 m/s trong 120 s → ~156 m (±10%), phân lớp walking, chất lượng cao', () {
    final f = GpsNoiseFilter();
    final r = _run(f, t0: t0, v: 1.3, seconds: 120);
    expect(r.distance, closeTo(156, 15.6));
    expect(f.motion, MotionClass.walking);
    final deltas = r.updates.where((u) => u.delta != null).toList();
    expect(deltas, isNotEmpty);
    expect(deltas.last.delta!.highQuality, isTrue);
  });

  test('đi bộ không có tốc độ báo vẫn ra quãng đường & walking', () {
    final f = GpsNoiseFilter();
    final r = _run(f, t0: t0, v: 1.3, seconds: 120, reportSpeed: false);
    expect(r.distance, closeTo(156, 20));
    expect(f.motion, MotionClass.walking);
  });

  test(
    'xe buýt 12 m/s ≥ 10 s → vehicle; xuống xe đi bộ ≥ 20 s → thoát vehicle',
    () {
      final f = GpsNoiseFilter();
      _run(f, t0: t0, v: 12, seconds: 30);
      expect(f.inVehicle, isTrue);
      expect(f.motion, MotionClass.vehicle);

      // Đi bộ tiếp từ vị trí cuối (360 m).
      _run(
        f,
        t0: t0.add(const Duration(seconds: 33)),
        v: 1.2,
        seconds: 45,
        startM: 360,
      );
      expect(f.inVehicle, isFalse);
      expect(f.motion, MotionClass.walking);
    },
  );

  test('chạy nhanh < 10 s trên 6 m/s không bị coi là đi xe', () {
    final f = GpsNoiseFilter();
    _run(f, t0: t0, v: 7, seconds: 6);
    expect(f.inVehicle, isFalse);
  });

  test(
    'loại mẫu sai số > 25 m, mẫu thời gian không tăng, toạ độ 0/0 và nhảy cóc',
    () {
      final f = GpsNoiseFilter();
      expect(f.accept(_north(0, t0, acc: 40)), isNull);
      expect(f.accept(_north(0, t0)), isNotNull); // mốc neo
      expect(f.accept(_north(5, t0)), isNull); // thời gian không tăng
      expect(
        f.accept(
          GpsSample(
            lat: 0,
            lng: 0,
            accuracyM: 5,
            time: t0.add(const Duration(seconds: 3)),
          ),
        ),
        isNull,
      );
      // Nhảy 1 km trong 3 s.
      expect(
        f.accept(_north(1000, t0.add(const Duration(seconds: 3)))),
        isNull,
      );
      // Mẫu bình thường tiếp theo vẫn được nhận.
      expect(
        f.accept(_north(4, t0.add(const Duration(seconds: 6)), speed: 1.3)),
        isNotNull,
      );
    },
  );

  test('sai số lớn (20 m) → dịch chuyển không đạt chất lượng hiệu chỉnh', () {
    final f = GpsNoiseFilter();
    final r = _run(f, t0: t0, v: 1.4, seconds: 120, acc: 20);
    final deltas = r.updates.where((u) => u.delta != null);
    expect(deltas, isNotEmpty);
    expect(deltas.every((u) => !u.delta!.highQuality), isTrue);
  });

  test('reset() xóa trạng thái', () {
    final f = GpsNoiseFilter();
    _run(f, t0: t0, v: 12, seconds: 30);
    f.reset();
    expect(f.inVehicle, isFalse);
    expect(f.motion, MotionClass.unknown);
  });
}
