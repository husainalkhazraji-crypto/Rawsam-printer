import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';

import 'filters.dart';
import 'shared.dart';

/// نموذج AI صغير (TEED، رخصة MIT) يحول الصورة لرسم خطوط داخل الجهاز نفسه، بدون إنترنت.
class LineArtAI {
  static OrtSession? _session;

  static Future<OrtSession> _load() async =>
      _session ??= await OnnxRuntime().createSessionFromAsset('assets/models/lineart.onnx');

  /// يرجع رسم رمادي (خطوط غامقة على أبيض) بنفس نسبة أبعاد الصورة المقصوصة.
  static Future<Raw> draw(Raw source, NormRect crop) async {
    final prep = await Isolate.run(() => aiPrepare(source, crop));
    final session = await _load();
    final input = await OrtValue.fromList(prep.input, [1, 3, aiSide, aiSide]);
    final outputs = await session.run({session.inputNames.first: input});
    await input.dispose();
    final out = outputs[session.outputNames.first] ?? outputs.values.first;
    final flat = await out.asFlattenedList();
    for (final v in outputs.values) {
      await v.dispose();
    }
    final lines = Float32List(flat.length);
    for (var i = 0; i < flat.length; i++) {
      lines[i] = (flat[i] as num).toDouble();
    }
    if (lines.length < aiSide * aiSide) throw AppError('لم يُرجع النموذج أي صورة');
    return Isolate.run(() => aiFinish(lines, prep.x, prep.y, prep.w, prep.h));
  }
}
