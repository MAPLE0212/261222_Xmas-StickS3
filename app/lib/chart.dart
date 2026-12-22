import 'dart:convert';

import 'package:flutter/services.dart';

/// tools/export_assets.sh が StickS3 と同じコードから書き出した譜面 (assets/chart.json)。

enum NoteType { tap, strong, hold }

/// 難易度。譜面は assets/chart.json (ふつう) と assets/chart_easy.json (やさしい)
enum Difficulty {
  normal('ふつう', 'assets/chart.json'),
  easy('やさしい', 'assets/chart_easy.json');

  const Difficulty(this.label, this.asset);
  final String label;
  final String asset;
}

class ChartNote {
  ChartNote(this.t, this.end, this.type, this.holdNeed);
  final double t; // 曲頭からの ms
  final double end; // HOLD の終わり
  final NoteType type;
  final int holdNeed;
}

class Syllable {
  Syllable(this.tick, this.text, this.wordEnd, this.lineEnd);
  final int tick;
  final String text;
  final bool wordEnd;
  final bool lineEnd;
}

class Chart {
  Chart({
    required this.tickMs,
    required this.ticksPerBar,
    required this.totalTicks,
    required this.winPerfect,
    required this.winGreat,
    required this.winGood,
    required this.strongCap,
    required this.notes,
    required this.syllables,
  });

  final double tickMs;
  final int ticksPerBar;
  final int totalTicks;
  final double winPerfect;
  final double winGreat;
  final double winGood;
  final bool strongCap; // 強振りノーツを弱く振ったら GOOD どまり
  final List<ChartNote> notes;
  final List<Syllable> syllables;

  double get lengthMs => totalTicks * tickMs;

  static Future<Chart> load([Difficulty d = Difficulty.normal]) async {
    final j = jsonDecode(await rootBundle.loadString(d.asset)) as Map<String, dynamic>;
    final w = j['windows'] as Map<String, dynamic>;
    return Chart(
      tickMs: (j['tickMs'] as num).toDouble(),
      ticksPerBar: j['ticksPerBar'] as int,
      totalTicks: j['totalTicks'] as int,
      winPerfect: (w['perfect'] as num).toDouble(),
      winGreat: (w['great'] as num).toDouble(),
      winGood: (w['good'] as num).toDouble(),
      strongCap: j['strongCap'] as bool? ?? true,
      notes: [
        for (final n in j['notes'] as List)
          ChartNote(
            (n['t'] as num).toDouble(),
            (n['end'] as num).toDouble(),
            NoteType.values.byName(n['type'] as String),
            n['holdNeed'] as int,
          ),
      ],
      syllables: [
        for (final s in j['syllables'] as List)
          Syllable(s['tick'] as int, s['text'] as String, s['wordEnd'] as bool, s['lineEnd'] as bool),
      ],
    );
  }
}
