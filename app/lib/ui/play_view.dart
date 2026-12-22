import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../chart.dart';
import '../clock.dart';
import '../controller.dart';
import '../game.dart';
import 'theme.dart';

/// プレイ中の画面。どこをタップしても「シャン」(StickS3 なしで遊べる)
class PlayView extends StatefulWidget {
  const PlayView({super.key, required this.ctrl});
  final GameController ctrl;

  @override
  State<PlayView> createState() => _PlayViewState();
}

class _PlayViewState extends State<PlayView> with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final _fx = _Effects();
  int _lastSeq = -1;
  int _lastHoldSeq = -1;
  double _lastFlash = -1;

  GameController get ctrl => widget.ctrl;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker((_) => _frame())..start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  void _frame() {
    final g = ctrl.game;
    final now = nowMs();
    // 判定が出たら火花を出す
    if (g.eventSeq != _lastSeq) {
      _lastSeq = g.eventSeq;
      final e = g.lastEvent;
      if (e != null && e.judge != Judge.miss && e.judge != Judge.none) {
        final color = switch (e.judge) {
          Judge.perfect => Xc.gold,
          Judge.great => Xc.cyan,
          _ => Xc.green,
        };
        _fx.burst(now, e.judge == Judge.perfect ? 26 : 16, color, strong: e.strong);
      }
    }
    if (g.holdShakeSeq != _lastHoldSeq) {
      _lastHoldSeq = g.holdShakeSeq;
      if (g.holdShakeSeq > 0) _fx.burst(now, 6, Xc.green);
    }
    if (ctrl.lastShakeMs != _lastFlash) {
      _lastFlash = ctrl.lastShakeMs;
      _fx.ring(now);
    }
    _fx.step(now);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final g = ctrl.game;
    final songMs = ctrl.phase == Phase.playing ? ctrl.songMs : 0.0;
    final progress = (songMs / ctrl.chart.lengthMs).clamp(0.0, 1.0);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => ctrl.tapOnPhone(),
      child: Stack(
        fit: StackFit.expand,
        children: [
          CustomPaint(painter: _LanePainter(ctrl, _fx)),
          // 上の HUD
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Column(
                children: [
                  Row(
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('SCORE', style: TextStyle(fontSize: 11, color: Xc.white70, letterSpacing: 2)),
                          TweenAnimationBuilder<double>(
                            tween: Tween(end: g.score.toDouble()),
                            duration: const Duration(milliseconds: 250),
                            builder: (_, v, __) => Text('${v.round()}', style: glowText(30, Colors.white, blur: 10)),
                          ),
                        ],
                      ),
                      const Spacer(),
                      _Badge(ctrl.difficulty.label, ctrl.difficulty == Difficulty.easy ? Xc.green : Xc.pink),
                      const SizedBox(width: 8),
                      IconButton.filledTonal(onPressed: ctrl.stop, icon: const Icon(Icons.close), tooltip: 'やめる'),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: progress,
                      minHeight: 5,
                      backgroundColor: Xc.glass,
                      valueColor: const AlwaysStoppedAnimation(Xc.red),
                    ),
                  ),
                ],
              ),
            ),
          ),
          // コンボ
          if (g.combo >= 3)
            Align(
              alignment: const Alignment(0, -0.45),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('${g.combo}', style: glowText(64, Xc.gold.withValues(alpha: 0.85), blur: 24)),
                  Text('COMBO', style: glowText(16, Xc.goldLight, blur: 8)),
                ],
              ),
            ),
          // 歌詞
          Align(
            alignment: const Alignment(0, 0.97),
            child: SafeArea(
              child: _Lyrics(chart: ctrl.chart, songMs: songMs),
            ),
          ),
        ],
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge(this.label, this.color);
  final String label;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: color),
      color: color.withValues(alpha: 0.15),
    ),
    child: Text(
      label,
      style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: 12),
    ),
  );
}

