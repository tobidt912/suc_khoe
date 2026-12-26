import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:suc_khoe/features/records/data/health_record.dart';
import 'package:suc_khoe/features/scan/data/device_ocr_service.dart';

void main() {
  group('DeviceOcrService weight parsing (cân điện tử & cân LED 2 chữ số thập phân)', () {
    final ocr = DeviceOcrService();

    test('Cân hiển thị lb được quy về kg, không lấy BMI làm cân nặng', () {
      expect(
        ocr.parseText('154.3 lbs', HealthMetricType.weight).weight,
        closeTo(69.99, 0.01),
      );
      expect(
        ocr.parseText('154.3 lb', HealthMetricType.weight).weight,
        closeTo(69.99, 0.01),
      );
      expect(
        ocr.parseText('BMI 22.9\n68.50 kg', HealthMetricType.weight).weight,
        68.5,
      );
      expect(
        ocr.parseText('BMI 22.9', HealthMetricType.weight).hasValue,
        isFalse,
      );
    });

    test('Ký hiệu kg không làm mất phần nguyên khi dấu chấm bị tách', () {
      expect(ocr.parseText('44 25 kg', HealthMetricType.weight).weight, 44.25);
      expect(ocr.parseText('68 5 kg', HealthMetricType.weight).weight, 68.5);
      expect(ocr.parseText('625 kg', HealthMetricType.weight).weight, 62.5);
    });

    test('Không dùng số trên máy huyết áp làm cân nặng', () {
      final r = ocr.parseText(
        '138 SYS. mmHg\n65 DIA.\n79 PUL.',
        HealthMetricType.weight,
      );
      expect(r.hasValue, isFalse);
    });

    test('đọc đúng các dạng thập phân, mất dấu chấm (4425) và tách khoảng trắng (44 25)', () {
      expect(
        ocr.parseText('44.25', HealthMetricType.weight).weight,
        closeTo(44.25, 1e-9),
      );
      expect(
        ocr.parseText('44,25 kg', HealthMetricType.weight).weight,
        closeTo(44.25, 1e-9),
      );
      expect(
        ocr.parseText('4425', HealthMetricType.weight).weight,
        closeTo(44.25, 1e-9),
      );
      expect(
        ocr.parseText('44 25', HealthMetricType.weight).weight,
        closeTo(44.25, 1e-9),
      );
      expect(
        ocr.parseText('10525', HealthMetricType.weight).weight,
        closeTo(105.25, 1e-9),
      );
      expect(
        ocr.parseText('1205', HealthMetricType.weight).weight,
        closeTo(120.5, 1e-9),
      );
      expect(
        ocr.parseText('625', HealthMetricType.weight).weight,
        closeTo(62.5, 1e-9),
      );
      expect(
        ocr.parseText('68', HealthMetricType.weight).weight,
        closeTo(68.0, 1e-9),
      );
    });

    test('extractBrightLedToDarkOnWhite tách nét LED trắng (242) trên mặt kính trắng (209) + bàn chân tối (70) thành chữ đen trên nền trắng', () {
      const w = 240;
      const h = 180;
      final src = img.Image(width: w, height: h);
      // Mặt kính cân màu trắng xám ~209
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          src.setPixelRgb(x, y, 209, 209, 209);
        }
      }
      // Hai bàn chân tối màu (~70) hai bên như ảnh thực tế
      for (var y = 60; y < 170; y++) {
        for (var x = 15; x < 70; x++) {
          src.setPixelRgb(x, y, 70, 70, 70);
        }
        for (var x = 170; x < 225; x++) {
          src.setPixelRgb(x, y, 70, 70, 70);
        }
      }
      // Thanh số LED trắng sáng (~242) ở giữa phía trên
      for (var y = 30; y < 56; y++) {
        for (var x = 116; x < 120; x++) {
          src.setPixelRgb(x, y, 242, 242, 242);
        }
      }

      final out = DeviceOcrService.extractBrightLedToDarkOnWhite(src);

      // Nền kính và vùng bàn chân đều sạch thành nền trắng (>= 240)
      expect(out.getPixel(120, 120).r, greaterThanOrEqualTo(240));
      expect(out.getPixel(40, 115).r, greaterThanOrEqualTo(240));
      // Nét LED trắng được đảo thành nét đen rõ nét (<= 60)
      expect(out.getPixel(118, 42).r, lessThanOrEqualTo(60));
    });

    test('từ chối ảnh màn hình code / văn bản dài không phải thiết bị đo (không bịa số huyết áp hay cân nặng)', () {
      const codeScreen = '''
import 'package:flutter_test/flutter_test.dart';
void main() {
  test('calculateIngredientsTotal', () {
    final total = calculateIngredientsTotal([
      (ingredient: rice, grams: 150), // 195 kcal
      (ingredient: chicken, grams: 100), // 165 kcal
    ]);
    expect(total.kcal, closeTo(450, 0.01));
  });
}
37
38
39
''';
      final bpRes = ocr.parseText(codeScreen, HealthMetricType.bloodPressure);
      expect(bpRes.hasValue, isFalse);
      expect(bpRes.confidence, 0);

      final wRes = ocr.parseText(codeScreen, HealthMetricType.weight);
      expect(wRes.hasValue, isFalse);
      expect(wRes.confidence, 0);

      const prosePage =
          'Hôm nay thời tiết mát mẻ có 120 người tham gia sự kiện tại phòng 80 tầng 3 lúc 75 phút';
      final proseBp = ocr.parseText(prosePage, HealthMetricType.bloodPressure);
      expect(proseBp.hasValue, isFalse);
      expect(proseBp.confidence, 0);
    });
  });
}
