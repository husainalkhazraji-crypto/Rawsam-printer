import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'filters.dart';

/// خطوط الكتابة بالمحرر (كلها برخصة OFL المجانية).
class TextFont {
  final String id, title;
  final String? family; // null = خط النظام
  final bool arabic;
  final double? weight; // للخطوط المتغيرة
  const TextFont(this.id, this.title, this.family, this.arabic, [this.weight]);

  static const all = [
    TextFont('naskh', 'نسخ', 'NotoNaskhArabic', true, 700),
    TextFont('amiri', 'أميري', 'Amiri', true),
    TextFont('ruqaa', 'رقعة', 'ArefRuqaa', true),
    TextFont('kufi', 'كوفي', 'ReemKufi', true, 700),
    TextFont('system', 'Classic', null, false),
    TextFont('script', 'Script', 'GreatVibes', false),
    TextFont('gothic', 'Gothic', 'UnifrakturMaguntia', false),
    TextFont('brush', 'Brush', 'Pacifico', false),
  ];
  static const standard = 'naskh';

  static TextFont find(String id) => all.firstWhere((f) => f.id == id, orElse: () => all[0]);

  TextStyle style(double size, {Color color = Colors.black}) => TextStyle(
        fontFamily: family,
        fontSize: size,
        color: color,
        fontWeight: family == null ? FontWeight.w600 : null,
        fontVariations: weight != null ? [ui.FontVariation('wght', weight!)] : null,
      );
}

final _arabic = RegExp(r'[\u0600-\u06FF\u0750-\u077F\uFB50-\uFDFF\uFE70-\uFEFF]');

/// يرسم النص أسود على شفاف ويقص الفراغ حوله.
Future<Raw> renderText(String text, String fontId) async {
  final font = TextFont.find(fontId);
  final painter = TextPainter(
    text: TextSpan(text: text.isEmpty ? ' ' : text, style: font.style(160)),
    textAlign: TextAlign.center,
    textDirection: _arabic.hasMatch(text) ? TextDirection.rtl : TextDirection.ltr,
  )..layout(maxWidth: 4000);
  const pad = 48.0; // الخطوط المزخرفة تطلع ذيولها برة الحدود
  final w = (painter.width.ceil() + pad * 2).toInt().clamp(40, 4200);
  final h = (painter.height.ceil() + pad * 2).toInt().clamp(40, 4200);
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  painter.paint(canvas, const Offset(pad, pad));
  final image = await recorder.endRecording().toImage(w, h);
  final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  image.dispose();
  final raw = Raw(Uint8List.view(data!.buffer, data.offsetInBytes, data.lengthInBytes), w, h);
  return trimToInk(raw, 10);
}
