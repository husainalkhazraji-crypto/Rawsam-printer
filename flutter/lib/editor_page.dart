import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'cloud.dart';
import 'editor_model.dart';
import 'filters.dart';
import 'home_page.dart';
import 'printer_manager.dart';
import 'printer_protocol.dart';
import 'shared.dart';
import 'text_fonts.dart';

enum Tool { edit, crop, copy, text, add, heat }

extension ToolInfo on Tool {
  String get title => const {
        Tool.edit: 'تعديل',
        Tool.crop: 'قص',
        Tool.copy: 'نسخ',
        Tool.text: 'نص',
        Tool.add: 'إضافة',
        Tool.heat: 'الحرارة',
      }[this]!;
  IconData get icon => const {
        Tool.edit: Icons.auto_fix_high,
        Tool.crop: Icons.crop,
        Tool.copy: Icons.library_add_outlined,
        Tool.text: Icons.text_fields,
        Tool.add: Icons.add_photo_alternate_outlined,
        Tool.heat: Icons.local_fire_department_outlined,
      }[this]!;
  bool get needsSelection => this == Tool.edit || this == Tool.crop || this == Tool.copy;
}

const darkHeatWarning = 'يرجى استخدام هذا الخيار فقط في الرسمات ذات الخطوط الدقيقة';

class EditorPage extends StatefulWidget {
  final Future<Uint8List?> Function() load;
  const EditorPage({super.key, required this.load});
  @override
  State<EditorPage> createState() => _EditorPageState();
}

class _EditorPageState extends State<EditorPage> {
  final model = EditorModel();
  Tool? panel;
  bool loading = true, rendering = false;
  String? lastSelected;
  Density density = Density.values.firstWhere((d) => d.name == Prefs.p.getString('density'), orElse: () => Density.normal);

  PrintMode get mode => printer.autoMode;

  @override
  void initState() {
    super.initState();
    model.addListener(_onModel);
    printer.addListener(_onPrinter);
    _loadFirst();
  }

  Future<void> _loadFirst() async {
    final bytes = await widget.load();
    dlog('editor bytes ${bytes?.length}');
    final img = bytes == null ? null : await SourceImage.fromBytes(bytes);
    dlog('editor image ${img?.width}x${img?.height}');
    if (!mounted) return;
    if (img != null) {
      model.addImage(img);
    } else {
      toast(context, 'تعذر فتح الصورة');
    }
    setState(() => loading = false);
    _shotExtras();
  }

  /// للصور التجريبية فقط: تجربة الرسم بالذكاء الاصطناعي والنص والطباعة.
  Future<void> _shotExtras() async {
    if (shotScene != 'ai' || model.layers.isEmpty) return;
    model.update((l) => l.style = ImageStyle.aiStencil);
    await model.addText('روسم Rawsam');
    model.layers.last.center = const Offset(105, 250);
    model.select(model.layers.first.id);
    model.changed();
    await Future<void>.delayed(const Duration(seconds: 2));
    final b = await model.renderForPrint(PrintMode.mhtLegacy.widthDots);
    if (b == null) return;
    final rgba = Uint8List(b.width * b.height * 4);
    for (var i = 0; i < b.width * b.height; i++) {
      final v = b.pixels[i] == 1 ? 0 : 255;
      rgba[i * 4] = v;
      rgba[i * 4 + 1] = v;
      rgba[i * 4 + 2] = v;
      rgba[i * 4 + 3] = 255;
    }
    final png = encodePng(Raw(rgba, b.width, b.height));
    File('${Directory.systemTemp.path}/rawsam-print.png').writeAsBytesSync(png);
    dlog('print ${b.width}x${b.height} job ${PrinterProtocol.job(b, PrintMode.mhtLegacy, Density.normal).length} bytes');
  }

