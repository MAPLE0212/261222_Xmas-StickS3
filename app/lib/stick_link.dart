import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import 'clock.dart';

/// StickS3 との BLE リンク (プロトコルは src/phonelink.h)。
///
/// 時計合わせ: PING を投げて PONG に StickS3 の micros() をもらう。
/// 往復時間 (RTT) がいちばん短かったサンプルを信じて、
/// 「スマホの時刻 ⇔ StickS3 の時刻」の対応を作る。
/// 振ったイベントには StickS3 側の時刻が入っているので、BLE の遅れは判定に影響しない。

final Guid kServiceUuid = Guid('7e1a0001-5a17-4c3b-9d2e-58ad1c0ffee0');
final Guid kCmdUuid = Guid('7e1a0002-5a17-4c3b-9d2e-58ad1c0ffee0');
final Guid kEvtUuid = Guid('7e1a0003-5a17-4c3b-9d2e-58ad1c0ffee0');

const int _cmdPing = 0x01, _cmdStart = 0x02, _cmdStop = 0x03, _cmdVolume = 0x04;
const int _evtPong = 0x81, _evtShake = 0x82, _evtOnset = 0x83, _evtVolume = 0x84;
const int _volumeQuery = 0xFF;
const int startFlagStickMusic = 0x01;
const int startFlagEasy = 0x02; // やさしい譜面

enum StickState { idle, scanning, connecting, connected }

class ShakeEvent {
  ShakeEvent(this.phoneUs, this.peakG, this.strong);
  final int phoneUs; // 振り始めた時刻 (スマホの時計に直したもの)
  final double peakG;
  final bool strong;
}

class _SyncSample {
  _SyncSample(this.rttUs, this.phoneMidUs, this.stickUs);
  final int rttUs;
  final int phoneMidUs;
  final int stickUs;
}

int _signed32(int v) {
  v &= 0xFFFFFFFF;
  return v >= 0x80000000 ? v - 0x100000000 : v;
}

class StickLink extends ChangeNotifier {
  StickState state = StickState.idle;
  String? deviceName;
  String? error;

  /// 時計合わせの品質 (いちばん短い往復時間)。小さいほど正確
  int? bestRttUs;
  bool get synced => _ref != null;

  final _shakes = StreamController<ShakeEvent>.broadcast();
  final _onsets = StreamController<int>.broadcast();
  Stream<ShakeEvent> get shakes => _shakes.stream;
  Stream<int> get onsets => _onsets.stream;

  BluetoothDevice? _device;
  BluetoothCharacteristic? _cmd;
  StreamSubscription? _scanSub, _connSub, _evtSub;
  Timer? _pingTimer;

  /// StickS3 の音量 (0 = ミュート)。StickS3 から教えてもらうまでは null
  int? volumeLevel;
  int volumeLevels = 6;
  int _pingSeq = 0;
  final Map<int, int> _pingSent = {};
  final List<_SyncSample> _samples = [];
  _SyncSample? _ref;
  int _pingsSinceConnect = 0;

  // ---------------------------------------------------------------- 接続
  Future<void> scanAndConnect() async {
    if (state != StickState.idle) return;
    error = null;
    state = StickState.scanning;
    notifyListeners();
    try {
      await FlutterBluePlus.adapterState.where((s) => s == BluetoothAdapterState.on).first.timeout(
            const Duration(seconds: 5),
          );
      // 名前はスキャン応答で少し遅れて届く。最初の1件で決めると iOS が覚えている
      // 昔の名前 (前に入っていたファームのもの) が出てしまうので、少しだけ名前を待つ
      final found = Completer<BluetoothDevice>();
      BluetoothDevice? first;
      Timer? wait;
      _scanSub = FlutterBluePlus.onScanResults.listen((results) {
        for (final r in results) {
          if (found.isCompleted) return;
          final name = r.advertisementData.advName;
          if (name.isNotEmpty) {
            wait?.cancel();
            deviceName = name;
            found.complete(r.device);
            return;
          }
          if (first == null) {
            first = r.device;
            wait = Timer(const Duration(milliseconds: 1500), () {
              if (found.isCompleted) return;
              deviceName = 'StickS3';
              found.complete(first!);
            });
          }
        }
      });
      await FlutterBluePlus.startScan(withServices: [kServiceUuid], timeout: const Duration(seconds: 15));
      final device = await found.future.timeout(const Duration(seconds: 15));
      await FlutterBluePlus.stopScan();
      await _scanSub?.cancel();
      await _connect(device);
    } catch (e) {
      await FlutterBluePlus.stopScan();
      await _scanSub?.cancel();
      error = 'StickS3 が見つかりません ($e)';
      state = StickState.idle;
      notifyListeners();
    }
  }

  Future<void> _connect(BluetoothDevice device) async {
    state = StickState.connecting;
    notifyListeners();
    _device = device;
    await device.connect(timeout: const Duration(seconds: 10), mtu: null);
    _connSub = device.connectionState.listen((s) {
      if (s == BluetoothConnectionState.disconnected) _onDisconnected();
    });
    final services = await device.discoverServices();
    final svc = services.firstWhere((s) => s.uuid == kServiceUuid);
    _cmd = svc.characteristics.firstWhere((c) => c.uuid == kCmdUuid);
    final evt = svc.characteristics.firstWhere((c) => c.uuid == kEvtUuid);
    _evtSub = evt.onValueReceived.listen(_onEvent);
    device.cancelWhenDisconnected(_evtSub!);
    await evt.setNotifyValue(true);

    state = StickState.connected;
    _samples.clear();
    _ref = null;
    bestRttUs = null;
    _pingsSinceConnect = 0;
    volumeLevel = null;
    _schedulePing();
    notifyListeners();
    unawaited(_queryVolume());
  }

