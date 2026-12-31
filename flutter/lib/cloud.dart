import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'shared.dart';

/// نفس سيرفر نسخة الآيفون، فلوحة المدير وحدة للكل.
class Cloud {
  static const base = 'https://rawsam.husain-alkhazraji.workers.dev/';
  static Uri file(String name) => Uri.parse('${base}files/${Uri.encodeComponent(name)}');
  static const privacy = '${base}privacy';
}

class LibraryItem {
  final String file;
  final String? link;
  LibraryItem(this.file, this.link);
  factory LibraryItem.fromJson(Map<String, dynamic> m) => LibraryItem(m['file'] as String, m['link'] as String?);
}

class LibraryCategory {
  final String id, name;
  final List<LibraryItem> items;
  LibraryCategory(this.id, this.name, this.items);
  factory LibraryCategory.fromJson(Map<String, dynamic> m) =>
      LibraryCategory('${m['id']}', '${m['name']}', _items(m['items']));
}

class SocialLinks {
  final String? instagram, facebook, tiktok, whatsapp;
  SocialLinks(this.instagram, this.facebook, this.tiktok, this.whatsapp);
  factory SocialLinks.fromJson(Map<String, dynamic> m) => SocialLinks(
      m['instagram'] as String?, m['facebook'] as String?, m['tiktok'] as String?, m['whatsapp'] as String?);
}

List<LibraryItem> _items(dynamic v) =>
    v is List ? v.whereType<Map<String, dynamic>>().map(LibraryItem.fromJson).toList() : <LibraryItem>[];

class LibraryConfig {
  final double bannerSeconds;
  final List<LibraryItem> banners, editorBanners, settingsBanners;
  final String? productsLink;
  final SocialLinks? social;
  final List<LibraryCategory> categories;

  LibraryConfig.fromJson(Map<String, dynamic> m)
      : bannerSeconds = (m['bannerSeconds'] as num?)?.toDouble() ?? 3,
        banners = _items(m['banners']),
        editorBanners = _items(m['editorBanners']),
        settingsBanners = _items(m['settingsBanners']),
        productsLink = m['productsLink'] as String?,
        social = m['social'] is Map<String, dynamic> ? SocialLinks.fromJson(m['social']) : null,
        categories = m['categories'] is List
            ? (m['categories'] as List).whereType<Map<String, dynamic>>().map(LibraryCategory.fromJson).toList()
            : [];
}

class CloudLibrary extends ChangeNotifier {
  LibraryConfig? config;
  bool loading = false;
  String? error;

  Future<File> get _cacheFile async => File('${(await getApplicationSupportDirectory()).path}/library-config.json');

  Future<void> load() async {
    try {
      final f = await _cacheFile;
      if (await f.exists()) {
        config = LibraryConfig.fromJson(jsonDecode(await f.readAsString()));
        notifyListeners();
      }
    } catch (_) {}
  }

  Future<void> refresh() async {
    loading = true;
    notifyListeners();
    try {
      final r = await http.get(Uri.parse('${Cloud.base}config'), headers: {'cache-control': 'no-cache'});
      if (r.statusCode != 200) throw Exception();
      final text = utf8.decode(r.bodyBytes);
      config = LibraryConfig.fromJson(jsonDecode(text));
      error = null;
      (await _cacheFile).writeAsString(text);
    } catch (_) {
      error = 'تعذر تحديث المكتبة، تأكد من الإنترنت';
    }
    loading = false;
    notifyListeners();
  }
}

final cloud = CloudLibrary();

/// كاش الصور على الجهاز.
class FileCache {
  static final _memory = <String, Uint8List>{};
  static final _pending = <String, Future<Uint8List?>>{};
  static Directory? _dir;

  static Future<Uint8List?> get(String name) {
    final m = _memory[name];
    if (m != null) return Future.value(m);
    // ملاحظة: الدالة لازم ما ترجع شي، وإلا المستقبل ينتظر نفسه.
    return _pending[name] ??= _load(name).whenComplete(() {
      _pending.remove(name);
    });
  }

  static Future<Uint8List?> _load(String name) async {
    dlog('load $name');
    try {
      _dir ??= await Directory('${(await getApplicationSupportDirectory()).path}/cache').create(recursive: true);
      final safe = name.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
      final f = File('${_dir!.path}/$safe');
      dlog('dir ok $name ${await f.exists()}');
      Uint8List bytes;
      if (await f.exists()) {
        bytes = await f.readAsBytes();
      } else {
        final t = DateTime.now();
        dlog('get $name');
        final r = await http.get(Cloud.file(name)).timeout(const Duration(seconds: 60));
        dlog('got $name ${r.statusCode} ${r.bodyBytes.length} ${DateTime.now().difference(t).inMilliseconds}ms');
        if (r.statusCode != 200) return null;
        bytes = r.bodyBytes;
        await f.writeAsBytes(bytes);
      }
      dlog('read $name ${bytes.length}');
      if (_memory.length > 80) _memory.remove(_memory.keys.first);
      _memory[name] = bytes;
      return bytes;
    } catch (e) {
      dlog('fail $name $e');
      return null;
    }
  }
}

/// صورة من المكتبة السحابية.
class NetImage extends StatefulWidget {
  final String file;
  final BoxFit fit;
  final int? cacheWidth;
  const NetImage(this.file, {super.key, this.fit = BoxFit.contain, this.cacheWidth});
  @override
  State<NetImage> createState() => _NetImageState();
}

class _NetImageState extends State<NetImage> {
  Uint8List? bytes;
  bool failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(NetImage old) {
    super.didUpdateWidget(old);
    if (old.file != widget.file) _load();
  }

  Future<void> _load() async {
    final b = await FileCache.get(widget.file);
    dlog('net ${widget.file} ${b?.length} mounted=$mounted');
    if (!mounted) return;
    setState(() {
      bytes = b;
      failed = b == null;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (bytes != null) {
      return Image.memory(bytes!, fit: widget.fit, gaplessPlayback: true, cacheWidth: widget.cacheWidth,
          errorBuilder: (_, e, __) {
            dlog('img error ${widget.file} $e');
            return const Icon(Icons.image_outlined, color: Colors.black26);
          });
    }
    if (failed) return const Center(child: Icon(Icons.image_outlined, color: Colors.black26));
    return const Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2)));
  }
}

class Server {
  static Future<void> sendMessage(String text, String contact) async {
    http.Response r;
    try {
      r = await http.post(Uri.parse('${Cloud.base}messages'),
          headers: {'content-type': 'application/json'},
          body: jsonEncode({'text': text, 'contact': contact, 'device': Prefs.deviceId()}));
    } catch (_) {
      throw AppError('لا يوجد اتصال بالإنترنت أو انقطع الاتصال');
    }
    if (r.statusCode < 200 || r.statusCode >= 300) {
      String? msg;
      try {
        msg = (jsonDecode(utf8.decode(r.bodyBytes)) as Map)['error'] as String?;
      } catch (_) {}
      throw AppError(msg ?? 'خطأ من السيرفر (${r.statusCode})');
    }
  }
}
