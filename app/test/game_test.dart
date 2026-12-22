import 'package:flutter_test/flutter_test.dart';
import 'package:xmas_shanshan/chart.dart';
import 'package:xmas_shanshan/game.dart';
import 'package:xmas_shanshan/glasses_view.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Chart chart;

  setUpAll(() async {
    chart = await Chart.load();
  });

  test('譜面は StickS3 と同じ 140 ノーツで、強振りとシャカシャカが入っている', () {
    expect(chart.notes.length, 140);
    expect(chart.notes.where((n) => n.type == NoteType.strong), isNotEmpty);
    expect(chart.notes.where((n) => n.type == NoteType.hold), isNotEmpty);
    expect(chart.syllables.first.text, 'We');
  });

  test('ぴったり振り続けるとフルコンボで S ランク', () {
    final g = Game(chart);
    double t = 0;
    var ni = 0;
    while (t < chart.lengthMs + 600) {
      g.update(t, t);
      while (ni < chart.notes.length && chart.notes[ni].t <= t) {
        final n = chart.notes[ni];
        if (n.type == NoteType.hold) {
          // シャカシャカは 8分音符ごとに振る
          for (var s = n.t; s < n.end - Game.holdEndMargin; s += chart.tickMs) {
            g.onShake(s, false, s);
          }
        } else {
          g.onShake(n.t, n.type == NoteType.strong, n.t);
        }
        ni++;
      }
      t += 10;
    }
    expect(g.fullCombo, isTrue);
    expect(g.rank, 'S');
    expect(g.counts[Judge.miss.index], 0);
  });

  test('振らなければ全部 MISS', () {
    final g = Game(chart);
    for (double t = 0; t < chart.lengthMs + 600; t += 10) {
      g.update(t, t);
    }
    expect(g.counts[Judge.miss.index], chart.notes.length);
    expect(g.rank, 'D');
  });

  test('判定の幅: 40ms ずれは PERFECT、100ms ずれは GOOD', () {
    final g = Game(chart);
    final first = chart.notes.first.t;
    g.update(first - 200, 0);
    g.onShake(first + 40, false, 0);
    expect(g.lastEvent!.judge, Judge.perfect);
    final second = chart.notes[1].t;
    g.update(second - 200, 0);
    g.onShake(second - 100, false, 0);
    expect(g.lastEvent!.judge, Judge.good);
  });

  test('眼鏡の画面: 最初のノーツの時刻に【】の中にノーツが入る', () {
    final g = Game(chart);
    final view = GlassesView(chart);
    final step = (chart.notes.first.t / chart.tickMs).round();
    final f = view.frame(step: step, game: g, nowMs: 0);
    expect(f, contains('【●】'));
    final before = view.frame(step: step - 3, game: g, nowMs: 0);
    expect(before, contains('【　】・・●'));
  });

  test('やさしい: ノーツは 90 個、連打なし、判定が広く、強振りは弱く振っても PERFECT', () async {
    final easy = await Chart.load(Difficulty.easy);
    expect(easy.notes.length, 90);
    expect(easy.syllables.length, chart.syllables.length);
    final taps = easy.notes.where((n) => n.type != NoteType.hold).toList();
    for (var i = 1; i < taps.length; i++) {
      expect(taps[i].t - taps[i - 1].t, greaterThanOrEqualTo(easy.tickMs * 2 - 1));
    }
    expect(easy.winGood, greaterThan(chart.winGood));
    expect(easy.strongCap, isFalse);

    final g = Game(easy);
    final strong = easy.notes.lastWhere((n) => n.type == NoteType.strong);
    g.update(strong.t - 300, 0);
    g.onShake(strong.t + 60, false, 0); // 60ms ずれ・弱く振った
    expect(g.lastEvent!.judge, Judge.perfect);
  });
}
