import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'shared.dart';

enum ImageMode { original, drawing, ai }

class ImageStyle {
  final ImageMode mode;
  final double detail, darkness, thickness, shading;
  final bool custom;
  const ImageStyle({this.mode = ImageMode.original, this.detail = 0.5, this.darkness = 0.5, this.thickness = 0.2, this.shading = 0, this.custom = false});

  static const pencil = ImageStyle(mode: ImageMode.drawing);
  static const aiStencil = ImageStyle(mode: ImageMode.ai);
  static const aiDefaults = ImageStyle(mode: ImageMode.ai, detail: 0.5, darkness: 0.5, thickness: 0, shading: 0);

  ImageStyle copyWith({ImageMode? mode, double? detail, double? darkness, double? thickness, double? shading, bool? custom}) => ImageStyle(
      mode: mode ?? this.mode,
      detail: detail ?? this.detail,
      darkness: darkness ?? this.darkness,
      thickness: thickness ?? this.thickness,
      shading: shading ?? this.shading,
      custom: custom ?? this.custom);

  @override
  bool operator ==(Object o) =>
      o is ImageStyle && o.mode == mode && o.detail == detail && o.darkness == darkness && o.thickness == thickness && o.shading == shading && o.custom == custom;
  @override
  int get hashCode => Object.hash(mode, detail, darkness, thickness, shading, custom);
  @override
  String toString() => '$mode,$detail,$darkness,$thickness,$shading,$custom';
}

/// صورة خام بالذاكرة (RGBA).
class Raw {
  final Uint8List rgba;
  final int width, height;
  const Raw(this.rgba, this.width, this.height);
}

img.Image toImg(Raw r) => img.Image.fromBytes(
    width: r.width, height: r.height, bytes: r.rgba.buffer, bytesOffset: r.rgba.offsetInBytes, numChannels: 4, order: img.ChannelOrder.rgba);

/// يفك الصورة، يعدل اتجاهها، ويصغرها لحجم معقول.
Raw? decodeNormalize(Uint8List bytes, {int maxSide = 2400}) {
  var im = img.decodeImage(bytes);
  if (im == null) return null;
  im = img.bakeOrientation(im);
  final s = math.min(1.0, maxSide / math.max(im.width, im.height));
  if (s < 1) {
    im = img.copyResize(im, width: math.max(1, (im.width * s).round()), height: math.max(1, (im.height * s).round()), interpolation: img.Interpolation.average);
  }
  if (im.numChannels != 4 || im.format != img.Format.uint8) im = im.convert(format: img.Format.uint8, numChannels: 4, alpha: 255);
  return Raw(Uint8List.fromList(im.getBytes(order: img.ChannelOrder.rgba)), im.width, im.height);
}

Uint8List encodePng(Raw r) => Uint8List.fromList(img.encodePng(toImg(r)));

img.Image cropped(Raw src, NormRect c) {
  final im = toImg(src);
  if (c.isFull) return im;
  final x = (c.x * src.width).round().clamp(0, src.width - 1);
  final y = (c.y * src.height).round().clamp(0, src.height - 1);
  final w = (c.w * src.width).round().clamp(1, src.width - x);
  final h = (c.h * src.height).round().clamp(1, src.height - y);
  return img.copyCrop(im, x: x, y: y, width: w, height: h);
}

/// رمادي من 0 (أسود) إلى 255 (أبيض)، على خلفية بيضاء.
Uint8List grayPixels(img.Image src, int w, int h) {
  final r = (src.width == w && src.height == h)
      ? src
      : img.copyResize(src, width: w, height: h, interpolation: (w * h < src.width * src.height) ? img.Interpolation.average : img.Interpolation.linear);
  final b = r.getBytes(order: img.ChannelOrder.rgba);
  final g = Uint8List(w * h);
  for (var i = 0; i < w * h; i++) {
    final a = b[i * 4 + 3] / 255.0;
    final lum = 0.299 * b[i * 4] + 0.587 * b[i * 4 + 1] + 0.114 * b[i * 4 + 2];
    g[i] = (lum * a + 255 * (1 - a)).round().clamp(0, 255);
  }
  return g;
}