/// カラオケ風の歌詞 (いまの行。歌っている音節を光らせる)
class _Lyrics extends StatelessWidget {
  const _Lyrics({required this.chart, required this.songMs});
  final Chart chart;
  final double songMs;

  @override
  Widget build(BuildContext context) {
    final syl = chart.syllables;
    if (syl.isEmpty || songMs <= 0) return const SizedBox.shrink();
    final tick = songMs / chart.tickMs;
    var cur = -1;
    for (var i = 0; i < syl.length; i++) {
      if (syl[i].tick <= tick + 0.5) cur = i;
    }
    // いまの音節が入っている行 (まだなら最初の行)
    var start = 0;
    for (var i = 0; i < math.max(cur, 0); i++) {
      if (syl[i].lineEnd) start = i + 1;
    }
    var end = start;
    while (end < syl.length - 1 && !syl[end].lineEnd) {
      end++;
    }
    final spans = <TextSpan>[];
    for (var i = start; i <= end; i++) {
      final sung = i <= cur;
      spans.add(
        TextSpan(
          text: syl[i].text + (syl[i].wordEnd ? ' ' : ''),
          style: i == cur
              ? glowText(20, Xc.gold, blur: 10, weight: FontWeight.w800)
              : TextStyle(fontSize: 18, color: sung ? Colors.white : Colors.white38, fontWeight: FontWeight.w600),
        ),
      );
    }
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: glassBox(radius: 16),
      child: Text.rich(TextSpan(children: spans), textAlign: TextAlign.center),
    );
  }
}

// ---------------------------------------------------------------- エフェクト
class _Particle {
  _Particle(this.x, this.y, this.vx, this.vy, this.born, this.life, this.color, this.size);
  double x, y, vx, vy;
  final double born, life, size;
  final Color color;
}

class _Effects {
  final List<_Particle> parts = [];
  final List<double> rings = [];
  final _rnd = math.Random();
  double _last = 0;

  /// 判定位置 (0,0) を中心に火花を散らす
  void burst(double now, int n, Color color, {bool strong = false}) {
    for (var i = 0; i < n; i++) {
      final a = _rnd.nextDouble() * math.pi * 2;
      final sp = (strong ? 0.5 : 0.32) * (0.4 + _rnd.nextDouble());
      parts.add(
        _Particle(
          0,
          0,
          math.cos(a) * sp,
          math.sin(a) * sp - 0.12,
          now,
          420 + _rnd.nextDouble() * 300,
          color,
          2 + _rnd.nextDouble() * (strong ? 4 : 3),
        ),
      );
    }
  }

  void ring(double now) => rings.add(now);

  void step(double now) {
    final dt = _last == 0 ? 16.0 : (now - _last).clamp(0, 50).toDouble();
    _last = now;
    for (final p in parts) {
      p.x += p.vx * dt;
      p.y += p.vy * dt;
      p.vy += 0.0006 * dt; // 少し落ちる
    }
    parts.removeWhere((p) => now - p.born > p.life);
    rings.removeWhere((r) => now - r > 300);
  }
}

// ---------------------------------------------------------------- レーン
class _LanePainter extends CustomPainter {
  _LanePainter(this.ctrl, this.fx);
  final GameController ctrl;
  final _Effects fx;

  static const double speed = 0.26; // px / ms

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final cx = w / 2, judgeY = h * 0.74;
    final laneW = math.min(140.0, w * 0.36);
    final now = nowMs();
    final playing = ctrl.phase == Phase.playing;
    final songMs = playing ? ctrl.songMs : -1e9;
    final g = ctrl.game;