  void _onModel() {
    // الضغط على كتابة يفتح الخطوط مباشرة
    if (model.selectedId != lastSelected) {
      lastSelected = model.selectedId;
      if (model.selected?.text != null) {
        panel = Tool.edit;
      } else if (panel == Tool.edit && model.selected == null) {
        panel = null;
      }
    }
    if (mounted) setState(() {});
  }

  String? _shownMessage;
  void _onPrinter() {
    final m = printer.lastMessage;
    if (m != null && m != _shownMessage && mounted) {
      _shownMessage = m;
      toast(context, m);
    }
    if (m == null) _shownMessage = null;
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    model.removeListener(_onModel);
    printer.removeListener(_onPrinter);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.delete): model.delete,
        const SingleActivator(LogicalKeyboardKey.backspace): model.delete,
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('تعديل'),
            actions: [
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 10),
                child: rendering
                    ? const Padding(padding: EdgeInsets.all(12), child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2)))
                    : FilledButton.icon(
                        onPressed: model.layers.isEmpty || printer.isPrinting ? null : _printNow,
                        icon: const Icon(Icons.print, size: 18),
                        label: const Text('طباعة', style: TextStyle(fontWeight: FontWeight.bold)),
                      ),
              ),
            ],
          ),
          body: Stack(children: [
            Column(children: [
              ListenableBuilder(
                listenable: cloud,
                builder: (_, __) => Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  child: BannerView(items: cloud.config?.editorBanners ?? [], seconds: cloud.config?.bannerSeconds ?? 3),
                ),
              ),
              Expanded(
                child: Stack(children: [
                  Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: CanvasView(model: model)),
                  if (loading) const Center(child: CircularProgressIndicator()),
                ]),
              ),
              if (panel != null) _panel(panel!),
              _toolbar(),
            ]),
            if (printer.progress != null) _printingCard(),
          ]),
        ),
      ),
    );
  }

  // الأدوات

  Widget _toolbar() {
    return Container(
      color: Colors.white,
      padding: EdgeInsets.fromLTRB(4, 8, 4, 8 + MediaQuery.of(context).padding.bottom),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Row(children: [
            for (final t in Tool.values) Expanded(child: _toolButton(t)),
          ]),
        ),
      ),
    );
  }

  bool _enabled(Tool t) => !t.needsSelection || model.selected != null;

  Widget _toolButton(Tool t) {
    final on = panel == t, enabled = _enabled(t);
    final color = on ? brand : (enabled ? Colors.black87 : Colors.black26);
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: enabled ? () => _tap(t) : null,
      child: Container(
        height: 52,
        decoration: BoxDecoration(color: on ? brand.withValues(alpha: 0.1) : Colors.transparent, borderRadius: BorderRadius.circular(10)),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(t.icon, size: 22, color: color),
          const SizedBox(height: 3),
          Text(t.title, style: TextStyle(fontSize: 11, color: color)),
        ]),
      ),
    );
  }

  Future<void> _tap(Tool t) async {
    switch (t) {
      case Tool.edit:
      case Tool.heat:
        setState(() => panel = panel == t ? null : t);
      case Tool.crop:
        final l = model.selected;
        if (l == null) return;
        final r = await Navigator.of(context).push<NormRect>(MaterialPageRoute(builder: (_) => CropPage(image: l.source.image, rect: l.crop), fullscreenDialog: true));
        if (r != null) model.update((x) => x.crop = r);
      case Tool.copy:
        model.duplicate();
      case Tool.text:
        _textDialog();
      case Tool.add:
        final bytes = await pickImageBytes();
        if (bytes == null) return;
        final img = await SourceImage.fromBytes(bytes);
        if (img != null) {
          model.addImage(img);
        } else if (mounted) {
          toast(context, 'تعذر فتح الصورة');
        }
    }
  }

  Future<void> _textDialog() async {
    final editing = model.selected?.text != null;
    final c = TextEditingController(text: editing ? model.selected!.text : '');
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('نص'),
        content: TextField(controller: c, autofocus: true, minLines: 1, maxLines: 4, decoration: const InputDecoration(hintText: 'اكتب النص')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('تم')),
        ],
      ),
    );
    if (result == null || result.isEmpty) return;
    if (editing) {
      await model.updateText(result);
    } else {
      await model.addText(result);
    }
  }

  Widget _panel(Tool t) {
    Widget content;
    if (t == Tool.edit) {
      content = model.selected?.text != null ? _fontPanel() : _editPanel();
    } else if (t == Tool.heat) {
      content = _heatPanel();
    } else {
      content = const SizedBox.shrink();
    }
    return Container(
      width: double.infinity,
      decoration: const BoxDecoration(color: Colors.white, border: Border(top: BorderSide(color: Color(0x14000000)))),
      padding: const EdgeInsets.all(16),
      child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 720), child: content)),
    );
  }

  Widget _editPanel() {
    final l = model.selected;
    if (l == null) return const SizedBox.shrink();
    final st = l.style;
    final locked = st.mode == ImageMode.ai && !st.custom;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      SegmentedButton<ImageMode>(
        showSelectedIcon: false,
        segments: const [
          ButtonSegment(value: ImageMode.original, label: Text('الأصلية')),
          ButtonSegment(value: ImageMode.drawing, label: Text('رسم عادي')),
          ButtonSegment(value: ImageMode.ai, label: Text('رسم AI')),
        ],
        selected: {st.mode},
        onSelectionChanged: (s) {
          final m = s.first;
          model.aiError = null;
          model.update((x) => x.style = switch (m) {
                ImageMode.original => x.style.copyWith(mode: ImageMode.original),
                ImageMode.drawing => ImageStyle.pencil,
                ImageMode.ai => ImageStyle.aiStencil,
              });
        },
      ),
      if (model.aiWorking)
        const Padding(
          padding: EdgeInsets.only(top: 8),
          child: Row(children: [
            SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
            SizedBox(width: 8),
            Text('جاري الرسم بالذكاء الاصطناعي…', style: TextStyle(fontSize: 12, color: Colors.black54)),
          ]),
        ),
      if (st.mode == ImageMode.ai && !model.aiWorking && model.aiError == null)
        const Padding(
          padding: EdgeInsets.only(top: 8),
          child: Row(children: [
            Icon(Icons.verified, size: 16, color: okColor),
            SizedBox(width: 6),
            Text('تم الرسم بالذكاء الاصطناعي', style: TextStyle(fontSize: 12, color: okColor)),
          ]),
        ),
      if (model.aiError != null)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text('تعذر الرسم بالذكاء الاصطناعي: ${model.aiError}', style: const TextStyle(fontSize: 12, color: brand)),
        ),
      if (st.mode != ImageMode.original) ...[
        if (st.mode == ImageMode.ai)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: const Text('تطبيق الإعدادات', style: TextStyle(fontWeight: FontWeight.bold)),
            value: st.custom,
            onChanged: (v) => model.update((x) => x.style = x.style.copyWith(custom: v)),
          ),
        Opacity(
          opacity: locked ? 0.4 : 1,
          child: IgnorePointer(
            ignoring: locked,
            child: Column(children: [
              _slider('التفاصيل', st.detail, (v) => st.copyWith(detail: v)),
              _slider('الغمق', st.darkness, (v) => st.copyWith(darkness: v)),
              _slider('السُمك', st.thickness, (v) => st.copyWith(thickness: v)),
              _slider('تظليل', st.shading, (v) => st.copyWith(shading: v)),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: OutlinedButton(
                  onPressed: () => model.update((x) => x.style = x.style.mode == ImageMode.ai ? ImageStyle.aiStencil : ImageStyle.pencil),
                  child: const Text('استعادة الإعدادات المثالية'),
                ),
              ),
            ]),
          ),
        ),
      ],
    ]);
  }

  Widget _slider(String title, double value, ImageStyle Function(double) make) {
    return Row(children: [
      SizedBox(width: 64, child: Text(title, style: const TextStyle(fontSize: 14))),
      Expanded(
        child: Slider(value: value, onChanged: (v) => model.update((x) => x.style = make(v))),
      ),
    ]);
  }

  Widget _fontPanel() {
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Row(children: [
        const Text('نوع الخط', style: TextStyle(fontWeight: FontWeight.bold)),
        const Spacer(),
        TextButton.icon(onPressed: _textDialog, icon: const Icon(Icons.edit, size: 18), label: const Text('تعديل النص')),
      ]),
      _fontRow(TextFont.all.where((f) => f.arabic).toList(), 'روسم'),
      const SizedBox(height: 8),
      _fontRow(TextFont.all.where((f) => !f.arabic).toList(), 'Rawsam'),
    ]);
  }

  Widget _fontRow(List<TextFont> fonts, String sample) {
    return Row(children: [
      for (final f in fonts)
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => model.setFont(f.id),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 6),
                decoration: BoxDecoration(
                  color: model.selected?.font == f.id ? brand.withValues(alpha: 0.12) : const Color(0xFFF2F2F7),
                  border: Border.all(color: model.selected?.font == f.id ? brand : Colors.transparent, width: 1.5),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(children: [
                  SizedBox(height: 36, child: FittedBox(child: Text(sample, style: f.style(22)))),
                  Text(f.title, style: const TextStyle(fontSize: 11, color: Colors.black54)),
                ]),
              ),
            ),
          ),
        ),
    ]);
  }

  Widget _heatPanel() {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      const Text('حرارة الطباعة', style: TextStyle(fontWeight: FontWeight.bold)),
      const SizedBox(height: 8),
      SegmentedButton<Density>(
        showSelectedIcon: false,
        segments: [for (final d in Density.values) ButtonSegment(value: d, label: Text(d.title))],
        selected: {density},
        onSelectionChanged: (s) {
          setState(() => density = s.first);
          Prefs.p.setString('density', density.name);
          if (density == Density.thick) {
            showDialog(
              context: context,
              builder: (c) => AlertDialog(
                title: const Text('تنبيه'),
                content: const Text(darkHeatWarning),
                actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('تمام'))],
              ),
            );
          }
        },
      ),
      const SizedBox(height: 8),
      Text(
        density == Density.thick ? darkHeatWarning : 'إذا ظهرت الخطوط باهتة فارفع الحرارة، وإذا انتشرت فاخفضها.',
        style: TextStyle(fontSize: 12, color: density == Density.thick ? brand : Colors.black54),
      ),
    ]);
  }

  // الطباعة

  Widget _printingCard() {
    return Container(
      color: Colors.black26,
      alignment: Alignment.center,
      child: Container(
        width: 260,
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 20)]),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('جاري الطباعة…', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
          const SizedBox(height: 14),
          LinearProgressIndicator(value: printer.progress ?? 0),
          const SizedBox(height: 14),
          OutlinedButton(onPressed: printer.cancelPrint, child: const Text('إيقاف', style: TextStyle(color: brand))),
        ]),
      ),
    );
  }

  Future<void> _printNow() async {
    if (!printer.isReady) {
      showPrinterPicker(context);
      return;
    }
    setState(() => rendering = true);
    final bitmap = await model.renderForPrint(mode.widthDots);
    if (mounted) setState(() => rendering = false);
    if (bitmap != null) printer.send(PrinterProtocol.job(bitmap, mode, density));
  }
}

