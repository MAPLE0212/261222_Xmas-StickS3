import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'chart.dart';
import 'clock.dart';
import 'g2_link.dart';
import 'game.dart';
import 'glasses_view.dart';
import 'song_player.dart';
import 'stick_link.dart';

enum MusicSource { phone, stick }

enum Phase { idle, starting, playing, result }

/// ゲーム全体の進行役。
///
/// 時計の基準はスマホ。「曲の0秒が聞こえるスマホ時刻」(songZeroUs) を決めて、
///   - スマホで鳴らすとき: プレーヤーの再生位置から求める
///   - StickS3 で鳴らすとき: 少し先の時刻に決めて StickS3 に予約する
/// StickS3 にもその時刻を送るので、StickS3 の画面と判定もスマホとそろう。
class GameController extends ChangeNotifier {
  GameController(this.charts, this.stick, this.g2)
      : game = Game(charts[Difficulty.normal]!),
        view = GlassesView(charts[Difficulty.normal]!) {
    _subs.add(stick.shakes.listen(_onStickShake));
    _subs.add(stick.onsets.listen((us) => _flash(us)));
    _subs.add(g2.input.listen(_onGlassesInput));
    g2.addListener(_onG2Changed);
  }

  final Map<Difficulty, Chart> charts;
  final StickLink stick;
  final G2Link g2;
  Game game;
  GlassesView view;
  Difficulty difficulty = Difficulty.normal;
  Chart get chart => charts[difficulty]!;

  /// 難易度ごとのハイスコア
  final Map<Difficulty, int> best = {};
  bool newBest = false;
  final SongPlayer player = SongPlayer();
  final List<StreamSubscription> _subs = [];

  Phase phase = Phase.idle;
  MusicSource musicSource = MusicSource.phone;

  // 設定 (ms)
  int inputOffsetMs = 0; // 振りの判定のずれ
  int audioLatencyMs = 0; // スマホのスピーカー/イヤホンの遅れ
  int displayOffsetMs = 0; // 眼鏡の表示を何 ms 早めるか (自動の先回りに足す)

  int _songZeroUs = 0;
  Timer? _ticker;
  bool _glassesLoop = false;
  double lastShakeMs = -1e9; // 画面を光らせる用 (nowMs)
  bool _pageWasActive = false;

  double get songMs => (nowUs() - _songZeroUs) / 1000.0;
  double songMsAt(int phoneUs) => (phoneUs - _songZeroUs) / 1000.0;

  /// 眼鏡に送るときの先回り (ms)
  double get glassesLeadMs => g2.rttMs * 0.6 + displayOffsetMs;

  Future<void> loadSettings() async {
    final p = await SharedPreferences.getInstance();
    inputOffsetMs = p.getInt('inputOffsetMs') ?? 0;
    audioLatencyMs = p.getInt('audioLatencyMs') ?? 0;
    displayOffsetMs = p.getInt('displayOffsetMs') ?? 0;
    musicSource = MusicSource.values[p.getInt('musicSource') ?? 0];
    for (final d in Difficulty.values) {
      best[d] = p.getInt('best.${d.name}') ?? 0;
    }
    _useDifficulty(Difficulty.values[(p.getInt('difficulty') ?? 0).clamp(0, Difficulty.values.length - 1)]);
    await player.load();
    notifyListeners();
  }

  Future<void> saveSettings() async {
    final p = await SharedPreferences.getInstance();
    await p.setInt('inputOffsetMs', inputOffsetMs);
    await p.setInt('audioLatencyMs', audioLatencyMs);
    await p.setInt('displayOffsetMs', displayOffsetMs);
    await p.setInt('musicSource', musicSource.index);
    await p.setInt('difficulty', difficulty.index);
  }

  void setSettings({int? input, int? audio, int? display, MusicSource? source}) {
    inputOffsetMs = input ?? inputOffsetMs;
    audioLatencyMs = audio ?? audioLatencyMs;
    displayOffsetMs = display ?? displayOffsetMs;
    musicSource = source ?? musicSource;
    notifyListeners();
    unawaited(saveSettings());
  }

  /// 難易度を変える (遊んでいないときだけ)
  void setDifficulty(Difficulty d) {
    if (phase == Phase.starting || phase == Phase.playing || d == difficulty) return;
    _useDifficulty(d);
    if (phase == Phase.result) phase = Phase.idle;
    notifyListeners();
    unawaited(saveSettings());
    unawaited(_showIdle());
  }

  /// 結果画面を閉じてタイトルへ
  void dismissResult() {
    if (phase != Phase.result) return;
    phase = Phase.idle;
    notifyListeners();
    unawaited(_showIdle());
  }

  void _useDifficulty(Difficulty d) {
    difficulty = d;
    game = Game(chart);
    view = GlassesView(chart);
  }

  bool get canUseStickMusic => stick.state == StickState.connected && stick.synced;