    // レーン (奥がすぼまる)
    final topW = laneW * 0.55;
    final lane = Path()
      ..moveTo(cx - topW / 2, 0)
      ..lineTo(cx + topW / 2, 0)
      ..lineTo(cx + laneW / 2, h)
      ..lineTo(cx - laneW / 2, h)
      ..close();
    canvas.drawPath(
      lane,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Xc.lane.withValues(alpha: 0.2), Xc.lane.withValues(alpha: 0.85)],
        ).createShader(Offset.zero & size),
    );
    final edge = Paint()
      ..color = Xc.cyan.withValues(alpha: 0.55)
      ..strokeWidth = 2
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3);
    canvas.drawLine(Offset(cx - topW / 2, 0), Offset(cx - laneW / 2, h), edge);
    canvas.drawLine(Offset(cx + topW / 2, 0), Offset(cx + laneW / 2, h), edge);

    double xAt(double y) => (y / h).clamp(0.0, 1.0); // 0..1 (奥..手前)
    double scaleAt(double y) => 0.55 + 0.45 * xAt(y);

    // 小節線
    if (playing) {
      final barMs = ctrl.chart.tickMs * ctrl.chart.ticksPerBar;
      final first = ((songMs - 400) / barMs).floor();
      final line = Paint()..color = Colors.white.withValues(alpha: 0.12);
      for (var b = first; b < first + 8; b++) {
        final y = judgeY - (b * barMs - songMs) * speed;
        if (y < 0 || y > judgeY) continue;
        final half = laneW / 2 * scaleAt(y);
        canvas.drawLine(Offset(cx - half, y), Offset(cx + half, y), line);
      }
    }

    // 判定の輪
    final pulse = playing ? 0.5 + 0.5 * math.cos(2 * math.pi * (songMs / (ctrl.chart.tickMs * 2))) : 0.0;
    canvas.drawCircle(
      Offset(cx, judgeY),
      34,
      Paint()
        ..color = Xc.gold.withValues(alpha: 0.18 + 0.25 * pulse)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14),
    );
    canvas.drawCircle(
      Offset(cx, judgeY),
      28,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.9)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5,
    );
    canvas.drawLine(
      Offset(cx - laneW * 0.8, judgeY),
      Offset(cx - 34, judgeY),
      Paint()..color = Xc.gold.withValues(alpha: 0.5),
    );
    canvas.drawLine(
      Offset(cx + 34, judgeY),
      Offset(cx + laneW * 0.8, judgeY),
      Paint()..color = Xc.gold.withValues(alpha: 0.5),
    );

    // 振った/タップした輪
    for (final r in fx.rings) {
      final a = ((now - r) / 300).clamp(0.0, 1.0);
      canvas.drawCircle(
        Offset(cx, judgeY),
        28 + a * 40,
        Paint()
          ..color = Xc.goldLight.withValues(alpha: 1 - a)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4 * (1 - a) + 1,
      );
    }

    if (playing) {
      // ノーツ (奥から描く)
      for (var i = g.notes.length - 1; i >= 0; i--) {
        final s = g.notes[i];
        if (s.judge != Judge.none) continue;
        final n = s.note;
        final y = judgeY - (n.t - songMs) * speed;
        final ye = judgeY - (n.end - songMs) * speed;
        if (ye > h + 40 || y < -60) continue;
        final k = scaleAt(y);
        switch (n.type) {
          case NoteType.hold:
            final head = i == g.activeHold ? math.min(y, judgeY) : y;
            final top = math.max(ye, 0.0);
            final bodyW = 30 * scaleAt(head);
            canvas.drawRRect(
              RRect.fromLTRBR(cx - bodyW / 2, top, cx + bodyW / 2, head, const Radius.circular(14)),
              Paint()
                ..shader = LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Xc.green.withValues(alpha: 0.25), Xc.green.withValues(alpha: 0.8)],
                ).createShader(Rect.fromLTRB(0, top, w, head + 1)),
            );
            _glowDot(canvas, Offset(cx, head), 22 * scaleAt(head), Xc.green);
            _text(canvas, 'シャカ', Offset(cx, head), 12 * scaleAt(head), Colors.white);
            if (n.holdNeed > 0 && i == g.activeHold) {
              final p = (s.holdHits / n.holdNeed).clamp(0.0, 1.0);
              canvas.drawArc(
                Rect.fromCircle(center: Offset(cx, judgeY), radius: 40),
                -math.pi / 2,
                2 * math.pi * p,
                false,
                Paint()
                  ..color = Xc.green
                  ..style = PaintingStyle.stroke
                  ..strokeWidth = 5
                  ..strokeCap = StrokeCap.round,
              );
            }
          case NoteType.strong:
            _glowDot(canvas, Offset(cx, y), 26 * k, Xc.red);
            _text(canvas, '!', Offset(cx, y), 24 * k, Colors.white);
          case NoteType.tap:
            _glowDot(canvas, Offset(cx, y), 18 * k, Xc.gold);
            canvas.drawCircle(Offset(cx - 5 * k, y - 5 * k), 5 * k, Paint()..color = Xc.goldLight);
        }
      }

      // 火花
      for (final p in fx.parts) {
        final a = 1 - ((now - p.born) / p.life).clamp(0.0, 1.0);
        canvas.drawCircle(
          Offset(cx + p.x, judgeY + p.y),
          p.size * (0.5 + a),
          Paint()..color = p.color.withValues(alpha: a),
        );
      }

      // 判定の文字
      final e = g.lastEvent;
      if (g.activeHold >= 0) {
        final wob = math.sin(now * 0.03) * 4;
        _text(canvas, 'シャカシャカ!', Offset(cx + wob, judgeY - 80), 26, Xc.green, glow: true);
      } else if (e != null && now - e.atMs < 550) {
        final age = now - e.atMs;
        final (label, color) = switch (e.judge) {
          Judge.perfect => ('PERFECT', Xc.gold),
          Judge.great => ('GREAT', Xc.cyan),
          Judge.good => ('GOOD', Xc.green),
          _ => ('MISS', Colors.white54),
        };
        final pop = age < 90 ? 1.0 + (90 - age) / 150 : 1.0;
        final alpha = (1 - (age - 350) / 200).clamp(0.0, 1.0);
        _text(
          canvas,
          label,
          Offset(cx, judgeY - 80 - age * 0.03),
          30 * pop,
          color.withValues(alpha: alpha),
          glow: true,
        );
        if (e.strong) {
          _text(canvas, 'STRONG!', Offset(cx, judgeY - 112), 16, Xc.red.withValues(alpha: alpha), glow: true);
        }
      }

      // カウントダウン
      final tick = songMs / ctrl.chart.tickMs;
      if (tick >= 6 && tick < 15) {
        final label = tick < 8
            ? '3'
            : tick < 10
            ? '2'
            : tick < 12
            ? '1'
            : 'GO!';
        final frac = (tick - 6) % 2 / 2;
        _text(
          canvas,
          label,
          Offset(cx, h * 0.38),
          80 * (1.25 - frac * 0.35),
          Colors.white.withValues(alpha: 1 - frac * 0.6),
          glow: true,
        );
      }
    }
  }

  void _glowDot(Canvas canvas, Offset c, double r, Color color) {
    canvas.drawCircle(
      c,
      r * 1.35,
      Paint()
        ..color = color.withValues(alpha: 0.45)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, r * 0.6),
    );
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = RadialGradient(
          colors: [Color.lerp(color, Colors.white, 0.35)!, color],
        ).createShader(Rect.fromCircle(center: c - Offset(r * 0.3, r * 0.3), radius: r * 1.3)),
    );
  }

  void _text(Canvas canvas, String s, Offset c, double size, Color color, {bool glow = false}) {
    final tp = TextPainter(
      text: TextSpan(
        text: s,
        style: glow
            ? glowText(size, color, blur: 12)
            : TextStyle(fontSize: size, color: color, fontWeight: FontWeight.w900),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, c - Offset(tp.width / 2, tp.height / 2));
  }

  @override
  bool shouldRepaint(covariant _LanePainter oldDelegate) => true;
}
