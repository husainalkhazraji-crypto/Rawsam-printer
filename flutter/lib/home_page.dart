import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import 'cloud.dart';
import 'editor_page.dart';
import 'links.dart';
import 'local_library.dart';
import 'printer_manager.dart';
import 'settings_page.dart';
import 'shared.dart';

Future<Uint8List?> pickImageBytes() async {
  try {
    final f = await ImagePicker().pickImage(source: ImageSource.gallery);
    return f == null ? null : await f.readAsBytes();
  } catch (_) {
    return null;
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  static const mine = 'mine';
  String tab = mine; // أول ما يفتح التطبيق يطلع قسم «+» (صور المستخدم)

  @override
  void initState() {
    super.initState();
    cloud.refresh().then((_) => _shot());
  }

  Future<void> _shot() async {
    final scene = shotScene;
    if (scene == null) return;
    for (var i = 0; i < 40 && (cloud.config?.categories.isEmpty ?? true); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      if (cloud.config == null) await cloud.refresh();
    }
    final cats = (cloud.config?.categories ?? []).where((c) => c.items.isNotEmpty).toList();
    if (cats.isEmpty || !mounted) return;
    final second = cats.length > 1 ? cats[1] : cats[0];
    switch (scene) {
      case 'library1':
        setState(() => tab = cats.first.id);
      case 'library':
        setState(() => tab = second.id);
      case 'editor':
      case 'ai':
        _openEditor(() => FileCache.get(second.items.first.file));
      case 'settings':
        Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SettingsPage()));
    }
  }

  void _openEditor(Future<Uint8List?> Function() load) {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => EditorPage(load: load)));
  }

  Future<void> _pick() async {
    final bytes = await pickImageBytes();
    if (bytes == null) return;
    final f = await local.add(bytes);
    if (f == null) {
      if (mounted) toast(context, 'تعذر فتح الصورة');
      return;
    }
    _openEditor(() => f.readAsBytes());
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListenableBuilder(
          listenable: Listenable.merge([cloud, local]),
          builder: (context, _) => Column(children: [
            _header(),
            _tabs(),
            Expanded(
              child: RefreshIndicator(
                onRefresh: cloud.refresh,
                child: CustomScrollView(slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                    sliver: SliverToBoxAdapter(child: BannerView(items: cloud.config?.banners ?? [], seconds: cloud.config?.bannerSeconds ?? 3)),
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                    sliver: _grid(),
                  ),
                  if (cloud.config == null)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(children: [
                          if (cloud.loading) const CircularProgressIndicator(),
                          if (cloud.error != null) ...[
                            Text(cloud.error!, style: const TextStyle(color: Colors.black54)),
                            TextButton(onPressed: cloud.refresh, child: const Text('إعادة المحاولة')),
                          ],
                        ]),
                      ),
                    ),
                ]),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _header() {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(16, 6, 8, 4),
      child: Row(children: [
        Image.asset('assets/images/logo.png', height: 44),
        const Spacer(),
        const PrinterPill(),
        IconButton(
          icon: const Icon(Icons.settings, color: Colors.black45),
          onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SettingsPage())),
        ),
      ]),
    );
  }

  Widget _tabs() {
    final cats = cloud.config?.categories ?? [];
    return Container(
      decoration: const BoxDecoration(color: Colors.white, border: Border(bottom: BorderSide(color: Color(0x14000000)))),
      height: 46,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        children: [
          for (final c in cats) _tabButton(c.id, c.name),
          _tabButton(mine, '+'),
        ],
      ),
    );
  }

  Widget _tabButton(String id, String title) {
    final on = tab == id;
    return InkWell(
      onTap: () => setState(() => tab = id),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 11),
        child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
          Text(title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: on ? brand : Colors.black45)),
          const SizedBox(height: 6),
          AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            width: 26,
            height: 3,
            decoration: BoxDecoration(color: on ? brand : Colors.transparent, borderRadius: BorderRadius.circular(2)),
          ),
          const SizedBox(height: 4),
        ]),
      ),
    );
  }

  Widget _tile(Widget child, {VoidCallback? onTap, VoidCallback? onLongPress}) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      elevation: 0.6,
      shadowColor: Colors.black26,
      clipBehavior: Clip.antiAlias,
      child: InkWell(onTap: onTap, onLongPress: onLongPress, onSecondaryTap: onLongPress, child: child),
    );
  }

  Widget _grid() {
    final children = <Widget>[];
    if (tab == mine) {
      children.add(_tile(
        onTap: _pick,
        const Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(Icons.add, size: 48, color: brand),
          SizedBox(height: 8),
          Text('صورة من جهازك', style: TextStyle(color: brand)),
        ]),
      ));
      for (final f in local.items) {
        children.add(_tile(
          Padding(padding: const EdgeInsets.all(8), child: Image.file(f, fit: BoxFit.contain, cacheWidth: 400)),
          onTap: () => _openEditor(() => f.readAsBytes()),
          onLongPress: () => _confirmDelete(f),
        ));
      }
    } else {
      final cat = (cloud.config?.categories ?? []).where((c) => c.id == tab).firstOrNull;
      for (final item in cat?.items ?? <LibraryItem>[]) {
        children.add(_tile(
          Padding(padding: const EdgeInsets.all(8), child: NetImage(item.file, cacheWidth: 500)),
          onTap: () => _openEditor(() => FileCache.get(item.file)),
        ));
      }
    }
    return SliverGrid(
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 240, mainAxisSpacing: 12, crossAxisSpacing: 12),
      delegate: SliverChildListDelegate(children),
    );
  }

  Future<void> _confirmDelete(File f) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('حذف الصورة؟'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('إلغاء')),
          TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('حذف', style: TextStyle(color: brand))),
        ],
      ),
    );
    if (ok == true) local.delete(f);
  }
}

