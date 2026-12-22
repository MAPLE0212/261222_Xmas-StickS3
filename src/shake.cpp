#include "shake.h"

#include <math.h>

namespace {
// 振りとみなす |a|-1g のしきい値と、強振りのしきい値 (g)
const float kThreshold[3] = {1.6f, 1.1f, 0.7f};
const float kStrong[3]    = {3.6f, 2.8f, 2.2f};

constexpr uint32_t kRefractoryUs = 90000;   // 8分の連打 (208ms) より十分短い
constexpr uint32_t kPeakWindowUs = 45000;   // 振り始めからこの間の最大値を見る
constexpr uint32_t kRearmUs      = 260000;  // 下がりきらなくても、この時間で次を受け付ける
}  // namespace

void ShakeDetector::setSensitivity(int level) {
  if (level < 0) level = 0;
  if (level > 2) level = 2;
  level_    = level;
  th_       = kThreshold[level];
  strongTh_ = kStrong[level];
}

uint8_t ShakeDetector::feed(float ax, float ay, float az, uint32_t nowUs) {
  float   dyn = sqrtf(ax * ax + ay * ay + az * az) - 1.0f;   // 向きに関係なく大きさで見る
  uint8_t res = NONE;

  meter_ = fmaxf(dyn, meter_ * 0.97f);

  if (tracking_) {
    if (dyn > peak_) peak_ = dyn;
    if (nowUs - onsetUs_ >= kPeakWindowUs) {
      tracking_ = false;
      res |= FINAL;
    }
  }

  if (!armed_) {
    if (dyn < th_ * 0.5f || nowUs - lastOnsetUs_ > kRearmUs) armed_ = true;
  }

  if (!(res & FINAL) && armed_ && !tracking_ && dyn > th_ && nowUs - lastOnsetUs_ > kRefractoryUs) {
    armed_       = false;
    tracking_    = true;
    onsetUs_     = nowUs;
    lastOnsetUs_ = nowUs;
    peak_        = dyn;
    res |= ONSET;
  }
  return res;
}
