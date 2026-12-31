import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'cloud.dart';
import 'home_page.dart';
import 'local_library.dart';
import 'printer_manager.dart';
import 'shared.dart';

Future<void> main(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized();
  // للصور التجريبية فقط: --shot=library|editor|settings
  for (final a in args) {
    if (a.startsWith('--shot=')) shotScene = a.substring(7);
  }
  const shot = String.fromEnvironment('SHOT'); // صور Google Play فقط، النسخ العادية فارغة
  if (shot.isNotEmpty) shotScene = shot;
  await Prefs.init();
  await cloud.load();
  local.reload();
  printer.init();
  runApp(const RawsamApp());
}

class RawsamApp extends StatelessWidget {
  const RawsamApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Rawsam Printer',
      debugShowCheckedModeBanner: false,
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: brand, primary: brand, brightness: Brightness.light),
        scaffoldBackgroundColor: groupedBg,
        appBarTheme: const AppBarTheme(backgroundColor: Colors.white, surfaceTintColor: Colors.white, centerTitle: true),
      ),
      home: const HomePage(),
    );
  }
}
