import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

const brand = Color(0xFFD6122A);
const okColor = Color(0xFF1FA352);
const groupedBg = Color(0xFFF2F2F7);
String? shotScene;
const appVersion = String.fromEnvironment('APP_VERSION', defaultValue: '1.0.0');

/// الإعدادات المحفوظة بالجهاز.
class Prefs {
  static late SharedPreferences p;
  static Future<void> init() async => p = await SharedPreferences.getInstance();

  /// رقم عشوائي ثابت لكل جهاز (لحد رسالة باليوم).
  static String deviceId() {
    var id = p.getString('deviceId');
    if (id == null) {
      final r = Random.secure();
      id = List.generate(16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
      p.setString('deviceId', id);
    }
    return id;
  }
}

/// مستطيل بنسب من 0 إلى 1 (للقص).
class NormRect {
  final double x, y, w, h;
  const NormRect(this.x, this.y, this.w, this.h);
  static const full = NormRect(0, 0, 1, 1);
  bool get isFull => this == full;

  @override
  bool operator ==(Object o) => o is NormRect && o.x == x && o.y == y && o.w == w && o.h == h;
  @override
  int get hashCode => Object.hash(x, y, w, h);
  @override
  String toString() => '$x,$y,$w,$h';
}

/// يحول بايتات RGBA لصورة تنعرض.
Future<ui.Image> imageFromRgba(Uint8List rgba, int w, int h) {
  final c = Completer<ui.Image>();
  ui.decodeImageFromPixels(rgba, w, h, ui.PixelFormat.rgba8888, c.complete);
  return c.future;
}

String randomId() {
  final r = Random();
  return '${DateTime.now().microsecondsSinceEpoch}${r.nextInt(1 << 30)}';
}

void toast(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text), behavior: SnackBarBehavior.floating));
}

class AppError implements Exception {
  final String message;
  AppError(this.message);
  @override
  String toString() => message;
}

/// سجل تشخيص للصور التجريبية فقط.
void dlog(String s) {
  if (shotScene == null) return;
  try {
    File('${Directory.systemTemp.path}/rawsam.log').writeAsStringSync('${DateTime.now().toIso8601String()} $s\n', mode: FileMode.append, flush: true);
  } catch (_) {}
}