double _c01(double v) => v < 0 ? 0 : (v > 1 ? 1 : v);

class FilterJob {
  final Raw source;
  final NormRect crop;
  final ImageStyle style;
  final int width, height;
  final Raw? ai;
  final bool isText;
  FilterJob(this.source, this.crop, this.style, this.width, this.height, {this.ai, this.isText = false});
}

/// يرجع الصورة بالحجم المطلوب بالضبط. الرسم: نقاط سوداء على خلفية شفافة.
Raw? runFilter(FilterJob j) {
  final w = j.width, h = j.height;
  if (w <= 0 || h <= 0) return null;
  if (j.isText) {
    final g = grayPixels(toImg(j.source), w, h);
    return _mask(List<bool>.generate(w * h, (i) => g[i] < 140), w, h);
  }
  final image = cropped(j.source, j.crop);
  final scale = math.max(w, h) / 1000.0;
  final st = j.style;
  switch (st.mode) {
    case ImageMode.original:
      final r = img.copyResize(image, width: w, height: h, interpolation: (w * h < image.width * image.height) ? img.Interpolation.average : img.Interpolation.linear);
      final b = r.getBytes(order: img.ChannelOrder.rgba);
      final out = Uint8List(w * h * 4);
      for (var i = 0; i < w * h; i++) {
        final a = b[i * 4 + 3] / 255.0;
        for (var k = 0; k < 3; k++) {
          out[i * 4 + k] = (b[i * 4 + k] * a + 255 * (1 - a)).round().clamp(0, 255);
        }
        out[i * 4 + 3] = 255;
      }
      return Raw(out, w, h);
    case ImageMode.drawing:
      final gray = grayPixels(image, w, h);
      final sketch = _pencil(gray, w, h, st.detail);
      final cut = 0.76 + 0.18 * _c01(st.darkness);
      var black = List<bool>.generate(w * h, (i) => sketch[i] < cut);
      _removeSpecks(black, w, h, math.max(4, (8 * scale * scale).toInt()));
      black = _finish(black, sketch, w, h, st);
      return _mask(black, w, h);
    case ImageMode.ai:
      if (j.ai == null) return null;
      final lines = grayPixels(toImg(j.ai!), w, h);
      final s = st.custom ? st : ImageStyle.aiDefaults;
      final cut = (80 + 146 * _c01(s.darkness)).toInt();
      var black = List<bool>.generate(w * h, (i) => lines[i] < cut);
      final area = (6 + 30 * (1 - _c01(s.detail))) * scale * scale;
      _removeSpecks(black, w, h, math.max(4, area.toInt()));
      final sketch = s.shading > 0 ? _pencil(grayPixels(image, w, h), w, h, 0.5) : null;
      black = _finish(black, sketch, w, h, s);
      return _mask(black, w, h);
  }
}

/// رسم قلم رصاص: الصورة مقسومة على عكسها المغبّش (Color Dodge). النتيجة من 0 (أسود) إلى 1 (أبيض).
Float32List _pencil(Uint8List g, int w, int h, double detail) {
  final scale = math.max(w, h) / 1000.0;
  final sigma = math.max(1.0, (2 + 10 * _c01(detail)) * scale);
  final inv = Float32List(g.length);
  for (var i = 0; i < g.length; i++) {
    inv[i] = 1 - g[i] / 255.0;
  }
  final bi = _fastBlur(inv, w, h, sigma);
  final out = Float32List(g.length);
  for (var i = 0; i < g.length; i++) {
    final v = (g[i] / 255.0) / math.max(1 - bi[i], 0.001);
    out[i] = v > 1 ? 1 : v;
  }
  return out;
}

/// السمك والتظليل.
List<bool> _finish(List<bool> b, Float32List? sketch, int w, int h, ImageStyle s) {
  final scale = math.max(w, h) / 1000.0;
  final out = _dilate(b, w, h, (s.thickness * 3 * scale).round());
  if (s.shading <= 0 || sketch == null) return out;
  const bayer = [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5];
  final gamma = 1 + 5 * s.shading;
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final i = y * w + x;
      if (math.pow(sketch[i], gamma) < bayer[(y & 3) * 4 + (x & 3)] / 16) out[i] = true;
    }
  }
  return out;
}

