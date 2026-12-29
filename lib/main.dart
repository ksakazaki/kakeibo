import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'app.dart';
import 'data/auth_service.dart';
import 'data/device_settings.dart';
import 'state/kakeibo_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('ja');
  final controller = KakeiboController(
    createAuthService(),
    SharedPreferencesDeviceSettings(),
  )..start();
  runApp(
    KakeiboApp(
      controller: controller,
      textTheme: GoogleFonts.robotoTextTheme(),
    ),
  );
}