  void _onDisconnected() {
    _pingTimer?.cancel();
    _connSub?.cancel();
    _cmd = null;
    _device = null;
    _ref = null;
    state = StickState.idle;
    notifyListeners();
  }

  Future<void> disconnect() async {
    await _device?.disconnect();
    _onDisconnected();
  }

  // ---------------------------------------------------------------- 時計合わせ
  void _schedulePing() {
    _pingTimer?.cancel();
    // つないだ直後は速く、落ち着いたら 1 秒ごと
    final interval = _pingsSinceConnect < 20 ? 120 : 1000;
    _pingTimer = Timer(Duration(milliseconds: interval), () async {
      await _sendPing();
      if (state == StickState.connected) _schedulePing();
    });
  }

  Future<void> _sendPing() async {
    final seq = ++_pingSeq & 0xFFFFFFFF;
    final b = ByteData(5)
      ..setUint8(0, _cmdPing)
      ..setUint32(1, seq, Endian.little);
    _pingSent[seq] = nowUs();
    _pingsSinceConnect++;
    try {
      await _cmd?.write(b.buffer.asUint8List(), withoutResponse: true);
    } catch (_) {}
    _pingSent.removeWhere((k, v) => nowUs() - v > 3000000);
  }

  void _onPong(int seq, int stickUs) {
    final sent = _pingSent.remove(seq);
    if (sent == null) return;
    final now = nowUs();
    final rtt = now - sent;
    _samples.add(_SyncSample(rtt, sent + rtt ~/ 2, stickUs));
    if (_samples.length > 16) _samples.removeAt(0);
    // 最近のサンプルの中で往復がいちばん短いものを使う (時計のずれもゆっくり追える)
    var best = _samples.first;
    for (final s in _samples) {
      if (s.rttUs < best.rttUs) best = s;
    }
    _ref = best;
    final changed = bestRttUs != best.rttUs;
    bestRttUs = best.rttUs;
    if (changed) notifyListeners();
  }

  /// StickS3 の micros() → スマホの時刻 (us)
  int stickToPhoneUs(int stickUs) {
    final r = _ref;
    if (r == null) return nowUs();
    return r.phoneMidUs + _signed32(stickUs - r.stickUs);
  }

  /// スマホの時刻 (us) → StickS3 の micros()
  int phoneToStickUs(int phoneUs) {
    final r = _ref;
    if (r == null) return 0;
    return (r.stickUs + (phoneUs - r.phoneMidUs)) & 0xFFFFFFFF;
  }

  // ---------------------------------------------------------------- コマンド
  /// 曲の0秒が「聞こえる」スマホ時刻を伝えて、StickS3 側でもゲームを始める
  Future<void> sendStart({
    required int songZeroPhoneUs,
    required int inputOffsetMs,
    required bool stickMusic,
    bool easy = false,
  }) async {
    final b = ByteData(8)
      ..setUint8(0, _cmdStart)
      ..setUint32(1, phoneToStickUs(songZeroPhoneUs), Endian.little)
      ..setInt16(5, inputOffsetMs.clamp(-32768, 32767), Endian.little)
      ..setUint8(7, (stickMusic ? startFlagStickMusic : 0) | (easy ? startFlagEasy : 0));
    await _cmd?.write(b.buffer.asUint8List(), withoutResponse: false);
  }

  Future<void> sendStop() async {
    await _cmd?.write(Uint8List.fromList([_cmdStop]), withoutResponse: false);
  }

  /// StickS3 の音量を変える (0 = ミュート .. volumeLevels-1)。StickS3 側に保存される
  Future<void> setVolume(int level) async {
    final lv = level.clamp(0, volumeLevels - 1);
    volumeLevel = lv;
    notifyListeners();
    await _cmd?.write(Uint8List.fromList([_cmdVolume, lv]), withoutResponse: false);
  }

  Future<void> _queryVolume() async {
    try {
      await _cmd?.write(Uint8List.fromList([_cmdVolume, _volumeQuery]), withoutResponse: false);
    } catch (_) {}
  }

  void _onEvent(List<int> v) {
    if (v.isEmpty) return;
    final d = ByteData.sublistView(Uint8List.fromList(v));
    switch (v[0]) {
      case _evtPong:
        if (v.length >= 9) _onPong(d.getUint32(1, Endian.little), d.getUint32(5, Endian.little));
      case _evtShake:
        if (v.length >= 8) {
          _shakes.add(ShakeEvent(
            stickToPhoneUs(d.getUint32(1, Endian.little)),
            d.getUint16(5, Endian.little) / 100.0,
            v[7] != 0,
          ));
        }
      case _evtOnset:
        if (v.length >= 5) _onsets.add(stickToPhoneUs(d.getUint32(1, Endian.little)));
      case _evtVolume:
        if (v.length >= 3) {
          volumeLevel = v[1];
          volumeLevels = v[2];
          notifyListeners();
        }
    }
  }

  @override
  void dispose() {
    _pingTimer?.cancel();
    _scanSub?.cancel();
    _connSub?.cancel();
    _evtSub?.cancel();
    _shakes.close();
    _onsets.close();
    super.dispose();
  }
}
