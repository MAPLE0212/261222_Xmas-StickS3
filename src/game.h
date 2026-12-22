// 譜面・判定・スコア
#pragma once
#include <stdint.h>

#include <vector>

enum NoteType : uint8_t { NOTE_TAP, NOTE_STRONG, NOTE_HOLD };
enum Judge : uint8_t { J_NONE, J_PERFECT, J_GREAT, J_GOOD, J_MISS };

struct Note {
  float    tMs;          // 曲頭からの時刻
  float    endMs;        // HOLD の終わり (それ以外は tMs と同じ)
  NoteType type;
  Judge    judge = J_NONE;
  uint8_t  holdHits = 0; // HOLD 中に振った回数
  uint8_t  holdNeed = 0; // HOLD で満点に必要な回数
};

enum Difficulty : uint8_t { DIFF_NORMAL, DIFF_EASY, DIFF_COUNT };

// 難易度ごとのルール
struct Rules {
  float perfect;    // 判定の幅 (ms)
  float great;
  float good;
  float holdRatio;  // シャカシャカで満点に必要な、8分音符あたりの振る回数
  bool  strongCap;  // 強振りノーツを弱く振ったら GOOD どまりにするか
};

// ふつう: 判定の幅は ±45 / ±90 / ±140 ms
constexpr Rules RULES_NORMAL = {45.0f, 90.0f, 140.0f, 0.75f, true};
// やさしい: ノーツは半分くらい、判定は広め、強振りは弱くても OK、シャカシャカも少なめでよい
constexpr Rules RULES_EASY   = {70.0f, 120.0f, 180.0f, 0.5f, false};

// 表示用の出来事 (判定の文字やエフェクト)
struct GameEvent {
  Judge    judge;
  bool     strong;     // 強振りノーツを強振りで取った
  bool     hold;       // HOLD の結果
  uint32_t atMs;       // millis()
};

class Game {
 public:
  // 難易度を選んで譜面を作り直す
  void setDifficulty(Difficulty d);
  Difficulty difficulty() const { return diff_; }
  const Rules& rules() const { return rules_; }

  void buildChart();
  void reset();

  // 曲の時刻を進める (見逃しや HOLD の終わりを処理する)
  void update(float songMs, uint32_t nowMs);

  // 振った。peak は強さ (g)。戻り値: true ならノーツを取った
  bool onShake(float songMs, bool strong, uint32_t nowMs);

  const std::vector<Note>& notes() const { return notes_; }
  int  score() const { return score_; }
  int  combo() const { return combo_; }
  int  maxCombo() const { return maxCombo_; }
  int  count(Judge j) const { return counts_[j]; }
  int  totalNotes() const { return (int)notes_.size(); }
  bool holdActive() const { return activeHold_ >= 0; }
  int  activeHoldIndex() const { return activeHold_; }
  float accuracy() const;   // 0..1
  char rank() const;
  bool fullCombo() const { return counts_[J_MISS] == 0 && judged_ == (int)notes_.size(); }

  // 表示側が読む最新の出来事 (seq が変わったら新しい)
  const GameEvent& lastEvent() const { return last_; }
  uint32_t eventSeq() const { return seq_; }
  uint32_t holdShakeSeq() const { return holdShakeSeq_; }

 private:
  void apply(Note& n, Judge j, bool strong, bool hold, uint32_t nowMs);

  std::vector<Note> notes_;
  Difficulty diff_ = DIFF_NORMAL;
  Rules rules_ = RULES_NORMAL;
  int  score_ = 0, combo_ = 0, maxCombo_ = 0, judged_ = 0;
  int  counts_[5] = {0};
  int  next_ = 0;          // まだ判定していない最初のノーツ
  int  activeHold_ = -1;
  GameEvent last_{};
  uint32_t seq_ = 0;
  uint32_t holdShakeSeq_ = 0;
};
