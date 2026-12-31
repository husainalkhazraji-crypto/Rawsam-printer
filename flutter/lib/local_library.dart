import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'filters.dart';
import 'shared.dart';

Future<Uint8List?> _pngInIsolate(Uint8List bytes) => Isolate.run(() {
      final raw = decodeNormalize(bytes);
      return raw == null ? null : encodePng(raw);
    });

/// صور المستخدم الخاصة، تنحفظ بجهازه بس.
class LocalLibrary extends ChangeNotifier {
  List<File> items = [];
  Directory? _dir;

  Future<Directory> get folder async =>
      _dir ??= await Directory('${(await getApplicationSupportDirectory()).path}/MyDesigns').create(recursive: true);

  Future<void> reload() async {
    final dir = await folder;
    final files = dir.listSync().whereType<File>().where((f) => f.path.toLowerCase().endsWith('.png')).toList();
    files.sort((a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()));
    items = files;
    notifyListeners();
  }

  Future<File?> add(Uint8List data) async {
    final png = await _pngInIsolate(data);
    if (png == null) return null;
    final f = File('${(await folder).path}/${randomId()}.png');
    await f.writeAsBytes(png);
    await reload();
    return f;
  }

  Future<void> delete(File f) async {
    try {
      await f.delete();
    } catch (_) {}
    await reload();
  }
}

final local = LocalLibrary();