// الورقة

enum _Drag { none, move, resize, page }

class CanvasView extends StatefulWidget {
  final EditorModel model;
  const CanvasView({super.key, required this.model});
  @override
  State<CanvasView> createState() => _CanvasViewState();
}

class _CanvasViewState extends State<CanvasView> {
  static const ruler = 22.0;
  EditorModel get model => widget.model;
  _Drag drag = _Drag.none;
  Offset startCenter = Offset.zero, startFocal = Offset.zero;
  double startWidth = 0, startRotation = 0, startDist = 1;

  @override
  Widget build(BuildContext context) {
    return Directionality(
      // الورقة مثل الورق الحقيقي: الصفر باليسار.
      textDirection: TextDirection.ltr,
      child: LayoutBuilder(builder: (context, box) {
        final s = math.max(0.1, math.min((box.maxWidth - ruler - 4) / EditorModel.pageW, (box.maxHeight - ruler - 8) / EditorModel.pageH));
        final w = EditorModel.pageW * s, h = EditorModel.pageH * s;
        return Center(
          child: SizedBox(
            width: w + ruler,
            height: h + ruler,
            child: Stack(children: [
              Positioned(left: ruler, top: 0, width: w, height: ruler, child: CustomPaint(painter: _Ruler(false, s, EditorModel.pageW))),
              Positioned(left: 0, top: ruler, width: ruler, height: h, child: CustomPaint(painter: _Ruler(true, s, EditorModel.pageH))),
              Positioned(left: ruler, top: ruler, width: w, height: h, child: _page(s, w, h)),
            ]),
          ),
        );
      }),
    );
  }

