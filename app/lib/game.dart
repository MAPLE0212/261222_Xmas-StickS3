import 'chart.dart';

/// 判定とスコア。StickS3 の src/game.cpp と同じ規則にしてある
/// (同じ振りのタイムスタンプを入れれば、StickS3 とスマホで同じ結果になる)。

enum Judge { none, perfect, great, good, miss }

class NoteState {
  NoteState(this.note);
  final ChartNote note;
  Judge judge = Judge.none;
  int holdHits = 0;
}

class GameEvent {
  GameEvent(this.judge, this.strong, this.hold, this.atMs);
  final Judge judge;
  final bool strong; // 強振りノーツを強振りで取った
  final bool hold;
  final double atMs; // nowMs()
}

class Game {
  Game(this.chart) : notes = [for (final n in chart.notes) NoteState(n)];

  static const double holdStartEarly = 90;
  static const double holdEndMargin = 60;

  final Chart chart;
  final List<NoteState> notes;

  int score = 0, combo = 0, maxCombo = 0, judged = 0;
  final List<int> counts = List.filled(Judge.values.length, 0);
  int _next = 0;
  int activeHold = -1;
  GameEvent? lastEvent;
  int eventSeq = 0;
  int holdShakeSeq = 0;

  void reset() {
    for (final n in notes) {
      n.judge = Judge.none;
      n.holdHits = 0;
    }
    score = combo = maxCombo = judged = 0;
    counts.fillRange(0, counts.length, 0);
    _next = 0;
    activeHold = -1;
    lastEvent = null;
    eventSeq = 0;
    holdShakeSeq = 0;
  }

  void _apply(NoteState n, Judge j, bool strong, bool hold, double nowMs) {
    n.judge = j;
    judged++;
    counts[j.index]++;
    if (j == Judge.miss) {
      combo = 0;
    } else {
      combo++;
      if (combo > maxCombo) maxCombo = combo;
      var base = j == Judge.perfect ? 300 : (j == Judge.great ? 200 : 100);
      if (strong && j == Judge.perfect) base += 100;
      score += base + (combo < 50 ? combo : 50) * 2;
    }
    lastEvent = GameEvent(j, strong, hold, nowMs);
    eventSeq++;
  }

  void update(double songMs, double nowMs) {
    activeHold = -1;
    for (var i = _next; i < notes.length; i++) {
      final s = notes[i];
      final n = s.note;
      if (n.t - chart.winGood - holdStartEarly > songMs) break;
      if (s.judge != Judge.none) continue;
      if (n.type == NoteType.hold) {
        if (songMs >= n.end) {
          final r = s.holdHits / (n.holdNeed == 0 ? 1 : n.holdNeed);
          final j = r >= 1.0
              ? Judge.perfect
              : r >= 0.66
                  ? Judge.great
                  : r >= 0.34
                      ? Judge.good
                      : Judge.miss;
          _apply(s, j, false, true, nowMs);
        } else if (songMs >= n.t - holdStartEarly) {
          activeHold = i;
        }
      } else if (songMs > n.t + chart.winGood) {
        _apply(s, Judge.miss, false, false, nowMs);
      }
    }
    while (_next < notes.length && notes[_next].judge != Judge.none) {
      _next++;
    }
  }

  /// 振った。戻り値 true ならノーツを取った
  bool onShake(double songMs, bool strong, double nowMs) {
    var best = -1;
    var bestDt = chart.winGood + 1;
    for (var i = _next; i < notes.length; i++) {
      final s = notes[i];
      if (s.note.t - chart.winGood > songMs) break;
      if (s.judge != Judge.none || s.note.type == NoteType.hold) continue;
      final dt = (songMs - s.note.t).abs();
      if (dt <= chart.winGood && dt < bestDt) {
        best = i;
        bestDt = dt;
      }
    }
    if (best >= 0) {
      final s = notes[best];
      var j = bestDt <= chart.winPerfect
          ? Judge.perfect
          : bestDt <= chart.winGreat
              ? Judge.great
              : Judge.good;
      var strongHit = false;
      if (s.note.type == NoteType.strong) {
        if (strong) {
          strongHit = true;
        } else if (chart.strongCap) {
          j = Judge.good;
        }
      }
      _apply(s, j, strongHit, false, nowMs);
      return true;
    }
    if (activeHold >= 0) {
      final h = notes[activeHold];
      if (songMs >= h.note.t - holdStartEarly && songMs <= h.note.end - holdEndMargin) {
        if (h.holdHits < 255) h.holdHits++;
        if (h.holdHits <= h.note.holdNeed + h.note.holdNeed ~/ 2) score += 20;
        holdShakeSeq++;
        return true;
      }
    }
    return false;
  }

  double get accuracy {
    if (notes.isEmpty) return 0;
    final s = counts[Judge.perfect.index] * 1.0 + counts[Judge.great.index] * 0.7 + counts[Judge.good.index] * 0.4;
    return s / notes.length;
  }

  String get rank {
    final a = accuracy;
    if (a >= 0.95) return 'S';
    if (a >= 0.85) return 'A';
    if (a >= 0.70) return 'B';
    if (a >= 0.50) return 'C';
    return 'D';
  }

  bool get fullCombo => counts[Judge.miss.index] == 0 && judged == notes.length;
}
