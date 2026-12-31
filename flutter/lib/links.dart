import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'cloud.dart';

enum LinkKind { web, whatsapp, instagram, tiktok, facebook }

/// يحول أي نص يكتبه المدير لرابط يفتح.
Uri? linkUrl(String? raw, [LinkKind kind = LinkKind.web]) {
  var text = raw?.trim() ?? '';
  if (text.isEmpty) return null;
  final lower = text.toLowerCase();
  if (lower.startsWith('http://') || lower.startsWith('https://')) return Uri.tryParse(text);
  switch (kind) {
    case LinkKind.whatsapp:
      final digits = text.replaceAll(RegExp(r'[^0-9]'), '');
      if (digits.isEmpty) return null;
      final number = digits.startsWith('0') ? '964${digits.substring(1)}' : digits;
      return Uri.parse('https://wa.me/$number');
    case LinkKind.instagram:
      if (text.startsWith('@')) text = text.substring(1);
      return Uri.tryParse(text.contains('.') ? 'https://$text' : 'https://instagram.com/$text');
    case LinkKind.tiktok:
      if (text.startsWith('@')) text = text.substring(1);
      return Uri.tryParse(text.contains('.') ? 'https://$text' : 'https://www.tiktok.com/@$text');
    case LinkKind.facebook:
      return Uri.tryParse(text.contains('.') ? 'https://$text' : 'https://facebook.com/$text');
    case LinkKind.web:
      return Uri.tryParse('https://$text');
  }
}

Future<void> openLink(Uri? url) async {
  if (url == null) return;
  try {
    await launchUrl(url, mode: LaunchMode.externalApplication);
  } catch (_) {}
}

/// صف أيقونات التواصل بالإعدادات.
class SocialRow extends StatelessWidget {
  final SocialLinks social;
  const SocialRow(this.social, {super.key});

  List<(String, String, Uri?)> get items => [
        ('إنستغرام', 'instagram', linkUrl(social.instagram, LinkKind.instagram)),
        ('فيسبوك', 'facebook', linkUrl(social.facebook, LinkKind.facebook)),
        ('تيك توك', 'tiktok', linkUrl(social.tiktok, LinkKind.tiktok)),
        ('واتساب', 'whatsapp', linkUrl(social.whatsapp, LinkKind.whatsapp)),
      ];

  bool get isEmpty => items.every((i) => i.$3 == null);

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (final i in items.where((i) => i.$3 != null))
          Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => openLink(i.$3),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(children: [
                  Image.asset('assets/images/social_${i.$2}.png', width: 48, height: 48),
                  const SizedBox(height: 6),
                  Text(i.$1, style: const TextStyle(fontSize: 12)),
                ]),
              ),
            ),
          ),
      ],
    );
  }
}