  Widget _page(double s, double w, double h) {
    final sel = model.selected;
    Rect? r;
    if (sel != null) {
      final b = model.bounds(sel);
      r = Rect.fromLTWH(b.left * s, b.top * s, b.width * s, b.height * s);
    }
    return Listener(
      onPointerSignal: (e) {
        // عجلة الماوس تكبّر وتصغّر العنصر المحدد
        if (e is PointerScrollEvent && model.selected != null) {
          final f = math.pow(1.0015, -e.scrollDelta.dy).toDouble();
          model.update((l) => l.widthMM = (l.widthMM * f).clamp(5.0, 400.0));
        }
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (d) => model.select(model.hit(d.localPosition / s)?.id),
        onScaleStart: (d) => _start(d, s, r),
        onScaleUpdate: (d) => _update(d, s),
        onScaleEnd: (_) {
          if (drag == _Drag.move || drag == _Drag.page) model.snapRotation();
          drag = _Drag.none;
        },
        child: Stack(clipBehavior: Clip.none, children: [
          Positioned.fill(
            child: Container(decoration: const BoxDecoration(color: Colors.white, boxShadow: [BoxShadow(color: Color(0x1F000000), blurRadius: 6)])),
          ),
          Positioned.fill(
            child: ClipRect(
              child: Stack(clipBehavior: Clip.none, children: [for (final l in model.layers) _layer(l, s)]),
            ),
          ),
          if (r != null) ..._selection(r),
        ]),
      ),
    );
  }

