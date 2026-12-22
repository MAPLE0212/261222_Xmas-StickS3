import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'chart.dart';
import 'clock.dart';
import 'controller.dart';
import 'g2_link.dart';
import 'game.dart';
import 'stick_link.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final chart = await Chart.load();
  final stick = StickLink();
  final g2 = G2Link();
  final ctrl = GameController(chart, stick, g2);
  await ctrl.loadSettings();
  runApp(XmasApp(ctrl: ctrl));
  await g2.init();
}

const _bg = Color(0xFF0B1430);
const _lane = Color(0xFF14204A);
const _gold = Color(0xFFFFCC33);
const _red = Color(0xFFE8323C);
const _green = Color(0xFF2FA84F);
const _cyan = Color(0xFF5ADCFF);

class XmasApp extends StatelessWidget {
  const XmasApp({super.key, required this.ctrl});
  final GameController ctrl;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Xmas シャンシャン',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: _red, brightness: Brightness.dark),
        scaffoldBackgroundColor: _bg,
        useMaterial3: true,
      ),
      home: HomePage(ctrl: ctrl),
    );
  }
}

class HomePage extends StatelessWidget {
  const HomePage({super.key, required this.ctrl});
  final GameController ctrl;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('♪ Xmas シャンシャン'), backgroundColor: _bg),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: Listenable.merge([ctrl, ctrl.stick, ctrl.g2]),
          builder: (context, _) => ListView(
            padding: const EdgeInsets.all(12),
            children: [
              _G2Card(g2: ctrl.g2),
              _StickCard(stick: ctrl.stick),
              const SizedBox(height: 8),
              _PlayPanel(ctrl: ctrl),
              const SizedBox(height: 8),
              _SettingsCard(ctrl: ctrl),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- 接続
class _G2Card extends StatelessWidget {
  const _G2Card({required this.g2});
  final G2Link g2;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Icon(Icons.visibility, color: g2.pageActive ? _green : Colors.grey),
              const SizedBox(width: 8),
              const Text('Even G2', style: TextStyle(fontWeight: FontWeight.bold)),
              const Spacer(),
              if (g2.licensed && !g2.ready) FilledButton.tonal(onPressed: g2.scan, child: const Text('探す')),
              if (g2.ready && !g2.pageActive) TextButton(onPressed: g2.openPage, child: const Text('画面を開く')),
              if (g2.ready) TextButton(onPressed: g2.disconnect, child: const Text('切断')),
            ]),
            Text(g2.status, style: const TextStyle(fontSize: 12)),
            if (g2.pageActive)
              Text('表示の往復 ${g2.rttMs.toStringAsFixed(0)} ms / 更新 ${g2.sent} 回 / 見送り ${g2.skipped} 回',
                  style: const TextStyle(fontSize: 12, color: Colors.white70)),
            if (!g2.ready)
              Wrap(spacing: 8, children: [
                for (final sn in g2.candidates)
                  InputChip(
                    avatar: Icon(g2.canConnect(sn) ? Icons.link : Icons.hourglass_empty, size: 18),
                    label: Text('$sn (${_sidesLabel(g2, sn)})'),
                    onPressed: () => g2.connect(sn),
                    onDeleted: g2.remembered.containsKey(sn) ? () => g2.forget(sn) : null,
                  ),
              ]),
          ],
        ),
      ),
    );
  }
}

String _sidesLabel(G2Link g2, String sn) {
  if (g2.hasBothSides(sn)) return '左右OK';
  if (g2.remembered.containsKey(sn)) return '前につないだ眼鏡';
  final seen = g2.discovered[sn]?.keys ?? const <String>[];
  return seen.map((k) => k == 'left' ? '左だけ' : '右だけ').join();
}

class _StickCard extends StatelessWidget {
  const _StickCard({required this.stick});
  final StickLink stick;

