import 'dart:math' as math;

import '../../../core/utils/date_utils.dart';

/// Thông số trục Y đã căn tròn bội số đẹp để tránh dính chữ ở biên trên/dưới.
class ChartYAxisSpec {
  const ChartYAxisSpec({
    required this.minY,
    required this.maxY,
    required this.interval,
  });

  final double minY;
  final double maxY;
  final double interval;
}

/// Thông số trục X theo số ngày (1 / 7 / 30) đảm bảo khoảng cách nhãn đều, không đè chữ.
class ChartXAxisSpec {
  const ChartXAxisSpec({required this.maxX, required this.interval});

  final double maxX;
  final double interval;
}

/// Tiện ích tính trục X/Y thuần cho biểu đồ `fl_chart` (tách riêng để kiểm thử chặt).
class ChartAxisHelper {
  ChartAxisHelper._();

  static const List<double> _niceSteps = [
    0.5,
    1,
    2,
    5,
    10,
    20,
    25,
    50,
    100,
    200,
    250,
    500,
    1000,
    2000,
    2500,
    5000,
    10000,
  ];

  /// Tính trục Y tròn bội số `interval` cho tập [values].
  ///
  /// Đảm bảo:
  /// - `minY` và `maxY` luôn là bội của `interval` (không xuất hiện số lẻ như 34 sát 40).
  /// - Có khoảng đệm phía trên/dưới để điểm đo và đường ngưỡng không chạm sát khung.
  static ChartYAxisSpec computeNiceYAxis(
    List<double> values, {
    int targetTicks = 5,
    bool allowNegative = false,
    bool startAtZero = false,
  }) {
    final finite = values.where((v) => v.isFinite).toList();
    if (finite.isEmpty) {
      return const ChartYAxisSpec(minY: 0, maxY: 100, interval: 25);
    }

    var rawMin = finite.reduce(math.min);
    var rawMax = finite.reduce(math.max);
    if (startAtZero && rawMin > 0) {
      rawMin = 0;
    }

    if ((rawMax - rawMin).abs() < 1e-6) {
      final pad = rawMax.abs() <= 5 ? 1.0 : math.max(5.0, rawMax.abs() * 0.12);
      rawMin = startAtZero ? 0 : rawMin - pad;
      rawMax = rawMax + pad;
    }

    final span = (rawMax - rawMin).abs();
    final pad = math.max(span * 0.12, span < 4 ? 0.5 : 2.0);
    final desiredMin = startAtZero
        ? 0.0
        : (allowNegative ? rawMin - pad : math.max(0.0, rawMin - pad));
    final desiredMax = rawMax + pad;
    final desiredSpan = math.max(desiredMax - desiredMin, 1.0);

    final roughStep = desiredSpan / math.max(2, targetTicks);
    double interval = _niceSteps.last;
    for (final step in _niceSteps) {
      if (step >= roughStep) {
        interval = step;
        break;
      }
    }

    var minY = startAtZero
        ? 0.0
        : (desiredMin / interval).floorToDouble() * interval;
    if (!allowNegative && minY < 0) minY = 0;
    var maxY = (desiredMax / interval).ceilToDouble() * interval;
    if (maxY <= minY) {
      maxY = minY + interval * 2;
    }

    // Nếu khoảng quá nhiều vạch (> targetTicks + 2), nâng lên bước đẹp kế tiếp.
    while (((maxY - minY) / interval).round() > targetTicks + 2) {
      final idx = _niceSteps.indexOf(interval);
      if (idx < 0 || idx >= _niceSteps.length - 1) break;
      interval = _niceSteps[idx + 1];
      minY = startAtZero
          ? 0.0
          : (desiredMin / interval).floorToDouble() * interval;
      if (!allowNegative && minY < 0) minY = 0;
      maxY = (desiredMax / interval).ceilToDouble() * interval;
    }

    return ChartYAxisSpec(minY: minY, maxY: maxY, interval: interval);
  }

  /// Trục X theo khoảng ngày:
  /// - 1 ngày: `maxX = 24`, bước `6h` → `0h, 6h, 12h, 18h, 24h` (5 nhãn).
  /// - 7 ngày: `maxX = 168`, bước `48h` → `0, 48, 96, 144` (4 nhãn, kết thúc đúng hôm nay).
  /// - 30 ngày: `maxX = 720`, bước `144h` (6 ngày) → `0, 144, 288, 432, 576, 720` (6 nhãn cách đều).
  static ChartXAxisSpec computeTimeXAxis(int days) {
    if (days <= 1) {
      return const ChartXAxisSpec(maxX: 24, interval: 6);
    }
    if (days <= 7) {
      return const ChartXAxisSpec(maxX: 168, interval: 48);
    }
    return ChartXAxisSpec(maxX: days * 24.0, interval: 144);
  }

  /// Chỉ vẽ nhãn tại đúng bội của [interval] tính từ [min], tránh nhãn biên lẻ đè chữ.
  static bool shouldShowTick({
    required double value,
    required double min,
    required double max,
    required double interval,
  }) {
    if (interval <= 0 || !value.isFinite) return false;
    final offset = value - min;
    if (offset < -1e-4 || value > max + 1e-4) return false;

    final nearestStep = (offset / interval).round();
    final aligned = (offset - nearestStep * interval).abs() <= interval * 0.02;
    if (!aligned) return false;

    // Nếu không phải chính mốc max nhưng cách max quá sát (< 60% bước) mà max lại được vẽ thì ẩn.
    final distToMax = (max - value).abs();
    final maxAligned =
        ((max - min) - ((max - min) / interval).round() * interval).abs() <=
        interval * 0.02;
    if (maxAligned && distToMax > 1e-4 && distToMax < interval * 0.6) {
      return false;
    }
    return true;
  }

  /// Định dạng nhãn thời gian trục X. Với mốc cuối của khung nhiều ngày, hiển thị
  /// đúng ngày hôm nay (`from + days - 1`) thay vì `00:00` ngày mai.
  static String formatTimeLabel({
    required double value,
    required DateTime from,
    required int days,
    required double maxX,
  }) {
    if (days <= 1) {
      final h = value.round().clamp(0, 24);
      return '${h}h';
    }
    if ((value - maxX).abs() <= 0.5) {
      final lastDay = from.add(Duration(days: days - 1));
      return shortDateFormat.format(lastDay);
    }
    final d = from.add(Duration(minutes: (value * 60).round()));
    return shortDateFormat.format(d);
  }

  /// Định dạng số gọn trên trục/nhãn ngưỡng: bỏ `.0` thừa (`140.0` → `140`),
  /// hỗ trợ rút gọn nghìn (`6000` → `6k`) cho biểu đồ bước chân / calo.
  static String formatNumber(double value, {bool compactThousands = false}) {
    if (!value.isFinite) return '';
    if (compactThousands && value.abs() >= 1000) {
      final k = value / 1000.0;
      if ((k - k.roundToDouble()).abs() < 0.05) {
        return '${k.round()}k';
      }
      return '${k.toStringAsFixed(1)}k';
    }
    if ((value - value.roundToDouble()).abs() < 1e-6) {
      return value.round().toString();
    }
    return value.toStringAsFixed(1);
  }
}