/// زر حالة الطابعة.
class PrinterPill extends StatelessWidget {
  const PrinterPill({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: printer,
      builder: (context, _) {
        final ready = printer.isReady, busy = printer.isConnecting && !ready;
        final color = ready ? okColor : (busy ? Colors.orange : brand);
        final title = ready ? 'متصلة' : (busy ? 'جاري الاتصال…' : 'البحث عن طابعة');
        return Material(
          color: color,
          shape: const StadiumBorder(),
          elevation: 3,
          shadowColor: color.withValues(alpha: 0.4),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: () => ready ? _menu(context) : showPrinterPicker(context),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                if (busy)
                  const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                else
                  Icon(ready ? Icons.check_circle : Icons.print, color: Colors.white, size: 18),
                const SizedBox(width: 6),
                Text(title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14)),
              ]),
            ),
          ),
        );
      },
    );
  }

  void _menu(BuildContext context) {
    showModalBottomSheet(
      context: context,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(padding: const EdgeInsets.all(16), child: Text(printer.connectedName ?? '', style: const TextStyle(fontWeight: FontWeight.bold))),
          ListTile(
            leading: const Icon(Icons.link_off, color: brand),
            title: const Text('قطع الاتصال', style: TextStyle(color: brand)),
            onTap: () {
              Navigator.pop(c);
              printer.disconnect(forget: true);
            },
          ),
          ListTile(
            leading: const Icon(Icons.print),
            title: const Text('اختيار طابعة أخرى'),
            onTap: () {
              Navigator.pop(c);
              showPrinterPicker(context);
            },
          ),
        ]),
      ),
    );
  }
}

Future<void> showPrinterPicker(BuildContext context) async {
  printer.scan();
  await showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => const _PrinterPicker(),
  );
  printer.stopScan();
}

class _PrinterPicker extends StatefulWidget {
  const _PrinterPicker();
  @override
  State<_PrinterPicker> createState() => _PrinterPickerState();
}

