// 鈴の音 (シャン) の合成
#pragma once
#include <stddef.h>
#include <stdint.h>

namespace bell {

struct Sample {
  int16_t* data = nullptr;
  size_t   len  = 0;
};

constexpr int NORMAL_VARIANTS = 4;   // 毎回同じ音にならないように数種類作る
constexpr int STRONG_VARIANTS = 2;

bool init();
const Sample& normal(int i);
const Sample& strong(int i);
const Sample& sparkle();   // コンボやリザルトのキラキラ

}  // namespace bell
