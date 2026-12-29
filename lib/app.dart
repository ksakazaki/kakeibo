import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'state/kakeibo_controller.dart';
import 'ui/home_page.dart';

/// The app, with everything it needs passed in.
class KakeiboApp extends StatelessWidget {
  final KakeiboController controller;

  /// The fonts to use, or null for those of the platform.
  final TextTheme? textTheme;

  const KakeiboApp({super.key, required this.controller, this.textTheme});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'かけいぼ',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
        textTheme: textTheme,
      ),
      // Lets a mouse scroll the rows of choices and swipe between months too.
      scrollBehavior: const MaterialScrollBehavior().copyWith(
        dragDevices: PointerDeviceKind.values.toSet(),
      ),
      locale: const Locale('ja'),
      supportedLocales: const [Locale('ja')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: HomePage(controller: controller),
    );
  }
}
