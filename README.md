# Xmas シャンシャン StickS3

M5Stack **StickS3** を振ると「シャンシャン」と鈴が鳴る、クリスマスのリズムゲーム。
曲は **We Wish You a Merry Christmas**（パブリックドメイン）。振るタイミングは画面にリズムゲーム風に表示する。

将来は **Even G2**（Even Hub アプリ）にもノーツを表示する。まずは StickS3 単体で完成させる。

## ハードウェア (StickS3)

| 項目 | 内容 |
|---|---|
| MCU | ESP32-S3-PICO-1-N8R8（8MB Flash / 8MB PSRAM） |
| 液晶 | ST7789P3 1.14" 135×240 |
| IMU | BMI270（I2C 0x68） |
| オーディオ | ES8311 コーデック + AW8737 アンプ、1W スピーカー |
| ボタン | KEY1 = G11、KEY2 = G12（電源ボタンは M5PM1 側） |
| PMIC | M5PM1（I2C 0x6E、スピーカーアンプ有効化は PYG3） |
| I2C | SCL G48 / SDA G47 |

- ライブラリは **M5Unified 0.2.21 / M5GFX 0.2.28** を使う（StickS3 の自動判定・スピーカー・ボタン対応を確認済み）。
- バッテリーのみで動かすときは、音量を 75% 未満に抑える（超えるとリセットすることがある）。
- 書き込みモード: 電源ボタンを約 2 秒長押しし、緑 LED が点滅したら離す。

## ゲーム設計（決定事項）

- **音**: 録音は使わず、StickS3 上で合成する。
  - 伴奏（メロディ＋ベース＋和音）は起動時に PSRAM へ全曲レンダリングし、1 本のバッファとして再生する。
  - 鈴の音（シャン）も合成。振った瞬間に別チャンネルで鳴らす（ノーツ外でも鳴る）。
- **譜面**: 1 拍目だけの単調な譜面にはしない。
  - 歌詞「We wish you a mer-ry Christ-mas」の音節に合わせたノーツ
  - 8 分の連打、サビで密度を上げる構成
  - **強振り**ノーツ（大きく振る）
  - **長押しシャカシャカ**ノーツ（区間中ずっと振り続ける）
  - 曲構成: イントロ → 1 番 → サビ → 2 番（密度アップ）→ サビ → 転調ラスト
- **振り検出**: 加速度の大きさ（|a| − 1g）のスパイクで検出。向きに依存しない。
  強振りはピーク値で判定する。
- **判定**: PERFECT / GREAT / GOOD / MISS。
  時計は再生開始時刻からの経過時間で取り、遅延オフセットを調整できるようにする。
- **画面**: 縦向きで、上からノーツが落ちてきて判定ラインで振る。スコア・コンボ・進行バーを表示する。

## Even G2 連携（Enterprise SDK のスマホアプリ）

Even Hub の **Enterprise** は WebView プラグインではなく、G2 用の iOS/Android アプリを自分で作る SDK。
WebView プラグインは Bluetooth が使えないが、ネイティブアプリなら StickS3 と BLE で直接つなげられる。
そこで `app/` に Flutter アプリを作った。

```
StickS3 ──BLE──▶ iPhone アプリ (Flutter) ──Enterprise SDK──▶ Even G2
 振り検出         時計の基準・判定・音楽再生              テキストで譜面表示
 鈴を鳴らす
```

- **時計の基準はスマホ**。「曲の0秒が聞こえるスマホ時刻」を決めて、StickS3 にも送る。
  - 音楽をスマホで鳴らす: プレーヤーの再生位置から 0 秒の時刻を求める（イヤホンの遅れは「音のずれ」で足す）
  - 音楽を StickS3 で鳴らす: 1.5 秒先の時刻を予約して StickS3 が鳴らす
- **時計合わせ**: PING/PONG で StickS3 の `micros()` をもらい、往復がいちばん短いサンプルで対応を作る。
  振りのイベントには StickS3 の時刻が入っているので、BLE の遅れは判定に影響しない。