  @override
  Widget build(BuildContext context) {
    final connected = stick.state == StickState.connected;
    final label = switch (stick.state) {
      StickState.idle => stick.error ?? '未接続',
      StickState.scanning => '探しています…',
      StickState.connecting => '接続しています…',
      StickState.connected => '${stick.deviceName ?? "StickS3"} 接続中'
          '${stick.bestRttUs != null ? " / 時計合わせ ±${(stick.bestRttUs! / 2000).toStringAsFixed(1)} ms" : ""}',
    };
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(children: [
          Row(children: [
          Icon(Icons.notifications_active, color: connected ? _gold : Colors.grey),
          const SizedBox(width: 8),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('StickS3', style: TextStyle(fontWeight: FontWeight.bold)),
              Text(label, style: const TextStyle(fontSize: 12)),
            ]),
          ),
          if (stick.state == StickState.idle)
            FilledButton.tonal(onPressed: stick.scanAndConnect, child: const Text('接続')),
          if (connected) TextButton(onPressed: stick.disconnect, child: const Text('切断')),
          ]),
          if (connected && stick.volumeLevel != null)
            Row(children: [
              Icon(stick.volumeLevel == 0 ? Icons.volume_off : Icons.volume_up, size: 20),
              Expanded(
                child: Slider(
                  value: stick.volumeLevel!.toDouble(),
                  max: (stick.volumeLevels - 1).toDouble(),
                  divisions: stick.volumeLevels - 1,
                  label: stick.volumeLevel == 0 ? 'ミュート' : '${stick.volumeLevel}',
                  onChanged: (v) => stick.setVolume(v.round()),
                ),
              ),
              SizedBox(
                width: 64,
                child: Text(stick.volumeLevel == 0 ? 'ミュート' : '音量 ${stick.volumeLevel}',
                    style: const TextStyle(fontSize: 12)),
              ),
            ]),
        ]),
      ),
    );
  }
}

// ---------------------------------------------------------------- ゲーム
class _PlayPanel extends StatelessWidget {
  const _PlayPanel({required this.ctrl});
  final GameController ctrl;

  @override
  Widget build(BuildContext context) {
    final g = ctrl.game;
    final playing = ctrl.phase == Phase.playing || ctrl.phase == Phase.starting;
    return Column(children: [
      SegmentedButton<MusicSource>(
        segments: const [
          ButtonSegment(value: MusicSource.phone, label: Text('音楽: スマホ'), icon: Icon(Icons.phone_iphone)),
          ButtonSegment(value: MusicSource.stick, label: Text('音楽: StickS3'), icon: Icon(Icons.speaker)),
        ],
        selected: {ctrl.musicSource},
        onSelectionChanged: playing ? null : (s) => ctrl.setSettings(source: s.first),
      ),
      if (ctrl.musicSource == MusicSource.stick && !ctrl.canUseStickMusic)
        const Padding(
          padding: EdgeInsets.only(top: 4),
          child: Text('StickS3 につながっていないので、スマホで鳴らします', style: TextStyle(fontSize: 12, color: Colors.orange)),
        ),
      const SizedBox(height: 8),
      SizedBox(
        width: double.infinity,
        height: 52,
        child: FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: playing ? Colors.grey.shade700 : _red),
          onPressed: playing ? ctrl.stop : ctrl.start,
          icon: Icon(playing ? Icons.stop : Icons.play_arrow),
          label: Text(playing ? 'やめる' : 'スタート', style: const TextStyle(fontSize: 18)),
        ),
      ),
      const SizedBox(height: 8),
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
        Text('${g.score}', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
        if (ctrl.phase == Phase.result)
          Text('ランク ${g.rank}${g.fullCombo ? "  FULL COMBO!" : ""}',
              style: const TextStyle(fontSize: 18, color: _gold, fontWeight: FontWeight.bold)),
        Text(g.combo > 0 ? '${g.combo} COMBO' : '', style: const TextStyle(fontSize: 18, color: _gold)),
      ]),
      const SizedBox(height: 4),
      // 下のレーンをタップしても振ったことになる (StickS3 なしで試す用)
      GestureDetector(
        onTapDown: (_) => ctrl.tapOnPhone(),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: SizedBox(
            height: 380,
            width: double.infinity,
            child: CustomPaint(painter: LanePainter(ctrl)),
          ),
        ),
      ),
      const Padding(
        padding: EdgeInsets.only(top: 4),
        child: Text('レーンをタップしても「シャン」になります', style: TextStyle(fontSize: 11, color: Colors.white54)),
      ),
    ]);
  }
}

/// スマホの画面のレーン (上から落ちてくる)
class LanePainter extends CustomPainter {
  LanePainter(this.ctrl);
  final GameController ctrl;

  static const double speed = 0.22; // px / ms

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final cx = w / 2, judgeY = h - 70;
    canvas.drawRect(Offset.zero & size, Paint()..color = _lane);

    final active = ctrl.phase == Phase.playing;
    final songMs = active ? ctrl.songMs : -1e9;
    final game = ctrl.game;

    // 判定ライン
    final flash = (nowMs() - ctrl.lastShakeMs).clamp(0, 1000).toDouble();
    if (flash < 180) {
      canvas.drawCircle(Offset(cx, judgeY), 26 + flash * 0.15,
          Paint()..color = _gold.withValues(alpha: 1 - flash / 180)..style = PaintingStyle.stroke..strokeWidth = 4);
    }
    canvas.drawLine(Offset(cx - 70, judgeY), Offset(cx + 70, judgeY), Paint()..color = _gold.withValues(alpha: 0.5));
    canvas.drawCircle(Offset(cx, judgeY), 24, Paint()..color = Colors.white..style = PaintingStyle.stroke..strokeWidth = 2);

