import 'dart:async';
import 'dart:convert';

import 'package:even_devices_native/even_devices_native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Even G2 Enterprise SDK の窓口。
///
/// - ライセンス: assets/licenses/*.json (Even Hub の Enterprise ページから落としたもの。名前はそのままでよい)
/// - 画面: 全面のテキストコンテナ 1 つ。毎回 updateText で書き換える
/// - updateText は眼鏡の応答 (ACK) を待って終わるので、その往復時間を測って
///   「どれだけ先回りして送れば、ちょうどのタイミングで見えるか」の目安にする
class G2Link extends ChangeNotifier {
  G2Link();

  static const String namespace = 'xmas-shanshan';
  static const int _containerId = 1;
  static const String _containerName = 'main';

  final EvenDevicesNative _sdk = EvenDevicesNative.instance;
  StreamSubscription<EvenDevicesEvent>? _sub;

  String status = '準備中';
  bool licensed = false;
  bool ready = false; // 左右そろって使える状態
  bool pageActive = false;
  String? connectedSn;

  /// 見つかった眼鏡: シリアル番号 → (left/right → 接続先)
  final Map<String, Map<String, G2DiscoveredEndpoint>> discovered = {};

  /// 前につないだ眼鏡の左右の接続先 (シリアル番号 → left/right → address)。
  /// 一度つなぐと iPhone のシステムとつながったままになり、片側が電波を出さなくなる。
  /// SDK は「前回の接続先を明示すれば、見えていない側も補える」作りなので、それを覚えておく
  final Map<String, Map<String, String>> remembered = {};
  static const String _prefsKey = 'g2.endpoints';

  /// updateText の往復時間 (ms) の移動平均
  double rttMs = 150;
  int sent = 0;
  int skipped = 0; // SDK が heartbeat 中で送れなかった回数
  int timeouts = 0;

  final _input = StreamController<String>.broadcast();

  /// 眼鏡やリングの操作 (click / doubleClick / scrollUp / scrollDown ...)
  Stream<String> get input => _input.stream;

  bool _busy = false;
  int _lastBytes = 0;

  Future<void> init() async {
    _sub = _sdk.events.listen(_onEvent, onError: (Object e) => _setStatus('SDK エラー: $e'));
    // Even Hub から落としたファイルは「<app id>.licenses.json」という名前なので、
    // assets/licenses/ にある .json ならどれでも読む
    String license;
    try {
      final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
      final file = manifest.listAssets().where((a) => a.startsWith('assets/licenses/') && a.endsWith('.json')).first;
      license = await rootBundle.loadString(file);
    } catch (_) {
      _setStatus('ライセンス未設定 (assets/licenses/ に .json を置く)');
      return;
    }
    try {
      await _sdk.requestBluetoothPermissions();
    } catch (_) {}
    try {
      await _sdk.initialize(namespace: namespace, licenseJson: license);
      licensed = true;
      await _loadRemembered();
      _setStatus(remembered.isEmpty ? '眼鏡を探してください' : '前の眼鏡にすぐ接続できます');
    } on PlatformException catch (e) {
      _setStatus('ライセンスが読めません: ${e.message}');
    }
  }

  Future<void> scan() async {
    if (!licensed) return;
    discovered.clear();
    _setStatus('眼鏡を探しています…');
    await _sdk.scan();
  }

  /// 左右両方が見えているか (SDK は両方そろわないと deviceNotSeen で失敗する)
  bool hasBothSides(String sn) {
    final sides = discovered[sn] ?? const {};
    return sides['left'] != null && sides['right'] != null;
  }

  /// 見えている側と、前回覚えた側を合わせて左右そろうか
  bool canConnect(String sn) {
    final seen = discovered[sn] ?? const {};
    final mem = remembered[sn] ?? const {};
    return (seen['left'] != null || mem['left'] != null) && (seen['right'] != null || mem['right'] != null);
  }

  /// 画面に出す候補 (見つかったもの + 前につないだもの)
  List<String> get candidates => {...remembered.keys, ...discovered.keys}.toList();

