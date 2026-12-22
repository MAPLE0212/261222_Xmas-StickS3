#include "game.h"

#include <math.h>
#include <string.h>

#include "music.h"

namespace {

// 譜面: 1小節 = 6文字 (8分音符ごと)。小節は '|' で区切る。
//   o = 振る   O = 強く振る   H = シャカシャカ (後ろの '-' の分だけ続く)   . = 休み
// 小節番号は music.h の BAR_* と対応している。
const char* const CHART =
  // イントロ (0-3)。3小節目の最後がアウフタクト「We」
  "......|......|o.....|o.o.o.|"
  // 1番 (4-11)  We wish you a merry Christmas...
  "o...o.|o.o.o.|o...o.|o.o.o.|o.oooo|o.o.oo|o.o.o.|O...o.|"
  // サビ1 (12-19)  Good tidings we bring~ ...
  "o.o.o.|H---o.|o.o.o.|H---o.|o.o.o.|O.o.oo|o.o.o.|O...o.|"
  // 2番 (20-27) 歌詞の音節ぜんぶ
  "o.oooo|o.o.o.|o.oooo|o.o.o.|o.oooo|o.o.oo|o.o.o.|O...o.|"
  // サビ2 (28-35) 裏拍の連打が増える
  "ooooo.|H---o.|ooooo.|H---o.|oooooo|O.o.oo|o.o.o.|O.....|"
  // 転調のつなぎ (36)
  "H---o.|"
  // ラスト (37-44) 1音上げ、強振り多め。最後は2小節シャカシャカ
  "O.oooo|o.o.o.|O.oooo|o.o.o.|O.oooo|o.o.oo|o.o.o.|H-----|"
  "------|O.....|";

// やさしい: 8分音符の連打をなくし、拍の頭を中心にした半分くらいの密度。
// シャカシャカの直後のノーツは外し、強振りは最後の 1 つだけ (弱く振っても OK)。
// 一番近いノーツどうしでも 2 ティック (約 417ms) 空くので、広い判定でも取り合わない。
const char* const CHART_EASY =
  // イントロ (0-3)
  "......|......|o.....|o...o.|"
  // 1番 (4-11)
  "o...o.|o...o.|o...o.|o...o.|o...o.|o...o.|o.o.o.|o.....|"
  // サビ1 (12-19)
  "o.o.o.|H---..|o.o.o.|H---..|o...o.|o...o.|o.o.o.|o.....|"
  // 2番 (20-27)
  "o...o.|o.o.o.|o...o.|o.o.o.|o...o.|o...o.|o.o.o.|o.....|"
  // サビ2 (28-35)
  "o.o.o.|H---..|o.o.o.|H---..|o.o.o.|o...o.|o.o.o.|o.....|"
  // 転調のつなぎ (36)
  "H---..|"
  // ラスト (37-46)
  "o...o.|o.o.o.|o...o.|o.o.o.|o...o.|o...o.|o.o.o.|H-----|"
  "------|O.....|";

constexpr float HOLD_START_EARLY = 90.0f;  // HOLD はこれだけ早く振り始めてもよい
constexpr float HOLD_END_MARGIN  = 60.0f;  // 終わりの直後のノーツと取り合わない

}  // namespace

void Game::setDifficulty(Difficulty d) {
  diff_  = d < DIFF_COUNT ? d : DIFF_NORMAL;
  rules_ = diff_ == DIFF_EASY ? RULES_EASY : RULES_NORMAL;
  buildChart();
  reset();
}

void Game::buildChart() {
  notes_.clear();
  const char* chart = diff_ == DIFF_EASY ? CHART_EASY : CHART;
  int tick = 0;
  int holdStart = -1;
  auto closeHold = [&](int endTick) {
    if (holdStart < 0) return;
    Note n;
    n.type     = NOTE_HOLD;
    n.tMs      = music::tickToMs(holdStart);
    n.endMs    = music::tickToMs(endTick);
    int len    = endTick - holdStart;
    n.holdNeed = (uint8_t)ceilf(len * rules_.holdRatio);
    notes_.push_back(n);
    holdStart = -1;
  };

  for (const char* p = chart; *p; ++p) {
    char c = *p;
    if (c == '|') continue;
    if (c != '-') closeHold(tick);
    if (c == 'o' || c == 'O') {
      Note n;
      n.type  = (c == 'O') ? NOTE_STRONG : NOTE_TAP;
      n.tMs   = music::tickToMs(tick);
      n.endMs = n.tMs;
      notes_.push_back(n);
    } else if (c == 'H') {
      holdStart = tick;
    }
    ++tick;
  }
  closeHold(tick);
}

