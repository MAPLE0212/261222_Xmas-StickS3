import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../chart.dart';
import '../controller.dart';
import '../game.dart';
import '../stick_link.dart';
import 'background.dart';
import 'play_view.dart';
import 'sheets.dart';
import 'theme.dart';

/// 画面の切り替え役: タイトル / プレイ中 / 結果
class HomePage extends StatelessWidget {
  const HomePage({super.key, required this.ctrl});
  final GameController ctrl;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SnowBackground(
        child: ListenableBuilder(
          listenable: Listenable.merge([ctrl, ctrl.stick, ctrl.g2]),
          builder: (context, _) {
            final playing = ctrl.phase == Phase.playing || ctrl.phase == Phase.starting;
            return AnimatedSwitcher(
              duration: const Duration(milliseconds: 350),
              child: playing
                  ? PlayView(key: const ValueKey('play'), ctrl: ctrl)
                  : Stack(
                      key: const ValueKey('title'),
                      fit: StackFit.expand,
                      children: [
                        _TitleView(ctrl: ctrl),
                        if (ctrl.phase == Phase.result) _ResultOverlay(ctrl: ctrl),
                      ],
                    ),
            );
          },
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- タイトル
class _TitleView extends StatefulWidget {
  const _TitleView({required this.ctrl});
  final GameController ctrl;

  @override
  State<_TitleView> createState() => _TitleViewState();
}

class _TitleViewState extends State<_TitleView> with SingleTickerProviderStateMixin {
  late final AnimationController _beat = AnimationController(vsync: this, duration: const Duration(milliseconds: 833))
    ..repeat(); // 144BPM の付点2分

  GameController get ctrl => widget.ctrl;

  @override
  void dispose() {
    _beat.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: LayoutBuilder(
        builder: (context, box) => SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: box.maxHeight),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
              child: Column(
                children: [
                  _TopBar(ctrl: ctrl),
                  const SizedBox(height: 24),
                  _Logo(beat: _beat),
                  const SizedBox(height: 28),
                  Row(
                    children: [
                      for (final d in Difficulty.values) ...[
                        if (d != Difficulty.values.first) const SizedBox(width: 12),
                        Expanded(
                          child: _DifficultyCard(ctrl: ctrl, d: d),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 16),
                  _MusicSourcePicker(ctrl: ctrl),
                  const SizedBox(height: 24),
                  _StartButton(beat: _beat, onTap: ctrl.start),
                  const SizedBox(height: 14),
                  Text(
                    ctrl.stick.state == StickState.connected ? 'StickS3 を振ってシャンシャン！' : '画面タップでも遊べます (StickS3 は右上からつなぐ)',
                    style: const TextStyle(color: Xc.white70, fontSize: 13),
                  ),
                  const SizedBox(height: 12),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.ctrl});
  final GameController ctrl;

  @override
  Widget build(BuildContext context) {
    final g2 = ctrl.g2;
    final stickOn = ctrl.stick.state == StickState.connected;
    return Row(
      children: [
        _StatusPill(
          icon: Icons.visibility,
          label: g2.pageActive ? 'G2 表示中' : (g2.ready ? 'G2 接続' : 'G2'),
          on: g2.pageActive,
          warn: g2.ready && !g2.pageActive,
          onTap: () => showConnectSheet(context, ctrl),
        ),
        const SizedBox(width: 8),
        _StatusPill(
          icon: Icons.notifications_active,
          label: stickOn ? 'StickS3' : 'StickS3 未接続',
          on: stickOn,
          onTap: () => showConnectSheet(context, ctrl),
        ),
        const Spacer(),
        IconButton(
          onPressed: () => showSettingsSheet(context, ctrl),
          icon: const Icon(Icons.tune, color: Colors.white),
          tooltip: 'せってい',
        ),
      ],
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({
    required this.icon,
    required this.label,
    required this.on,
    this.warn = false,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final bool on, warn;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = on ? Xc.green : (warn ? Xc.gold : Colors.white54);
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: glassBox(radius: 20, edge: color.withValues(alpha: 0.7)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                boxShadow: on ? [BoxShadow(color: color, blurRadius: 6)] : null,
              ),
            ),
            const SizedBox(width: 6),
            Icon(icon, size: 16, color: color),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(fontSize: 12, color: color, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    );
  }
}

class _Logo extends StatelessWidget {
  const _Logo({required this.beat});
  final Animation<double> beat;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: beat,
      builder: (_, __) {
        // 鈴が拍に合わせてゆれる
        final swing = math.sin(beat.value * 2 * math.pi) * 0.35;
        final bounce = 1 + 0.06 * math.max(0, math.cos(beat.value * 2 * math.pi));
        return Column(
          children: [
            Transform.rotate(
              angle: swing,
              alignment: Alignment.topCenter,
              child: Transform.scale(
                scale: bounce,
                child: Icon(
                  Icons.notifications,
                  size: 72,
                  color: Xc.gold,
                  shadows: [Shadow(color: Xc.gold.withValues(alpha: 0.9), blurRadius: 24)],
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text('Merry Xmas', style: glowText(20, Xc.pink, blur: 10, weight: FontWeight.w700)),
            ShaderMask(
              shaderCallback: (r) =>
                  const LinearGradient(colors: [Xc.goldLight, Xc.gold, Color(0xFFFF9F43)]).createShader(r),
              child: Text('シャンシャン', style: glowText(46, Colors.white, blur: 16)),
            ),
            const SizedBox(height: 2),
            const Text(
              'We Wish You a Merry Christmas',
              style: TextStyle(color: Xc.white70, letterSpacing: 1.5, fontSize: 12),
            ),
          ],
        );
      },
    );
  }
}

class _DifficultyCard extends StatelessWidget {
  const _DifficultyCard({required this.ctrl, required this.d});
  final GameController ctrl;
  final Difficulty d;

  @override
  Widget build(BuildContext context) {
    final selected = ctrl.difficulty == d;
    final color = d == Difficulty.easy ? Xc.green : Xc.pink;
    final stars = d == Difficulty.easy ? 1 : 3;
    final notes = ctrl.charts[d]!.notes.length;
    return GestureDetector(
      onTap: () => ctrl.setDifficulty(d),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          color: selected ? color.withValues(alpha: 0.18) : Xc.glass,
          border: Border.all(color: selected ? color : Xc.glassEdge, width: selected ? 2 : 1.2),
          boxShadow: selected ? [BoxShadow(color: color.withValues(alpha: 0.45), blurRadius: 18)] : null,
        ),
        child: Column(
          children: [
            Text(
              d.label,
              style: selected
                  ? glowText(20, color, blur: 8)
                  : const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < 3; i++)
                  Icon(Icons.star_rounded, size: 18, color: i < stars ? Xc.gold : Colors.white24),
              ],
            ),
            const SizedBox(height: 6),
            Text('$notes ノーツ', style: const TextStyle(fontSize: 11, color: Xc.white70)),
            Text(
              'BEST ${ctrl.best[d] ?? 0}',
              style: const TextStyle(fontSize: 12, color: Xc.goldLight, fontWeight: FontWeight.bold),
            ),
          ],
        ),
      ),
    );
  }
}

class _MusicSourcePicker extends StatelessWidget {
  const _MusicSourcePicker({required this.ctrl});
  final GameController ctrl;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        SegmentedButton<MusicSource>(
          style: SegmentedButton.styleFrom(
            backgroundColor: Xc.glass,
            selectedBackgroundColor: Xc.red.withValues(alpha: 0.35),
            side: const BorderSide(color: Xc.glassEdge),
          ),
          segments: const [
            ButtonSegment(value: MusicSource.phone, label: Text('音楽: スマホ'), icon: Icon(Icons.phone_iphone)),
            ButtonSegment(value: MusicSource.stick, label: Text('音楽: StickS3'), icon: Icon(Icons.speaker)),
          ],
          selected: {ctrl.musicSource},
          onSelectionChanged: (s) => ctrl.setSettings(source: s.first),
        ),
        if (ctrl.musicSource == MusicSource.stick && !ctrl.canUseStickMusic)
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Text('StickS3 につながっていないので、スマホで鳴らします', style: TextStyle(fontSize: 12, color: Colors.orangeAccent)),
          ),
      ],
    );
  }
}

class _StartButton extends StatelessWidget {
  const _StartButton({required this.beat, required this.onTap});
  final Animation<double> beat;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: beat,
      builder: (_, __) {
        final p = math.max(0.0, math.cos(beat.value * 2 * math.pi));
        return Transform.scale(
          scale: 1 + 0.03 * p,
          child: GestureDetector(
            onTap: onTap,
            child: Container(
              height: 68,
              width: double.infinity,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(34),
                gradient: const LinearGradient(colors: [Xc.red, Xc.pink]),
                boxShadow: [
                  BoxShadow(
                    color: Xc.red.withValues(alpha: 0.4 + 0.35 * p),
                    blurRadius: 20 + 14 * p,
                    spreadRadius: 1,
                  ),
                ],
              ),
              child: const Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.play_arrow_rounded, size: 34, color: Colors.white),
                  SizedBox(width: 6),
                  Text(
                    'スタート',
                    style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900, color: Colors.white, letterSpacing: 4),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------- 結果
class _ResultOverlay extends StatelessWidget {
  const _ResultOverlay({required this.ctrl});
  final GameController ctrl;

  @override
  Widget build(BuildContext context) {
    final g = ctrl.game;
    final rankColor = switch (g.rank) {
      'S' => Xc.gold,
      'A' => Xc.pink,
      'B' => Xc.cyan,
      _ => Colors.white70,
    };
    return BackdropFilter(
      filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
      child: Container(
        color: Colors.black.withValues(alpha: 0.5),
        alignment: Alignment.center,
        padding: const EdgeInsets.all(24),
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0.6, end: 1),
          duration: const Duration(milliseconds: 450),
          curve: Curves.elasticOut,
          builder: (_, s, child) => Transform.scale(scale: s, child: child),
          child: Container(
            padding: const EdgeInsets.fromLTRB(24, 20, 24, 16),
            decoration: glassBox(radius: 28, edge: rankColor.withValues(alpha: 0.7), fill: const Color(0xF2101433)),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    const SizedBox(width: 40),
                    Expanded(
                      child: Text(
                        'RESULT  ${ctrl.difficulty.label}',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Xc.white70, letterSpacing: 3),
                      ),
                    ),
                    IconButton(onPressed: ctrl.dismissResult, icon: const Icon(Icons.close), tooltip: 'タイトルへ'),
                  ],
                ),
                Text(g.rank, style: glowText(110, rankColor, blur: 30)),
                if (g.fullCombo) Text('FULL COMBO!', style: glowText(22, Xc.gold, blur: 10)),
                if (ctrl.newBest) Text('NEW BEST!', style: glowText(18, Xc.pink, blur: 10)),
                const SizedBox(height: 8),
                Text('${g.score}', style: glowText(40, Colors.white, blur: 8)),
                Text(
                  'MAX COMBO ${g.maxCombo}',
                  style: const TextStyle(color: Xc.goldLight, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _count('PERFECT', g.counts[Judge.perfect.index], Xc.gold),
                    _count('GREAT', g.counts[Judge.great.index], Xc.cyan),
                    _count('GOOD', g.counts[Judge.good.index], Xc.green),
                    _count('MISS', g.counts[Judge.miss.index], Colors.white54),
                  ],
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => ctrl.setDifficulty(
                          ctrl.difficulty == Difficulty.easy ? Difficulty.normal : Difficulty.easy,
                        ),
                        child: FittedBox(child: Text(ctrl.difficulty == Difficulty.easy ? 'ふつうに挑戦' : 'やさしいで遊ぶ')),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(backgroundColor: Xc.red),
                        onPressed: ctrl.start,
                        icon: const Icon(Icons.replay),
                        label: const Text('もう一度'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _count(String label, int n, Color color) => Column(
    children: [
      Text(
        '$n',
        style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: color),
      ),
      Text(label, style: const TextStyle(fontSize: 10, color: Xc.white70)),
    ],
  );
}
