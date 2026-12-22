import 'package:flutter/material.dart';

import '../controller.dart';
import '../g2_link.dart';
import '../stick_link.dart';
import 'theme.dart';

/// 下から出す「接続」パネル (Even G2 と StickS3)
void showConnectSheet(BuildContext context, GameController ctrl) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => ListenableBuilder(
      listenable: Listenable.merge([ctrl.g2, ctrl.stick]),
      builder: (context, _) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const _Handle(),
              Text('つなぐ', style: glowText(22, Colors.white, blur: 6)),
              const SizedBox(height: 12),
              G2Panel(g2: ctrl.g2),
              const SizedBox(height: 12),
              StickPanel(stick: ctrl.stick),
            ],
          ),
        ),
      ),
    ),
  );
}

/// 下から出す「設定」パネル (タイミングと StickS3 の音量)
void showSettingsSheet(BuildContext context, GameController ctrl) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => ListenableBuilder(
      listenable: Listenable.merge([ctrl, ctrl.stick]),
      builder: (context, _) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const _Handle(),
              Text('せってい', style: glowText(22, Colors.white, blur: 6)),
              const SizedBox(height: 8),
              if (ctrl.stick.state == StickState.connected && ctrl.stick.volumeLevel != null) ...[
                const _Label('StickS3 の音量'),
                StickVolume(stick: ctrl.stick),
                const SizedBox(height: 8),
              ],
              const _Label('タイミング調整'),
              _slider('振りの判定 (遅れて判定されるなら＋)', ctrl.inputOffsetMs, -150, 150, (v) => ctrl.setSettings(input: v)),
              _slider(
                '音のずれ (Bluetooth イヤホンなら＋150〜250)',
                ctrl.audioLatencyMs,
                0,
                400,
                (v) => ctrl.setSettings(audio: v),
              ),
              _slider('眼鏡の表示 (ノーツが遅れて見えるなら＋)', ctrl.displayOffsetMs, -200, 400, (v) => ctrl.setSettings(display: v)),
              Text(
                '眼鏡の先回り いま ${ctrl.glassesLeadMs.toStringAsFixed(0)} ms (往復時間から自動 + 上の調整)',
                style: const TextStyle(fontSize: 12, color: Xc.white70),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

Widget _slider(String label, int value, int min, int max, ValueChanged<int> onChanged) {
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('$label: $value ms', style: const TextStyle(fontSize: 12, color: Xc.white70)),
      Slider(
        value: value.toDouble().clamp(min.toDouble(), max.toDouble()),
        min: min.toDouble(),
        max: max.toDouble(),
        divisions: (max - min) ~/ 10,
        onChanged: (v) => onChanged(v.round()),
      ),
    ],
  );
}

class _Handle extends StatelessWidget {
  const _Handle();
  @override
  Widget build(BuildContext context) => Center(
    child: Container(
      width: 40,
      height: 4,
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(2)),
    ),
  );
}

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 4, bottom: 4),
    child: Text(
      text,
      style: const TextStyle(color: Xc.gold, fontWeight: FontWeight.bold, letterSpacing: 1),
    ),
  );
}

// ---------------------------------------------------------------- Even G2
class G2Panel extends StatelessWidget {
  const G2Panel({super.key, required this.g2});
  final G2Link g2;

  @override
  Widget build(BuildContext context) {
    final color = g2.pageActive ? Xc.green : (g2.ready ? Xc.gold : Colors.white38);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: glassBox(edge: color.withValues(alpha: 0.6)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.visibility, color: color),
              const SizedBox(width: 8),
              const Text('Even G2', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              const Spacer(),
              if (g2.licensed && !g2.ready) FilledButton.tonal(onPressed: g2.scan, child: const Text('探す')),
              if (g2.ready && !g2.pageActive) TextButton(onPressed: g2.openPage, child: const Text('画面を開く')),
              if (g2.ready) TextButton(onPressed: g2.disconnect, child: const Text('切断')),
            ],
          ),
          const SizedBox(height: 4),
          Text(g2.status, style: const TextStyle(fontSize: 12, color: Xc.white70)),
          if (g2.pageActive)
            Text(
              '表示の往復 ${g2.rttMs.toStringAsFixed(0)} ms / 更新 ${g2.sent} 回 / 見送り ${g2.skipped} 回',
              style: const TextStyle(fontSize: 11, color: Colors.white54),
            ),
          if (!g2.ready && g2.candidates.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final sn in g2.candidates)
                  InputChip(
                    avatar: Icon(g2.canConnect(sn) ? Icons.link : Icons.hourglass_empty, size: 18),
                    label: Text('$sn (${_sidesLabel(g2, sn)})'),
                    onPressed: () => g2.connect(sn),
                    onDeleted: g2.remembered.containsKey(sn) ? () => g2.forget(sn) : null,
                  ),
              ],
            ),
          ],
        ],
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

// ---------------------------------------------------------------- StickS3
class StickPanel extends StatelessWidget {
  const StickPanel({super.key, required this.stick});
  final StickLink stick;

  @override
  Widget build(BuildContext context) {
    final connected = stick.state == StickState.connected;
    final label = switch (stick.state) {
      StickState.idle => stick.error ?? '未接続',
      StickState.scanning => '探しています…',
      StickState.connecting => '接続しています…',
      StickState.connected =>
        '${stick.deviceName ?? "StickS3"} 接続中'
            '${stick.bestRttUs != null ? " / 時計合わせ ±${(stick.bestRttUs! / 2000).toStringAsFixed(1)} ms" : ""}',
    };
    final color = connected ? Xc.gold : Colors.white38;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: glassBox(edge: color.withValues(alpha: 0.6)),
      child: Column(
        children: [
          Row(
            children: [
              Icon(Icons.notifications_active, color: color),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('StickS3', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                    Text(label, style: const TextStyle(fontSize: 12, color: Xc.white70)),
                  ],
                ),
              ),
              if (stick.state == StickState.idle)
                FilledButton.tonal(onPressed: stick.scanAndConnect, child: const Text('接続')),
              if (connected) TextButton(onPressed: stick.disconnect, child: const Text('切断')),
            ],
          ),
          if (connected && stick.volumeLevel != null) StickVolume(stick: stick),
        ],
      ),
    );
  }
}

class StickVolume extends StatelessWidget {
  const StickVolume({super.key, required this.stick});
  final StickLink stick;

  @override
  Widget build(BuildContext context) {
    final lv = stick.volumeLevel ?? 0;
    return Row(
      children: [
        Icon(lv == 0 ? Icons.volume_off : Icons.volume_up, size: 20, color: Xc.white70),
        Expanded(
          child: Slider(
            value: lv.toDouble(),
            max: (stick.volumeLevels - 1).toDouble(),
            divisions: stick.volumeLevels - 1,
            label: lv == 0 ? 'ミュート' : '$lv',
            onChanged: (v) => stick.setVolume(v.round()),
          ),
        ),
        SizedBox(
          width: 64,
          child: Text(lv == 0 ? 'ミュート' : '音量 $lv', style: const TextStyle(fontSize: 12, color: Xc.white70)),
        ),
      ],
    );
  }
}
