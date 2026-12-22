#include "ui.h"

#include <M5Unified.h>
#include <math.h>

#include "game.h"
#include "music.h"
#include "shake.h"

namespace ui {
namespace {

constexpr int W = 135;
constexpr int H = 240;

// レーン
constexpr int   LANE_X   = 67;
constexpr int   LANE_W   = 64;
constexpr int   JUDGE_Y  = 190;
constexpr float SPEED    = 0.15f;   // px / ms (8分音符 = 31px)
constexpr int   TOP_Y    = 20;

constexpr uint16_t rgb(uint8_t r, uint8_t g, uint8_t b) {
  return (uint16_t)(((r & 0xF8) << 8) | ((g & 0xFC) << 3) | (b >> 3));
}

const uint16_t C_BG_TOP   = rgb(8, 14, 42);
const uint16_t C_LANE     = rgb(18, 30, 70);
const uint16_t C_LANE_EDGE= rgb(52, 74, 140);
const uint16_t C_WHITE    = rgb(255, 255, 255);
const uint16_t C_SNOW     = rgb(220, 232, 255);
const uint16_t C_GOLD     = rgb(255, 204, 51);
const uint16_t C_GOLD_HI  = rgb(255, 244, 176);
const uint16_t C_GOLD_DK  = rgb(170, 110, 0);
const uint16_t C_RED      = rgb(232, 50, 60);
const uint16_t C_RED_DK   = rgb(140, 20, 30);
const uint16_t C_GREEN    = rgb(40, 170, 80);
const uint16_t C_GREEN_HI = rgb(150, 230, 160);
const uint16_t C_GREEN_DK = rgb(20, 90, 45);
const uint16_t C_CYAN     = rgb(90, 220, 255);
const uint16_t C_GRAY     = rgb(130, 140, 160);
const uint16_t C_DIM      = rgb(60, 86, 150);
const uint16_t C_TEXT_DIM = rgb(160, 175, 210);

M5Canvas canvas(&M5.Display);

UiState*             g_state = nullptr;
const Game*          g_game  = nullptr;
const ShakeDetector* g_shake = nullptr;

// ---------------------------------------------------------------- 雪
struct Flake {
  float x, y, vy, phase;
  uint8_t size;
};
constexpr int NFLAKES = 26;
Flake         flakes[NFLAKES];

uint32_t g_rnd = 0x1234567;
float    frand() {
  g_rnd ^= g_rnd << 13;
  g_rnd ^= g_rnd >> 17;
  g_rnd ^= g_rnd << 5;
  return (g_rnd & 0xFFFFFF) / 16777216.0f;
}

void initSnow() {
  for (auto& f : flakes) {
    f.x     = frand() * W;
    f.y     = frand() * H;
    f.vy    = 8 + frand() * 18;
    f.phase = frand() * 6.28f;
    f.size  = frand() < 0.25f ? 2 : 1;
  }
}

void drawBackground(float dt, uint32_t nowMs) {
  for (int y = 0; y < H; ++y) {
    float    t = (float)y / H;
    uint8_t  r = 8 + (uint8_t)(18 * t), g = 14 + (uint8_t)(26 * t), b = 42 + (uint8_t)(46 * t);
    canvas.drawFastHLine(0, y, W, rgb(r, g, b));
  }
  for (auto& f : flakes) {
    f.y += f.vy * dt;
    if (f.y > H + 2) {
      f.y = -2;
      f.x = frand() * W;
    }
    float x = f.x + sinf(nowMs * 0.0012f + f.phase) * 4;
    if (f.size == 1) canvas.drawPixel((int)x, (int)f.y, C_SNOW);
    else canvas.fillCircle((int)x, (int)f.y, 1, C_SNOW);
  }
}

// ---------------------------------------------------------------- 部品
void textJa(const char* s, int x, int y, uint16_t color, textdatum_t datum = middle_center, float size = 1.0f) {
  canvas.setFont(&fonts::lgfxJapanGothicP_16);
  canvas.setTextSize(size);
  canvas.setTextDatum(datum);
  canvas.setTextColor(color);
  canvas.drawString(s, x, y);
  canvas.setTextSize(1);
}

void text(const char* s, int x, int y, uint16_t color, const lgfx::IFont* font, textdatum_t datum = middle_center,
          float size = 1.0f) {
  canvas.setFont(font);
  canvas.setTextSize(size);
  canvas.setTextDatum(datum);
  canvas.setTextColor(color);
  canvas.drawString(s, x, y);
  canvas.setTextSize(1);
}

void drawBell(int x, int y, int r, uint16_t body, uint16_t hi, uint16_t dark) {
  canvas.fillCircle(x, y, r, dark);
  canvas.fillCircle(x, y, r - 2, body);
  canvas.fillCircle(x - r / 3, y - r / 3, r / 3, hi);
  canvas.fillRect(x - r / 2, y + r / 3, r, 2, dark);   // 鈴の割れ目
  canvas.fillCircle(x, y + r / 2, 2, dark);
}

void drawTree(int cx, int top, uint32_t nowMs, bool burst) {
  const uint16_t g1 = rgb(30, 130, 60), g2 = rgb(20, 100, 45);
  canvas.fillRect(cx - 6, top + 92, 12, 14, rgb(110, 70, 40));
  canvas.fillTriangle(cx, top + 44, cx - 44, top + 96, cx + 44, top + 96, g2);
  canvas.fillTriangle(cx, top + 24, cx - 35, top + 70, cx + 35, top + 70, g1);
  canvas.fillTriangle(cx, top + 6, cx - 25, top + 44, cx + 25, top + 44, g2);
  // 星
  float a = nowMs * 0.002f;
  for (int i = 0; i < 5; ++i) {
    float t0 = a + i * 1.2566f;
    canvas.fillTriangle(cx, top + 4, cx + (int)(cosf(t0) * 9), top + 4 + (int)(sinf(t0) * 9),
                        cx + (int)(cosf(t0 + 0.4f) * 4), top + 4 + (int)(sinf(t0 + 0.4f) * 4), C_GOLD);
  }
  // オーナメント
  static const int8_t ox[] = {-12, 10, -20, 4, 22, -28, -6, 16, 30};
  static const int8_t oy[] = {30, 38, 56, 52, 62, 84, 78, 88, 90};
  static const uint16_t oc[] = {C_RED, C_GOLD, C_CYAN, C_RED, C_WHITE, C_GOLD, C_RED, C_CYAN, C_GOLD};
  for (int i = 0; i < 9; ++i) {
    bool on = burst || ((nowMs / 300 + i) % 3 != 0);
    canvas.fillCircle(cx + ox[i], top + oy[i], 3, on ? oc[i] : C_DIM);
  }
}

void drawProgressBar(int x, int y, int w, int h, float p, uint16_t fg, uint16_t bg) {
  if (p < 0) p = 0;
  if (p > 1) p = 1;
  canvas.fillRect(x, y, w, h, bg);
  canvas.fillRect(x, y, (int)(w * p), h, fg);
}

// ---------------------------------------------------------------- 各画面
void drawLoading(uint32_t nowMs) {
  drawTree(LANE_X, 40, nowMs, false);
  textJa("じゅんび中…", W / 2, 170, C_WHITE);
  drawProgressBar(17, 190, W - 34, 6, g_state->loadProgress, C_GOLD, C_DIM);
  if (!g_state->audioOk) textJa("メモリ不足", W / 2, 215, C_RED);
}

void drawTitle(uint32_t nowMs) {
  text("Merry", W / 2, 16, C_WHITE, &fonts::FreeSerifBoldItalic12pt7b);
  text("Xmas!", W / 2, 40, C_GOLD, &fonts::FreeSerifBoldItalic12pt7b);
  bool burst = nowMs - g_state->lastShakeMs < 250;
  drawTree(LANE_X, 54, nowMs, burst);
  if (g_state->linkConnected) textJa("スマホと接続中", W / 2, 176, C_CYAN);
  else textJa("振ってシャンシャン", W / 2, 176, C_WHITE);
  if ((nowMs / 500) % 2 == 0) textJa("A: スタート", W / 2, 200, C_GOLD);
  textJa("B: せってい", W / 2, 220, C_TEXT_DIM);
  char buf[24];
  if (g_state->difficulty == 1) {
    // やさしいときは、いちばん下にそれとわかるように出す (ハイスコアも別)
    snprintf(buf, sizeof(buf), "やさしい BEST %lu", (unsigned long)g_state->bestScore);
    textJa(buf, W / 2, 234, C_GREEN_HI, middle_center, 0.75f);
  } else {
    snprintf(buf, sizeof(buf), "BEST %lu", (unsigned long)g_state->bestScore);
    text(buf, W / 2, 236, C_DIM, &fonts::Font0, bottom_center);
  }
}

void drawSettings(uint32_t nowMs) {
  textJa("せってい", W / 2, 14, C_GOLD);
  static const char* SENS[] = {"にぶい", "ふつう", "びんかん"};
  // 並びは main.cpp の SettingItem と同じ
  char lines[4][32];
  snprintf(lines[0], 32, "むずかしさ: %s", g_state->difficulty == 1 ? "やさしい" : "ふつう");
  snprintf(lines[1], 32, "感度: %s", SENS[g_state->sensitivity]);
  if (g_state->volumeLevel == 0) snprintf(lines[2], 32, "音量: ミュート");
  else snprintf(lines[2], 32, "音量: %d/%d", g_state->volumeLevel, VOLUME_LEVELS - 1);
  snprintf(lines[3], 32, "ずれ: %+dms", g_state->offsetMs);
  for (int i = 0; i < 4; ++i) {
    int  y   = 38 + i * 23;
    bool sel = g_state->settingsItem == i;
    if (sel) canvas.fillRoundRect(4, y - 11, W - 8, 22, 5, C_LANE_EDGE);
    textJa(lines[i], 10, y, sel ? C_WHITE : C_TEXT_DIM, middle_left);
  }

  // 振りの強さメーター
  textJa("振ってためす", W / 2, 132, C_WHITE);
  const int   mx = 10, my = 146, mw = W - 20, mh = 12;
  const float full = 5.0f;   // g
  float       m    = g_shake->meter();
  uint16_t    col  = m >= g_shake->strongThreshold() ? C_RED : m >= g_shake->threshold() ? C_GOLD : C_CYAN;
  drawProgressBar(mx, my, mw, mh, m / full, col, C_LANE);
  int tx = mx + (int)(mw * g_shake->threshold() / full);
  int sx = mx + (int)(mw * g_shake->strongThreshold() / full);
  canvas.drawFastVLine(tx, my - 3, mh + 6, C_GOLD);
  canvas.drawFastVLine(sx, my - 3, mh + 6, C_RED);
  text("shake", tx, my + mh + 4, C_GOLD, &fonts::Font0, top_center);
  text("STRONG", sx, my + mh + 4, C_RED, &fonts::Font0, top_center);
  if (nowMs - g_state->lastShakeMs < 200) drawBell(W / 2, 190, 9, C_GOLD, C_GOLD_HI, C_GOLD_DK);

  textJa("A:かえる B:つぎ", W / 2, 214, C_TEXT_DIM);
  textJa("B長押し:もどる", W / 2, 232, C_TEXT_DIM);
}

// 歌詞: いまの行を出し、歌ったところを金色にする
void drawLyrics(float nowTick) {
  const int n = music::syllableCount();
  int       cur = -1;
  for (int i = 0; i < n; ++i) {
    if (music::syllable(i).tick <= nowTick + 0.6f) cur = i;   // 少しだけ先に次の行を出す
    else break;
  }
  if (cur < 0) return;
  // 行の先頭を探す
  int start = cur;
  while (start > 0 && !(music::syllable(start - 1).flags & music::SYL_LINE_END)) --start;
  canvas.setFont(&fonts::Font2);
  canvas.setTextSize(1);
  canvas.setTextDatum(top_left);
  const int left = 4, right = W - 4, lineH = 15;
  int       x = left, y = 208, row = 0;
  int       i = start;
  while (i < n && row < 2) {
    // 単語をまとめて幅を測る
    int  j = i;
    int  wordW = 0;
    char word[32];
    word[0] = 0;
    while (j < n) {
      strncat(word, music::syllable(j).text, sizeof(word) - strlen(word) - 1);
      bool end = music::syllable(j).flags & (music::SYL_WORD_END | music::SYL_LINE_END);
      ++j;
      if (end) break;
    }
    wordW = canvas.textWidth(word);
    if (x + wordW > right && x > left) {
      x = left;
      y += lineH;
      if (++row >= 2) break;
    }
    // 音節ごとに色を変えて描く
    for (int k = i; k < j; ++k) {
      const auto& s = music::syllable(k);
      canvas.setTextColor(s.tick <= nowTick ? C_GOLD : C_TEXT_DIM);
      canvas.drawString(s.text, x, y);
      x += canvas.textWidth(s.text);
    }
    x += 4;
    bool lineEnd = music::syllable(j - 1).flags & music::SYL_LINE_END;
    i = j;
    if (lineEnd) break;
  }
}

void drawNotes(float songMs, uint32_t nowMs) {
  const auto& notes = g_game->notes();
  const int   active = g_game->activeHoldIndex();
  for (int idx = (int)notes.size() - 1; idx >= 0; --idx) {   // 奥 (後のノーツ) から描く
    const Note& n  = notes[idx];
    float       y  = JUDGE_Y - (n.tMs - songMs) * SPEED;
    float       ye = JUDGE_Y - (n.endMs - songMs) * SPEED;
    if (ye > H + 20 || y < TOP_Y - 30) continue;

    if (n.type == NOTE_HOLD) {
      if (n.judge != J_NONE) continue;
      bool  isActive = idx == active;
      float head     = isActive ? fminf(y, JUDGE_Y) : y;
      int   top      = (int)fmaxf(ye, TOP_Y);
      int   bottom   = (int)head;
      if (bottom > top) {
        canvas.fillRoundRect(LANE_X - 11, top, 22, bottom - top, 6, C_GREEN_DK);
        canvas.fillRect(LANE_X - 9, top, 18, bottom - top, C_GREEN);
        // キャンディのしま模様 (時間で流れる)
        int off = (int)(songMs * SPEED) % 12;
        for (int sy = top - 12 + off; sy < bottom; sy += 12) {
          int a = sy < top ? top : sy;
          int b = sy + 5 > bottom ? bottom : sy + 5;
          if (b > a) canvas.fillRect(LANE_X - 9, a, 18, b - a, C_GREEN_HI);
        }
      }
      if (head > TOP_Y - 14) {
        int r = isActive ? 14 + (int)(3 * sinf(nowMs * 0.03f)) : 13;
        canvas.fillCircle(LANE_X, (int)head, r, C_GREEN_DK);
        canvas.fillCircle(LANE_X, (int)head, r - 2, C_GREEN);
        textJa("シャカ", LANE_X, (int)head, C_WHITE, middle_center, 0.7f);
      }
      continue;
    }

    if (n.judge != J_NONE) continue;
    if (y < TOP_Y - 16 || y > H + 16) continue;
    if (n.type == NOTE_STRONG) {
      int pulse = (int)(2 * sinf(nowMs * 0.02f));
      canvas.drawCircle(LANE_X, (int)y, 17 + pulse, C_RED);
      canvas.fillCircle(LANE_X, (int)y, 14, C_RED_DK);
      canvas.fillCircle(LANE_X, (int)y, 12, C_RED);
      canvas.fillCircle(LANE_X - 4, (int)y - 4, 3, rgb(255, 150, 150));
      text("!", LANE_X, (int)y + 1, C_WHITE, &fonts::FreeSansBold9pt7b);
    } else {
      drawBell(LANE_X, (int)y, 10, C_GOLD, C_GOLD_HI, C_GOLD_DK);
    }
  }
}

void drawJudgeLine(uint32_t nowMs) {
  canvas.drawFastHLine(LANE_X - LANE_W / 2, JUDGE_Y, LANE_W, C_GOLD_DK);
  uint32_t since = nowMs - g_state->lastShakeMs;
  if (since < 160) {
    int r = 14 + (int)(since * 0.12f);
    canvas.drawCircle(LANE_X, JUDGE_Y, r, C_GOLD_HI);
    canvas.drawCircle(LANE_X, JUDGE_Y, r + 1, C_GOLD);
  }
  uint32_t ss = nowMs - g_state->lastStrongMs;
  if (ss < 260) {
    int r = 18 + (int)(ss * 0.15f);
    canvas.drawCircle(LANE_X, JUDGE_Y, r, C_RED);
    canvas.drawCircle(LANE_X, JUDGE_Y, r + 2, C_RED);
  }
  canvas.drawCircle(LANE_X, JUDGE_Y, 14, C_WHITE);
  canvas.drawCircle(LANE_X, JUDGE_Y, 15, C_GOLD);
}

void drawJudgePopup(uint32_t nowMs) {
  const GameEvent& e = g_game->lastEvent();
  if (g_game->eventSeq() == 0) return;
  uint32_t age = nowMs - e.atMs;
  if (age > 500) return;
  const char* s;
  uint16_t    c;
  switch (e.judge) {
    case J_PERFECT: s = "PERFECT"; c = C_GOLD; break;
    case J_GREAT:   s = "GREAT";   c = C_CYAN; break;
    case J_GOOD:    s = "GOOD";    c = C_GREEN_HI; break;
    default:        s = "MISS";    c = C_GRAY; break;
  }
  float size = age < 80 ? 1.0f + (80 - age) / 160.0f : 1.0f;
  int   y    = 152 - (int)(age / 40);
  text(s, LANE_X, y, c, &fonts::FreeSansBold9pt7b, middle_center, size);
  if (e.strong) text("STRONG!", LANE_X, y - 18, C_RED, &fonts::Font2);
}

void drawPlay(uint32_t nowMs) {
  float songMs = songMsAt(*g_state, micros()) + DISPLAY_LEAD_MS;
  float tick   = songMs / music::TICK_MS;

  // レーン
  canvas.fillRect(LANE_X - LANE_W / 2, TOP_Y, LANE_W, H - TOP_Y, C_LANE);
  canvas.drawFastVLine(LANE_X - LANE_W / 2, TOP_Y, H - TOP_Y, C_LANE_EDGE);
  canvas.drawFastVLine(LANE_X + LANE_W / 2, TOP_Y, H - TOP_Y, C_LANE_EDGE);
  // 小節線
  float firstBar = floorf((songMs - 400) / (music::TICK_MS * 6));
  for (int b = (int)firstBar; b < firstBar + 6; ++b) {
    float y = JUDGE_Y - (b * 6 * music::TICK_MS - songMs) * SPEED;
    if (y > TOP_Y && y < JUDGE_Y) canvas.drawFastHLine(LANE_X - LANE_W / 2, (int)y, LANE_W, C_LANE_EDGE);
  }

  // コンボ (レーンの奥に大きく)
  int combo = g_game->combo();
  if (combo >= 5) {
    char buf[12];
    snprintf(buf, sizeof(buf), "%d", combo);
    text(buf, LANE_X, 92, C_DIM, &fonts::Font4, middle_center, 1.5f);
    text("COMBO", LANE_X, 116, C_DIM, &fonts::Font0);
  }

  // カウントダウン (イントロ2小節目)
  if (tick >= 6 && tick < 15) {
    const char* cd = tick < 8 ? "3" : tick < 10 ? "2" : tick < 12 ? "1" : "GO!";
    text(cd, LANE_X, 60, C_WHITE, &fonts::Font4, middle_center, 1.6f);
  }

  drawJudgeLine(nowMs);
  drawNotes(songMs, nowMs);

  // シャカシャカ中
  int hi = g_game->activeHoldIndex();
  if (hi >= 0) {
    const Note& h = g_game->notes()[hi];
    if (songMs >= h.tMs - 90) {
      float wob = sinf(nowMs * 0.05f) * 4;
      textJa("シャカシャカ!", LANE_X + (int)wob, 150, C_GREEN_HI);
      float p = (float)h.holdHits / (h.holdNeed ? h.holdNeed : 1);
      drawProgressBar(LANE_X - 24, 162, 48, 4, p, C_GREEN_HI, C_GREEN_DK);
    }
  } else {
    drawJudgePopup(nowMs);
  }

  // 上のスコア
  canvas.fillRect(0, 0, W, TOP_Y, C_BG_TOP);
  canvas.drawFastHLine(0, TOP_Y - 1, W, C_LANE_EDGE);
  char buf[24];
  snprintf(buf, sizeof(buf), "%d", g_game->score());
  text(buf, 4, TOP_Y / 2, C_WHITE, &fonts::Font2, middle_left);
  if (combo > 0) {
    snprintf(buf, sizeof(buf), "x%d", combo);
    text(buf, W - 4, TOP_Y / 2, C_GOLD, &fonts::Font2, middle_right);
  }

  // 歌詞
  canvas.fillRect(0, 204, W, 34, C_BG_TOP);
  drawLyrics(tick);

  // 進み具合
  float total = music::tickToMs(music::TOTAL_TICKS);
  drawProgressBar(0, H - 2, W, 2, songMs / total, C_RED, C_LANE);
}

void drawResult(uint32_t nowMs) {
  text("RESULT", W / 2, 14, C_GOLD, &fonts::FreeSansBold9pt7b);
  char r = g_game->rank();
  uint16_t rc = r == 'S' ? C_GOLD : r == 'A' ? C_RED : r == 'B' ? C_GREEN_HI : r == 'C' ? C_CYAN : C_GRAY;
  char rs[2] = {r, 0};
  text(rs, W / 2, 58, rc, &fonts::FreeSansBold24pt7b);

  char buf[32];
  snprintf(buf, sizeof(buf), "%d", g_game->score());
  text(buf, W / 2, 98, C_WHITE, &fonts::Font4);
  if (g_state->newBest && (nowMs / 300) % 2 == 0) text("NEW BEST!", W / 2, 116, C_GOLD, &fonts::Font2);

  static const char* NAMES[] = {"", "PERFECT", "GREAT", "GOOD", "MISS"};
  static const uint16_t COLS[] = {0, C_GOLD, C_CYAN, C_GREEN_HI, C_GRAY};
  for (int j = J_PERFECT; j <= J_MISS; ++j) {
    int y = 134 + (j - 1) * 15;
    text(NAMES[j], 14, y, COLS[j], &fonts::Font2, middle_left);
    snprintf(buf, sizeof(buf), "%d", g_game->count((Judge)j));
    text(buf, W - 14, y, C_WHITE, &fonts::Font2, middle_right);
  }
  snprintf(buf, sizeof(buf), "MAX COMBO %d", g_game->maxCombo());
  text(buf, W / 2, 200, C_TEXT_DIM, &fonts::Font2);
  if (g_game->fullCombo() && (nowMs / 250) % 2 == 0) text("FULL COMBO!", W / 2, 216, C_GOLD, &fonts::Font2);
  textJa("A: もどる", W / 2, 232, C_TEXT_DIM);
}

// 音量を変えたあと 1.2 秒だけ、上のほうに出す (設定画面は一覧に出ているので出さない)
void drawVolumeOverlay(uint32_t nowMs) {
  if (g_state->volumeShownMs == 0 || g_state->scene == SCENE_SETTINGS) return;
  if (nowMs - g_state->volumeShownMs > 1200) return;
  const int x = 8, y = 30, w = W - 16, h = 34;
  canvas.fillRoundRect(x, y, w, h, 6, C_BG_TOP);
  canvas.drawRoundRect(x, y, w, h, 6, C_GOLD);
  int lv = g_state->volumeLevel;
  if (lv == 0) {
    textJa("音量: ミュート", W / 2, y + h / 2, C_WHITE);
    return;
  }
  textJa("音量", x + 22, y + h / 2, C_WHITE);
  const int bx = x + 44, bw = 12, gap = 3, maxLv = VOLUME_LEVELS - 1;
  for (int i = 0; i < maxLv; ++i) {
    int bh = 8 + i * 3;
    int by = y + h - 7 - bh;
    uint16_t c = i < lv ? C_GOLD : C_LANE;
    canvas.fillRect(bx + i * (bw + gap), by, bw, bh, c);
  }
}

void renderTask(void*) {
  uint32_t last = millis();
  for (;;) {
    uint32_t now = millis();
    float    dt  = (now - last) / 1000.0f;
    last         = now;

    drawBackground(dt, now);
    switch (g_state->scene) {
      case SCENE_LOADING:  drawLoading(now); break;
      case SCENE_TITLE:    drawTitle(now); break;
      case SCENE_SETTINGS: drawSettings(now); break;
      case SCENE_PLAY:     drawPlay(now); break;
      case SCENE_RESULT:   drawResult(now); break;
    }
    drawVolumeOverlay(now);
    canvas.pushSprite(0, 0);

    uint32_t spent = millis() - now;
    vTaskDelay(pdMS_TO_TICKS(spent < 16 ? 16 - spent : 1));
  }
}

}  // namespace

float songMsAt(const UiState& s, uint32_t us) {
  return (int32_t)(us - s.startUs) / 1000.0f - AUDIO_LATENCY_MS;
}

void begin() {
  canvas.setColorDepth(16);
  canvas.setPsram(false);
  canvas.createSprite(W, H);
  initSnow();
}

void startTask(UiState* state, const Game* game, const ShakeDetector* shake) {
  g_state = state;
  g_game  = game;
  g_shake = shake;
  xTaskCreatePinnedToCore(renderTask, "render", 8192, nullptr, 1, nullptr, 0);
}

}  // namespace ui
