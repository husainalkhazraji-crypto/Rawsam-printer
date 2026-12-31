import 'dart:async';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'filters.dart';
import 'line_art_ai.dart';
import 'printer_protocol.dart';
import 'shared.dart';
import 'text_fonts.dart';

// دالة عامة حتى ما ينرسل للـ isolate غير بيانات المهمة.
Future<Raw?> _filterInIsolate(FilterJob job) => Isolate.run(() => runFilter(job));
Future<Raw?> _decodeInIsolate(Uint8List bytes) => Isolate.run(() => decodeNormalize(bytes));

/// صورة المصدر: البايتات للمعالجة، والصورة للعرض.
class SourceImage {
  final Raw raw;
  final ui.Image image;
  SourceImage(this.raw, this.image);
  int get width => raw.width;
  int get height => raw.height;

  static Future<SourceImage?> fromBytes(Uint8List bytes) async {
    final raw = await _decodeInIsolate(bytes);
    if (raw == null) return null;
    return SourceImage(raw, await imageFromRgba(raw.rgba, raw.width, raw.height));
  }

  static Future<SourceImage> fromRaw(Raw raw) async => SourceImage(raw, await imageFromRgba(raw.rgba, raw.width, raw.height));
}

/// عنصر على ورقة الطباعة (صورة أو نص). القياسات بالملم.
class Layer {
  String id;
  SourceImage source;
  String? text;
  String font;
  Offset center;
  double widthMM;
  double rotation; // بالدرجات
  bool mirrored;
  NormRect crop;
  ImageStyle style;
  int version;

  Layer({required this.source, this.text, this.font = TextFont.standard, this.center = Offset.zero, this.widthMM = 120, this.rotation = 0, this.mirrored = false, this.crop = NormRect.full, this.style = const ImageStyle(), this.version = 0, String? id})
      : id = id ?? randomId();

  Layer copy() => Layer(source: source, text: text, font: font, center: center, widthMM: widthMM, rotation: rotation, mirrored: mirrored, crop: crop, style: style, version: version);

  double get aspect {
    final w = source.width * crop.w, h = source.height * crop.h;
    return w > 0 ? h / w : 1;
  }

  double get heightMM => widthMM * aspect;
  int get px => (widthMM * 8).round().clamp(8, 2400);
  String get key => '$id|$crop|$style|$version|$px|${text != null}';
}

class Processed {
  final String key;
  final ui.Image image;
  Processed(this.key, this.image);
}

class EditorModel extends ChangeNotifier {
  static const pageW = 210.0, pageH = 297.0, dotsPerMM = 8.0;

  final List<Layer> layers = [];
  String? selectedId;
  final Map<String, Processed> processed = {};
  bool aiWorking = false;
  String? aiError;
  final Map<String, Raw> _aiMaps = {};
  bool _running = false, _again = false;
  Timer? _debounce;

  int? get selectedIndex {
    final i = layers.indexWhere((l) => l.id == selectedId);
    return i < 0 ? null : i;
  }

  Layer? get selected => selectedIndex == null ? null : layers[selectedIndex!];

  void select(String? id) {
    selectedId = id;
    notifyListeners();
  }

  void changed() {
    notifyListeners();
    schedule();
  }

  void update(void Function(Layer l) change) {
    final l = selected;
    if (l == null) return;
    change(l);
    changed();
  }

  void addImage(SourceImage img) {
    final layer = Layer(source: img);
    layer.widthMM = math.min(150, 200 / math.max(layer.aspect, 0.01));
    layer.center = Offset(pageW / 2, 15 + layer.heightMM / 2);
    layers.add(layer);
    selectedId = layer.id;
    changed();
  }

  Future<void> addText(String text) async {
    final raw = await renderText(text, TextFont.standard);
    final layer = Layer(source: await SourceImage.fromRaw(raw), text: text);
    layer.widthMM = (text.length * 12.0).clamp(30.0, 180.0);
    layer.center = Offset(pageW / 2, 20 + layer.heightMM / 2);
    layers.add(layer);
    selectedId = layer.id;
    changed();
  }

  Future<void> updateText(String text) async {
    final l = selected;
    if (l == null) return;
    final oldH = l.heightMM;
    final src = await SourceImage.fromRaw(await renderText(text, l.font));
    l
      ..text = text
      ..source = src
      ..version += 1
      ..widthMM = oldH / math.max(l.aspect, 0.01); // نحافظ على حجم الحروف
    changed();
  }

  Future<void> setFont(String font) async {
    final l = selected;
    if (l == null || l.text == null || l.font == font) return;
    final oldH = l.heightMM;
    final src = await SourceImage.fromRaw(await renderText(l.text!, font));
    l
      ..font = font
      ..source = src
      ..version += 1
      ..widthMM = math.min(200, oldH / math.max(l.aspect, 0.01));
    changed();
  }

  void duplicate() {
    final s = selected;
    if (s == null) return;
    final c = s.copy()..center = s.center + const Offset(8, 8);
    final p = processed[s.id];
    if (p != null) processed[c.id] = Processed(c.key, p.image);
    layers.add(c);
    selectedId = c.id;
    changed();
  }

