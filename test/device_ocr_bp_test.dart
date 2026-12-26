import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:suc_khoe/features/records/data/health_record.dart';
import 'package:suc_khoe/features/scan/data/device_ocr_service.dart';

const bp = HealthMetricType.bloodPressure;

// LCD giả lập có khung, dấu trạng thái và hàng nhịp tim nhỏ.
Uint8List display({required bool labelsOnRight, bool blank = false}) {
  final lcd = img.Image(width: 310, height: 240);
  img.fill(lcd, color: img.ColorRgb8(202, 205, 203));
  final ink = img.ColorRgb8(42, 48, 50);
  img.drawRect(lcd, x1: 90, y1: 17, x2: 209, y2: 218, color: ink, thickness: 2);
  if (blank) return img.encodePng(lcd);

  void row(List<String> digits, int y, int h) {
    final w = h ~/ 2;
    final t = h ~/ 9;
    for (var i = 0; i < digits.length; i++) {
      final x = 202 - w - (digits.length - 1 - i) * (w + 6);
      void bar(String name, int left, int top, int width, int height) {
        if (!digits[i].contains(name)) return;
        img.fillRect(
          lcd,
          x1: x + left,
          y1: y + top,
          x2: x + left + width - 1,
          y2: y + top + height - 1,
          color: ink,
        );
      }

      final half = h ~/ 2;
      bar('a', 2, 0, w - 4, t);
      bar('b', w - t, 2, t, half - 3);
      bar('c', w - t, half + 1, t, half - 3);
      bar('d', 2, h - t, w - 4, t);
      bar('e', 0, half + 1, t, half - 3);
      bar('f', 0, 2, t, half - 3);
      bar('g', 2, half - t ~/ 2, w - 4, t);
    }
  }

  img.fillRect(lcd, x1: 101, y1: 107, x2: 110, y2: 123, color: ink);
  if (labelsOnRight) {
    row(['bc', 'abcdg', 'abcdefg'], 28, 52);
    row(['acdefg', 'acdfg'], 91, 52);
    row(['abc', 'abcdfg'], 155, 36);
  } else {
    row(['bc', 'abdeg', 'abcdef'], 28, 52);
    row(['abcdefg', 'abcdef'], 91, 52);
    row(['abc', 'bcfg'], 155, 36);
  }
  return img.encodeJpg(lcd, quality: 88);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final ocr = DeviceOcrService();

  Map<String, dynamic> frame(List<(String, int, int, int, int)> rows) {
    final lines = [
      for (final (text, x, y, w, h) in rows)
        {
          'text': text,
          'rect': {'left': x, 'top': y, 'right': x + w, 'bottom': y + h},
          'elements': [],
          'recognizedLanguages': [],
          'points': [],
        },
    ];
    final text = rows.map((r) => r.$1).join('\n');
    return {
      'text': text,
      'blocks': [
        {...lines.first, 'text': text, 'lines': lines},
      ],
    };
  }

  test('Không gán số bị cắt ở hàng SYS cho PUL khi nhãn tách cột', () {
    final r = ocr.parseRecognizedText(
      RecognizedText.fromJson(
        frame([
          ('38', 410, 96, 58, 51),
          ('65', 405, 156, 60, 52),
          ('SYS.', 482, 93, 44, 22),
          ('DIA.', 482, 162, 47, 21),
          ('PUL.', 482, 230, 44, 22),
        ]),
      ),
      bp,
    );
    expect((r.systolic, r.diastolic, r.heartRate), (null, 65, null));
  });

  test(
    'Quét ảnh gốc một lần khi ML Kit chỉ nhận nhãn và LCD đủ ba số',
    () async {
      const channel = MethodChannel('google_mlkit_text_recognizer');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final dir = await Directory.systemTemp.createTemp('lcd_test');
      addTearDown(() async {
        messenger.setMockMethodCallHandler(channel, null);
        await dir.delete(recursive: true);
      });
      final file = await File('${dir.path}/lcd.jpg')
          .writeAsBytes(display(labelsOnRight: true));
      var calls = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method != 'vision#startTextRecognizer') return null;
        calls++;
        return frame([
          ('55', 145, 91, 56, 52),
          ('SYS.', 217, 31, 42, 22),
          ('DIA.', 217, 98, 42, 22),
          ('9PUL.', 190, 155, 69, 36),
          ('UA-611', 100, 220, 55, 16),
        ]);
      });
      final r = await ocr.parseDevicePhoto(XFile(file.path), bp);
      expect((r.systolic, r.diastolic, r.heartRate), (138, 65, 79));
      expect(calls, 1);
    },
  );
  for (final right in [true, false]) {
    final x = right ? 217.0 : 40.0;
    final labels = [
      (kind: 'sys', left: x, top: 31.0, right: x + 42, bottom: 53.0),
      (kind: 'dia', left: x, top: 98.0, right: x + 42, bottom: 120.0),
      (kind: 'pul', left: x, top: 165.0, right: x + 42, bottom: 187.0),
    ];
    test('LCD nhãn bên phải = $right, nhịp tim nhỏ hơn', () async {
      final r = await ocr.decodeSevenSegmentBpFromBytes(
        display(labelsOnRight: right),
        labels,
      );
      expect((
        r.systolic,
        r.diastolic,
        r.heartRate,
      ), right ? (138, 65, 79) : (120, 80, 74));
    });
    test('Không coi khung LCD trống là số ($right)', () async {
      final r = await ocr.decodeSevenSegmentBpFromBytes(
        display(labelsOnRight: right, blank: true),
        labels,
      );
      expect(r.hasValue, isFalse);
    });
  }
  test('Chỉ nhận diện DIA vẫn có dữ liệu để xác nhận', () {
    final r = ocr.parseText('SYS.\nDIA. 65\nPUL.', bp);
    expect((r.systolic, r.diastolic, r.heartRate), (null, 65, null));
    expect(r.hasValue, isTrue);
    expect(r.confidence, greaterThan(0));
  });
  test('Không lấy mã máy hoặc nhịp tim bù vào huyết áp bị thiếu', () {
    final r = ocr.parseText('UA-120\nSYS.\nDIA. 65\nPUL. 79', bp);
    expect((r.systolic, r.diastolic, r.heartRate), (null, 65, 79));
  });
  test('Đọc ba nhãn trên một dòng, không gán lại tâm thu cho nhịp tim', () {
    final r = ocr.parseText('SYS 138 DIA 65 PUL 79', bp);
    expect((r.systolic, r.diastolic, r.heartRate), (138, 65, 79));
  });
  test('Ảnh nhỏ hoặc nhãn nằm ngoài ảnh không gây lỗi', () async {
    final r = await ocr.decodeSevenSegmentBpFromBytes(
      img.encodePng(img.Image(width: 18, height: 20)),
      [
        (kind: 'sys', left: 2.0, top: 2.0, right: 7.0, bottom: 6.0),
        (kind: 'dia', left: 2.0, top: 60.0, right: 7.0, bottom: 80.0),
      ],
    );
    expect(r.hasValue, isFalse);
  });
}