class _PrinterPickerState extends State<_PrinterPicker> {
  bool showAll = false;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.6,
      child: ListenableBuilder(
        listenable: printer,
        builder: (context, _) {
          final shown = printer.devices.where((d) => showAll || printer.looksLikePrinter(d)).toList();
          final warning = printer.permissionError ?? (printer.bluetoothOff ? 'يرجى تشغيل البلوتوث والسماح للتطبيق باستخدامه' : null);
          return Column(children: [
            const Text('اختر الطابعة', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            if (warning != null)
              ListTile(leading: const Icon(Icons.warning_amber_rounded, color: brand), title: Text(warning, style: const TextStyle(color: brand))),
            Expanded(
              child: ListView(children: [
                if (shown.isEmpty)
                  const ListTile(
                    leading: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2)),
                    title: Text('جاري البحث عن طابعة… تأكد أن الطابعة تعمل', style: TextStyle(color: Colors.black54)),
                  ),
                for (final d in shown)
                  ListTile(
                    leading: Icon(printer.looksLikePrinter(d) ? Icons.print : Icons.bluetooth, color: brand),
                    title: Text(d.name),
                    trailing: Icon(_signal(d.rssi), color: Colors.black38),
                    onTap: () {
                      Navigator.pop(context);
                      printer.connect(d);
                    },
                  ),
              ]),
            ),
            SwitchListTile(
              title: const Text('عرض كل أجهزة البلوتوث'),
              value: showAll,
              onChanged: (v) => setState(() => showAll = v),
            ),
            const SizedBox(height: 8),
          ]);
        },
      ),
    );
  }

  IconData _signal(int rssi) {
    if (rssi > -60) return Icons.signal_cellular_alt;
    if (rssi > -80) return Icons.signal_cellular_alt_2_bar;
    return Icons.signal_cellular_alt_1_bar;
  }
}

/// بانر صور يتبدل وحده. يستخدم بالرئيسية وصفحة الطباعة.
class BannerView extends StatefulWidget {
  final List<LibraryItem> items;
  final double seconds;
  const BannerView({super.key, required this.items, required this.seconds});
  @override
  State<BannerView> createState() => _BannerViewState();
}

class _BannerViewState extends State<BannerView> {
  final controller = PageController();
  int index = 0;
  Timer? timer;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void didUpdateWidget(BannerView old) {
    super.didUpdateWidget(old);
    if (old.items.length != widget.items.length || old.seconds != widget.seconds) _start();
  }

  void _start() {
    timer?.cancel();
    if (widget.items.length < 2) return;
    timer = Timer.periodic(Duration(milliseconds: (widget.seconds.clamp(1, 60) * 1000).round()), (_) {
      if (!controller.hasClients) return;
      final next = (index + 1) % widget.items.length;
      controller.animateToPage(next, duration: const Duration(milliseconds: 500), curve: Curves.easeInOut);
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    if (items.isEmpty) return const SizedBox.shrink();
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: AspectRatio(
          aspectRatio: 2.5,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: Stack(children: [
              PageView.builder(
                controller: controller,
                itemCount: items.length,
                onPageChanged: (i) => setState(() => index = i),
                itemBuilder: (_, i) => GestureDetector(
                  onTap: () => openLink(linkUrl(items[i].link)),
                  child: MouseRegion(
                    cursor: items[i].link != null ? SystemMouseCursors.click : MouseCursor.defer,
                    child: NetImage(items[i].file, fit: BoxFit.cover),
                  ),
                ),
              ),
              if (items.length > 1)
                Positioned(
                  bottom: 4,
                  left: 0,
                  right: 0,
                  child: IgnorePointer(
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        for (var i = 0; i < items.length; i++)
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            margin: const EdgeInsets.symmetric(horizontal: 2),
                            width: 2.5,
                            height: i == index ? 10 : 7,
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: i == index ? 1 : 0.5),
                              borderRadius: BorderRadius.circular(2),
                              boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 1)],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}