  void delete() {
    layers.removeWhere((l) => l.id == selectedId);
    selectedId = null;
    changed();
  }

  void rotate90() => update((l) => l.rotation = (l.rotation + 90) % 360);

  void snapRotation() {
    update((l) {
      var r = l.rotation % 360;
      if (r < 0) r += 360;
      final nearest = (r / 90).round() * 90.0;
      if ((r - nearest).abs() < 4) r = nearest % 360;
      l.rotation = r;
    });
  }

  /// المربع المحيط بالعنصر بعد التدوير، بالملم.
  Rect bounds(Layer l) {
    final a = l.rotation * math.pi / 180;
    final c = math.cos(a).abs(), s = math.sin(a).abs();
    final w = l.widthMM * c + l.heightMM * s, h = l.widthMM * s + l.heightMM * c;
    return Rect.fromCenter(center: l.center, width: w, height: h);
  }

  /// أي عنصر تحت النقطة (بالملم)، الأعلى أولاً.
  Layer? hit(Offset p) {
    for (final l in layers.reversed) {
      final d = p - l.center;
      final a = -l.rotation * math.pi / 180;
      final x = d.dx * math.cos(a) - d.dy * math.sin(a), y = d.dx * math.sin(a) + d.dy * math.cos(a);
      if (x.abs() <= l.widthMM / 2 && y.abs() <= l.heightMM / 2) return l;
    }
    return null;
  }

  // تجهيز الصور بالأبيض والأسود

  void schedule() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 200), processPending);
  }

  Future<void> processPending() async {
    if (_running) {
      _again = true;
      while (_running) {
        await Future<void>.delayed(const Duration(milliseconds: 30));
      }
      return;
    }
    _running = true;
    do {
      _again = false;
      await _processOnce();
    } while (_again);
    _running = false;
  }

  Future<void> _processOnce() async {
    for (final layer in List<Layer>.of(layers)) {
      final key = layer.key;
      if (processed[layer.id]?.key == key) continue;
      final w = layer.px;
      final h = (w * layer.aspect).round().clamp(1, 3400);
      Raw? ai;
      if (layer.style.mode == ImageMode.ai && layer.text == null) {
        final aiKey = '${layer.id}|${layer.crop}|${layer.version}';
        ai = _aiMaps[aiKey];
        if (ai == null) {
          aiWorking = true;
          notifyListeners();
          try {
            ai = await LineArtAI.draw(layer.source.raw, layer.crop);
            _aiMaps[aiKey] = ai;
            aiError = null;
          } catch (e) {
            aiError = '$e';
            layer.style = layer.style.copyWith(mode: ImageMode.original);
            aiWorking = false;
            notifyListeners();
            _again = true;
            return;
          }
          aiWorking = false;
          notifyListeners();
        }
      }
      final job = FilterJob(layer.source.raw, layer.crop, layer.style, w, h, ai: ai, isText: layer.text != null);
      final result = await _filterInIsolate(job);
      if (result == null) continue;
      final image = await imageFromRgba(result.rgba, result.width, result.height);
      processed[layer.id] = Processed(key, image);
      notifyListeners();
    }
    final alive = layers.map((l) => l.id).toSet();
    processed.removeWhere((k, _) => !alive.contains(k));
  }

  // الطباعة

  /// يرسم الورقة كلها من الأعلى لحد آخر عنصر، بعرض رأس الطابعة.
  Future<Bitmap?> renderForPrint(int headWidth) async {
    _debounce?.cancel();
    await processPending();
    if (layers.isEmpty) return null;
    const dots = dotsPerMM;
    final leftMM = (pageW - headWidth / dots) / 2;
    final bottom = layers.map((l) => bounds(l).bottom).reduce(math.max);
    if (bottom <= 0) return null;
    final height = math.max(8, (math.min(pageH, bottom + 3) * dots).round());
    final width = headWidth;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawRect(Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()), Paint()..color = Colors.white);
    final paint = Paint()..filterQuality = FilterQuality.high;
    for (final l in layers) {
      final img = processed[l.id]?.image;
      if (img == null) continue;
      canvas.save();
      canvas.translate((l.center.dx - leftMM) * dots, l.center.dy * dots);
      canvas.rotate(l.rotation * math.pi / 180);
      if (l.mirrored) canvas.scale(-1, 1);
      final w = l.widthMM * dots, h = l.heightMM * dots;
      canvas.drawImageRect(img, Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()), Rect.fromCenter(center: Offset.zero, width: w, height: h), paint);
      canvas.restore();
    }
    final image = await recorder.endRecording().toImage(width, height);
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    image.dispose();
    if (data == null) return null;
    final rgba = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    final px = Uint8List(width * height);
    for (var i = 0; i < width * height; i++) {
      final lum = 0.299 * rgba[i * 4] + 0.587 * rgba[i * 4 + 1] + 0.114 * rgba[i * 4 + 2];
      px[i] = lum < 128 ? 1 : 0;
    }
    return Bitmap(width, height, px);
  }
}