    if (active) {
      for (var i = game.notes.length - 1; i >= 0; i--) {
        final s = game.notes[i];
        final n = s.note;
        if (s.judge != Judge.none) continue;
        final y = judgeY - (n.t - songMs) * speed;
        final ye = judgeY - (n.end - songMs) * speed;
        if (ye > h + 30 || y < -40) continue;
        switch (n.type) {
          case NoteType.hold:
            final head = i == game.activeHold ? math.min(y, judgeY) : y;
            canvas.drawRRect(
                RRect.fromLTRBR(cx - 16, math.max(ye, 0), cx + 16, head, const Radius.circular(10)), Paint()..color = _green);
            canvas.drawCircle(Offset(cx, head), 20, Paint()..color = _green);
            _text(canvas, 'シャカ', Offset(cx, head), 12, Colors.white);
          case NoteType.strong:
            canvas.drawCircle(Offset(cx, y), 24, Paint()..color = _red);
            _text(canvas, '!', Offset(cx, y), 22, Colors.white);
          case NoteType.tap:
            canvas.drawCircle(Offset(cx, y), 17, Paint()..color = _gold);
            canvas.drawCircle(Offset(cx - 5, y - 5), 5, Paint()..color = const Color(0xFFFFF3B0));
        }
      }
      // 判定の文字
      final e = game.lastEvent;
      if (game.activeHold >= 0) {
        _text(canvas, 'シャカシャカ!', Offset(cx, judgeY - 70), 24, _green);
      } else if (e != null && nowMs() - e.atMs < 500) {
        final (label, color) = switch (e.judge) {
          Judge.perfect => ('PERFECT', _gold),
          Judge.great => ('GREAT', _cyan),
          Judge.good => ('GOOD', Colors.lightGreenAccent),
          _ => ('MISS', Colors.grey),
        };
        _text(canvas, label, Offset(cx, judgeY - 70), 26, color);
        if (e.strong) _text(canvas, 'STRONG!', Offset(cx, judgeY - 100), 16, _red);
      }
      // カウントダウン
      final tick = songMs / ctrl.chart.tickMs;
      if (tick >= 6 && tick < 15) {
        _text(canvas, tick < 8 ? '3' : tick < 10 ? '2' : tick < 12 ? '1' : 'GO!', Offset(cx, h * 0.3), 56, Colors.white);
      }
      // 進み具合
      canvas.drawRect(Rect.fromLTWH(0, h - 4, w * (songMs / ctrl.chart.lengthMs).clamp(0, 1), 4), Paint()..color = _red);
    } else {
      _text(canvas, ctrl.phase == Phase.result ? 'Merry Christmas!' : 'スタートを押してね', Offset(cx, h * 0.4), 22, Colors.white70);
    }
  }

  void _text(Canvas canvas, String s, Offset c, double size, Color color) {
    final tp = TextPainter(
      text: TextSpan(text: s, style: TextStyle(fontSize: size, color: color, fontWeight: FontWeight.bold)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, c - Offset(tp.width / 2, tp.height / 2));
  }

  @override
  bool shouldRepaint(covariant LanePainter oldDelegate) => true;
}

// ---------------------------------------------------------------- 設定
class _SettingsCard extends StatelessWidget {
  const _SettingsCard({required this.ctrl});
  final GameController ctrl;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ExpansionTile(
        title: const Text('タイミング調整'),
        subtitle: Text('眼鏡の先回り ${ctrl.glassesLeadMs.toStringAsFixed(0)} ms', style: const TextStyle(fontSize: 12)),
        children: [
          _slider('振りの判定 (遅れて判定されるなら＋)', ctrl.inputOffsetMs, -150, 150, (v) => ctrl.setSettings(input: v)),
          _slider('音のずれ (Bluetooth イヤホンなら＋150〜250)', ctrl.audioLatencyMs, 0, 400, (v) => ctrl.setSettings(audio: v)),
          _slider('眼鏡の表示 (ノーツが遅れて見えるなら＋)', ctrl.displayOffsetMs, -200, 400, (v) => ctrl.setSettings(display: v)),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  Widget _slider(String label, int value, int min, int max, ValueChanged<int> onChanged) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('$label: $value ms', style: const TextStyle(fontSize: 12)),
        Slider(
          value: value.toDouble().clamp(min.toDouble(), max.toDouble()),
          min: min.toDouble(),
          max: max.toDouble(),
          divisions: (max - min) ~/ 10,
          onChanged: (v) => onChanged(v.round()),
        ),
      ]),
    );
  }
}