  Future<void> connect(String sn) async {
    if (!canConnect(sn)) {
      _setStatus('$sn は片側しか見えていない。Even アプリを終了して、もう一度「探す」');
      return;
    }
    await _sdk.stopScan();
    final seen = discovered[sn] ?? const {};
    final mem = remembered[sn] ?? const {};
    G2Endpoint pick(String side) => seen[side] ?? G2Endpoint(address: mem[side]!);
    final left = pick('left');
    final right = pick('right');
    connectedSn = sn;
    _setStatus('$sn に接続しています…');
    // iOS は左右両方を渡す (片側だけは受け付けない)
    await _sdk.connectG2(sn: sn, left: left, right: right);
    // 両方とも実際に見えていたときだけ覚え直す
    if (hasBothSides(sn)) {
      remembered[sn] = {'left': left.address, 'right': right.address};
      unawaited(_saveRemembered());
    }
  }

  Future<void> forget(String sn) async {
    remembered.remove(sn);
    await _saveRemembered();
    notifyListeners();
  }

  Future<void> _loadRemembered() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw == null) return;
      final m = jsonDecode(raw) as Map<String, dynamic>;
      m.forEach((sn, v) {
        final sides = (v as Map).map((k, a) => MapEntry(k as String, a as String));
        if (sides['left'] != null && sides['right'] != null) remembered[sn] = sides;
      });
    } catch (_) {}
  }

  Future<void> _saveRemembered() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsKey, jsonEncode(remembered));
  }

  Future<void> disconnect() async {
    await _sdk.disconnectG2();
  }

  void _onEvent(EvenDevicesEvent e) {
    switch (e.type) {
      case 'discovery':
        final sn = e.sn;
        if (sn == null) return;
        final m = discovered.putIfAbsent(sn, () => {});
        for (final d in e.devices) {
          m[d.side] = d;
        }
        final missing = [if (m['left'] == null) '左', if (m['right'] == null) '右'];
        _setStatus(
          missing.isEmpty ? '見つかった: $sn (左右そろった。押すと接続)' : '見つかった: $sn (${missing.join("・")}がまだ見えない。Even アプリとつながっているかも)',
        );
      case 'g2':
        if (e.side != null) return; // 左右それぞれの途中経過は見ない
        final phase = e.phase ?? '';
        if (phase == 'ready') {
          ready = true;
          _setStatus('${e.sn ?? connectedSn ?? ""} 接続完了');
          unawaited(openPage());
        } else if (phase == 'failed' || phase == 'disconnected') {
          ready = false;
          pageActive = false;
          _setStatus('眼鏡: $phase ${e.failure ?? ""}');
        } else {
          _setStatus('眼鏡: $phase');
        }
      case 'evenHub':
        final ev = e.event;
        if (e.phase == 'failed') {
          // transportFailed の中身 (timedOut / busy / writeFailed ...) はこちらに来る
          lastHubFailure = e.failure;
          pageActive = false;
          _setStatus('眼鏡の画面が落ちた: ${_hubFailure(e.failure)}');
        } else if (e.phase == 'closed' || ev == 'exit' || ev == 'abnormalExit') {
          pageActive = false;
          notifyListeners();
        }
        if (ev != null && ev != 'audioEvent') _input.add(ev);
    }
  }

  bool _opening = false;

  /// 眼鏡に画面を作る。つないだ直後は SDK や眼鏡がまだ落ち着いていなくて
  /// busy / notReady で断られることがあるので、少し待って何回かやり直す
  Future<void> openPage() async {
    if (!ready || pageActive || _opening) return;
    _opening = true;
    String? lastCode;
    try {
      for (var attempt = 0; attempt < 5; attempt++) {
        if (attempt > 0) {
          _setStatus('画面を開いています… (やり直し $attempt 回目: ${_reason(lastCode ?? "")})');
          await Future<void>.delayed(Duration(milliseconds: 600 * attempt));
          if (!ready) return;
        }
        try {
          await _sdk.executeEvenHubCommand(
            EvenHubCommand.createPage,
            parameters: {
              'widgetId': 11417,
              'textObjects': [
                {
                  'containerId': _containerId,
                  'containerName': _containerName,
                  'xPosition': 0,
                  'yPosition': 0,
                  'width': 576,
                  'height': 288,
                  'paddingLength': 12,
                  'content': 'Xmas シャンシャン\n\nスマホの準備をしています',
                  'isEventCapture': true,
                },
              ],
            },
          );
          pageActive = true;
          _lastBytes = 0;
          _setStatus('眼鏡に表示中');
          return;
        } on PlatformException catch (e) {
          lastCode = e.code;
          if (e.code != 'busy' && e.code != 'notReady' && e.code != 'transportFailed') break;
        }
      }
      final detail = lastCode == 'transportFailed' && lastHubFailure != null ? ' / ${_hubFailure(lastHubFailure)}' : '';
      _setStatus('画面を開けません: ${_reason(lastCode ?? "?")}$detail (code: $lastCode)。「画面を開く」で試せます');
    } catch (e) {
      _setStatus('画面を開けません: $e');
    } finally {
      _opening = false;
    }
  }

  /// 文字を差し替える。前の更新がまだ終わっていなければ false (送らない)
  Future<bool> show(String content) async {
    if (!pageActive || _busy) return false;
    _busy = true;
    // 前より短いと古い文字が残ることがあるので、空白で長さをそろえる
    var bytes = utf8.encode(content).length;
    if (bytes < _lastBytes) {
      content = content + ' ' * (_lastBytes - bytes);
      bytes = _lastBytes;
    }
    if (bytes > 1999) {
      _busy = false;
      return false;
    }
    final t0 = DateTime.now().microsecondsSinceEpoch;
    try {
      await _sdk
          .executeEvenHubCommand(
            EvenHubCommand.updateText,
            parameters: {'containerId': _containerId, 'containerName': _containerName, 'content': content},
          )
          .timeout(const Duration(seconds: 3));
      final rtt = (DateTime.now().microsecondsSinceEpoch - t0) / 1000.0;
      rttMs = rttMs * 0.8 + rtt * 0.2;
      _lastBytes = bytes;
      sent++;
      if (status.startsWith('表示の更新に失敗')) {
        _setStatus('眼鏡に表示中');
      } else if (sent % 10 == 0) {
        notifyListeners();
      }
      return true;
    } on PlatformException catch (e) {
      // SDK は 5 秒ごとに眼鏡へ heartbeat を送っていて、その返事を待つ間は
      // 次の命令を busy で断る。これは失敗ではないので、その回は送らずに次の回を待つ
      if (e.code == 'busy') {
        skipped++;
        return false;
      }
      _setStatus('表示の更新に失敗: ${_reason(e.code)}');
      return false;
    } on TimeoutException {
      timeouts++;
      _setStatus('表示の更新に失敗: 眼鏡から 3 秒返事がない (電波が弱いかも)');
      return false;
    } catch (e) {
      _setStatus('表示の更新に失敗: $e');
      return false;
    } finally {
      _busy = false;
    }
  }

  /// evenHub の failed イベントに入っている、送信が失敗したくわしい理由
  String? lastHubFailure;

  String _hubFailure(String? f) => switch (f) {
        'timedOut' => '右のつるから 3 秒返事がない (timedOut。Even アプリが眼鏡を使っているかも)',
        'busy' => '右のつるが別の命令を処理中 (busy)',
        'writeFailed' => 'Bluetooth の書き込みに失敗 (writeFailed)',
        'transportRejected' => '眼鏡に送信を断られた (transportRejected)',
        'deviceRejected' => '眼鏡に命令を断られた (deviceRejected)',
        'disconnected' => '接続が切れた (disconnected)',
        'heartbeatRejected' => '生存確認が通らなかった (heartbeatRejected)',
        _ => f ?? '不明',
      };

  String _reason(String code) => switch (code) {
    'notReady' => '眼鏡の準備がまだ (つないだ直後か、画面が閉じている)',
    'busy' => '眼鏡が前の命令を処理中',
    'disconnected' => '眼鏡との接続が切れた',
    'transportFailed' => 'Bluetooth の送信に失敗',
    'deviceRejected' => '眼鏡に断られた',
    'invalidArguments' || 'invalidText' => '送った文字が受け付けられない',
    _ => code,
  };

  void _setStatus(String s) {
    status = s;
    notifyListeners();
  }

  @override
  void dispose() {
    _sub?.cancel();
    _input.close();
    super.dispose();
  }
}
