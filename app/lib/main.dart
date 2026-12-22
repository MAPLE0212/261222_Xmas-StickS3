import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'chart.dart';
import 'controller.dart';
import 'g2_link.dart';
import 'stick_link.dart';
import 'ui/home.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle.light);
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  final charts = {for (final d in Difficulty.values) d: await Chart.load(d)};
  final stick = StickLink();
  final g2 = G2Link();
  final ctrl = GameController(charts, stick, g2);
  await ctrl.loadSettings();
  runApp(XmasApp(ctrl: ctrl));
  await g2.init();
}

class XmasApp extends StatelessWidget {
  const XmasApp({super.key, required this.ctrl});
  final GameController ctrl;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Xmas シャンシャン',
      debugShowCheckedModeBanner: false,
      theme: xmasTheme(),
      home: HomePage(ctrl: ctrl),
    );
  }
}
