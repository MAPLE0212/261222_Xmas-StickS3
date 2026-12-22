import 'package:flutter/material.dart';

/// 色とよく使う見た目。夜空 + 金 + 赤のクリスマス配色
class Xc {
  static const night = Color(0xFF070B1F);
  static const night2 = Color(0xFF16114A);
  static const lane = Color(0xFF101A44);
  static const gold = Color(0xFFFFCC33);
  static const goldLight = Color(0xFFFFF0B3);
  static const red = Color(0xFFFF3B4E);
  static const pink = Color(0xFFFF7AA8);
  static const green = Color(0xFF3DDC84);
  static const cyan = Color(0xFF5ADCFF);
  static const white70 = Color(0xB3FFFFFF);
  static const glass = Color(0x1AFFFFFF); // すりガラス風の面
  static const glassEdge = Color(0x33FFFFFF);
}

/// 光る文字
TextStyle glowText(double size, Color color, {double blur = 18, FontWeight weight = FontWeight.w900}) {
  return TextStyle(
    fontSize: size,
    fontWeight: weight,
    color: color,
    letterSpacing: size > 30 ? 2 : 0.5,
    shadows: [
      Shadow(color: color.withValues(alpha: 0.9), blurRadius: blur),
      Shadow(color: color.withValues(alpha: 0.5), blurRadius: blur * 2),
    ],
  );
}

/// すりガラス風の箱
BoxDecoration glassBox({double radius = 20, Color? edge, Color? fill}) {
  return BoxDecoration(
    color: fill ?? Xc.glass,
    borderRadius: BorderRadius.circular(radius),
    border: Border.all(color: edge ?? Xc.glassEdge, width: 1.2),
  );
}

ThemeData xmasTheme() {
  final base = ThemeData(
    colorScheme: ColorScheme.fromSeed(seedColor: Xc.red, brightness: Brightness.dark),
    useMaterial3: true,
    scaffoldBackgroundColor: Xc.night,
  );
  return base.copyWith(
    sliderTheme: base.sliderTheme.copyWith(
      activeTrackColor: Xc.gold,
      thumbColor: Xc.gold,
      inactiveTrackColor: Xc.glassEdge,
      valueIndicatorColor: Xc.red,
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Color(0xF0101433),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    ),
  );
}
