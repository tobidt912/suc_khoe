/// Công thức thuần (không I/O) cho sải chân, quãng đường, calo và phút vận động.
/// Tất cả là ƯỚC TÍNH, dùng cho mục đích theo dõi sức khỏe chung.
class ActivityMetrics {
  const ActivityMetrics._();

  /// Sải chân mặc định khi chưa biết chiều cao (giữ nguyên giá trị cũ của app).
  static const double defaultStrideM = 0.75;

  /// Calo / bước khi chưa có cân nặng (giữ nguyên `StepService.kcalPerStep`).
  static const double kcalPerStepFallback = 0.04;

  /// Calo đi bộ ≈ 0.5 kcal / kg / km.
  static const double kcalPerKgPerKm = 0.5;

  /// Giới hạn sải chân hợp lý tính từ chiều cao.
  static const double minHeightStrideM = 0.45;
  static const double maxHeightStrideM = 1.00;

  /// Giới hạn sải chân chấp nhận cho giá trị hiệu chỉnh GPS.
  static const double minCalibratedStrideM = 0.40;
  static const double maxCalibratedStrideM = 1.20;

  /// Hệ số sải chân theo giới tính: Nam 0.415 × h, Nữ 0.413 × h, khác/không rõ 0.414 × h.
  static double strideFactorForGender(String? gender) {
    final g = gender?.trim().toLowerCase();
    if (g == 'nam' || g == 'male') return 0.415;
    if (g == 'nữ' || g == 'nu' || g == 'female') return 0.413;
    return 0.414;
  }

  /// Sải chân (m) theo chiều cao (cm) & giới tính. Thiếu/không hợp lệ → 0.75 m.
  static double strideFromHeight({double? heightCm, String? gender}) {
    if (heightCm == null ||
        !heightCm.isFinite ||
        heightCm < 50 ||
        heightCm > 260) {
      return defaultStrideM;
    }
    final s = heightCm / 100.0 * strideFactorForGender(gender);
    return s.clamp(minHeightStrideM, maxHeightStrideM).toDouble();
  }

  static bool isValidCalibratedStride(double? v) =>
      v != null &&
      v.isFinite &&
      v >= minCalibratedStrideM &&
      v <= maxCalibratedStrideM;

  /// Ưu tiên sải chân đã hiệu chỉnh bằng GPS; nếu không có thì tính từ chiều cao.
  static double effectiveStride({
    double? heightCm,
    String? gender,
    double? calibratedStrideM,
  }) {
    if (isValidCalibratedStride(calibratedStrideM)) return calibratedStrideM!;
    return strideFromHeight(heightCm: heightCm, gender: gender);
  }

  static double distanceKmFromSteps(int steps, double strideM) {
    if (steps <= 0 || !strideM.isFinite || strideM <= 0) return 0;
    return steps * strideM / 1000.0;
  }

  /// Calo tiêu hao do đi bộ: có cân nặng → 0.5 × kg × km; không có → bước × 0.04.
  static double caloriesKcal({
    required int steps,
    required double distanceKm,
    double? weightKg,
  }) {
    final safeSteps = steps < 0 ? 0 : steps;
    if (weightKg != null &&
        weightKg.isFinite &&
        weightKg >= 20 &&
        weightKg <= 300 &&
        distanceKm.isFinite &&
        distanceKm > 0) {
      return kcalPerKgPerKm * weightKg * distanceKm;
    }
    return safeSteps * kcalPerStepFallback;
  }

  /// Ước tính cũ (100 bước ≈ 1 phút) dùng khi chưa có dữ liệu phút vận động thật.
  static int fallbackActiveMinutes(int steps) =>
      steps <= 0 ? 0 : (steps / 100).round();
}
