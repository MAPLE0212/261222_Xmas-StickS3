import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'theme.dart';

/// 夜空・またたく星・降る雪。時刻 (秒) だけで決まる絵なので状態を持たない
class SnowBackground extends StatefulWidget {
  const SnowBackground({super.key, required this.child});
  final Widget child;

  @override
  State<SnowBackground> createState() => _SnowBackgroundState();
}

class _SnowBackgroundState extends State<SnowBackground> with SingleTickerProviderStateMixin {
  late final AnimationController _anim = AnimationController(vsync: this, duration: const Duration(seconds: 60))
    ..repeat();

  @override
  void dispose() {
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Xc.night, Xc.night2, Color(0xFF2A0F3D)],
              stops: [0, 0.6, 1],
            ),
          ),
        ),
        RepaintBoundary(
          child: AnimatedBuilder(
            animation: _anim,
            builder: (_, __) => CustomPaint(painter: _SkyPainter(_anim.value * 60)),
          ),
        ),
        widget.child,
      ],
    );
  }
}

class _SkyPainter extends CustomPainter {
  _SkyPainter(this.t);
  final double t; // 秒

  static double _rand(int i, int salt) {
    final x = math.sin(i * 12.9898 + salt * 78.233) * 43758.5453;
    return x - x.floorToDouble();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    // 星
    final star = Paint()..color = Colors.white;
    for (var i = 0; i < 70; i++) {
      final x = _rand(i, 1) * w, y = _rand(i, 2) * h * 0.7;
      final tw = 0.35 + 0.65 * (0.5 + 0.5 * math.sin(t * (1 + _rand(i, 3) * 2) + i));
      star.color = Colors.white.withValues(alpha: 0.15 + 0.6 * tw * _rand(i, 4));
      canvas.drawCircle(Offset(x, y), 0.6 + _rand(i, 5) * 1.2, star);
    }
    // 雪 (奥は小さく遅く、手前は大きく速く)
    final flake = Paint();
    for (var i = 0; i < 90; i++) {
      final depth = _rand(i, 6);
      final speed = 18 + depth * 55;
      final r = 1 + depth * 2.6;
      final y = (_rand(i, 7) * (h + 40) + t * speed) % (h + 40) - 20;
      final x = (_rand(i, 8) * w + math.sin(t * 0.6 + i) * (8 + depth * 14)) % w;
      flake.color = Colors.white.withValues(alpha: 0.25 + depth * 0.55);
      canvas.drawCircle(Offset(x, y), r, flake);
    }
  }

  @override
  bool shouldRepaint(covariant _SkyPainter old) => old.t != t;
}
