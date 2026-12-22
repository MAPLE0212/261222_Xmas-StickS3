// 加速度から「振った」を検出する
#pragma once
#include <stdint.h>

class ShakeDetector {
 public:
  enum Result : uint8_t {
    NONE  = 0,
    ONSET = 1,   // 振り始めを検出した (すぐ鈴を鳴らす)
    FINAL = 2,   // ピークが確定した (強振りかどうか分かる → 判定する)
  };

  // level: 0=にぶい 1=ふつう 2=びんかん
  void setSensitivity(int level);
  int  sensitivity() const { return level_; }

  // 加速度 (g) を入れる。戻り値は Result のビット和。
  uint8_t feed(float ax, float ay, float az, uint32_t nowUs);

  // FINAL のときの結果
  uint32_t onsetUs() const { return onsetUs_; }
  float    peak() const { return peak_; }
  bool     strong() const { return peak_ >= strongTh_; }

  // 設定画面のメーター用 (|a|-1g を少しずつ下げた値)
  float meter() const { return meter_; }
  float threshold() const { return th_; }
  float strongThreshold() const { return strongTh_; }

 private:
  int      level_    = 1;
  float    th_       = 1.1f;
  float    strongTh_ = 2.8f;
  bool     armed_    = true;
  bool     tracking_ = false;
  uint32_t onsetUs_  = 0;
  uint32_t lastOnsetUs_ = 0;
  float    peak_     = 0;
  float    meter_    = 0;
};
