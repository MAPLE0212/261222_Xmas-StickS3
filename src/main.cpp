// Xmas シャンシャン StickS3
// 振ると鈴が鳴る、We Wish You a Merry Christmas のリズムゲーム
//
// タスクの分け方:
//   メイン (core 1): ボタン・IMU・振り検出・判定・音を鳴らす (I2C はすべてここ)
//   描画   (core 0): 画面を描いて送る (SPI のみ)
//   スピーカー (core 0, M5Unified 内): I2S 出力
//   BLE (NimBLE): スマホアプリ (Even G2 表示) とのリンク。phonelink.h を参照

#include <M5Unified.h>
#include <Preferences.h>

#include "bell.h"
#include "game.h"
#include "phonelink.h"
#include "music.h"
#include "shake.h"
#include "ui.h"

namespace {

constexpr int     DISPLAY_ROTATION = 0;       // 縦向き。上下が逆なら 2 にする
// 0 はミュート。バッテリーだけのときは 75% (191) 未満にする
constexpr uint8_t VOLUMES[VOLUME_LEVELS] = {0, 60, 95, 130, 160, 185};
constexpr uint8_t MUSIC_CH         = 0;
constexpr uint8_t BELL_CH_FIRST    = 1;       // 1..4 を順番に使う (重なっても切れない)
constexpr uint8_t BELL_CH_COUNT    = 4;
constexpr uint8_t STRONG_CH        = 5;
constexpr uint8_t SPARKLE_CH       = 6;
constexpr int     OFFSET_STEP      = 10;
// 設定画面の並び (ui.cpp の drawSettings と同じ順)
enum SettingItem { SET_DIFFICULTY, SET_SENSITIVITY, SET_VOLUME, SET_OFFSET, SET_COUNT };
constexpr int     OFFSET_MAX       = 120;

UiState       g_ui;
Game          g_game;
ShakeDetector g_shake;
Preferences   g_prefs;

uint32_t g_lastBtnMs   = 0;
float    g_onsetSongMs = 0;
int      g_bellIdx     = 0;
int      g_lastComboMilestone = 0;
bool     g_musicPending = false;   // リンク時: 指定の時刻になったら StickS3 で曲を鳴らす
int      g_linkOffsetMs = 0;       // リンク時はスマホの設定を使う

// ---------------------------------------------------------------- 音
void playSample(const bell::Sample& s, uint8_t ch) {
  if (!s.data) return;
  M5.Speaker.playRaw(s.data, s.len, music::SAMPLE_RATE, false, 1, ch, true);
}

void playBell() {
  playSample(bell::normal(g_bellIdx), BELL_CH_FIRST + (g_bellIdx % BELL_CH_COUNT));
  ++g_bellIdx;
}

void applyVolume() { M5.Speaker.setVolume(VOLUMES[g_ui.volumeLevel]); }

// 音量を変えて、画面に少し出し、鈴で聞かせる (ミュートなら鳴らさない)
void setVolumeLevel(int level, bool save) {
  g_ui.volumeLevel   = constrain(level, 0, VOLUME_LEVELS - 1);
  g_ui.volumeShownMs = millis();
  applyVolume();
  if (g_ui.scene != SCENE_PLAY && g_ui.volumeLevel > 0) playBell();
  if (save) g_prefs.putUChar("vol6", g_ui.volumeLevel);
  phonelink::sendVolume(g_ui.volumeLevel, VOLUME_LEVELS);
}

// 1 段上げる。いちばん上の次はミュートに戻る
void stepVolume() { setVolumeLevel((g_ui.volumeLevel + 1) % VOLUME_LEVELS, true); }

// ---------------------------------------------------------------- 難易度
// ハイスコアは難易度ごとに分けて持つ
const char* bestKey() { return g_game.difficulty() == DIFF_EASY ? "bestE" : "best"; }

void useDifficulty(Difficulty d) {
  if (g_game.difficulty() != d) g_game.setDifficulty(d);
  g_ui.difficulty = d;
  g_ui.bestScore  = g_prefs.getUInt(bestKey(), 0);
}

// ---------------------------------------------------------------- 設定の保存
void loadSettings() {
  g_prefs.begin("xmas", false);
  g_ui.sensitivity = g_prefs.getUChar("sens", 1) % 3;
  g_ui.volumeLevel = g_prefs.getUChar("vol6", 3) % VOLUME_LEVELS;
  g_ui.offsetMs    = constrain((int)g_prefs.getShort("ofs", 0), -OFFSET_MAX, OFFSET_MAX);
  g_ui.difficulty  = g_prefs.getUChar("diff", DIFF_NORMAL) % DIFF_COUNT;
  g_game.setDifficulty((Difficulty)g_ui.difficulty);
  g_ui.bestScore   = g_prefs.getUInt(bestKey(), 0);
  g_shake.setSensitivity(g_ui.sensitivity);
}

void saveSettings() {
  g_prefs.putUChar("sens", g_ui.sensitivity);
  g_prefs.putUChar("vol6", g_ui.volumeLevel);
  g_prefs.putShort("ofs", g_ui.offsetMs);
  g_prefs.putUChar("diff", g_ui.difficulty);
}

// ---------------------------------------------------------------- 場面
void startGame() {
  g_game.reset();
  g_lastComboMilestone = 0;
  g_ui.newBest         = false;
  g_ui.linkMode        = false;
  g_musicPending       = false;
  M5.Speaker.stop();
  M5.Speaker.playRaw(music::pcm(), music::pcmLength(), music::SAMPLE_RATE, false, 1, MUSIC_CH, true);
  g_ui.startUs = micros();
  g_ui.scene   = SCENE_PLAY;
}

// スマホから START が来た。曲の0秒が聞こえる時刻 (StickS3 の時計) が入っている
void startLinkedGame(const phonelink::Command& cmd) {
  g_game.reset();
  g_lastComboMilestone = 0;
  g_ui.newBest         = false;
  g_ui.linkMode        = true;
  g_linkOffsetMs       = cmd.inputOffsetMs;
  useDifficulty((cmd.flags & phonelink::START_FLAG_EASY) ? DIFF_EASY : DIFF_NORMAL);
  g_game.reset();
  M5.Speaker.stop();
  // songMsAt() は音の遅れぶんを引くので、その分だけ早い時刻を基準にする
  g_ui.startUs   = cmd.songZeroUs - (uint32_t)(ui::AUDIO_LATENCY_MS * 1000.0f);
  g_musicPending = cmd.flags & phonelink::START_FLAG_STICK_MUSIC;
  g_ui.scene     = SCENE_PLAY;
  Serial.printf("[link] start in %ld ms, stickMusic=%d offset=%d\n",
                (long)((int32_t)(g_ui.startUs - micros()) / 1000), (int)g_musicPending, g_linkOffsetMs);
}

int currentOffsetMs() { return g_ui.linkMode ? g_linkOffsetMs : g_ui.offsetMs; }

void finishGame() {
  uint32_t score = g_game.score();
  if (score > g_ui.bestScore) {
    g_ui.bestScore = score;
    g_ui.newBest   = true;
    g_prefs.putUInt(bestKey(), score);
  }
  Serial.printf("[result] score=%lu rank=%c P=%d G=%d g=%d M=%d maxCombo=%d\n", (unsigned long)score,
                g_game.rank(), g_game.count(J_PERFECT), g_game.count(J_GREAT), g_game.count(J_GOOD),
                g_game.count(J_MISS), g_game.maxCombo());
  playSample(bell::sparkle(), SPARKLE_CH);
  g_ui.scene = SCENE_RESULT;
}

void quitToTitle() {
  M5.Speaker.stop();
  g_musicPending = false;
  g_ui.scene = SCENE_TITLE;
}

// 振った (または A ボタン) をゲームに伝える
void judgeShake(float songMs, bool strong) {
  if (g_ui.scene != SCENE_PLAY) return;
  g_game.onShake(songMs - currentOffsetMs(), strong, millis());
}

// ---------------------------------------------------------------- 入力
void handleButtons() {
  M5.update();
  switch (g_ui.scene) {
    case SCENE_TITLE:
      if (M5.BtnA.wasClicked()) startGame();
      if (M5.BtnB.wasClicked()) {
        g_ui.settingsItem = 0;
        g_ui.scene        = SCENE_SETTINGS;
      }
      break;

    case SCENE_SETTINGS:
      if (M5.BtnA.wasClicked()) {
        switch (g_ui.settingsItem) {
          case SET_DIFFICULTY:
            useDifficulty(g_ui.difficulty == DIFF_EASY ? DIFF_NORMAL : DIFF_EASY);
            playBell();
            break;
          case SET_SENSITIVITY:
            g_ui.sensitivity = (g_ui.sensitivity + 1) % 3;
            g_shake.setSensitivity(g_ui.sensitivity);
            break;
          case SET_VOLUME:
            stepVolume();
            break;
          case SET_OFFSET:
            g_ui.offsetMs += OFFSET_STEP;
            if (g_ui.offsetMs > OFFSET_MAX) g_ui.offsetMs = -OFFSET_MAX;
            break;
        }
      }
      if (M5.BtnB.wasClicked()) g_ui.settingsItem = (g_ui.settingsItem + 1) % SET_COUNT;
      if (M5.BtnB.wasHold()) {
        saveSettings();
        g_ui.scene = SCENE_TITLE;
      }
      break;

    case SCENE_PLAY:
      if (M5.BtnA.wasPressed()) {   // 振らずに遊ぶ / 動作確認用
        uint32_t us = micros();
        playBell();
        g_ui.lastShakeMs = millis();
        judgeShake(ui::songMsAt(g_ui, us), false);
        phonelink::sendShake(us, 0, false);
      }
      if (M5.BtnB.wasClicked()) stepVolume();   // プレイ中に音量を変える
      if (M5.BtnB.wasHold()) quitToTitle();
      break;

    case SCENE_RESULT:
      if (M5.BtnA.wasClicked() || M5.BtnB.wasClicked()) g_ui.scene = SCENE_TITLE;
      break;

    default:
      break;
  }
}

void handleImu() {
  if (!M5.Imu.update()) return;
  auto     d   = M5.Imu.getImuData();
  uint32_t now = micros();
  uint8_t  r   = g_shake.feed(d.accel.x, d.accel.y, d.accel.z, now);

  if (r & ShakeDetector::FINAL) {
    bool strong = g_shake.strong();
    if (strong) {
      playSample(bell::strong(g_bellIdx), STRONG_CH);   // シャーン! を重ねる
      g_ui.lastStrongMs = millis();
    }
    judgeShake(g_onsetSongMs, strong);
    phonelink::sendShake(g_shake.onsetUs(), g_shake.peak(), strong);
  }
  if (r & ShakeDetector::ONSET) {
    playBell();   // 待たずにすぐ鳴らす
    g_onsetSongMs    = ui::songMsAt(g_ui, g_shake.onsetUs());
    g_ui.lastShakeMs = millis();
    ++g_ui.shakeCount;
    phonelink::sendOnset(g_shake.onsetUs());
  }
}

void handleLink() {
  g_ui.linkConnected = phonelink::connected();
  phonelink::Command cmd;
  while (phonelink::poll(cmd)) {
    if (cmd.type == phonelink::CMD_START) startLinkedGame(cmd);
    else if (cmd.type == phonelink::CMD_STOP && g_ui.scene == SCENE_PLAY) quitToTitle();
    else if (cmd.type == phonelink::CMD_VOLUME) {
      if (cmd.flags == phonelink::VOLUME_QUERY) phonelink::sendVolume(g_ui.volumeLevel, VOLUME_LEVELS);
      else setVolumeLevel(cmd.flags, true);
    }
  }
}

void updatePlay() {
  uint32_t now = micros();
  if (g_musicPending && (int32_t)(now - g_ui.startUs) >= 0) {
    g_musicPending = false;
    M5.Speaker.playRaw(music::pcm(), music::pcmLength(), music::SAMPLE_RATE, false, 1, MUSIC_CH, true);
  }
  float songMs = ui::songMsAt(g_ui, now);
  g_game.update(songMs - currentOffsetMs(), millis());

  // 25 コンボごとにキラキラ
  int milestone = g_game.combo() / 25;
  if (milestone > g_lastComboMilestone) playSample(bell::sparkle(), SPARKLE_CH);
  g_lastComboMilestone = milestone;

  if (songMs > music::tickToMs(music::TOTAL_TICKS) + 600) finishGame();
}

void setupImu() {
  // BMI270 の加速度を 200Hz にする (既定は 100Hz)。レンジは ±8g のまま
  if (M5.Imu.getType() == m5::imu_t::imu_bmi270) {
    M5.In_I2C.writeRegister8(0x68, 0x40, 0xA9, 400000);
  }
}

void setupSpeaker() {
  auto cfg = M5.Speaker.config();
  // 振ってから鳴るまでを短くするため、DMA バッファを小さくする (128 x 4 = 約 23ms)
  cfg.dma_buf_len      = 128;
  cfg.dma_buf_count    = 4;
  cfg.task_priority    = 4;
  cfg.task_pinned_core = 0;
  M5.Speaker.config(cfg);
  M5.Speaker.begin();
  M5.Speaker.setChannelVolume(MUSIC_CH, 170);
  for (int i = 0; i < BELL_CH_COUNT; ++i) M5.Speaker.setChannelVolume(BELL_CH_FIRST + i, 255);
  M5.Speaker.setChannelVolume(STRONG_CH, 230);
  M5.Speaker.setChannelVolume(SPARKLE_CH, 160);
  applyVolume();
}

}  // namespace