void _removeSpecks(List<bool> b, int w, int h, int minArea) {
  final seen = Uint8List(b.length);
  final stack = <int>[];
  final comp = <int>[];
  for (var start = 0; start < b.length; start++) {
    if (!b[start] || seen[start] == 1) continue;
    stack
      ..clear()
      ..add(start);
    comp.clear();
    seen[start] = 1;
    while (stack.isNotEmpty) {
      final p = stack.removeLast();
      comp.add(p);
      final x = p % w, y = p ~/ w;
      for (var dy = -1; dy <= 1; dy++) {
        final yy = y + dy;
        if (yy < 0 || yy >= h) continue;
        for (var dx = -1; dx <= 1; dx++) {
          final xx = x + dx;
          if (xx < 0 || xx >= w || (dx == 0 && dy == 0)) continue;
          final q = yy * w + xx;
          if (b[q] && seen[q] == 0) {
            seen[q] = 1;
            stack.add(q);
          }
        }
      }
    }
    if (comp.length < minArea) {
      for (final p in comp) {
        b[p] = false;
      }
    }
  }
}

List<bool> _dilate(List<bool> b, int w, int h, int r) {
  if (r <= 0) return b;
  final tmp = List<bool>.filled(b.length, false);
  for (var y = 0; y < h; y++) {
    final row = y * w;
    for (var x = 0; x < w; x++) {
      if (!b[row + x]) continue;
      for (var xx = math.max(0, x - r); xx <= math.min(w - 1, x + r); xx++) {
        tmp[row + xx] = true;
      }
    }
  }
  final out = List<bool>.filled(b.length, false);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      if (!tmp[y * w + x]) continue;
      for (var yy = math.max(0, y - r); yy <= math.min(h - 1, y + r); yy++) {
        out[yy * w + x] = true;
      }
    }
  }
  return out;
}

/// تغبيش سريع للقيم الكبيرة: نصغّر، نغبّش، ونرجع نكبّر.
Float32List _fastBlur(Float32List src, int w, int h, double sigma) {
  final f = sigma ~/ 2;
  if (f < 2) return _blur(src, w, h, sigma);
  final sw = (w + f - 1) ~/ f, sh = (h + f - 1) ~/ f;
  final small = Float32List(sw * sh), count = Float32List(sw * sh);
  for (var y = 0; y < h; y++) {
    final sy = y ~/ f;
    for (var x = 0; x < w; x++) {
      final i = sy * sw + x ~/ f;
      small[i] += src[y * w + x];
      count[i] += 1;
    }
  }
  for (var i = 0; i < small.length; i++) {
    small[i] /= math.max(count[i], 1);
  }
  final b = _blur(small, sw, sh, sigma / f);
  final out = Float32List(w * h);
  for (var y = 0; y < h; y++) {
    final fy = (y + 0.5) / f - 0.5;
    final y0 = fy.floor().clamp(0, sh - 1);
    final y1 = math.min(sh - 1, y0 + 1);
    final ty = (fy - y0).clamp(0.0, 1.0);
    for (var x = 0; x < w; x++) {
      final fx = (x + 0.5) / f - 0.5;
      final x0 = fx.floor().clamp(0, sw - 1);
      final x1 = math.min(sw - 1, x0 + 1);
      final tx = (fx - x0).clamp(0.0, 1.0);
      final top = b[y0 * sw + x0] * (1 - tx) + b[y0 * sw + x1] * tx;
      final bottom = b[y1 * sw + x0] * (1 - tx) + b[y1 * sw + x1] * tx;
      out[y * w + x] = top * (1 - ty) + bottom * ty;
    }
  }
  return out;
}

