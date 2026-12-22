// 曲データ (We Wish You a Merry Christmas / パブリックドメイン) と伴奏の合成
#pragma once
#include <stddef.h>
#include <stdint.h>

namespace music {

#ifndef MUSIC_SAMPLE_RATE
#define MUSIC_SAMPLE_RATE 22050   // StickS3 のスピーカー出力と同じ。スマホ用の書き出しでは 44100
#endif
constexpr int   SAMPLE_RATE   = MUSIC_SAMPLE_RATE;
constexpr float BPM           = 144.0f;          // 4分音符
constexpr float TICK_MS       = 60000.0f / BPM / 2.0f;  // 1 tick = 8分音符
constexpr int   TICKS_PER_BAR = 6;               // 3拍子
constexpr int   TOTAL_BARS    = 47;
constexpr int   TOTAL_TICKS   = TOTAL_BARS * TICKS_PER_BAR;

inline float tickToMs(float tick) { return tick * TICK_MS; }

// 曲の区切り (小節番号)
constexpr int BAR_INTRO   = 0;
constexpr int BAR_VERSE1  = 4;
constexpr int BAR_CHORUS1 = 12;
constexpr int BAR_VERSE2  = 20;
constexpr int BAR_CHORUS2 = 28;
constexpr int BAR_KEYUP   = 36;   // 転調のつなぎ
constexpr int BAR_VERSE3  = 37;   // 1音上げ
constexpr int BAR_FINAL   = 46;   // 最後のジャーン

// 歌詞 (カラオケ表示用)
enum : uint8_t { SYL_WORD_END = 1, SYL_LINE_END = 2 };
struct Syllable {
  int16_t     tick;   // 曲頭からの tick
  const char* text;
  uint8_t     flags;
};

// 伴奏を PSRAM に全曲レンダリングする。progress は 0..1 で呼ばれる。
bool render(void (*progress)(float));

const int16_t* pcm();
size_t         pcmLength();     // サンプル数
float          lengthMs();      // 音が鳴り終わるまで

int             syllableCount();
const Syllable& syllable(int i);

}  // namespace music