void setup() {
  auto cfg         = M5.config();
  cfg.internal_mic = false;   // マイクとスピーカーは同じ I2S を使うので、マイクは止める
  M5.begin(cfg);
  Serial.begin(115200);

  M5.Display.setRotation(DISPLAY_ROTATION);
  if (M5.Display.width() > M5.Display.height()) M5.Display.setRotation((DISPLAY_ROTATION + 1) % 4);
  M5.Display.setBrightness(150);

  loadSettings();
  setupImu();

  ui::begin();
  ui::startTask(&g_ui, &g_game, &g_shake);

  M5.Speaker.end();
  setupSpeaker();

  g_game.buildChart();
  bool ok = bell::init();
  ok &= music::render([](float p) { g_ui.loadProgress = p; });
  g_ui.audioOk = ok;
  Serial.printf("[boot] board=%d audio=%s pcm=%u samples notes=%d psram_free=%u\n", (int)M5.getBoard(),
                ok ? "ok" : "FAIL", (unsigned)music::pcmLength(), g_game.totalNotes(),
                (unsigned)ESP.getFreePsram());
  if (!ok) {
    for (;;) delay(1000);   // 画面に「メモリ不足」を出したまま止まる
  }
  phonelink::begin("StickS3-Xmas");
  g_ui.scene = SCENE_TITLE;
}

void loop() {
  uint32_t nowMs = millis();
  if (nowMs - g_lastBtnMs >= 10) {
    g_lastBtnMs = nowMs;
    handleButtons();
  }
  handleImu();
  handleLink();
  if (g_ui.scene == SCENE_PLAY) updatePlay();
  delay(1);
}
