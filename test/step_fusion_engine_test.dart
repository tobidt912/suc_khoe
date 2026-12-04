import 'package:flutter_test/flutter_test.dart';
import 'package:suc_khoe/features/activity/tracking/gps_noise_filter.dart';
import 'package:suc_khoe/features/activity/tracking/step_fusion_engine.dart';

GpsUpdate _walkGps(
  DateTime t, {
  double meters = 10,
  bool highQuality = true,
  MotionClass motion = MotionClass.walking,
}) => GpsUpdate(
  time: t,
  motion: motion,
  speedMps: 1.4,
  accuracyM: 8,
  delta: GpsFilteredDelta(
    distanceM: meters,
    dt: const Duration(seconds: 5),
    speedMps: 1.4,
    motion: motion,
    highQuality: highQuality,
  ),
);

GpsUpdate _vehicleGps(DateTime t) =>
    GpsUpdate(time: t, motion: MotionClass.vehicle, speedMps: 12, accuracyM: 8);

void main() {
  final t0 = DateTime(2026, 3, 1, 8);
  DateTime at(int s) => t0.add(Duration(seconds: s));

  group('bước từ bộ đếm cảm biến', () {
    test('lần đọc đầu chỉ đặt mốc, sau đó cộng delta, quãng đường = bước × sải chân', () {
      final e = StepFusionEngine(strideM: 0.7);
      e.onRawSteps(1000, at(0));
      expect(e.steps, 0);
      e.onRawSteps(1050, at(30));
      expect(e.steps, 50);
      expect(e.distanceKm, closeTo(0.035, 1e-9));
      expect(e.source, StepSource.pedometer);
    });

    test('giữ số đã lưu làm nền (initialSteps)', () {
      final e = StepFusionEngine(
        strideM: 0.7,
        initialSteps: 300,
        initialDistanceKm: 0.2,
      );
      e.onRawSteps(5000, at(0));
      e.onRawSteps(5010, at(10));
      expect(e.steps, 310);
      expect(e.distanceKm, closeTo(0.207, 1e-9));
    });

    test('máy khởi động lại (raw giảm) → cộng toàn bộ raw mới', () {
      final e = StepFusionEngine(strideM: 0.7);
      e.onRawSteps(1000, at(0));
      e.onRawSteps(1100, at(60));
      e.onRawSteps(30, at(120));
      expect(e.steps, 130);
    });

    test('nhịp phi sinh lý (> 4.5 bước/s) bị cắt, phần thừa vào excluded', () {
      final e = StepFusionEngine(strideM: 0.7);
      e.onRawSteps(0, at(0));
      e.onRawSteps(100, at(2));
      expect(e.steps, 9); // ceil(2 × 4.5)
      expect(e.excludedSteps, 91);
    });

    test('mốc từ lần lưu trước + bù phần đã đếm (không đếm lặp khi app bị tắt đột ngột)', () {
      // Mốc lưu: raw 1100 khi đã lưu 100 bước; sau đó Hive đã lưu tới 160 bước (raw 1160) rồi app chết.
      final e = StepFusionEngine(
        strideM: 0.7,
        initialSteps: 160,
        lastRaw: 1100,
        lastRawAt: at(0),
        alreadyCountedSinceCursor: 60,
      );
      e.onRawSteps(1200, at(3600));
      expect(e.steps, 200); // 100 bước cảm biến kể từ mốc, 60 đã tính → +40
    });

    test('đi xe (theo GPS) → bước phát sinh bị loại; xuống xe đếm lại', () {
      final e = StepFusionEngine(strideM: 0.7);
      e.onRawSteps(0, at(0));
      e.onRawSteps(20, at(10));
      e.onGpsUpdate(_vehicleGps(at(15)));
      expect(e.inVehicle, isTrue);
      e.onRawSteps(60, at(40));
      expect(e.steps, 20);
      expect(e.excludedSteps, 40);
      e.onGpsUpdate(
        _walkGps(at(50), meters: 0).copyNoDelta(MotionClass.walking),
      );
      e.onRawSteps(80, at(60));
      expect(e.steps, 40);
    });

    test('GPS tắt → bỏ cờ đi xe', () {
      final e = StepFusionEngine(strideM: 0.7);
      e.onGpsUpdate(_vehicleGps(at(0)));
      e.onGpsStopped();
      expect(e.inVehicle, isFalse);
      expect(e.motion, MotionClass.unknown);
    });
  });

  group('phút vận động', () {
    test('≥ 60 bước trong 1 phút → +1 (chỉ 1 lần/phút)', () {
      final e = StepFusionEngine(strideM: 0.7);
      e.onRawSteps(0, at(0));
      e.onRawSteps(40, at(20));
      expect(e.activeMinutes, 0);
      e.onRawSteps(70, at(40));
      expect(e.activeMinutes, 1);
      e.onRawSteps(150, at(55));
      expect(e.activeMinutes, 1);
      e.onRawSteps(220, at(90)); // phút kế tiếp: 70 bước
      expect(e.activeMinutes, 2);
    });

    test('ít bước nhưng trạng thái đi bộ ≥ 30 s trong phút → +1', () {
      final e = StepFusionEngine(strideM: 0.7);
      e.onPedestrianStatus('walking', at(5));
      e.onRawSteps(0, at(5));
      e.onRawSteps(20, at(20));
      expect(e.activeMinutes, 0);
      e.onRawSteps(30, at(40));
      expect(e.activeMinutes, 1);
    });

    test('đi xe không tính phút vận động', () {
      final e = StepFusionEngine(strideM: 0.7);
      e.onGpsUpdate(_vehicleGps(at(0)));
      e.onPedestrianStatus('walking', at(1));
      e.onPedestrianStatus('stopped', at(50));
      expect(e.activeMinutes, 0);
    });
  });

  group('kết hợp GPS', () {
    /// 13 lần: mỗi 5 s +10 bước và 1 đoạn GPS [gpsM] m (đi bộ, chất lượng cao).
    StepFusionEngine runWindow({required double gpsM, double stride = 0.7}) {
      final e = StepFusionEngine(strideM: stride, referenceStrideM: stride);
      e.onRawSteps(0, at(0));
      var raw = 0;
      for (var i = 1; i <= 13; i++) {
        raw += 10;
        e.onRawSteps(raw, at(5 * i));
        e.onGpsUpdate(_walkGps(at(5 * i), meters: gpsM));
      }
      return e;
    }

    test(
      'cửa sổ ≥ 60 s có GPS tốt → quãng đường theo GPS (trong biên kẹp)',
      () {
        final e = runWindow(gpsM: 10);
        // Đóng cửa sổ ở lần bước thứ 13: 130 bước (91 m) ↔ GPS 120 m → 120 m; sau đó +10 m GPS của cửa sổ mới chưa cộng.
        expect(e.steps, 130);
        expect(e.distanceKm, closeTo(0.120, 1e-9));
      },
    );

    test('GPS lệch quá lớn bị kẹp ở 1.6 × bước × sải chân', () {
      final e = runWindow(gpsM: 30);
      expect(e.distanceKm, closeTo(1.6 * 0.091, 1e-9));
      expect(e.takeCalibratedStride(), isNull); // 360/130 m/bước bị loại
    });

    test('GPS chất lượng thấp → giữ quãng đường theo bước', () {
      final e = StepFusionEngine(strideM: 0.7);
      e.onRawSteps(0, at(0));
      var raw = 0;
      for (var i = 1; i <= 13; i++) {
        raw += 10;
        e.onRawSteps(raw, at(5 * i));
        e.onGpsUpdate(_walkGps(at(5 * i), meters: 10, highQuality: false));
      }
      expect(e.distanceKm, closeTo(0.091, 1e-9));
    });

    test('hiệu chỉnh sải chân từ cửa sổ đi bộ tốt (lần đầu trộn 50/50)', () {
      final e = runWindow(gpsM: 10);
      final s = e.takeCalibratedStride();
      expect(s, isNotNull);
      // obs = 120 / 130 = 0.923 (lệch 32% so với 0.7, < 40%) → 0.7 + 0.5 × (0.923 − 0.7)
      expect(s!, closeTo(0.7 + 0.5 * (120 / 130 - 0.7), 1e-9));
      expect(e.strideM, closeTo(s, 1e-12));
      expect(e.strideCalibrated, isTrue);
      expect(e.takeCalibratedStride(), isNull);
    });

    test('đã hiệu chỉnh trước đó → EMA α = 0.2', () {
      final e = StepFusionEngine(
        strideM: 0.8,
        referenceStrideM: 0.75,
        strideCalibrated: true,
      );
      e.onRawSteps(0, at(0));
      var raw = 0;
      for (var i = 1; i <= 13; i++) {
        raw += 10;
        e.onRawSteps(raw, at(5 * i));
        e.onGpsUpdate(_walkGps(at(5 * i), meters: 9));
      }
      // obs = 108 / 130 = 0.831 (lệch 11% so với 0.75; ≥ 100 m & ≥ 120 bước)
      expect(
        e.takeCalibratedStride(),
        closeTo(0.8 + 0.2 * (108 / 130 - 0.8), 1e-9),
      );
    });

    test('không có cảm biến bước → ước tính bước từ GPS', () {
      final e = StepFusionEngine(strideM: 0.5);
      e.setSensorAvailable(false);
      for (var i = 1; i <= 7; i++) {
        e.onGpsUpdate(_walkGps(at(5 * i), meters: 10));
      }
      expect(e.steps, 140); // 70 m / 0.5 m
      expect(e.distanceKm, closeTo(0.07, 1e-9));
      expect(e.source, StepSource.gpsEstimate);
      // Đi xe không ước tính bước.
      e.onGpsUpdate(_walkGps(at(60), meters: 100, motion: MotionClass.vehicle));
      expect(e.steps, 140);
    });
  });

  group('trạng thái ngày', () {
    test('sang ngày mới: về 0 nhưng giữ mốc cảm biến', () {
      final e = StepFusionEngine(strideM: 0.7);
      e.onRawSteps(1000, at(0));
      e.onRawSteps(1500, at(600));
      e.resetForNewDay();
      expect(e.steps, 0);
      expect(e.distanceKm, 0);
      expect(e.activeMinutes, 0);
      e.onRawSteps(1520, at(620));
      expect(e.steps, 20);
    });

    test(
      'loadStored: keepHigherLive giữ số lớn hơn, false thì lấy số đã lưu',
      () {
        final e = StepFusionEngine(strideM: 0.7, initialSteps: 500);
        e.loadStored(steps: 300, distanceKm: 0.1, activeMinutes: 2);
        expect(e.steps, 500);
        e.loadStored(steps: 900, distanceKm: 0.6, activeMinutes: 8);
        expect(e.steps, 900);
        expect(e.activeMinutes, 8);
        e.loadStored(
          steps: 100,
          distanceKm: 0.05,
          activeMinutes: 1,
          keepHigherLive: false,
        );
        expect(e.steps, 100);
        expect(e.distanceKm, closeTo(0.05, 1e-12));
      },
    );
  });
}

extension on GpsUpdate {
  GpsUpdate copyNoDelta(MotionClass m) => GpsUpdate(
    time: time,
    motion: m,
    speedMps: speedMps,
    accuracyM: accuracyM,
  );
}