  // ---------------------------------------------------------------- 進行
  Future<void> start() async {
    if (phase == Phase.starting || phase == Phase.playing) return;
    phase = Phase.starting;
    newBest = false;
    notifyListeners();
    game.reset();

    final useStickMusic = musicSource == MusicSource.stick && canUseStickMusic;
    if (useStickMusic) {
      _songZeroUs = nowUs() + 1500 * 1000; // 1.5 秒後に StickS3 が鳴らし始める
    } else {
      await player.start();
      _songZeroUs = player.songZeroUs(audioLatencyMs)!;
    }
    if (stick.state == StickState.connected && stick.synced) {
      await stick.sendStart(
        songZeroPhoneUs: _songZeroUs,
        inputOffsetMs: inputOffsetMs,
        stickMusic: useStickMusic,
        easy: difficulty == Difficulty.easy,
      );
    }
    phase = Phase.playing;
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(milliseconds: 16), (_) => _tick());
    unawaited(_runGlasses());
    notifyListeners();
  }

  Future<void> stop() async {
    _ticker?.cancel();
    _glassesLoop = false;
    await player.stop();
    if (stick.state == StickState.connected) await stick.sendStop();
    phase = Phase.idle;
    notifyListeners();
    await _showIdle();
  }

  /// `--dart-define=DEMO=true` でビルドすると自動で振る (README のスクショ・展示用)
  static const bool demo = bool.fromEnvironment('DEMO');
  double _demoLastHoldMs = 0;

  void _demoPlay(double now) {
    for (final s in game.notes) {
      final n = s.note;
      if (n.t > now) break;
      if (s.judge != Judge.none) continue;
      if (n.type == NoteType.hold) {
        if (now <= n.end - 80 && now - _demoLastHoldMs > 110) {
          _demoLastHoldMs = now;
          game.onShake(now, false, nowMs());
          _flash(nowUs());
        }
      } else if (now - n.t < 40) {
        game.onShake(n.t + 8, n.type == NoteType.strong, nowMs());
        _flash(nowUs());
      }
    }
  }

  void _tick() {
    final now = songMs;
    if (demo) _demoPlay(now - inputOffsetMs);
    game.update(now - inputOffsetMs, nowMs());
    if (now > chart.lengthMs + 600) {
      unawaited(_finish());
    }
    notifyListeners();
  }

  Future<void> _finish() async {
    _ticker?.cancel();
    _glassesLoop = false;
    await player.stop();
    if (game.score > (best[difficulty] ?? 0)) {
      best[difficulty] = game.score;
      newBest = true;
      final p = await SharedPreferences.getInstance();
      await p.setInt('best.${difficulty.name}', game.score);
    }
    phase = Phase.result;
    notifyListeners();
    await _showResult();
  }

  // ---------------------------------------------------------------- 入力
  void _onStickShake(ShakeEvent e) {
    if (phase != Phase.playing) return;
    game.onShake(songMsAt(e.phoneUs) - inputOffsetMs, e.strong, nowMs());
    notifyListeners();
  }

  /// スマホの画面をタップしたとき (StickS3 なしで試す用)
  void tapOnPhone() {
    final us = nowUs();
    _flash(us);
    if (phase == Phase.playing) game.onShake(songMsAt(us) - inputOffsetMs, false, nowMs());
    notifyListeners();
  }

  void _flash(int phoneUs) {
    lastShakeMs = phoneUs / 1000.0;
    notifyListeners();
  }

  void _onGlassesInput(String ev) {
    if (ev != 'click') return;
    if (phase == Phase.playing) {
      unawaited(stop());
    } else {
      unawaited(start());
    }
  }

  void _onG2Changed() {
    if (g2.pageActive && !_pageWasActive && phase != Phase.playing) unawaited(_showIdle());
    _pageWasActive = g2.pageActive;
  }

  // ---------------------------------------------------------------- 眼鏡の表示
  //
  // 8分音符 1 つ (208ms) ごとに 1 回書き換える。
  // ステップ k の絵は「k の時刻 − 先回り」に送る。先回り = 往復時間の 6 割 + 手動の調整。
  // 前の更新が終わらないうちに次の時刻が来たら、そのステップは飛ばして次へ進む。
  Future<void> _runGlasses() async {
    if (_glassesLoop) return;
    _glassesLoop = true;
    var lastStep = -1000;
    while (_glassesLoop && phase == Phase.playing) {
      if (!g2.pageActive) {
        await Future.delayed(const Duration(milliseconds: 200));
        continue;
      }
      final lead = glassesLeadMs;
      var k = ((songMs + lead) / chart.tickMs).ceil();
      if (k <= lastStep) k = lastStep + 1;
      final sendAt = k * chart.tickMs - lead;
      final wait = sendAt - songMs;
      if (wait > 0) await Future.delayed(Duration(microseconds: (wait * 1000).round()));
      if (!_glassesLoop) break;
      await g2.show(view.frame(step: k, game: game, nowMs: nowMs() + lead));
      lastStep = k;
    }
  }

  Future<void> _showIdle() async {
    if (!g2.pageActive) return;
    final stickText = stick.state == StickState.connected ? 'StickS3 接続中' : 'StickS3 未接続 (スマホをタップでも遊べる)';
    await _showWhenFree(view.message(
      '♪ Xmas シャンシャン',
      '振ってシャンシャン！  むずかしさ: ${difficulty.label}\n$stickText\n\nリングをタップでスタート',
    ));
  }

  Future<void> _showResult() async {
    final fc = game.fullCombo ? '  FULL COMBO!' : '';
    await _showWhenFree(view.message(
      '★ RESULT  ランク ${game.rank}$fc',
      'SCORE ${game.score}   MAX COMBO ${game.maxCombo}\n'
          'PERFECT ${game.counts[Judge.perfect.index]}  GREAT ${game.counts[Judge.great.index]}  '
          'GOOD ${game.counts[Judge.good.index]}  MISS ${game.counts[Judge.miss.index]}\n\n'
          'Merry Christmas!   リングをタップでもう一度',
    ));
  }

  Future<void> _showWhenFree(String text) async {
    for (var i = 0; i < 20; i++) {
      if (await g2.show(text)) return;
      await Future.delayed(const Duration(milliseconds: 100));
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    g2.removeListener(_onG2Changed);
    player.dispose();
    super.dispose();
  }
}