Float32List _blur(Float32List src, int w, int h, double sigma) {
  final r = math.max(1, (sigma * 3).ceil());
  final k = Float32List(2 * r + 1);
  var sum = 0.0;
  for (var i = -r; i <= r; i++) {
    final v = math.exp(-(i * i) / (2 * sigma * sigma));
    k[i + r] = v;
    sum += v;
  }
  for (var i = 0; i < k.length; i++) {
    k[i] /= sum;
  }
  final tmp = Float32List(w * h), out = Float32List(w * h);
  for (var y = 0; y < h; y++) {
    final row = y * w;
    for (var x = 0; x < w; x++) {
      var acc = 0.0;
      for (var j = -r; j <= r; j++) {
        final xx = (x + j).clamp(0, w - 1);
        acc += src[row + xx] * k[j + r];
      }
      tmp[row + x] = acc;
    }
  }
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      var acc = 0.0;
      for (var j = -r; j <= r; j++) {
        final yy = (y + j).clamp(0, h - 1);
        acc += tmp[yy * w + x] * k[j + r];
      }
      out[y * w + x] = acc;
    }
  }
  return out;
}

Raw _mask(List<bool> black, int w, int h) {
  final px = Uint8List(w * h * 4);
  for (var i = 0; i < w * h; i++) {
    if (black[i]) px[i * 4 + 3] = 255;
  }
  return Raw(px, w, h);
}

// تحضير صورة نموذج الذكاء الاصطناعي.

const aiSide = 768;

class AiPrep {
  final Float32List input;
  final int x, y, w, h;
  AiPrep(this.input, this.x, this.y, this.w, this.h);
}

/// الصورة بالنص على مربع أبيض 768، بقيم 0..255 بترتيب 1x3xHxW.
AiPrep aiPrepare(Raw src, NormRect crop) {
  final im = cropped(src, crop);
  final s = aiSide / math.max(im.width, im.height);
  final w = math.max(1, (im.width * s).toInt()), h = math.max(1, (im.height * s).toInt());
  final x = (aiSide - w) ~/ 2, y = (aiSide - h) ~/ 2;
  final r = img.copyResize(im, width: w, height: h, interpolation: img.Interpolation.average);
  final b = r.getBytes(order: img.ChannelOrder.rgba);
  final input = Float32List(3 * aiSide * aiSide)..fillRange(0, 3 * aiSide * aiSide, 255);
  const plane = aiSide * aiSide;
  for (var yy = 0; yy < h; yy++) {
    for (var xx = 0; xx < w; xx++) {
      final i = (yy * w + xx) * 4;
      final a = b[i + 3] / 255.0;
      final o = (y + yy) * aiSide + (x + xx);
      for (var c = 0; c < 3; c++) {
        input[c * plane + o] = b[i + c] * a + 255 * (1 - a);
      }
    }
  }
  return AiPrep(input, x, y, w, h);
}

/// نتيجة النموذج (رمادي 768×768) مقصوصة على منطقة الصورة.
Raw aiFinish(Float32List lines, int x, int y, int w, int h) {
  final out = Uint8List(w * h * 4);
  for (var yy = 0; yy < h; yy++) {
    for (var xx = 0; xx < w; xx++) {
      final v = lines[(y + yy) * aiSide + (x + xx)].round().clamp(0, 255);
      final i = (yy * w + xx) * 4;
      out[i] = v;
      out[i + 1] = v;
      out[i + 2] = v;
      out[i + 3] = 255;
    }
  }
  return Raw(out, w, h);
}

/// يقص الفراغ الشفاف حول الكتابة.
Raw trimToInk(Raw r, int margin) {
  final w = r.width, h = r.height;
  var minX = w, minY = h, maxX = -1, maxY = -1;
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      if (r.rgba[(y * w + x) * 4 + 3] > 56) {
        if (x < minX) minX = x;
        if (x > maxX) maxX = x;
        if (y < minY) minY = y;
        if (y > maxY) maxY = y;
      }
    }
  }
  if (maxX < minX || maxY < minY) return r;
  final x0 = math.max(0, minX - margin), y0 = math.max(0, minY - margin);
  final x1 = math.min(w, maxX + margin + 1), y1 = math.min(h, maxY + margin + 1);
  final nw = x1 - x0, nh = y1 - y0;
  final out = Uint8List(nw * nh * 4);
  for (var y = 0; y < nh; y++) {
    out.setRange(y * nw * 4, (y + 1) * nw * 4, r.rgba, ((y0 + y) * w + x0) * 4);
  }
  return Raw(out, nw, nh);
}
