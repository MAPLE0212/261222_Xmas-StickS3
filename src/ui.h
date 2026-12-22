// 画面の描画 (別タスクで動く)
#pragma once
#include <stdint.h>

class Game;
class ShakeDetector;

constexpr int VOLUME_LEVELS = 6;

enum Scene : uint8_t { SCENE_LOADING, SCENE_TITLE, SCENE_SETTINGS, SCENE_PLAY, SCENE_RESULT };

// メインタスクが書き、描画タスクが読む
struct UiState {
  volatile Scene    scene        = SCENE_LOADING;
  volatile float    loadProgress = 0;
  volatile uint32_t startUs      = 0;      // 曲を鳴らし始めた時刻
  volatile uint32_t lastShakeMs  = 0;      // 最後に振った時刻 (millis)
  volatile uint32_t lastStrongMs = 0;
  volatile uint32_t shakeCount   = 0;
  volatile int      settingsItem = 0;
  volatile int      sensitivity  = 1;      // 0..2
  volatile int      difficulty   = 0;      // 0 = ふつう, 1 = やさしい (Difficulty)
  volatile int      volumeLevel  = 3;      // 0..VOLUME_LEVELS-1 (0 = ミュート)
  volatile uint32_t volumeShownMs = 0;     // 音量を変えた時刻 (しばらく画面に出す)
  volatile int      offsetMs     = 0;      // 判定のずれ補正
  volatile uint32_t bestScore    = 0;
  volatile bool     newBest      = false;
  volatile bool     audioOk      = true;
  volatile bool     linkConnected = false; // スマホアプリと BLE でつながっている
  volatile bool     linkMode      = false; // スマホから始めたゲーム
};

namespace ui {

constexpr float AUDIO_LATENCY_MS = 24.0f;   // 鳴らしてからスピーカーから出るまで
constexpr float DISPLAY_LEAD_MS  = 12.0f;   // 画面の更新遅れぶん先に描く

// 曲の時刻 (ms)。startUs からの経過から、音の遅れを引いたもの
float songMsAt(const UiState& s, uint32_t us);

void begin();
void startTask(UiState* state, const Game* game, const ShakeDetector* shake);

}  // namespace ui
