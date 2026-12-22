#include "bell.h"

#include <Arduino.h>
#include <esp_heap_caps.h>
#include <math.h>
#include <string.h>

#include "music.h"

namespace bell {
namespace {

Sample g_normal[NORMAL_VARIANTS];
Sample g_strong[STRONG_VARIANTS];
Sample g_sparkle;

uint32_t g_seed = 12345;
float    rnd() {   // 0..1
  g_seed = g_seed * 1664525u + 1013904223u;
  return (g_seed >> 8) * (1.0f / 16777216.0f);
}
float rnd(float a, float b) { return a + (b - a) * rnd(); }

struct Builder {
  float* buf = nullptr;
  size_t len = 0;

  bool begin(float seconds) {
    len = (size_t)(seconds * music::SAMPLE_RATE);
    buf = (float*)heap_caps_calloc(len, sizeof(float), MALLOC_CAP_SPIRAM);
    return buf != nullptr;
  }

  // 減衰する正弦波を1本足す
  void partial(size_t start, float freq, float amp, float tau) {
    if (freq >= music::SAMPLE_RATE * 0.47f) return;   // ナイキストより上は捨てる
    const float sr  = (float)music::SAMPLE_RATE;
    const float w   = 6.2831853f * freq / sr;
    const float mul = expf(-1.0f / (tau * sr));
    // 回転で正弦波を作る (sin を毎回呼ばない)
    float c = cosf(w), s = sinf(w);
    float x = 1.0f, y = 0.0f, env = amp;
    size_t n = (size_t)(tau * 6.0f * sr);
    for (size_t i = 0; i < n && start + i < len; ++i) {
      buf[start + i] += y * env;
      float nx = x * c - y * s;
      y        = x * s + y * c;
      x        = nx;
      env *= mul;
    }
  }

  // 鈴がぶつかる「シャッ」というノイズ
  void noise(size_t start, float amp, float tau) {
    const float sr  = (float)music::SAMPLE_RATE;
    const float mul = expf(-1.0f / (tau * sr));
    float       env = amp, prev = 0;
    size_t      n   = (size_t)(tau * 6.0f * sr);
    for (size_t i = 0; i < n && start + i < len; ++i) {
      float w = rnd(-1.0f, 1.0f);
      buf[start + i] += (w - prev) * 0.5f * env;   // 高い成分だけ残す
      prev = w;
      env *= mul;
    }
  }

  // 小さな鈴を1個鳴らす
  void jingle(float atSec, float f0, float amp, float tauScale) {
    size_t       st      = (size_t)(atSec * music::SAMPLE_RATE);
    // 鈴らしい、ずれた倍音
    const float ratio[]  = {1.0f, 1.52f, 2.17f, 2.79f};
    const float level[]  = {1.0f, 0.55f, 0.35f, 0.22f};
    const float tau[]    = {0.10f, 0.07f, 0.05f, 0.04f};
    for (int k = 0; k < 4; ++k) partial(st, f0 * ratio[k], amp * level[k], tau[k] * tauScale);
    noise(st, amp * 0.5f, 0.012f);
  }

  Sample finish(float peak) {
    float mx = 1e-6f;
    for (size_t i = 0; i < len; ++i) mx = fmaxf(mx, fabsf(buf[i]));
    float    g   = peak * 32767.0f / mx;
    Sample   out;
    out.data = (int16_t*)heap_caps_malloc(len * sizeof(int16_t), MALLOC_CAP_SPIRAM);
    if (out.data) {
      // 最後の 10ms をフェードアウト
      size_t fade = music::SAMPLE_RATE / 100;
      for (size_t i = 0; i < len; ++i) {
        float v = buf[i] * g;
        if (i + fade > len) v *= (float)(len - i) / fade;
        out.data[i] = (int16_t)v;
      }
      out.len = len;
    }
    heap_caps_free(buf);
    buf = nullptr;
    return out;
  }
};

Sample makeNormal() {
  Builder b;
  if (!b.begin(0.45f)) return {};
  // 4〜6個の鈴が 35ms のあいだにばらばらに鳴る = シャン
  int n = 4 + (int)(rnd() * 3);
  for (int i = 0; i < n; ++i) {
    float t = (i == 0) ? 0.0f : rnd(0.002f, 0.035f);
    b.jingle(t, rnd(2300.0f, 4200.0f), rnd(0.5f, 1.0f), 1.0f);
  }
  return b.finish(0.85f);
}

Sample makeStrong() {
  Builder b;
  if (!b.begin(0.9f)) return {};
  // 鈴を多めに、長めに。低めのチャイムも重ねる = シャーン!
  int n = 9 + (int)(rnd() * 4);
  for (int i = 0; i < n; ++i) {
    float t = (i == 0) ? 0.0f : rnd(0.002f, 0.07f);
    b.jingle(t, rnd(2000.0f, 4500.0f), rnd(0.5f, 1.0f), 1.8f);
  }
  b.partial(0, 1567.98f, 0.9f, 0.35f);   // G6
  b.partial(0, 2349.32f, 0.5f, 0.28f);   // D7
  b.partial(0, 3135.96f, 0.3f, 0.22f);   // G7
  return b.finish(0.95f);
}

Sample makeSparkle() {
  Builder b;
  if (!b.begin(0.8f)) return {};
  // 上がっていくキラキラ (グロッケン風)
  const float notes[] = {1567.98f, 1975.53f, 2349.32f, 3135.96f};
  for (int i = 0; i < 4; ++i) {
    size_t st = (size_t)(i * 0.06f * music::SAMPLE_RATE);
    b.partial(st, notes[i], 1.0f, 0.25f);
    b.partial(st, notes[i] * 2.76f, 0.3f, 0.08f);
  }
  return b.finish(0.7f);
}

}  // namespace

bool init() {
  bool ok = true;
  for (int i = 0; i < NORMAL_VARIANTS; ++i) ok &= (g_normal[i] = makeNormal()).data != nullptr;
  for (int i = 0; i < STRONG_VARIANTS; ++i) ok &= (g_strong[i] = makeStrong()).data != nullptr;
  ok &= (g_sparkle = makeSparkle()).data != nullptr;
  return ok;
}

const Sample& normal(int i) { return g_normal[(unsigned)i % NORMAL_VARIANTS]; }
const Sample& strong(int i) { return g_strong[(unsigned)i % STRONG_VARIANTS]; }
const Sample& sparkle() { return g_sparkle; }

}  // namespace bell