  Widget _layer(Layer l, double s) {
    final w = math.max(1.0, l.widthMM * s), h = math.max(1.0, l.heightMM * s);
    final p = model.processed[l.id];
    Widget child = p != null
        ? RawImage(image: p.image, fit: BoxFit.fill, filterQuality: FilterQuality.medium)
        : Stack(fit: StackFit.expand, children: [
            Opacity(opacity: 0.3, child: RawImage(image: l.source.image, fit: BoxFit.fill)),
            const Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))),
          ]);
    if (l.mirrored) child = Transform.flip(flipX: true, child: child);
    return Positioned(
      left: l.center.dx * s - w / 2,
      top: l.center.dy * s - h / 2,
      width: w,
      height: h,
      child: IgnorePointer(child: Transform.rotate(angle: l.rotation * math.pi / 180, child: child)),
    );
  }

  List<Widget> _selection(Rect r) {
    Widget handle(IconData icon, Offset at, VoidCallback? onTap) => Positioned(
          left: at.dx - 22,
          top: at.dy - 22,
          width: 44,
          height: 44,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            child: MouseRegion(
              cursor: onTap == null ? SystemMouseCursors.resizeUpLeftDownRight : SystemMouseCursors.click,
              child: Center(
                child: Container(
                  width: 26,
                  height: 26,
                  decoration: const BoxDecoration(color: Colors.black, shape: BoxShape.circle),
                  child: Icon(icon, size: 14, color: Colors.white),
                ),
              ),
            ),
          ),
        );
    return [
      Positioned.fromRect(rect: r, child: IgnorePointer(child: CustomPaint(painter: _Dashed()))),
      handle(Icons.close, r.topLeft, model.delete),
      handle(Icons.rotate_right, r.topRight, model.rotate90),
      handle(Icons.flip, r.bottomLeft, () => model.update((l) => l.mirrored = !l.mirrored)),
      handle(Icons.open_in_full, r.bottomRight, null),
    ];
  }

  void _start(ScaleStartDetails d, double s, Rect? r) {
    final p = d.localFocalPoint;
    final sel = model.selected;
    if (sel != null && r != null && (p - r.bottomRight).distance < 24 && d.pointerCount == 1) {
      drag = _Drag.resize;
      final c = sel.center * s;
      startDist = math.max(1, (p - c).distance);
      startWidth = sel.widthMM;
      return;
    }
    final hit = model.hit(p / s);
    if (hit != null) {
      if (hit.id != model.selectedId) model.select(hit.id);
      drag = _Drag.move;
    } else if (sel != null && d.pointerCount > 1) {
      drag = _Drag.page; // قرصة بإصبعين خارج العنصر: تكبير وتدوير بس
    } else {
      drag = _Drag.none;
      return;
    }
    final l = model.selected!;
    startCenter = l.center;
    startFocal = p;
    startWidth = l.widthMM;
    startRotation = l.rotation;
  }

  void _update(ScaleUpdateDetails d, double s) {
    final l = model.selected;
    if (l == null || drag == _Drag.none) return;
    final p = d.localFocalPoint;
    switch (drag) {
      case _Drag.resize:
        final c = l.center * s;
        l.widthMM = (startWidth * (p - c).distance / startDist).clamp(5.0, 400.0);
      case _Drag.move:
      case _Drag.page:
        if (drag == _Drag.move) l.center = startCenter + (p - startFocal) / s;
        if (d.pointerCount > 1) {
          l.widthMM = (startWidth * d.scale).clamp(5.0, 400.0);
          l.rotation = startRotation + d.rotation * 180 / math.pi;
        }
      case _Drag.none:
        return;
    }
    model.changed();
  }
}