void Game::reset() {
  for (auto& n : notes_) {
    n.judge    = J_NONE;
    n.holdHits = 0;
  }
  score_ = combo_ = maxCombo_ = judged_ = 0;
  memset(counts_, 0, sizeof(counts_));
  next_       = 0;
  activeHold_ = -1;
  last_       = GameEvent{};
  seq_        = 0;
  holdShakeSeq_ = 0;
}

void Game::apply(Note& n, Judge j, bool strong, bool hold, uint32_t nowMs) {
  n.judge = j;
  ++judged_;
  ++counts_[j];
  if (j == J_MISS) {
    combo_ = 0;
  } else {
    ++combo_;
    if (combo_ > maxCombo_) maxCombo_ = combo_;
    int base = (j == J_PERFECT) ? 300 : (j == J_GREAT) ? 200 : 100;
    if (strong && j == J_PERFECT) base += 100;
    score_ += base + (combo_ < 50 ? combo_ : 50) * 2;
  }
  last_.judge  = j;
  last_.strong = strong;
  last_.hold   = hold;
  last_.atMs   = nowMs;
  ++seq_;
}

void Game::update(float songMs, uint32_t nowMs) {
  activeHold_ = -1;
  for (int i = next_; i < (int)notes_.size(); ++i) {
    Note& n = notes_[i];
    if (n.tMs - rules_.good - HOLD_START_EARLY > songMs) break;   // まだ先
    if (n.judge != J_NONE) continue;

    if (n.type == NOTE_HOLD) {
      if (songMs >= n.endMs) {
        float r = (float)n.holdHits / (n.holdNeed ? n.holdNeed : 1);
        Judge j = r >= 1.0f ? J_PERFECT : r >= 0.66f ? J_GREAT : r >= 0.34f ? J_GOOD : J_MISS;
        apply(n, j, false, true, nowMs);
      } else if (songMs >= n.tMs - HOLD_START_EARLY) {
        activeHold_ = i;
      }
    } else if (songMs > n.tMs + rules_.good) {
      apply(n, J_MISS, false, false, nowMs);
    }
  }
  while (next_ < (int)notes_.size() && notes_[next_].judge != J_NONE) ++next_;
}

bool Game::onShake(float songMs, bool strong, uint32_t nowMs) {
  // いちばん近い、まだ取っていない普通/強振りノーツ
  int   best   = -1;
  float bestDt = rules_.good + 1;
  for (int i = next_; i < (int)notes_.size(); ++i) {
    const Note& n = notes_[i];
    if (n.tMs - rules_.good > songMs) break;
    if (n.judge != J_NONE || n.type == NOTE_HOLD) continue;
    float dt = fabsf(songMs - n.tMs);
    if (dt <= rules_.good && dt < bestDt) {
      best   = i;
      bestDt = dt;
    }
  }
  if (best >= 0) {
    Note& n = notes_[best];
    Judge j = bestDt <= rules_.perfect ? J_PERFECT : bestDt <= rules_.great ? J_GREAT : J_GOOD;
    bool  strongHit = false;
    if (n.type == NOTE_STRONG) {
      if (strong) strongHit = true;
      else if (rules_.strongCap) j = J_GOOD;   // 強振りノーツを弱く振ったら GOOD どまり
    }
    apply(n, j, strongHit, false, nowMs);
    return true;
  }

  if (activeHold_ >= 0) {
    Note& h = notes_[activeHold_];
    if (songMs >= h.tMs - HOLD_START_EARLY && songMs <= h.endMs - HOLD_END_MARGIN) {
      if (h.holdHits < 255) ++h.holdHits;
      if (h.holdHits <= h.holdNeed + h.holdNeed / 2) score_ += 20;
      ++holdShakeSeq_;
      return true;
    }
  }
  return false;
}

float Game::accuracy() const {
  if (notes_.empty()) return 0;
  float s = counts_[J_PERFECT] * 1.0f + counts_[J_GREAT] * 0.7f + counts_[J_GOOD] * 0.4f;
  return s / notes_.size();
}

char Game::rank() const {
  float a = accuracy();
  if (a >= 0.95f) return 'S';
  if (a >= 0.85f) return 'A';
  if (a >= 0.70f) return 'B';
  if (a >= 0.50f) return 'C';
  return 'D';
}
