import 'package:flutter_test/flutter_test.dart';
import 'package:suc_khoe/features/activity/tracking/activity_metrics.dart';

void main() {
  group('ActivityMetrics.strideFromHeight', () {
    test('theo giới tính: Nam 0.415h, Nữ 0.413h, Khác 0.414h', () {
      expect(
        ActivityMetrics.strideFromHeight(heightCm: 170, gender: 'Nam'),
        closeTo(0.7055, 1e-9),
      );
      expect(
        ActivityMetrics.strideFromHeight(heightCm: 160, gender: 'Nữ'),
        closeTo(0.6608, 1e-9),
      );
      expect(
        ActivityMetrics.strideFromHeight(heightCm: 165, gender: 'Khác'),
        closeTo(0.6831, 1e-9),
      );
      expect(
        ActivityMetrics.strideFromHeight(heightCm: 165),
        closeTo(0.6831, 1e-9),
      );
    });

    test('thiếu / không hợp lệ chiều cao → 0.75 m', () {
      expect(ActivityMetrics.strideFromHeight(), 0.75);
      expect(ActivityMetrics.strideFromHeight(heightCm: double.nan), 0.75);
      expect(ActivityMetrics.strideFromHeight(heightCm: 10), 0.75);
      expect(ActivityMetrics.strideFromHeight(heightCm: 400), 0.75);
    });

    test('kẹp trong [0.45, 1.00]', () {
      expect(
        ActivityMetrics.strideFromHeight(heightCm: 60, gender: 'Nam'),
        0.45,
      );
      expect(
        ActivityMetrics.strideFromHeight(heightCm: 250, gender: 'Nam'),
        1.0,
      );
    });
  });

  group('ActivityMetrics.effectiveStride', () {
    test('ưu tiên sải chân đã hiệu chỉnh hợp lệ', () {
      expect(
        ActivityMetrics.effectiveStride(
          heightCm: 170,
          gender: 'Nam',
          calibratedStrideM: 0.8,
        ),
        0.8,
      );
    });
    test('bỏ qua giá trị hiệu chỉnh ngoài [0.40, 1.20]', () {
      expect(
        ActivityMetrics.effectiveStride(
          heightCm: 170,
          gender: 'Nam',
          calibratedStrideM: 1.5,
        ),
        closeTo(0.7055, 1e-9),
      );
    });
  });

  group('ActivityMetrics.caloriesKcal', () {
    test('có cân nặng: 0.5 × kg × km', () {
      expect(
        ActivityMetrics.caloriesKcal(
          steps: 5000,
          distanceKm: 3.5,
          weightKg: 60,
        ),
        closeTo(105, 1e-9),
      );
    });
    test('không có cân nặng: bước × 0.04', () {
      expect(ActivityMetrics.caloriesKcal(steps: 5000, distanceKm: 3.5), 200);
      expect(
        ActivityMetrics.caloriesKcal(
          steps: 5000,
          distanceKm: 3.5,
          weightKg: double.nan,
        ),
        200,
      );
    });
    test('không âm', () {
      expect(ActivityMetrics.caloriesKcal(steps: -10, distanceKm: 0), 0);
    });
  });

  test('distanceKmFromSteps & fallbackActiveMinutes', () {
    expect(ActivityMetrics.distanceKmFromSteps(1000, 0.7), closeTo(0.7, 1e-9));
    expect(ActivityMetrics.distanceKmFromSteps(-5, 0.7), 0);
    expect(ActivityMetrics.fallbackActiveMinutes(1049), 10);
    expect(ActivityMetrics.fallbackActiveMinutes(0), 0);
  });
}
