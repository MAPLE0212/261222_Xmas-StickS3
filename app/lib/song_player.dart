import 'dart:async';

import 'package:just_audio/just_audio.dart';

import 'clock.dart';

/// スマホで伴奏 (assets/song.wav) を鳴らし、「曲の0秒がいつ鳴ったか」をスマホの時計で求める。
///
/// プレーヤーの再生位置を何度か読んで (今の時刻 − 再生位置) の中央値を基準にする。
/// スピーカーから実際に音が出るまでの遅れ (Bluetooth イヤホンだと 150〜250ms) は
/// 設定の「音のずれ」で足す。
class SongPlayer {
  final AudioPlayer _player = AudioPlayer();
  bool _loaded = false;
  int? _anchorUs; // 再生位置 0 のスマホ時刻
  Timer? _reanchor;

  Future<void> load() async {
    if (_loaded) return;
    await _player.setAsset('assets/song.wav');
    _loaded = true;
  }

  bool get playing => _player.playing;

  /// 再生を始め、基準時刻が決まったら返す
  Future<int> start() async {
    await load();
    await _player.pause();
    await _player.seek(Duration.zero);
    _anchorUs = null;
    unawaited(_player.play());

    final samples = <int>[];
    final deadline = nowUs() + 3000000;
    while (samples.length < 9 && nowUs() < deadline) {
      await Future.delayed(const Duration(milliseconds: 15));
      final pos = _player.position.inMicroseconds;
      if (_player.playing && pos > 60000) samples.add(nowUs() - pos);
    }
    if (samples.isEmpty) {
      _anchorUs = nowUs();
    } else {
      samples.sort();
      _anchorUs = samples[samples.length ~/ 2];
    }
    // 再生中もときどき読み直して、少しずつ合わせる
    _reanchor?.cancel();
    _reanchor = Timer.periodic(const Duration(seconds: 2), (_) {
      if (!_player.playing || _anchorUs == null) return;
      final cand = nowUs() - _player.position.inMicroseconds;
      final diff = cand - _anchorUs!;
      if (diff.abs() < 40000) _anchorUs = _anchorUs! + diff ~/ 8;
    });
    return _anchorUs!;
  }

  /// 曲の0秒が聞こえるスマホ時刻 (us)
  int? songZeroUs(int outputLatencyMs) => _anchorUs == null ? null : _anchorUs! + outputLatencyMs * 1000;

  Future<void> stop() async {
    _reanchor?.cancel();
    _anchorUs = null;
    await _player.pause();
  }

  Future<void> dispose() async {
    _reanchor?.cancel();
    await _player.dispose();
  }
}
