import 'dart:async';

import 'package:flutter/material.dart';

import 'cloud.dart';
import 'links.dart';
import 'shared.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('الإعدادات')),
      body: ListenableBuilder(
        listenable: cloud,
        builder: (context, _) {
          final c = cloud.config;
          final social = c?.social;
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: ListView(padding: const EdgeInsets.all(16), children: [
                const _Header('اقترح تعديل أو إضافة'),
                const _Card(child: SuggestionSection()),
                if (social != null && !SocialRow(social).isEmpty) ...[
                  const _Header('تواصل معنا'),
                  _Card(child: SocialRow(social)),
                ],
                const SizedBox(height: 16),
                _Card(
                  padding: EdgeInsets.zero,
                  child: Column(children: [
                    const ListTile(title: Text('الإصدار'), trailing: Text(appVersion, style: TextStyle(color: Colors.black54))),
                    const Divider(height: 1, indent: 16),
                    ListTile(
                      title: const Text('سياسة الخصوصية', style: TextStyle(color: brand)),
                      onTap: () => openLink(Uri.parse(Cloud.privacy)),
                    ),
                  ]),
                ),
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Text('Designed by Rawsam Tattoo', textAlign: TextAlign.center, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Colors.black54)),
                ),
                if (c != null && c.settingsBanners.isNotEmpty)
                  ProductsStrip(items: c.settingsBanners, seconds: c.bannerSeconds, link: linkUrl(c.productsLink)),
              ]),
            ),
          );
        },
      ),
    );
  }
}

class _Header extends StatelessWidget {
  final String text;
  const _Header(this.text);
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
        child: Text(text, style: const TextStyle(fontSize: 13, color: Colors.black54)),
      );
}

class _Card extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  const _Card({required this.child, this.padding = const EdgeInsets.all(12)});
  @override
  Widget build(BuildContext context) => Container(
        padding: padding,
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
        child: child,
      );
}

class SuggestionSection extends StatefulWidget {
  const SuggestionSection({super.key});
  @override
  State<SuggestionSection> createState() => _SuggestionSectionState();
}

class _SuggestionSectionState extends State<SuggestionSection> {
  final text = TextEditingController(), contact = TextEditingController();
  bool sending = false;
  String? result;
  static const limit = 300;

  String get today {
    final d = DateTime.now();
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    if (Prefs.p.getString('lastMessageDay') == today) {
      return const ListTile(
        leading: Icon(Icons.check_circle, color: okColor),
        title: Text('وصلتنا رسالتك، شكراً لك! يمكنك إرسال رسالة أخرى غداً.', style: TextStyle(color: okColor)),
      );
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TextField(controller: contact, decoration: const InputDecoration(hintText: 'رقمك أو حسابك للرد عليك (اختياري)', border: InputBorder.none)),
      const Divider(height: 1),
      TextField(
        controller: text,
        minLines: 3,
        maxLines: 6,
        maxLength: limit,
        onChanged: (_) => setState(() {}),
        decoration: const InputDecoration(hintText: 'اكتب اقتراحك هنا…', border: InputBorder.none, counterText: ''),
      ),
      Row(children: [
        Text('متبقٍ ${limit - text.text.length} حرف', style: TextStyle(fontSize: 12, color: text.text.length >= limit ? brand : Colors.black54)),
        const Spacer(),
        FilledButton.icon(
          onPressed: sending || text.text.trim().isEmpty ? null : _send,
          icon: sending ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.send, size: 18),
          label: const Text('إرسال'),
        ),
      ]),
      if (result != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(result!, style: const TextStyle(fontSize: 12, color: brand))),
    ]);
  }

  Future<void> _send() async {
    setState(() {
      sending = true;
      result = null;
    });
    try {
      await Server.sendMessage(text.text.trim(), contact.text.trim());
      await Prefs.p.setString('lastMessageDay', today);
      text.clear();
      contact.clear();
    } catch (e) {
      result = '$e';
    }
    if (mounted) setState(() => sending = false);
  }
}

/// شريط «منتجاتنا»: 3 مربعات بعرض الشاشة، يتحرك كله سوة.
class ProductsStrip extends StatefulWidget {
  final List<LibraryItem> items;
  final double seconds;
  final Uri? link;
  const ProductsStrip({super.key, required this.items, required this.seconds, this.link});
  @override
  State<ProductsStrip> createState() => _ProductsStripState();
}

class _ProductsStripState extends State<ProductsStrip> {
  final controller = ScrollController();
  int position = 0;
  Timer? timer;
  double side = 0;

  @override
  void initState() {
    super.initState();
    if (widget.items.length > 3) {
      timer = Timer.periodic(Duration(milliseconds: (widget.seconds.clamp(1, 60) * 1000).round()), (_) {
        if (!controller.hasClients || side == 0) return;
        position = position + 1 > widget.items.length - 3 ? 0 : position + 1;
        controller.animateTo(position * (side + 10), duration: const Duration(milliseconds: 600), curve: Curves.easeInOut);
      });
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Padding(padding: EdgeInsets.only(bottom: 10), child: Text('منتجاتنا', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold))),
          LayoutBuilder(builder: (context, box) {
            side = (box.maxWidth - 20) / 3;
            return SizedBox(
              height: side,
              child: GestureDetector(
                onTap: () => openLink(widget.link),
                child: ListView.separated(
                  controller: controller,
                  scrollDirection: Axis.horizontal,
                  itemCount: widget.items.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 10),
                  itemBuilder: (_, i) => ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: Container(color: Colors.white, width: side, height: side, child: NetImage(widget.items[i].file, fit: BoxFit.cover)),
                  ),
                ),
              ),
            );
          }),
        ]),
      ),
    );
  }
}
