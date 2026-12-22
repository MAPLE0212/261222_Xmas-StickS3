// スマホアプリ (Even G2 表示) とつなぐ BLE リンク
//
// サービス   : 7e1a0001-5a17-4c3b-9d2e-58ad1c0ffee0
//   CMD (write)  7e1a0002-... スマホ → StickS3
//   EVT (notify) 7e1a0003-... StickS3 → スマホ
//
// パケット (リトルエンディアン)
//   スマホ → StickS3
//     0x01 PING  : u8 type, u32 seq
//     0x02 START : u8 type, u32 songZeroUs (StickS3 の micros で「曲の0秒が聞こえる時刻」),
//                  i16 inputOffsetMs, u8 flags (bit0 = StickS3 で音楽を鳴らす)
//     0x03 STOP  : u8 type
//   StickS3 → スマホ
//     0x81 PONG  : u8 type, u32 seq, u32 stickUs
//     0x82 SHAKE : u8 type, u32 onsetUs, u16 peak (0.01g), u8 strong (判定に使う確定イベント)
//     0x83 ONSET : u8 type, u32 onsetUs (振った瞬間。表示を光らせる用)
#pragma once
#include <stdint.h>

// 1 = スマホ連携あり (既定)。standalone/ のビルドでは 0 にして BLE を外す
#ifndef XMAS_PHONE_LINK
#define XMAS_PHONE_LINK 1
#endif

namespace phonelink {

constexpr uint8_t CMD_PING  = 0x01;
constexpr uint8_t CMD_START = 0x02;
constexpr uint8_t CMD_STOP  = 0x03;
constexpr uint8_t CMD_VOLUME = 0x04;  // u8 level (0 = ミュート .. VOLUME_LEVELS-1)
constexpr uint8_t EVT_PONG  = 0x81;
constexpr uint8_t EVT_SHAKE = 0x82;
constexpr uint8_t EVT_ONSET = 0x83;
constexpr uint8_t EVT_VOLUME = 0x84;  // u8 level, u8 levels
constexpr uint8_t VOLUME_QUERY = 0xFF; // CMD_VOLUME にこれを送ると、いまの音量を返す

constexpr uint8_t START_FLAG_STICK_MUSIC = 0x01;
constexpr uint8_t START_FLAG_EASY        = 0x02;  // やさしい譜面で遊ぶ

struct Command {
  uint8_t  type;
  uint32_t seq;           // PING
  uint32_t receivedUs;    // PING を受けた時刻
  uint32_t songZeroUs;    // START
  int16_t  inputOffsetMs; // START
  uint8_t  flags;         // START / VOLUME のときは音量の段階
};

#if XMAS_PHONE_LINK
void begin(const char* name);
bool connected();

// BLE のタスクから来たコマンドを取り出す (メインタスクで呼ぶ)
bool poll(Command& out);

void sendPong(uint32_t seq, uint32_t stickUs);
void sendShake(uint32_t onsetUs, float peakG, bool strong);
void sendOnset(uint32_t onsetUs);
void sendVolume(uint8_t level, uint8_t levels);

#else
// StickS3 単体版 (standalone/) では BLE を入れない。呼び出し側はそのままで何もしない
inline void begin(const char*) {}
inline bool connected() { return false; }
inline bool poll(Command&) { return false; }
inline void sendPong(uint32_t, uint32_t) {}
inline void sendShake(uint32_t, float, bool) {}
inline void sendOnset(uint32_t) {}
inline void sendVolume(uint8_t, uint8_t) {}
#endif

}  // namespace phonelink
