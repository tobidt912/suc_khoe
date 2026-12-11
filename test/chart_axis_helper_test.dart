import 'package:flutter_test/flutter_test.dart';
import 'package:suc_khoe/features/records/presentation/chart_axis_helper.dart';

void main() {
  group('ChartAxisHelper — trục X không đè nhãn', () {
    test('chế độ Tháng (30 ngày) chia đều 6 ngày, không còn mốc sát nhau ở mép phải', () {
      final spec = ChartAxisHelper.computeTimeXAxis(30);
      expect(spec.maxX, 720);
      expect(spec.interval, 144);

      // Các mốc mà fl_chart sẽ hỏi gồm cả các bội 144 và các mốc lẻ (vd 672 trước đây).
      final shown = <double>[];
      for (var v = 0.0; v <= 720.0; v += 24.0) {
        if (ChartAxisHelper.shouldShowTick(
          value: v,
          min: 0,
          max: spec.maxX,
          interval: spec.interval,
        )) {
          shown.add(v);
        }
      }
      expect(shown, equals([0.0, 144.0, 288.0, 432.0, 576.0, 720.0]));

      // Không có 2 nhãn nào gần nhau hơn 144h (6 ngày) → không thể đè chữ như 09/121/12.
      for (var i = 1; i < shown.length; i++) {
        expect(shown[i] - shown[i - 1], equals(144.0));
      }

      // Nhãn cuối cùng hiển thị đúng ngày hôm nay (10/12), không nhảy sang ngày mai (11/12).
      final from = DateTime(2026, 11, 11);
      final labels = shown
          .map(
            (v) => ChartAxisHelper.formatTimeLabel(
              value: v,
              from: from,
              days: 30,
              maxX: spec.maxX,
            ),
          )
          .toList();
      expect(labels.first, '11/11');
      expect(labels.last, '10/12');
    });

    test('chế độ Tuần (7 ngày) ẩn mốc dư 168h và kết thúc đúng hôm nay', () {
      final spec = ChartAxisHelper.computeTimeXAxis(7);
      expect(spec.maxX, 168);
      expect(spec.interval, 48);

      final shown = <double>[];
      for (var v = 0.0; v <= 168.0; v += 24.0) {
        if (ChartAxisHelper.shouldShowTick(
          value: v,
          min: 0,
          max: spec.maxX,
          interval: spec.interval,
        )) {
          shown.add(v);
        }
      }
      expect(shown, equals([0.0, 48.0, 96.0, 144.0]));
      final from = DateTime(2026, 12, 4);
      expect(
        ChartAxisHelper.formatTimeLabel(
          value: shown.last,
          from: from,
          days: 7,
          maxX: spec.maxX,
        ),
        '10/12',
      );
    });

    test('chế độ Ngày (1 ngày) hiện đúng 0h, 6h, 12h, 18h, 24h', () {
      final spec = ChartAxisHelper.computeTimeXAxis(1);
      final from = DateTime(2026, 12, 10);
      final labels = [
        for (var v = 0.0; v <= 24.0; v += 6.0)
          if (ChartAxisHelper.shouldShowTick(
            value: v,
            min: 0,
            max: spec.maxX,
            interval: spec.interval,
          ))
            ChartAxisHelper.formatTimeLabel(
              value: v,
              from: from,
              days: 1,
              maxX: spec.maxX,
            ),
      ];
      expect(labels, equals(['0h', '6h', '12h', '18h', '24h']));
    });
  });

  group('ChartAxisHelper — trục Y tròn bội số & format số gọn', () {
    test('huyết áp 70/44 + ngưỡng 90/140 không tạo số biên lẻ 34 hay 150 dính mốc tròn', () {
      final y = ChartAxisHelper.computeNiceYAxis([70, 44, 90, 140]);
      expect(y.minY % y.interval, closeTo(0, 1e-6));
      expect(y.maxY % y.interval, closeTo(0, 1e-6));
      expect(y.minY, lessThanOrEqualTo(40));
      expect(y.maxY, greaterThanOrEqualTo(150));

      final tickCount = ((y.maxY - y.minY) / y.interval).round() + 1;
      expect(tickCount, inInclusiveRange(4, 8));
    });

    test('nhiệt độ cơ thể khoảng hẹp 36.2–37.5 chia bước nhỏ sạch sẽ', () {
      final y = ChartAxisHelper.computeNiceYAxis([36.2, 36.8, 37.5]);
      expect(y.interval, lessThanOrEqualTo(1.0));
      expect(y.minY, lessThan(36.2));
      expect(y.maxY, greaterThan(37.5));
    });

    test('formatNumber bỏ .0 thừa và rút gọn nghìn cho bước chân', () {
      expect(ChartAxisHelper.formatNumber(140.0), '140');
      expect(ChartAxisHelper.formatNumber(90.0), '90');
      expect(ChartAxisHelper.formatNumber(36.5), '36.5');
      expect(ChartAxisHelper.formatNumber(6000, compactThousands: true), '6k');
      expect(ChartAxisHelper.formatNumber(2500, compactThousands: true), '2.5k');
    });
  });
}