class _Dashed extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = brand
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;
    void dash(Offset a, Offset b) {
      final len = (b - a).distance;
      final dir = (b - a) / len;
      for (var t = 0.0; t < len; t += 9) {
        canvas.drawLine(a + dir * t, a + dir * math.min(t + 5, len), paint);
      }
    }

    final r = Offset.zero & size;
    dash(r.topLeft, r.topRight);
    dash(r.topRight, r.bottomRight);
    dash(r.bottomRight, r.bottomLeft);
    dash(r.bottomLeft, r.topLeft);
  }

  @override
  bool shouldRepaint(_Dashed old) => false;
}

class _Ruler extends CustomPainter {
  final bool vertical;
  final double scale, length;
  _Ruler(this.vertical, this.scale, this.length);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.grey
      ..strokeWidth = 0.6;
    final labelEvery = scale * 10 >= 16 ? 10 : 20;
    for (var mm = 0; mm <= length; mm++) {
      double tick;
      if (mm % 10 == 0) {
        tick = 9;
      } else if (mm % 5 == 0) {
        tick = 6;
      } else if (scale >= 1.4) {
        tick = 3;
      } else {
        continue;
      }
      final p = mm * scale;
      if (vertical) {
        canvas.drawLine(Offset(size.width, p), Offset(size.width - tick, p), paint);
      } else {
        canvas.drawLine(Offset(p, size.height), Offset(p, size.height - tick), paint);
      }
      if (mm % labelEvery == 0) {
        final tp = TextPainter(
          text: TextSpan(text: '$mm', style: const TextStyle(fontSize: 7, color: Colors.grey)),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, vertical ? Offset(1, p + 1) : Offset(p + 1, 1));
      }
    }
  }

  @override
  bool shouldRepaint(_Ruler old) => old.scale != scale;
}

