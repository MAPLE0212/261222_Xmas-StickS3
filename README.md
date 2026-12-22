# Xmas シャンシャン StickS3

M5Stack **StickS3** を鈴のように振って遊ぶ、クリスマスのリズムゲーム。
曲は **We Wish You a Merry Christmas**（パブリックドメイン）。タイミングよく振ると「シャン」と鈴が鳴る。

ノーツは StickS3 の画面、iPhone アプリ、**Even G2**（スマートグラス）の 3 か所に出せる。
StickS3 だけでも遊べるし、iPhone とつなげば眼鏡を見ながら振って遊べる。

| タイトル | プレイ中 | シャカシャカ | 結果 | StickS3 |
|---|---|---|---|---|
| ![タイトル](docs/img/app_title.png) | ![プレイ中](docs/img/app_play.png) | ![シャカシャカ](docs/img/app_hold.png) | ![結果](docs/img/app_result.png) | ![StickS3](docs/img/stick_title.png) |

iPhone アプリの画面は iOS シミュレーターで撮った（自動プレイのデモモード）。

## 遊び方

### ノーツの種類

| ノーツ | 見た目 | やること |
|---|---|---|
| ふつう | 金の玉 | 判定の輪に来たら 1 回振る |
| 強振り | 赤い玉「!」 | 大きく振る（ふつうに振ると GOOD 止まり。やさしいでは OK） |
| シャカシャカ | 緑の帯 | 帯が輪を通る間、振り続ける |

判定は PERFECT / GREAT / GOOD / MISS。歌詞の音節にノーツが付いていて、サビと 2 番で密度が上がり、
最後は 1 音上がって 2 小節のシャカシャカで終わる。

### むずかしさ

| | ふつう | やさしい |
|---|---|---|
| ノーツ | 140 | 90（8 分の連打なし） |
| 判定 (PERFECT / GREAT / GOOD) | ±45 / 90 / 140 ms | ±70 / 120 / 180 ms |
| 強振り | 強く振らないと GOOD | 最後の 1 つだけ。弱くても OK |

ハイスコアはむずかしさごとに記録する。

### StickS3 だけで遊ぶ

1. 電源を入れてタイトルが出たら、**A ボタン（正面）** でスタート
2. 落ちてくるノーツが下の線に来たら振る
3. **B ボタン（横）** で設定（むずかしさ・感度・音量・ずれ）。B 長押しでもどる
4. プレイ中に B を押すと音量が変わる

### iPhone アプリと Even G2 で遊ぶ

1. iPhone アプリを開き、左上の **StickS3** と **G2** のマークをタップしてつなぐ
   - G2 は「探す」→ 眼鏡のシリアル番号のボタンをタップ。左右そろうと「左右OK」になる
   - Even の公式アプリが眼鏡をつかんでいるとつながらないので、先に終了しておく
2. むずかしさのカードを選び、音楽を **スマホ** か **StickS3** から鳴らすかを選ぶ
3. **スタート**（眼鏡のタッチでもスタート / やめる）
4. 眼鏡には文字のレーンが出る。左の【 】にノーツが入ったら振る
5. StickS3 がなくても、スマホの画面をタップすれば「シャン」になる

音がずれて感じるときは、右上の設定でタイミングを合わせる（Bluetooth イヤホンなら「音のずれ」を ＋150〜250）。

## システム構成

```mermaid
flowchart LR
  subgraph STICK["StickS3 (ESP32-S3)"]
    IMU["BMI270 加速度"] --> SHAKE["振り検出<br/>強さも判定"]
    SHAKE --> BELL["鈴の音を合成"]
    MUSIC["伴奏<br/>起動時に PSRAM へ合成"] --> SPK["スピーカー"]
    BELL --> SPK
    SHAKE --> JUDGE1["判定 game.cpp"]
    JUDGE1 --> LCD["液晶 135x240"]
  end

  subgraph PHONE["iPhone アプリ (Flutter)"]
    CLOCK["時計の基準<br/>PING/PONG で時計合わせ"]
    PLAYER["伴奏 song.wav"]
    JUDGE2["判定 game.dart<br/>StickS3 と同じ規則"]
    UI["ゲーム画面"]
    G2OUT["眼鏡の表示<br/>往復時間ぶん先回り"]
    CLOCK --> JUDGE2
    PLAYER --> CLOCK
    JUDGE2 --> UI
    JUDGE2 --> G2OUT
  end

  G2["Even G2<br/>文字のレーン"]

  SHAKE -- "BLE: 振った時刻 (StickS3 の時計)" --> CLOCK
  CLOCK -- "BLE: START (曲の0秒の時刻) / STOP / 音量" --> STICK
  G2OUT -- "Even Enterprise SDK (BLE)" --> G2
  G2 -- "タッチ: スタート / やめる" --> PHONE
```

- **時計の基準はスマホ**。曲の 0 秒が聞こえる時刻をスマホの時計で決め、StickS3 にも送る。
- 振りのイベントには StickS3 の時刻が入っているので、BLE の遅れは判定に影響しない。
- 曲と譜面の正本は `src/` の C++ だけ。スマホ用の `song.wav` と `chart*.json` は同じコードを Mac でビルドして書き出す。

| フォルダ | 中身 |
|---|---|
| `src/` | StickS3 のファームウェア（曲・譜面・判定・画面・BLE） |
| `standalone/` | スマホ連携を外した StickS3 単体版のビルド設定 |
| `app/` | iPhone アプリ（Flutter）。Even G2 の表示もここから |
| `tools/` | 曲と譜面をスマホ用に書き出すツール |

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

## Even G2 連携のしくみ（Enterprise SDK のスマホアプリ）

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

**Even の SDK はソースのまま同梱している。** 公式の iOS 用 SDK は Swift 6.4.2 でビルド済みのバイナリで、
本来は Xcode 27（macOS Tahoe 26.6 以上）が要る。そこで同じ版 (0.1.0-beta.15) の SDK をソースのまま
`app/third_party/even_devices_native/` に置き、アプリと一緒にビルドしている（Apache 2.0）。
古い Swift で通すために 1 か所だけ書き方を変えた（`Vendor/PATCHES.md`）。
Xcode 27 が使えるようになったら、`app/pubspec.yaml` を公式の git 指定に戻せる。

テスト（判定ロジックと眼鏡の画面）: `cd app && flutter test`

デモモード（自動で振る。スクショや展示用）: `flutter build ios --dart-define=DEMO=true ...` のように `DEMO=true` を付けてビルドする。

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
