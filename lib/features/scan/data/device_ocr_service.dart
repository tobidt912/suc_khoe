import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';

import '../../records/data/health_record.dart';

class OcrResult {
  final int? systolic;
  final int? diastolic;
  final int? heartRate;
  final double? weight;
  final double confidence;
  final String rawText;

  const OcrResult({
    this.systolic,
    this.diastolic,
    this.heartRate,
    this.weight,
    required this.confidence,
    required this.rawText,
  });

  bool get hasValue =>
      systolic != null ||
      diastolic != null ||
      weight != null ||
      heartRate != null;
}

/// UC02 — quét ảnh thiết bị đo bằng ML Kit Text Recognition (on-device) + tiền xử lý ảnh LCD 7 đoạn.
/// Kết quả chỉ là số ỨNG VIÊN: giao diện phải hiện cho người dùng xác nhận/sửa trước khi lưu.
class DeviceOcrService {
  final ImagePicker _picker = ImagePicker();

  Future<XFile?> pickImage({required bool fromCamera}) {
    return _picker.pickImage(
      source: fromCamera ? ImageSource.camera : ImageSource.gallery,
      maxWidth: 1440,
      maxHeight: 1440,
      imageQuality: 88,
    );
  }

  /// Chuyển màn hình LED sáng trên nền kính sáng/tối (vd. cân điện tử mặt kính trắng LED trắng)
  /// thành chữ số đen rõ nét trên nền trắng bằng White Top-Hat hình thái học (`gray - opening(gray)`)
  /// + kéo giãn độ nhạy cố định cho nét LED mảnh + đảo màu + nối nét 7 đoạn.
  @visibleForTesting
  static img.Image extractBrightLedToDarkOnWhite(img.Image srcGray) {
    var work = srcGray;
    const maxEdge = 960;
    if (work.width > maxEdge || work.height > maxEdge) {
      work = work.width >= work.height
          ? img.copyResize(work, width: maxEdge)
          : img.copyResize(work, height: maxEdge);
    }
    final w = work.width;
    final h = work.height;
    final n = w * h;
    final gray = Uint8List(n);
    var idx = 0;
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        gray[idx++] = work.getPixel(x, y).r.toInt();
      }
    }

    // Morphological Opening = dilate(erode(gray)): giữ nguyên biên lớn (cạnh chân/mặt kính -> topHat = 0)
    // nhưng xóa sạch các nét LED mảnh phát sáng -> hiệu `gray - opened` chỉ giữ lại đúng nét số LED.
    final openR = (math.min(w, h) / 40).round().clamp(5, 12);
    var opened = _minMax1D(gray, w, h, openR, true, true);
    opened = _minMax1D(opened, w, h, openR, false, true);
    opened = _minMax1D(opened, w, h, openR, true, false);
    opened = _minMax1D(opened, w, h, openR, false, false);

    // Độ nhạy cố định (noiseFloor=6, saturation=28) để nét LED trắng trên nền kính trắng (+20..+40)
    // luôn đen đậm (0..40) mà không bị các vùng chênh sáng lớn khác (khe ngón chân/đèn) kéo tụt tương phản.
    const noiseFloor = 6;
    const span = 22;
    final inv = Uint8List(n);
    for (var i = 0; i < n; i++) {
      final diff = gray[i] - opened[i];
      if (diff <= noiseFloor) {
        inv[i] = 255;
      } else {
        final strength = (((diff - noiseFloor) * 255) / span).round().clamp(
          0,
          255,
        );
        inv[i] = 255 - strength;
      }
    }

    // Nối khe hở giữa các thanh LED 7 đoạn sau khi đảo thành chữ đen trên nền trắng.
    final closeR = (math.min(w, h) / 260).round().clamp(1, 3);
    var closed = _minMax1D(inv, w, h, closeR, true, true);
    closed = _minMax1D(closed, w, h, closeR, false, true);
    if (closeR > 1) {
      closed = _minMax1D(closed, w, h, closeR - 1, true, false);
      closed = _minMax1D(closed, w, h, closeR - 1, false, false);
    }

    final out = img.Image(width: w, height: h);
    idx = 0;
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final v = closed[idx++];
        out.setPixelRgb(x, y, v, v, v);
      }
    }
    return out;
  }

  /// Bộ lọc hình thái học 1D trên mảng Uint8List phẳng (nhanh ~15x và tốn RAM ít hơn nhiều so với getPixel).
  static Uint8List _minMax1D(
    Uint8List src,
    int w,
    int h,
    int radius,
    bool horizontal,
    bool isMin,
  ) {
    final out = Uint8List(w * h);
    if (horizontal) {
      for (var y = 0; y < h; y++) {
        final row = y * w;
        for (var x = 0; x < w; x++) {
          final x0 = x - radius < 0 ? 0 : x - radius;
          final x1 = x + radius >= w ? w - 1 : x + radius;
          var best = isMin ? 255 : 0;
          for (var nx = x0; nx <= x1; nx++) {
            final v = src[row + nx];
            if (isMin ? v < best : v > best) best = v;
          }
          out[row + x] = best;
        }
      }
    } else {
      for (var y = 0; y < h; y++) {
        final y0 = y - radius < 0 ? 0 : y - radius;
        final y1 = y + radius >= h ? h - 1 : y + radius;
        final row = y * w;
        for (var x = 0; x < w; x++) {
          var best = isMin ? 255 : 0;
          for (var ny = y0; ny <= y1; ny++) {
            final v = src[ny * w + x];
            if (isMin ? v < best : v > best) best = v;
          }
          out[row + x] = best;
        }
      }
    }
    return out;
  }

  /// Tạo các biến thể ảnh đã tiền xử lý (crop vùng LCD, xám, tăng tương phản, nối nét 7 đoạn,
  /// và tách LED sáng trên mặt kính sáng cho cân điện tử) trong Isolate nền.
  Future<List<({String name, Uint8List bytes})>> _buildPreprocessedVariants(
    Uint8List rawBytes,
    HealthMetricType type,
  ) {
    return Isolate.run(() {
      final decoded = img.decodeImage(rawBytes);
      if (decoded == null) return <({String name, Uint8List bytes})>[];

      var upright = img.bakeOrientation(decoded);
      const maxEdge = 1440;
      if (upright.width > maxEdge || upright.height > maxEdge) {
        upright = upright.width >= upright.height
            ? img.copyResize(upright, width: maxEdge)
            : img.copyResize(upright, height: maxEdge);
      }

      img.Image capScale(img.Image src, {int maxWidth = 1600}) {
        final targetW = (src.width * 1.5).round().clamp(src.width, maxWidth);
        if (targetW <= src.width) return src;
        final targetH = (src.height * targetW / src.width).round();
        return img.copyResize(
          src,
          width: targetW,
          height: targetH,
          interpolation: img.Interpolation.linear,
        );
      }

      img.Image centerCropRatio(img.Image src, double insetX, double insetY) {
        if (src.width < 260 || src.height < 260) return img.Image.from(src);
        final x = (src.width * insetX).round();
        final y = (src.height * insetY).round();
        final w = (src.width - x * 2).clamp(100, src.width);
        final h = (src.height - y * 2).clamp(100, src.height);
        return img.copyCrop(src, x: x, y: y, width: w, height: h);
      }

      img.Image bridgeDarkSegments(img.Image src) {
        // Thu nhỏ tạm về <= 960px trước khi chạy closing để xử lý nhanh < 300ms trên iPhone.
        var work = src;
        const maxMorphEdge = 960;
        if (work.width > maxMorphEdge || work.height > maxMorphEdge) {
          work = work.width >= work.height
              ? img.copyResize(work, width: maxMorphEdge)
              : img.copyResize(work, height: maxMorphEdge);
        }
        final w = work.width;
        final h = work.height;
        final gray = Uint8List(w * h);
        var idx = 0;
        for (var y = 0; y < h; y++) {
          for (var x = 0; x < w; x++) {
            gray[idx++] = work.getPixel(x, y).r.toInt();
          }
        }
        final closeR = (math.min(w, h) / 220).round().clamp(2, 4);
        final erodeR = (closeR - 1).clamp(1, 3);
        var buf = _minMax1D(gray, w, h, closeR, true, true);
        buf = _minMax1D(buf, w, h, closeR, false, true);
        buf = _minMax1D(buf, w, h, erodeR, true, false);
        buf = _minMax1D(buf, w, h, erodeR, false, false);

        final out = img.Image(width: w, height: h);
        idx = 0;
        for (var y = 0; y < h; y++) {
          for (var x = 0; x < w; x++) {
            final v = buf[idx++];
            out.setPixelRgb(x, y, v, v, v);
          }
        }
        return img.gaussianBlur(out, radius: 1);
      }

      // Ảnh xám gốc dùng chung cho các bộ lọc LED sáng & LCD tối.
      final baseGray = img.grayscale(img.Image.from(upright));

      // Biến thể chuyên dụng cho màn hình LED phát sáng (cân mặt kính trắng/đen LED sáng).
      final ledFull = extractBrightLedToDarkOnWhite(baseGray);
      final ledFullBytes = Uint8List.fromList(
        img.encodeJpg(ledFull, quality: 92),
      );

      // Pass 1: Crop sát vùng màn hình trung tâm, chuẩn hoá dải sáng, tăng tương phản.
      var p1 = centerCropRatio(baseGray, 0.10, 0.08);
      p1 = img.normalize(p1, min: 0, max: 255);
      p1 = img.contrast(p1, contrast: 175);
      p1 = capScale(p1);
      final b1 = Uint8List.fromList(img.encodeJpg(p1, quality: 90));

      // Pass 2: Giữ khung rộng hơn + nối khe hở 7 đoạn + tương phản cao.
      var p2 = centerCropRatio(baseGray, 0.03, 0.03);
      p2 = img.normalize(p2, min: 0, max: 255);
      p2 = img.contrast(p2, contrast: 185);
      p2 = bridgeDarkSegments(p2);
      final b2 = Uint8List.fromList(img.encodeJpg(p2, quality: 90));

      // Pass 3: Ảnh đã xoay thẳng nguyên vẹn (dự phòng khi ảnh đã là màn hình cắt sẵn).
      var p3 = img.normalize(img.Image.from(baseGray), min: 0, max: 255);
      p3 = img.contrast(p3, contrast: 155);
      final b3 = Uint8List.fromList(img.encodeJpg(p3, quality: 88));

      if (type == HealthMetricType.weight) {
        // Trên cân đứng, dãy LED thường nằm ở nửa trên giữa 2 bàn chân.
        final topW = (ledFull.width * 0.76).round().clamp(1, ledFull.width);
        final topH = (ledFull.height * 0.62).round().clamp(1, ledFull.height);
        final topX = ((ledFull.width - topW) / 2).round();
        final ledTop = capScale(
          img.copyCrop(ledFull, x: topX, y: 0, width: topW, height: topH),
          maxWidth: 1400,
        );
        final ledTopBytes = Uint8List.fromList(
          img.encodeJpg(ledTop, quality: 92),
        );
        return [
          (name: 'led_bright_top', bytes: ledTopBytes),
          (name: 'led_bright_full', bytes: ledFullBytes),
          (name: 'crop_contrast_2x', bytes: b1),
          (name: 'lcd_bridge_2x', bytes: b2),
          (name: 'full_gray_contrast', bytes: b3),
        ];
      }

      return [
        (name: 'crop_contrast_2x', bytes: b1),
        (name: 'lcd_bridge_2x', bytes: b2),
        (name: 'full_gray_contrast', bytes: b3),
        (name: 'led_bright_full', bytes: ledFullBytes),
      ];
    });
  }

  Future<OcrResult> parseDevicePhoto(XFile image, HealthMetricType type) async {
    final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
    Directory? tempDir;
    try {
      final rawBytes = await image.readAsBytes();
      final isBp = type == HealthMetricType.bloodPressure;
      var best = const OcrResult(confidence: 0, rawText: '');

      Future<bool> runPass(String path, {Uint8List? fullFrame}) async {
        final recognized = await recognizer.processImage(
          InputImage.fromFilePath(path),
        );
        if (type == HealthMetricType.weight && _hasBpLabels(recognized.text)) {
          best = OcrResult(confidence: 0, rawText: recognized.text);
          return true;
        }
        final result = parseRecognizedText(recognized, type);
        if (result.confidence > best.confidence) best = result;

        if (best.confidence >= 0.85) return true;
        if (!isBp || fullFrame == null) return false;
        final anchors = _extractBpLabelAnchors(recognized);
        if (anchors.length < 2 ||
            _looksLikeNonDeviceText(recognized.text, hasMedicalLabels: true)) {
          return false;
        }
        // Tọa độ nhãn chỉ hợp lệ trên chính ảnh đã đưa vào ML Kit.
        final lcd = await decodeSevenSegmentBpFromBytes(
          fullFrame,
          anchors,
          baseRawText: recognized.text,
        );
        if (lcd.confidence > best.confidence) best = lcd;
        return best.confidence >= 0.85;
      }

      // Ảnh rõ thường đã đủ nhãn, không cần tạo nhiều JPEG tạm.
      if (await runPass(image.path, fullFrame: rawBytes)) return best;
      final variants = await _buildPreprocessedVariants(rawBytes, type);
      if (variants.isNotEmpty) {
        tempDir = await Directory.systemTemp.createTemp('ocr_lcd_');
        for (final (i, v) in variants.indexed) {
          final file = File('${tempDir.path}/pass_$i.jpg');
          await file.writeAsBytes(v.bytes);
          if (await runPass(
            file.path,
            fullFrame: v.name == 'full_gray_contrast' ? v.bytes : null,
          )) {
            break;
          }
        }
      }
      return best;
    } finally {
      try {
        await recognizer.close();
      } finally {
        if (tempDir != null && await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      }
    }
  }

  /// Tách số có sử dụng thông tin hình học (tọa độ các dòng chữ trên ảnh ML Kit),
  /// sau đó bổ sung/fallback về [parseText].
  OcrResult parseRecognizedText(
    RecognizedText recognized,
    HealthMetricType type,
  ) {
    if (type == HealthMetricType.bloodPressure &&
        recognized.blocks.isNotEmpty) {
      final geoResult = _parseBloodPressureWithGeometry(recognized);
      // Khi các nhãn nằm trên những hàng riêng, thứ tự khối văn bản
      // không cho biết số bị thiếu thuộc hàng nào.
      final anchors = _extractBpLabelAnchors(recognized);
      if (anchors.map((a) => a.top).toSet().length >= 2 && geoResult.hasValue) {
        return geoResult;
      }
      final textResult = _parseBloodPressure(recognized.text);
      if (geoResult.confidence >= textResult.confidence && geoResult.hasValue) {
        return geoResult;
      }
      if (textResult.hasValue) return textResult;
      return geoResult;
    }
    return parseText(recognized.text, type);
  }

  /// Tách số từ văn bản OCR (public để dễ kiểm thử).
  OcrResult parseText(String text, HealthMetricType type) {
    switch (type) {
      case HealthMetricType.bloodPressure:
        return _parseBloodPressure(text);
      case HealthMetricType.weight:
        return _parseWeight(text);
      case HealthMetricType.heartRate:
        final ints = _integers(text).where((n) => n >= 30 && n <= 220).toList();
        if (ints.isEmpty) return OcrResult(confidence: 0, rawText: text);
        return OcrResult(heartRate: ints.first, confidence: 0.6, rawText: text);
      default:
        return OcrResult(confidence: 0, rawText: text);
    }
  }

  static const Set<String> _knownLabels = {
    'SYS',
    'SYSTOLIC',
    'DIA',
    'DIASTOLIC',
    'PUL',
    'PULSE',
    'HR',
    'BPM',
    'MMHG',
    'KPA',
    'MAP',
    'AVG',
    'MEM',
    'SET',
    'OK',
    'ERR',
    'ERROR',
    'LO',
    'HI',
    'AM',
    'PM',
    'KG',
    'LB',
    'LBS',
    'CM',
    'OMRON',
    'MICROLIFE',
    'BEURER',
    'ROSSMAX',
    'MIN',
  };

  static const Set<String> _englishStopwords = {
    'IS',
    'OS',
    'SO',
    'ID',
    'OD',
    'SI',
    'BI',
    'BO',
    'DO',
    'GO',
    'LO',
    'NO',
    'TO',
    'ILL',
    'OLD',
    'OIL',
    'SOL',
    'LOG',
    'DOG',
    'GOD',
    'BIG',
    'DIG',
    'GIG',
    'LID',
    'DID',
    'IDS',
    'SOS',
    'OBS',
    'BOS',
    'ODD',
    'BOB',
    'BIB',
    'SIS',
  };

  static const Map<String, String> _sevenSegmentCharMap = {
    'O': '0',
    'o': '0',
    'D': '0',
    'Q': '0',
    'l': '1',
    'I': '1',
    'i': '1',
    '|': '1',
    '!': '1',
    'Z': '2',
    'z': '2',
    'S': '5',
    's': '5',
    'b': '6',
    'G': '6',
    'B': '8',
    'g': '9',
    'q': '9',
  };

  /// Chỉ chuẩn hóa ký tự dễ nhận nhầm của font 7 đoạn khi token nằm trong cụm số
  /// (chứa chữ số hoặc toàn ký tự 7-segment không thuộc từ thông thường / nhãn thiết bị).
  static String _normalizeToken(String rawToken, {bool allowDecimal = false}) {
    final trimmed = rawToken.replaceAll(RegExp(r'^[^\w|!]+|[^\w|!]+$'), '');
    if (trimmed.isEmpty) return rawToken;
    final upper = trimmed.toUpperCase();
    if (_knownLabels.contains(upper) || _englishStopwords.contains(upper)) {
      return rawToken;
    }

    var hasDigit = false;
    var hasMapping = false;
    final converted = StringBuffer();

    for (var i = 0; i < trimmed.length; i++) {
      final ch = trimmed[i];
      if (ch.codeUnitAt(0) >= 48 && ch.codeUnitAt(0) <= 57) {
        hasDigit = true;
        converted.write(ch);
      } else if (allowDecimal && (ch == '.' || ch == ',')) {
        converted.write(ch);
      } else if (_sevenSegmentCharMap.containsKey(ch)) {
        hasMapping = true;
        converted.write(_sevenSegmentCharMap[ch]);
      } else {
        // Ký tự chữ cái không phải số 7 đoạn (ví dụ Y, A, P, M) -> giữ nguyên token gốc.
        return rawToken;
      }
    }

    if (!hasMapping) return rawToken;
    // Yêu cầu có ít nhất 1 chữ số thật hoặc cụm từ 2 ký tự trở lên toàn ký tự 7-segment (vd: Bl -> 81).
    if (!hasDigit && trimmed.length < 2) return rawToken;

    final result = converted.toString();
    return rawToken.replaceFirst(trimmed, result);
  }

  /// Tiền xử lý một dòng text thô: bỏ giờ (`12:30`), tách `130/80`, chuẩn hóa lỗi 7 đoạn
  /// và ghép các chữ số rời trên cùng dòng (vd: `"1 0 7"` -> `"107"`).
  static String _normalizeLine(String line, {bool allowDecimal = false}) {
    // Bỏ định dạng giờ (12:30) và ngày (12/11/2026) để không bắt nhầm thành chỉ số.
    var cleaned = line
        .replaceAll(RegExp(r'\b[A-Za-z]{1,6}-\d{2,5}\b'), ' ')
        .replaceAll(RegExp(r'\b\d{1,2}:\d{2}(:\d{2})?\b'), ' ')
        .replaceAll(RegExp(r'\b\d{1,4}[/-]\d{1,2}[/-]\d{1,4}\b'), ' ');

    // Nếu không phải decimal thì tách dấu `/` giữa 2 số (vd: `130/80` -> `130 80`).
    if (!allowDecimal) {
      cleaned = cleaned.replaceAll('/', ' ');
    }

    final rawTokens = cleaned.split(RegExp(r'\s+')).where((t) => t.isNotEmpty);
    final normalizedTokens = rawTokens
        .map((t) => _normalizeToken(t, allowDecimal: allowDecimal))
        .toList();

    // Ghép các cụm số 1 chữ số rời rạc liền nhau trên cùng dòng (vd: "1", "0", "7" -> "107").
    final merged = <String>[];
    final singleDigitReg = RegExp(r'^\d$');
    final intTokenReg = RegExp(r'^\d{1,2}$');

    var i = 0;
    while (i < normalizedTokens.length) {
      final cur = normalizedTokens[i];
      if (intTokenReg.hasMatch(cur) && i + 1 < normalizedTokens.length) {
        final next = normalizedTokens[i + 1];
        if ((singleDigitReg.hasMatch(cur) || singleDigitReg.hasMatch(next)) &&
            intTokenReg.hasMatch(next) &&
            cur.length + next.length <= 3) {
          var combined = cur + next;
          i += 2;
          while (i < normalizedTokens.length &&
              combined.length < 3 &&
              singleDigitReg.hasMatch(normalizedTokens[i])) {
            combined += normalizedTokens[i];
            i++;
          }
          merged.add(combined);
          continue;
        }
      }
      merged.add(cur);
      i++;
    }

    return merged.join(' ');
  }

  List<int> _integers(String text) {
    final normalized = text
        .split('\n')
        .map((line) => _normalizeLine(line))
        .join('\n');
    return RegExp(r'(?<![A-Za-z0-9.,])\d{2,3}(?![\d]|[.,]\d)')
        .allMatches(normalized)
        .map((m) => int.parse(m.group(0)!))
        .toList();
  }

  static final RegExp _sysLabelReg = RegExp(
    r'\b(SYS|SYSTOLIC|TÂM THU|TAM THU)\b',
    caseSensitive: false,
  );
  static final RegExp _diaLabelReg = RegExp(
    r'\b(DIA|DIASTOLIC|TÂM TRƯƠNG|TAM TRUONG)\b',
    caseSensitive: false,
  );
  static final RegExp _pulLabelReg = RegExp(
    r'\b(PULSE|PUL|HR|BPM|NHỊP TIM|NHIP TIM|/MIN)\b',
    caseSensitive: false,
  );
  static final RegExp _weightLabelReg = RegExp(
    r'\b(KG|LB|LBS|BMI|CÂN|WEIGHT)\b',
    caseSensitive: false,
  );
  static final RegExp _codeSyntaxReg = RegExp(
    r'[{};]|=>|\(\)\s*\{|\b(import|void|final|const|class|return|expect|group|test)\b',
  );

  /// Từ chối ảnh không phải màn hình thiết bị đo (màn hình máy tính/code, trang sách, hóa đơn...)
  /// để tránh nhặt số ngẫu nhiên trong văn bản dài làm chỉ số sức khỏe.
  static bool _looksLikeNonDeviceText(
    String text, {
    required bool hasMedicalLabels,
  }) {
    if (_codeSyntaxReg.hasMatch(text)) return true;
    final unrelatedWords = RegExp(r'[A-Za-zÀ-ỹ]{3,}')
        .allMatches(text)
        .map((m) => m.group(0)!.toUpperCase())
        .where((w) => !_knownLabels.contains(w))
        .length;
    if (unrelatedWords >= 16) return true;
    if (!hasMedicalLabels && unrelatedWords >= 6) return true;
    final nonEmptyLines = text
        .split('\n')
        .where((l) => l.trim().isNotEmpty)
        .length;
    if (!hasMedicalLabels && nonEmptyLines >= 8) return true;
    return false;
  }

  /// Phân tích theo nhãn + tọa độ dòng từ ML Kit để xử lý trường hợp nhãn và số nằm ở 2 cột tách biệt.
  OcrResult _parseBloodPressureWithGeometry(RecognizedText recognized) {
    final lines = <TextLine>[
      for (final block in recognized.blocks) ...block.lines,
    ];
    if (lines.isEmpty) return _parseBloodPressure(recognized.text);

    final labelKinds = <String>{};
    final labelLines = <({String kind, TextLine line})>[];
    final numLines = <({int value, double cy})>[];

    for (final line in lines) {
      final raw = line.text.trim();
      if (_sysLabelReg.hasMatch(raw)) {
        labelKinds.add('sys');
        labelLines.add((kind: 'sys', line: line));
      }
      if (_diaLabelReg.hasMatch(raw)) {
        labelKinds.add('dia');
        labelLines.add((kind: 'dia', line: line));
      }
      if (_pulLabelReg.hasMatch(raw)) {
        labelKinds.add('pul');
        labelLines.add((kind: 'pul', line: line));
      }

      final ints = _integers(raw);
      final box = line.boundingBox;
      final cy = box.center.dy;
      for (final n in ints) {
        if (n >= 30 && n <= 260) {
          numLines.add((value: n, cy: cy));
        }
      }
    }

    if (_looksLikeNonDeviceText(
          recognized.text,
          hasMedicalLabels: labelKinds.isNotEmpty,
        ) ||
        numLines.isEmpty) {
      return OcrResult(confidence: 0, rawText: recognized.text);
    }

    numLines.sort((a, b) => a.cy.compareTo(b.cy));

    int? sys;
    int? dia;
    int? pul;
    final usedIndices = <int>{};

    int? pickClosestToLabel(String kind, bool Function(int) valid) {
      final candidates = labelLines.where((l) => l.kind == kind).toList();
      if (candidates.isEmpty) return null;
      final labelBox = candidates.first.line.boundingBox;
      final labelCy = labelBox.center.dy;

      int? bestIdx;
      double bestDist = double.infinity;
      for (var i = 0; i < numLines.length; i++) {
        if (usedIndices.contains(i)) continue;
        final item = numLines[i];
        if (!valid(item.value)) continue;
        final dist = (item.cy - labelCy).abs();
        if (labelLines.any(
          (other) =>
              other.kind != kind &&
              (other.line.boundingBox.center.dy - item.cy).abs() < dist,
        )) {
          continue;
        }
        final tolerance = labelBox.height * 1.8;
        if (dist <= tolerance && dist < bestDist) {
          bestDist = dist;
          bestIdx = i;
        }
      }
      if (bestIdx != null) {
        usedIndices.add(bestIdx);
        return numLines[bestIdx].value;
      }
      return null;
    }

    sys = pickClosestToLabel('sys', (v) => v >= 70 && v <= 260);
    dia = pickClosestToLabel(
      'dia',
      (v) => v >= 30 && v <= 160 && (sys == null || v < sys),
    );
    pul = pickClosestToLabel('pul', (v) => v >= 30 && v <= 220);

    // Nếu ghép theo tọa độ chưa đủ, lấy theo thứ tự trên xuống dưới trong ảnh.
    final remaining = <int>[
      for (var i = 0; i < numLines.length; i++)
        if (!usedIndices.contains(i)) numLines[i].value,
    ];

    if (sys == null && !labelKinds.contains('sys')) {
      final idx = remaining.indexWhere((v) => v >= 70 && v <= 260);
      if (idx != -1) {
        sys = remaining.removeAt(idx);
      }
    }
    if (dia == null && sys != null && !labelKinds.contains('dia')) {
      final idx = remaining.indexWhere((v) => v >= 30 && v <= 160 && v < sys!);
      if (idx != -1) {
        dia = remaining.removeAt(idx);
      }
    }
    if (pul == null &&
        sys != null &&
        dia != null &&
        !labelKinds.contains('pul')) {
      final idx = remaining.indexWhere((v) => v >= 30 && v <= 220);
      if (idx != -1) {
        pul = remaining.removeAt(idx);
      }
    }

    return _buildBpResult(
      sys: sys,
      dia: dia,
      pul: pul,
      rawText: recognized.text,
      labelCount: labelKinds.length,
    );
  }

  OcrResult _parseBloodPressure(String text) {
    final lines = text
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty)
        .toList();

    final labelKinds = <String>{
      if (_sysLabelReg.hasMatch(text)) 'sys',
      if (_diaLabelReg.hasMatch(text)) 'dia',
      if (_pulLabelReg.hasMatch(text)) 'pul',
    };
    if (_looksLikeNonDeviceText(
      text,
      hasMedicalLabels: labelKinds.isNotEmpty,
    )) {
      return OcrResult(confidence: 0, rawText: text);
    }

    int? sys;
    int? dia;
    int? pul;

    bool isAnyLabel(String s) =>
        _sysLabelReg.hasMatch(s) ||
        _diaLabelReg.hasMatch(s) ||
        _pulLabelReg.hasMatch(s);

    // Ưu tiên 1: gán theo nhãn cùng dòng hoặc dòng ngay kế tiếp (vd: "SYS 107" hoặc "SYS\n107"),
    // tránh gán nhầm số đầu tiên cho nhãn cuối cùng khi nhiều nhãn đứng thành 1 khối (SYS\nDIA\nPULSE\n107\n71\n81).
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      // Khi ML Kit gộp cả màn hình vào một dòng, dùng thứ tự các số
      // thay vì cấp cùng một số cho nhiều nhãn.
      if ([
            _sysLabelReg,
            _diaLabelReg,
            _pulLabelReg,
          ].where((label) => label.hasMatch(line)).length >
          1) {
        continue;
      }
      List<int> nearbyNums() {
        final sameLine = _integers(line);
        if (sameLine.isNotEmpty) return sameLine;
        final prevIsLabel = i > 0 && isAnyLabel(lines[i - 1]);
        if (!prevIsLabel && i + 1 < lines.length && !isAnyLabel(lines[i + 1])) {
          return _integers(lines[i + 1]);
        }
        return const [];
      }

      if (sys == null && _sysLabelReg.hasMatch(line)) {
        final cands = nearbyNums().where((v) => v >= 70 && v <= 260).toList();
        if (cands.isNotEmpty) sys = cands.first;
      }
      if (dia == null && _diaLabelReg.hasMatch(line)) {
        final cands = nearbyNums()
            .where((v) => v >= 30 && v <= 160 && (sys == null || v < sys))
            .toList();
        if (cands.isNotEmpty) dia = cands.first;
      }
      if (pul == null && _pulLabelReg.hasMatch(line)) {
        final cands = nearbyNums().where((v) => v >= 30 && v <= 220).toList();
        if (cands.isNotEmpty) pul = cands.first;
      }
    }

    // Ưu tiên 2: theo thứ tự xuất hiện (số đầu = tâm thu, số hai = tâm trương, số ba = nhịp tim).
    final nums = _integers(text);
    final used = <int>[?sys, ?dia, ?pul];
    final available = List<int>.from(nums);
    for (final u in used) {
      available.remove(u);
    }

    var idx = 0;
    if (sys == null) {
      for (; idx < available.length; idx++) {
        if (available[idx] >= 70 && available[idx] <= 260) {
          sys = available[idx];
          idx++;
          break;
        }
      }
    }
    if (dia == null && sys != null) {
      for (; idx < available.length; idx++) {
        if (available[idx] >= 30 &&
            available[idx] <= 160 &&
            available[idx] < sys) {
          dia = available[idx];
          idx++;
          break;
        }
      }
    }
    if (pul == null && dia != null) {
      for (; idx < available.length; idx++) {
        if (available[idx] >= 30 && available[idx] <= 220) {
          pul = available[idx];
          break;
        }
      }
    }

    return _buildBpResult(
      sys: sys,
      dia: dia,
      pul: pul,
      rawText: text,
      labelCount: labelKinds.length,
    );
  }

  static OcrResult _buildBpResult({
    required int? sys,
    required int? dia,
    required int? pul,
    required String rawText,
    int labelCount = 0,
  }) {
    if (sys == null || dia == null) {
      return OcrResult(
        systolic: sys,
        diastolic: dia,
        heartRate: pul,
        confidence: 0.15 * [?sys, ?dia, ?pul].length,
        rawText: rawText,
      );
    }
    // Khi không có nhãn y tế (SYS/DIA/PUL), kiểm tra hợp lý sinh lý để tránh bắt nhầm số ngẫu nhiên.
    if (labelCount == 0) {
      final pulsePressure = sys - dia;
      if (dia < 40 || dia > 140 || pulsePressure < 15 || pulsePressure > 120) {
        return OcrResult(confidence: 0, rawText: rawText);
      }
      return OcrResult(
        systolic: sys,
        diastolic: dia,
        heartRate: pul,
        confidence: pul != null ? 0.65 : 0.55,
        rawText: rawText,
      );
    }
    final conf = labelCount >= 2
        ? (pul != null ? 0.90 : 0.78)
        : (pul != null ? 0.75 : 0.65);
    return OcrResult(
      systolic: sys,
      diastolic: dia,
      heartRate: pul,
      confidence: conf,
      rawText: rawText,
    );
  }

  static bool _hasBpLabels(String text) =>
      _sysLabelReg.hasMatch(text) ||
      _diaLabelReg.hasMatch(text) ||
      RegExp(r'mmhg\b', caseSensitive: false).hasMatch(text);

  OcrResult _parseWeight(String text) {
    if (_hasBpLabels(text) ||
        _looksLikeNonDeviceText(
          text,
          hasMedicalLabels: _weightLabelReg.hasMatch(text),
        )) {
      return OcrResult(confidence: 0, rawText: text);
    }
    final normalizedLines = text
        .split('\n')
        .map((line) => _normalizeLine(line, allowDecimal: true))
        .toList();
    final normalized = normalizedLines.join('\n');

    // Chỉ số BMI và số đo cơ thể có thể đứng trước cân nặng trên cân thông minh.
    // Đơn vị ghi cạnh số được ưu tiên, dữ liệu ứng dụng luôn lưu bằng kg.
    final withUnit = RegExp(
      r"(?<![\d.,])(\d{1,3}(?:[.,]\d{1,2}|[ \t']+\d{1,2})?)\s*(kg|lbs?)\b",
      caseSensitive: false,
    ).firstMatch(normalized);
    if (withUnit != null) {
      final number = withUnit.group(1)!.replaceFirst(RegExp(r"[, \t']+"), '.');
      final value = double.parse(number);
      final pounds = withUnit.group(2)!.toLowerCase().startsWith('lb');
      final kg = pounds ? (value * 0.45359237 * 100).round() / 100 : value;
      if (kg >= 1 && kg <= 300) {
        return OcrResult(weight: kg, confidence: 0.9, rawText: text);
      }
    }
    if (RegExp(r'\b(BMI|lbs?)\b', caseSensitive: false).hasMatch(text)) {
      return OcrResult(confidence: 0, rawText: text);
    }

    // 1. Số thập phân rõ ràng (vd. 44.25, 62,5, 105.4).
    final decimals = RegExp(r'\d{1,3}[.,]\d{1,2}')
        .allMatches(normalized)
        .map((m) => double.tryParse(m.group(0)!.replaceAll(',', '.')))
        .whereType<double>()
        .where((v) => v >= 1 && v <= 300)
        .toList();
    if (decimals.isNotEmpty) {
      return OcrResult(weight: decimals.first, confidence: 0.88, rawText: text);
    }

    // 2. Cân LED mất dấu chấm thành khoảng trắng hoặc dấu nháy (vd. "44 25" -> 44.25).
    for (final line in normalizedLines) {
      final spaced = RegExp(r'\b(\d{2,3})[\s\x27]+(\d{1,2})\b')
          .firstMatch(line);
      if (spaced != null) {
        final whole = int.tryParse(spaced.group(1)!);
        final frac = spaced.group(2)!;
        if (whole != null && whole >= 20 && whole <= 250) {
          final parsed = double.tryParse('$whole.$frac');
          if (parsed != null && parsed >= 20 && parsed <= 250) {
            return OcrResult(weight: parsed, confidence: 0.80, rawText: text);
          }
        }
      }
    }

    // 3. Cân điện tử 2 chữ số thập phân bị ML Kit bỏ qua dấu chấm nhỏ (vd. "4425" -> 44.25, "10525" -> 105.25).
    final longDigits = RegExp(r'(?<!\d)\d{4,5}(?!\d)')
        .allMatches(normalized)
        .map((m) => int.tryParse(m.group(0)!))
        .whereType<int>()
        .toList();
    for (final n in longDigits) {
      if (n >= 2000 && n <= 25000) {
        return OcrResult(weight: n / 100.0, confidence: 0.78, rawText: text);
      }
      if (n >= 1000 && n < 2000) {
        return OcrResult(weight: n / 10.0, confidence: 0.72, rawText: text);
      }
    }

    // 4. Số 3 chữ số vượt ngưỡng cân nguyên (vd. "442" -> 44.2, "625" -> 62.5) hoặc cân nguyên 20..220.
    final allInts = _integers(text);
    for (final n in allInts) {
      if (n > 220 && n <= 999) {
        return OcrResult(weight: n / 10.0, confidence: 0.72, rawText: text);
      }
    }
    final wholeWeights = allInts.where((n) => n >= 20 && n <= 220).toList();
    if (wholeWeights.isNotEmpty) {
      return OcrResult(
        weight: wholeWeights.first.toDouble(),
        confidence: 0.60,
        rawText: text,
      );
    }
    return OcrResult(confidence: 0, rawText: text);
  }

  List<({String kind, double left, double top, double right, double bottom})>
  _extractBpLabelAnchors(RecognizedText recognized) {
    final result =
        <
          ({String kind, double left, double top, double right, double bottom})
        >[];
    final seen = <String>{};
    for (final block in recognized.blocks) {
      for (final line in block.lines) {
        final raw = line.text.trim();
        String? kind;
        if (!seen.contains('sys') && _sysLabelReg.hasMatch(raw)) {
          kind = 'sys';
        } else if (!seen.contains('dia') && _diaLabelReg.hasMatch(raw)) {
          kind = 'dia';
        } else if (!seen.contains('pul') && _pulLabelReg.hasMatch(raw)) {
          kind = 'pul';
        }
        if (kind != null) {
          final pattern = switch (kind) {
            'sys' => _sysLabelReg,
            'dia' => _diaLabelReg,
            _ => _pulLabelReg,
          };
          final element = line.elements
              .where((e) => pattern.hasMatch(e.text))
              .firstOrNull;
          final box = element?.boundingBox ?? line.boundingBox;
          seen.add(kind);
          result.add((
            kind: kind,
            left: box.left,
            top: box.top,
            right: box.right,
            bottom: box.bottom,
          ));
        }
      }
    }
    return result;
  }

  /// Giải mã chữ số 7 đoạn ngoại tuyến từ ảnh gốc dựa trên tọa độ nhãn (`SYS`, `DIA`, `PULSE`).
  @visibleForTesting
  Future<OcrResult> decodeSevenSegmentBpFromBytes(
    Uint8List rawBytes,
    List<({String kind, double left, double top, double right, double bottom})>
    anchors, {
    String baseRawText = '',
  }) {
    return Isolate.run(() {
      final decoded = img.decodeImage(rawBytes);
      if (decoded == null) {
        return OcrResult(confidence: 0, rawText: baseRawText);
      }
      final upright = img.bakeOrientation(decoded);
      final gray = img.grayscale(upright);

      final empty = OcrResult(confidence: 0, rawText: baseRawText);
      final anchorMap = {
        for (final a in anchors)
          if (a.left >= 0 &&
              a.right <= gray.width &&
              a.top >= 0 &&
              a.bottom <= gray.height &&
              a.right > a.left &&
              a.bottom > a.top)
            a.kind: a,
      };
      const order = ['sys', 'dia', 'pul'];
      final rows = order.where(anchorMap.containsKey).toList();
      if (rows.length < 2) return empty;
      final first = anchorMap[rows.first]!;
      final last = anchorMap[rows.last]!;
      final firstY = (first.top + first.bottom) / 2;
      final firstIndex = order.indexOf(first.kind);
      final step =
          ((last.top + last.bottom) / 2 - firstY) /
          (order.indexOf(last.kind) - firstIndex);
      if (step < 16 ||
          step > gray.height / 2 ||
          (last.left - first.left).abs() > step) {
        return empty;
      }

      // Chọn một phía cho cả cụm, không trộn các hàng ở hai bên nhãn.
      OcrResult readSide(bool left) {
        int? read(String kind) {
          final label = anchorMap[kind];
          final y = label == null
              ? firstY + (order.indexOf(kind) - firstIndex) * step
              : (label.top + label.bottom) / 2;
          final edge = left ? (label ?? first).left : (label ?? first).right;
          return _decodeRowSevenSegment(gray, y, step, edge, left);
        }

        final sys = read('sys');
        final dia = read('dia');
        if (sys == null ||
            dia == null ||
            sys < 50 ||
            sys > 250 ||
            dia < 30 ||
            dia > 180 ||
            dia >= sys) {
          return empty;
        }
        final pul = read('pul');
        return _buildBpResult(
          sys: sys,
          dia: dia,
          pul: pul != null && pul >= 30 && pul <= 220 ? pul : null,
          rawText: baseRawText,
          labelCount: rows.length,
        );
      }

      final left = readSide(true);
      final right = readSide(false);
      if (left.hasValue && right.hasValue) return empty;
      return left.hasValue ? left : right;
    });
  }

  /// Tìm dải nét gần tâm nhãn, rồi tách các chữ số theo cột.
  /// Khoảng cách nhãn xác định vùng tìm, không ấn định chiều cao chữ số.
  static int? _decodeRowSevenSegment(
    img.Image gray,
    double cy,
    double step,
    double edge,
    bool left,
  ) {
    final x0 = math.max(0, (edge + (left ? -2.05 : 0.05) * step).round());
    final x1 = math.min(
      gray.width,
      (edge + (left ? -0.05 : 2.05) * step).round(),
    );
    final y0 = math.max(0, (cy - step * 0.75).round());
    final y1 = math.min(gray.height, (cy + step * 0.75).round());
    final w = x1 - x0;
    final h = y1 - y0;
    if (w < step * 0.55 || h < step * 0.65) return null;

    final pixels = Uint8List(w * h);
    final histogram = List.filled(256, 0);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final v = gray.getPixel(x0 + x, y0 + y).r.toInt();
        pixels[y * w + x] = v;
        histogram[v]++;
      }
    }
    int percentile(double fraction) {
      var count = 0;
      for (var i = 0; i < 256; i++) {
        count += histogram[i];
        if (count >= pixels.length * fraction) return i;
      }
      return 255;
    }

    final dark = percentile(0.05);
    final bg = percentile(0.65);
    if (bg - dark < 35) return null;
    final threshold = (dark + (bg - dark) * 0.38).round();

    // Bỏ vạch dọc/viền LCD chạy xuyên qua nhiều hàng.
    final ink = Uint8List(w * h);
    final rowHits = List.filled(h, 0);
    for (var x = 0; x < w; x++) {
      var count = 0;
      for (var y = 0; y < h; y++) {
        if (pixels[y * w + x] < threshold) count++;
      }
      if (count > h * 0.80) continue;
      for (var y = 0; y < h; y++) {
        if (pixels[y * w + x] < threshold) {
          ink[y * w + x] = 1;
          rowHits[y]++;
        }
      }
    }

    // Nối các khe hẹp giữa các thanh trong cùng một hàng.
    final bands = <(int, int)>[];
    for (var y = 0; y < h; y++) {
      if (rowHits[y] < step * 0.075 || rowHits[y] > w * 0.72) continue;
      if (bands.isEmpty || y - bands.last.$2 > 1 + (step * 0.035).round()) {
        bands.add((y, y));
      } else {
        bands.last = (bands.last.$1, y);
      }
    }
    final candidates = bands.where((b) {
      final height = b.$2 - b.$1 + 1;
      return height >= step * 0.34 &&
          height <= step * 1.04 &&
          (y0 + (b.$1 + b.$2) / 2 - cy).abs() <= step * 0.38;
    }).toList();
    if (candidates.length != 1) return null;
    final (top, bottom) = candidates.single;
    final height = bottom - top + 1;
    final boxes = <({int x0, int y0, int x1, int y1})>[];
    var start = -1;
    for (var x = 0; x <= w; x++) {
      var hits = 0;
      if (x < w) {
        for (var y = top; y <= bottom; y++) {
          hits += ink[y * w + x];
        }
      }
      if (hits >= height * 0.09) {
        if (start < 0) start = x;
      } else if (start >= 0) {
        var minY = bottom;
        var maxY = top;
        for (var col = start; col < x; col++) {
          for (var y = top; y <= bottom; y++) {
            if (ink[y * w + col] != 0) {
              minY = math.min(minY, y);
              maxY = math.max(maxY, y);
            }
          }
        }
        // Một nét mảnh kéo qua khe trống phía trên/dưới là viền, không phải số 1.
        final padding = math.max(2, (height * 0.10).round());
        bool continuesPast(int end, int direction) {
          for (var i = 1; i <= padding; i++) {
            final y = end + direction * i;
            if (y < 0 || y >= h) return false;
            var hits = 0;
            for (var col = start; col < x; col++) {
              hits += ink[y * w + col];
            }
            if (hits == 0) return false;
          }
          return true;
        }

        final frame =
            x - start < height * 0.22 &&
            ((minY == top && continuesPast(top, -1)) ||
                (maxY == bottom && continuesPast(bottom, 1)));
        if (!frame &&
            maxY - minY + 1 >= height * 0.70 &&
            x - start >= height * 0.06) {
          if (x - start > height * 0.85) return null;
          boxes.add((
            x0: x0 + start,
            x1: x0 + x - 1,
            y0: y0 + top,
            y1: y0 + bottom,
          ));
        }
        start = -1;
      }
    }
    if (boxes.length < 2 || boxes.length > 3) return null;
    final digits = StringBuffer();
    for (final box in boxes) {
      final digit = _decodeSingleSevenSegmentBox(gray, box, threshold);
      if (digit == null) return null;
      digits.write(digit);
    }
    return int.tryParse(digits.toString());
  }

  static const Map<int, String> _sevenSegBitmaskTable = {
    0x7E: '0', // a,b,c,d,e,f
    0x30: '1', // b,c
    0x06: '1', // e,f (hiếm)
    0x6D: '2', // a,b,d,e,g
    0x79: '3', // a,b,c,d,g
    0x33: '4', // b,c,f,g
    0x5B: '5', // a,c,d,f,g
    0x5F: '6', // a,c,d,e,f,g
    0x1F: '6', // c,d,e,f,g
    0x70: '7', // a,b,c
    0x72: '7', // a,b,c,f
    0x7F: '8', // all
    0x7B: '9', // a,b,c,d,f,g
    0x73: '9', // a,b,c,f,g
  };

  static String? _decodeSingleSevenSegmentBox(
    img.Image gray,
    ({int x0, int y0, int x1, int y1}) box,
    int darkThresh,
  ) {
    final bw = box.x1 - box.x0 + 1;
    final bh = box.y1 - box.y0 + 1;

    double fillInRect(double fx0, double fy0, double fx1, double fy1) {
      final x0 = (box.x0 + bw * fx0).floor().clamp(box.x0, box.x1);
      final x1 = (box.x0 + bw * fx1).ceil().clamp(x0, box.x1);
      final y0 = (box.y0 + bh * fy0).floor().clamp(box.y0, box.y1);
      final y1 = (box.y0 + bh * fy1).ceil().clamp(y0, box.y1);
      var dark = 0;
      var total = 0;
      for (var y = y0; y <= y1; y++) {
        for (var x = x0; x <= x1; x++) {
          total++;
          if (gray.getPixel(x, y).r.toInt() < darkThresh) dark++;
        }
      }
      return total == 0 ? 0.0 : dark / total;
    }

    // Chữ số '1' hẹp ngang và đặc nét theo chiều dọc.
    if (bw / bh < 0.34) {
      return fillInRect(0.0, 0.05, 1.0, 0.95) >= 0.42 ? '1' : null;
    }

    // Kiểm tra 7 vùng thanh chuẩn [a, b, c, d, e, f, g].
    final ratios = [
      fillInRect(0.25, 0.00, 0.75, 0.18), // a
      fillInRect(0.72, 0.15, 1.00, 0.46), // b
      fillInRect(0.72, 0.54, 1.00, 0.85), // c
      fillInRect(0.25, 0.82, 0.75, 1.00), // d
      fillInRect(0.00, 0.54, 0.28, 0.85), // e
      fillInRect(0.00, 0.15, 0.28, 0.46), // f
      fillInRect(0.25, 0.42, 0.75, 0.58), // g
    ];

    var mask = 0;
    for (var i = 0; i < 7; i++) {
      if (ratios[i] >= 0.24) {
        mask |= 1 << (6 - i);
      }
    }

    // Không đoán thanh bị thiếu vì có thể làm đổi giá trị đo.
    return _sevenSegBitmaskTable[mask];
  }
}
