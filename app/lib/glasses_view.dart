import 'chart.dart';
import 'game.dart';

/// G2 に出す文字の画面を作る。
///
/// G2 の画像更新は 1 枚 0.5〜2 秒かかるので、ノーツは文字で描く。
/// レーンは「8分音符 1 つ = 1 マス」で、左の【 】に入ったときが振るタイミング。
/// 1 ステップ (208ms) ごとに 1 マスずつ左へ動く。
///
/// マスには全角文字だけを使う (全角どうしなら幅がそろうので、マスがずれない)。
class GlassesView {
  GlassesView(this.chart) {
    for (var idx = 0; idx < chart.notes.length; idx++) {
      final n = chart.notes[idx];
      final start = (n.t / chart.tickMs).round();
      if (n.type == NoteType.hold) {
        final end = (n.end / chart.tickMs).round();
        _holdStart[start] = end;
        for (var t = start + 1; t < end; t++) {
          _holdBody.add(t);
        }
      } else {
        _taps[start] = idx;
      }
    }
  }

  final Chart chart;
  final Map<int, int> _taps = {}; // tick → ノーツの番号 (Game.notes と同じ並び)
  final Map<int, int> _holdStart = {};
  final Set<int> _holdBody = {};

  static const int cells = 12; // 【】の右に見えるマスの数 (約 2.5 秒先まで)

  static const String _empty = '・';
  static const String _tap = '●';
  static const String _strong = '◎';
  static const String _hold = '＝';
  static const String _blank = '　';

  /// step (曲頭からの 8分音符の番号) のときの画面
  String frame({required int step, required Game game, required double nowMs, String? banner}) {
    final b = StringBuffer();

    // 1行目: 歌詞
    b.writeln(_lyrics(step));
    b.writeln();

    // 3行目: レーン
    b.write('【${_cell(step, game, inBox: true)}】');
    for (var i = 1; i <= cells; i++) {
      b.write(_cell(step + i, game, inBox: false));
    }
    b.writeln();
    b.writeln();

    // 5行目: 判定・コンボ・スコア (カウントダウンやお知らせがあればそちら)
    b.writeln(banner ?? _status(step, game, nowMs));
    return b.toString();
  }

  String _cell(int tick, Game game, {required bool inBox}) {
    final idx = _taps[tick];
    if (idx != null) {
      final st = game.notes[idx];
      if (st.judge == Judge.none) return st.note.type == NoteType.strong ? _strong : _tap;
      if (st.judge == Judge.miss) return inBox ? _blank : _empty;
      return inBox ? '★' : _empty; // 取ったノーツは星になって消える
    }
    if (_holdStart.containsKey(tick)) return _tap;
    if (_holdBody.contains(tick)) return _hold;
    return inBox ? _blank : _empty;
  }

  String _status(int step, Game game, double nowMs) {
    // カウントダウン (イントロ 2 小節目)
    if (step >= 6 && step < 15) {
      return step < 8 ? '　　３' : step < 10 ? '　　２' : step < 12 ? '　　１' : '　　ＧＯ！';
    }
    if (game.activeHold >= 0) return 'シャカシャカ！！　${game.combo} COMBO';
    final e = game.lastEvent;
    var judge = '';
    if (e != null && nowMs - e.atMs < 700) {
      judge = switch (e.judge) {
        Judge.perfect => e.strong ? 'PERFECT!! STRONG' : 'PERFECT!',
        Judge.great => 'GREAT',
        Judge.good => 'GOOD',
        Judge.miss => 'MISS',
        Judge.none => '',
      };
    }
    final combo = game.combo >= 2 ? '${game.combo} COMBO' : '';
    return '$judge   $combo   ${game.score}'.trim();
  }

  // 歌詞: いまの行を出し、いま歌っている音節を ［ ］ で囲む
  String _lyrics(int step) {
    final syl = chart.syllables;
    var cur = -1;
    for (var i = 0; i < syl.length; i++) {
      if (syl[i].tick <= step) {
        cur = i;
      } else {
        break;
      }
    }
    if (cur < 0) return '♪ We Wish You a Merry Christmas';
    var start = cur;
    while (start > 0 && !syl[start - 1].lineEnd) {
      start--;
    }
    final b = StringBuffer('♪ ');
    for (var i = start; i < syl.length; i++) {
      final s = syl[i];
      b.write(i == cur ? '［${s.text}］' : s.text);
      if (s.wordEnd) b.write(' ');
      if (s.lineEnd) break;
    }
    return b.toString().trimRight();
  }

  /// ゲームの前後に出す画面
  String message(String title, String body) => '$title\n\n$body';
}
