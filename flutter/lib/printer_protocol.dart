import 'dart:typed_data';

/// صورة بلونين: 1 = نقطة سوداء (تسخين)، 0 = أبيض.
class Bitmap {
  final int width, height;
  final Uint8List pixels;
  Bitmap(this.width, this.height, [Uint8List? px]) : pixels = px ?? Uint8List(width * height);

  int get rowBytes => (width + 7) >> 3;

  /// 8 نقاط بكل بايت، والبت الأعلى هو النقطة اليسرى.
  Uint8List packedRow(int y) {
    final row = Uint8List(rowBytes);
    final base = y * width;
    for (var x = 0; x < width; x++) {
      if (pixels[base + x] == 1) row[x >> 3] |= 0x80 >> (x & 7);
    }
    return row;
  }
}

enum Density { low, normal, medium, thick }

extension DensityTitle on Density {
  String get title => const {
        Density.low: 'خفيف',
        Density.normal: 'عادي',
        Density.medium: 'وسط',
        Density.thick: 'غامق',
      }[this]!;
}

enum PrintMode { mhtLegacy, mhtNew, escpos }

extension PrintModeInfo on PrintMode {
  int get widthDots => this == PrintMode.mhtLegacy ? 1680 : 1664;
}

class PrinterProtocol {
  static const dotsPerMM = 8;
  static const maxRows = 2376; // طول A4 = 297 ملم
  static const queryModel = [0x10, 0x04, 0x06];

  static List<int> setup(PrintMode mode, Density density) {
    final out = <int>[0x1B, 0x40];
    if (mode == PrintMode.escpos) return out;
    final isNew = mode == PrintMode.mhtNew;
    final heat = switch (density) {
      Density.low => isNew ? 100 : 130,
      Density.normal => isNew ? 120 : 160,
      Density.medium => isNew ? 135 : 175,
      Density.thick => isNew ? 150 : 190,
    };
    final settings = [
      [1, isNew ? 8 : 16],
      [2, 100],
      [3, 1],
      [4, isNew ? 4 : 2],
      [5, 0],
      [6, heat],
    ];
    for (final s in settings) {
      out.addAll([0x1F, 0xFD, 0x01, s[0], s[1]]);
    }
    return out;
  }

  static Uint8List job(Bitmap bitmap, PrintMode mode, Density density) {
    final out = BytesBuilder(copy: false)..add(setup(mode, density));
    switch (mode) {
      case PrintMode.mhtLegacy:
      case PrintMode.mhtNew:
        for (var y = 0; y < bitmap.height; y++) {
          out.add([0x16, bitmap.rowBytes]);
          out.add(bitmap.packedRow(y));
          out.add([0x15, 0x01]);
        }
        out.add([0x0A, 0x0A, 0x0A, 0x1F, 0x01, 0x06]);
      case PrintMode.escpos:
        var y = 0;
        while (y < bitmap.height) {
          final rows = (bitmap.height - y) < 128 ? bitmap.height - y : 128;
          out.add([0x1D, 0x76, 0x30, 0x00, bitmap.rowBytes, 0x00, rows & 0xFF, rows >> 8]);
          for (var r = y; r < y + rows; r++) {
            out.add(bitmap.packedRow(r));
          }
          y += rows;
        }
        out.add([0x0A, 0x0A, 0x0A]);
    }
    return out.takeBytes();
  }
}

/// التعرّف التلقائي على نوع الطابعة من اسمها أو ردها.
class PrinterDetection {
  static const known = ['MHT-P19', 'P19', 'HERCULES', 'MHT'];
  static const fallback = PrintMode.mhtLegacy;

  static bool matches(String? text) {
    final upper = text?.toUpperCase() ?? '';
    return upper.isNotEmpty && known.any(upper.contains);
  }
}