- **判定**は StickS3 とスマホで同じ規則（`src/game.cpp` と `app/lib/game.dart`）。同じ入力なら同じ結果になる。
- **G2 の表示**: 画像は 1 枚 0.5〜2 秒かかるので、文字でレーンを描く。8分音符 1 つ = 1 マスで、
  左の【 】に入ったときが振るタイミング。`updateText` は眼鏡の ACK を待つので、その往復時間を測り、
  「往復の 6 割 + 手動調整」だけ先回りして送る。間に合わないステップは飛ばす。

```
♪ We wish you a ［mer］ry Christmas,

【●】・・●・・●・●●・・◎・

PERFECT!   12 COMBO   3400
```

### BLE プロトコル

`src/phonelink.h` に書いてある（PING / START / STOP / VOLUME と PONG / SHAKE / ONSET / VOLUME）。

### 曲と譜面の書き出し

曲と譜面は `src/music.cpp` と `src/game.cpp` だけが正本。スマホ用は同じコードを Mac でビルドして書き出す。

```bash
./tools/export_assets.sh   # app/assets/song.wav (44.1kHz) と chart.json を作る
```

### アプリを動かすまで

1. Even Hub の Enterprise ページで、眼鏡のシリアル番号と app ID (`com.maple0212.xmasShanshan`) を登録し、
   「Download licenses」したファイルを `app/assets/licenses/` (ダウンロードしたファイル名のままでよい) に置く（git には入れない）。
   G2 のファームウェアは 2.5.0 以上が必要。
2. Flutter の Swift Package Manager を有効にする（SDK が SwiftPM 専用のため。設定済み）: `flutter config --enable-swift-package-manager`
3. iPhone をつないで `app/tool/ios_device.sh`（ビルド → インストール → 起動）
   - iPhone 17 / iOS 27 には Xcode 16.4 では入れられないので、Xcode 26.3 を `/Applications/Xcode-26.3.app` に並べて置いて使う
   - 初回だけ: iPhone のデベロッパモードをオン、Xcode に Apple ID でサインイン、
     iPhone の「設定 → 一般 → VPNとデバイス管理」で自分の Apple ID を信頼

**Xcode は今の 16.4 のままでよい。** 公式の iOS 用 SDK は Swift 6.4.2 でビルド済みのバイナリで、
本来は Xcode 27（macOS Tahoe 26.6 以上）が要る。そこで同じ版 (0.1.0-beta.15) の SDK をソースのまま
`app/third_party/even_devices_native/` に置き、アプリと一緒にビルドしている。
Xcode 16.4 で通すために 1 か所だけ書き方を変えた（`Vendor/PATCHES.md`）。
Xcode 27 が使えるようになったら、`app/pubspec.yaml` を公式の git 指定に戻せる。

テスト（判定ロジックと眼鏡の画面）: `cd app && flutter test`

## StickS3 のビルド

PlatformIO（`~/.platformio/penv/bin/pio`）を使う。

```bash
pio run -t upload
pio device monitor
```

- A ボタン: スタート（プレイ中は振らずに「シャン」）/ B ボタン: 設定（感度・音量・ずれ）/ B 長押し: もどる
- むずかしさ: 「ふつう」(140 ノーツ、判定 ±45/90/140ms) と「やさしい」(90 ノーツ、連打なし、判定 ±70/120/180ms、強振りは弱くても OK)。
  StickS3 の設定画面かスマホアプリで選ぶ。スマホから始めたときはスマホの選択が StickS3 にも伝わる。ハイスコアは難易度ごと
- 音量は 6 段階（0 = ミュート）。設定画面の A、プレイ中の B、スマホアプリの StickS3 欄のスライダーで変えられる（StickS3 に保存）
- スマホアプリとつながると、タイトルに「スマホと接続中」と出て、スタートはスマホから受ける

### StickS3 単体版 (`standalone/`)

スマホも G2 も使わず、StickS3 だけで遊ぶ版。スマホ連携 (BLE) を外してあるだけで、
曲・譜面・判定・画面は同じ `src/` をビルドしている (`-DXMAS_PHONE_LINK=0`)。

```bash
cd standalone && pio run -t upload
```