// القص

class CropPage extends StatefulWidget {
  final ui.Image image;
  final NormRect rect;
  const CropPage({super.key, required this.image, required this.rect});
  @override
  State<CropPage> createState() => _CropPageState();
}

class _CropPageState extends State<CropPage> {
  late NormRect rect = widget.rect;
  NormRect? start;
  int corner = -1; // -1 تحريك، 0..3 زوايا

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        surfaceTintColor: Colors.black,
        title: const Text('قص الصورة'),
        leading: TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء', style: TextStyle(color: Colors.white))),
        leadingWidth: 80,
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, rect),
            child: const Text('تم', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
          ),
        ],
      ),
      body: Column(children: [
        Expanded(
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: LayoutBuilder(builder: (context, box) {
                final iw = widget.image.width.toDouble(), ih = widget.image.height.toDouble();
                final sc = math.min(box.maxWidth / iw, box.maxHeight / ih);
                final size = Size(iw * sc, ih * sc);
                final r = Rect.fromLTWH(rect.x * size.width, rect.y * size.height, rect.w * size.width, rect.h * size.height);
                return Center(
                  child: SizedBox.fromSize(
                    size: size,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onPanStart: (d) {
                        start = rect;
                        final corners = [r.topLeft, r.topRight, r.bottomLeft, r.bottomRight];
                        corner = -1;
                        for (var i = 0; i < 4; i++) {
                          if ((d.localPosition - corners[i]).distance < 30) corner = i;
                        }
                      },
                      onPanUpdate: (d) {
                        final s = start;
                        if (s == null) return;
                        final dx = d.delta.dx / size.width;
                        final dy = d.delta.dy / size.height;
                        setState(() => rect = corner < 0 ? _move(rect, dx, dy) : _resize(corner, rect, dx, dy));
                      },
                      child: Stack(children: [
                        Positioned.fill(child: RawImage(image: widget.image, fit: BoxFit.fill)),
                        Positioned.fill(child: CustomPaint(painter: _CropShade(r))),
                        for (final c in [r.topLeft, r.topRight, r.bottomLeft, r.bottomRight])
                          Positioned(
                            left: c.dx - 13,
                            top: c.dy - 13,
                            child: const IgnorePointer(child: CircleAvatar(radius: 13, backgroundColor: Colors.white)),
                          ),
                      ]),
                    ),
                  ),
                );
              }),
            ),
          ),
        ),
        SafeArea(
          top: false,
          child: TextButton(
            onPressed: () => setState(() => rect = NormRect.full),
            child: const Text('الصورة كاملة', style: TextStyle(color: Colors.white)),
          ),
        ),
      ]),
    );
  }

  NormRect _move(NormRect s, double dx, double dy) =>
      NormRect((s.x + dx).clamp(0.0, 1 - s.w), (s.y + dy).clamp(0.0, 1 - s.h), s.w, s.h);

  NormRect _resize(int c, NormRect s, double dx, double dy) {
    var minX = s.x, minY = s.y, maxX = s.x + s.w, maxY = s.y + s.h;
    const gap = 0.05;
    if (c % 2 == 0) {
      minX = (minX + dx).clamp(0.0, maxX - gap);
    } else {
      maxX = (maxX + dx).clamp(minX + gap, 1.0);
    }
    if (c < 2) {
      minY = (minY + dy).clamp(0.0, maxY - gap);
    } else {
      maxY = (maxY + dy).clamp(minY + gap, 1.0);
    }
    return NormRect(minX, minY, maxX - minX, maxY - minY);
  }
}

class _CropShade extends CustomPainter {
  final Rect r;
  _CropShade(this.r);
  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addRect(r);
    canvas.drawPath(path, Paint()..color = Colors.black.withValues(alpha: 0.55));
    canvas.drawRect(r, Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2);
  }

  @override
  bool shouldRepaint(_CropShade old) => old.r != r;
}
