import 'dart:async';
import 'dart:convert';

import 'package:even_devices_native/even_devices_native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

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

  /// updateText の往復時間 (ms) の移動平均
  double rttMs = 150;
  int sent = 0;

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
      final file = manifest
          .listAssets()
          .where((a) => a.startsWith('assets/licenses/') && a.endsWith('.json'))
          .first;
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
      _setStatus('眼鏡を探してください');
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

  Future<void> connect(String sn) async {
    if (!hasBothSides(sn)) {
      _setStatus('$sn は片側しか見えていない。Even アプリを終了して、もう一度「探す」');
      return;
    }
    await _sdk.stopScan();
    final sides = discovered[sn]!;
    connectedSn = sn;
    _setStatus('$sn に接続しています…');
    // iOS は左右両方を渡す (片側だけは受け付けない)
    await _sdk.connectG2(sn: sn, left: sides['left'], right: sides['right']);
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
        final missing = [
          if (m['left'] == null) '左',
          if (m['right'] == null) '右',
        ];
        _setStatus(missing.isEmpty
            ? '見つかった: $sn (左右そろった。押すと接続)'
            : '見つかった: $sn (${missing.join("・")}がまだ見えない。Even アプリとつながっているかも)');
      case 'g2':
        if (e.side != null) return; // 左右それぞれの途中経過は見ない
        final phase = e.phase ?? '';
        if (phase == 'ready') {
          ready = true;
          _setStatus('${e.sn ?? connectedSn ?? ""} 接続完了');
          unawaited(_openPage());
        } else if (phase == 'failed' || phase == 'disconnected') {
          ready = false;
          pageActive = false;
          _setStatus('眼鏡: $phase ${e.failure ?? ""}');
        } else {
          _setStatus('眼鏡: $phase');
        }
      case 'evenHub':
        final ev = e.event;
        if (e.phase == 'closed' || ev == 'exit' || ev == 'abnormalExit') {
          pageActive = false;
          notifyListeners();
        }
        if (ev != null && ev != 'audioEvent') _input.add(ev);
    }
  }

  Future<void> _openPage() async {
    try {
      await _sdk.executeEvenHubCommand(EvenHubCommand.createPage, parameters: {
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
      });
      pageActive = true;
      _lastBytes = 0;
      _setStatus('眼鏡に表示中');
    } catch (e) {
      _setStatus('画面を開けません: $e');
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
          .executeEvenHubCommand(EvenHubCommand.updateText, parameters: {
            'containerId': _containerId,
            'containerName': _containerName,
            'content': content,
          })
          .timeout(const Duration(seconds: 3));
      final rtt = (DateTime.now().microsecondsSinceEpoch - t0) / 1000.0;
      rttMs = rttMs * 0.8 + rtt * 0.2;
      _lastBytes = bytes;
      sent++;
      if (sent % 10 == 0) notifyListeners();
      return true;
    } catch (e) {
      _setStatus('表示の更新に失敗: $e');
      return false;
    } finally {
      _busy = false;
    }
  }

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
