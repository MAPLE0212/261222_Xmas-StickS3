#include "music.h"

#include <Arduino.h>
#include <esp_heap_caps.h>
#include <math.h>
#include <string.h>

#include <vector>

namespace music {
namespace {

// ---------------------------------------------------------------- 楽譜
// MIDI ノート番号 (ト長調で書き、セクションごとに移調する)
enum : uint8_t {
  D4 = 62, E4 = 64, Fs4 = 66, G4 = 67, A4 = 69, B4 = 71, C5 = 72, D5 = 74,
};
constexpr uint8_t W = SYL_WORD_END;
constexpr uint8_t L = SYL_LINE_END;

struct MelNote {
  int8_t      t;     // セクション頭からの tick (負ならアウフタクト)
  uint8_t     len;   // tick
  uint8_t     midi;
  const char* syl;
  uint8_t     flags;
};

// 「We wish you a merry Christmas」(8小節 + アウフタクト)
const MelNote VERSE[] = {
  {-2, 2, D4, "We", W},
  {0, 2, G4, "wish", W}, {2, 1, G4, "you", W}, {3, 1, A4, "a", W}, {4, 1, G4, "mer", 0}, {5, 1, Fs4, "ry", W},
  {6, 2, E4, "Christ", 0}, {8, 2, E4, "mas,", W | L}, {10, 2, E4, "we", W},
  {12, 2, A4, "wish", W}, {14, 1, A4, "you", W}, {15, 1, B4, "a", W}, {16, 1, A4, "mer", 0}, {17, 1, G4, "ry", W},
  {18, 2, Fs4, "Christ", 0}, {20, 2, D4, "mas,", W | L}, {22, 2, D4, "we", W},
  {24, 2, B4, "wish", W}, {26, 1, B4, "you", W}, {27, 1, C5, "a", W}, {28, 1, B4, "mer", 0}, {29, 1, A4, "ry", W},
  {30, 2, G4, "Christ", 0}, {32, 2, E4, "mas", W | L}, {34, 1, D4, "and", W}, {35, 1, D4, "a", W},
  {36, 2, E4, "hap", 0}, {38, 2, A4, "py", W}, {40, 2, Fs4, "new", W},
  {42, 4, G4, "year!", W | L},
};

// 「Good tidings we bring」(サビ)
const MelNote CHORUS[] = {
  {-2, 2, D4, "Good", W},
  {0, 2, G4, "ti", 0}, {2, 2, G4, "dings", W}, {4, 2, G4, "we", W},
  {6, 4, Fs4, "bring", W}, {10, 2, Fs4, "to", W},
  {12, 2, G4, "you", W}, {14, 2, Fs4, "and", W}, {16, 2, E4, "your", W},
  {18, 4, D4, "kin.", W | L}, {22, 2, A4, "Good", W},
  {24, 2, B4, "ti", 0}, {26, 2, A4, "dings", W}, {28, 2, G4, "for", W},
  {30, 2, D5, "Christ", 0}, {32, 2, D4, "mas", W | L}, {34, 1, D4, "and", W}, {35, 1, D4, "a", W},
  {36, 2, E4, "hap", 0}, {38, 2, A4, "py", W}, {40, 2, Fs4, "new", W},
  {42, 4, G4, "year!", W | L},
};

enum ChordType : uint8_t { MAJ, MIN, DOM7 };
// 根音 (オクターブ3)
enum : uint8_t { rC = 48, rD = 50, rE = 52, rFs = 54, rG = 55, rA = 57, rB = 59 };

struct ChordEv {
  int8_t    t;
  uint8_t   root;
  ChordType type;
};

const ChordEv INTRO_CHORDS[] = {{0, rG, MAJ}, {6, rE, MIN}, {12, rC, MAJ}, {18, rD, DOM7}};
const ChordEv VERSE_CHORDS[] = {
  {0, rG, MAJ}, {6, rC, MAJ}, {12, rA, DOM7}, {18, rD, MAJ}, {24, rB, DOM7},
  {30, rE, MIN}, {36, rC, MAJ}, {40, rD, DOM7}, {42, rG, MAJ},
};
const ChordEv CHORUS_CHORDS[] = {
  {0, rG, MAJ}, {6, rD, MAJ}, {12, rA, DOM7}, {18, rD, MAJ}, {24, rG, MAJ},
  {30, rD, MAJ}, {36, rC, MAJ}, {40, rD, DOM7}, {42, rG, MAJ},
};
const ChordEv KEYUP_CHORDS[] = {{0, rD, DOM7}};  // +2 で E7 になる

// ---------------------------------------------------------------- 発音イベント
enum Voice : uint8_t { V_MELODY, V_CHORD, V_BASS, V_STAB };

struct Ev {
  int32_t start;   // サンプル
  int32_t length;  // サンプル (この後にリリース)
  float   freq;
  Voice   voice;
  float   gain;
};

std::vector<Ev>       g_events;
std::vector<Syllable> g_syllables;
int16_t*              g_pcm    = nullptr;
size_t                g_len    = 0;

int32_t tickToSample(float tick) {
  return (int32_t)lroundf(tick * TICK_MS * SAMPLE_RATE / 1000.0f);
}

float midiToFreq(float m) { return 440.0f * powf(2.0f, (m - 69.0f) / 12.0f); }

void addNote(float tick, float lenTicks, float midi, Voice v, float gain) {
  Ev e;
  e.start  = tickToSample(tick);
  e.length = tickToSample(lenTicks);
  e.freq   = midiToFreq(midi);
  e.voice  = v;
  e.gain   = gain;
  g_events.push_back(e);
}

void chordNotes(uint8_t root, ChordType type, int transpose, int out[4], int& n) {
  static const int MAJ_I[] = {0, 4, 7};
  static const int MIN_I[] = {0, 3, 7};
  static const int DOM_I[] = {0, 4, 7, 10};
  const int* iv = type == MAJ ? MAJ_I : type == MIN ? MIN_I : DOM_I;
  n             = type == DOM7 ? 4 : 3;
  for (int i = 0; i < n; ++i) {
    int m = root + 12 + iv[i] + transpose;
    while (m >= 72) m -= 12;   // 真ん中のドのあたりにまとめる
    while (m < 60) m += 12;
    out[i] = m;
  }
}

// 小節 bar の、tick 位置 t (0..5) で鳴っている和音
const ChordEv* chordAt(const ChordEv* chords, int n, int relTick) {
  const ChordEv* cur = &chords[0];
  for (int i = 0; i < n; ++i) {
    if (chords[i].t <= relTick) cur = &chords[i];
  }
  return cur;
}

// ズン・チャッ・チャッ (ワルツ) の伴奏
void addAccompaniment(int startBar, int bars, const ChordEv* chords, int nChords, int transpose,
                      bool busy) {
  for (int b = 0; b < bars; ++b) {
    int   bar  = startBar + b;
    float base = (float)bar * TICKS_PER_BAR;
    for (int beat = 0; beat < 3; ++beat) {
      int            rel = b * TICKS_PER_BAR + beat * 2;
      const ChordEv* c   = chordAt(chords, nChords, rel);
      if (beat == 0 || (c->t == rel && rel % TICKS_PER_BAR != 0)) {
        // 拍頭か、拍の途中で和音が変わったところでベース
        addNote(base + beat * 2, 2.0f, c->root + transpose, V_BASS, beat == 0 ? 1.0f : 0.8f);
      }
      if (beat > 0) {
        int notes[4], n;
        chordNotes(c->root, c->type, transpose, notes, n);
        for (int i = 0; i < n; ++i) addNote(base + beat * 2, 1.4f, notes[i], V_CHORD, 1.0f);
        if (busy) {
          // サビは裏拍にも軽く刻む
          for (int i = 0; i < n; ++i) addNote(base + beat * 2 + 1, 0.8f, notes[i], V_CHORD, 0.55f);
        }
      }
    }
  }
}

void addMelody(int startBar, const MelNote* mel, int n, int transpose, float gain, int lastLenOverride) {
  float base = (float)startBar * TICKS_PER_BAR;
  for (int i = 0; i < n; ++i) {
    const MelNote& m   = mel[i];
    float          len = m.len;
    if (i == n - 1 && lastLenOverride > 0) len = lastLenOverride;
    // 小さいスピーカーでも聞こえるように 1 オクターブ上げる
    addNote(base + m.t, len, m.midi + 12 + transpose, V_MELODY, gain);
    Syllable s;
    s.tick  = (int16_t)(base + m.t);
    s.text  = m.syl;
    s.flags = m.flags;
    g_syllables.push_back(s);
  }
}

#define COUNT(a) ((int)(sizeof(a) / sizeof((a)[0])))

void buildScore() {
  g_events.clear();
  g_syllables.clear();
  g_events.reserve(1400);

  addAccompaniment(BAR_INTRO, 4, INTRO_CHORDS, COUNT(INTRO_CHORDS), 0, false);

  addAccompaniment(BAR_VERSE1, 8, VERSE_CHORDS, COUNT(VERSE_CHORDS), 0, false);
  addMelody(BAR_VERSE1, VERSE, COUNT(VERSE), 0, 0.9f, 0);

  addAccompaniment(BAR_CHORUS1, 8, CHORUS_CHORDS, COUNT(CHORUS_CHORDS), 0, true);
  addMelody(BAR_CHORUS1, CHORUS, COUNT(CHORUS), 0, 0.9f, 0);

  addAccompaniment(BAR_VERSE2, 8, VERSE_CHORDS, COUNT(VERSE_CHORDS), 0, false);
  addMelody(BAR_VERSE2, VERSE, COUNT(VERSE), 0, 1.0f, 0);

  addAccompaniment(BAR_CHORUS2, 8, CHORUS_CHORDS, COUNT(CHORUS_CHORDS), 0, true);
  addMelody(BAR_CHORUS2, CHORUS, COUNT(CHORUS), 0, 1.0f, 0);

  addAccompaniment(BAR_KEYUP, 1, KEYUP_CHORDS, COUNT(KEYUP_CHORDS), 2, true);

  // ラストは 1 音上げて、最後の「year!」を 2 小節のばす
  addAccompaniment(BAR_VERSE3, 8, VERSE_CHORDS, COUNT(VERSE_CHORDS), 2, true);
  addAccompaniment(BAR_VERSE3 + 8, 1, VERSE_CHORDS + COUNT(VERSE_CHORDS) - 1, 1, 2, true);
  addMelody(BAR_VERSE3, VERSE, COUNT(VERSE), 2, 1.05f, 12);

  // 最後のジャーン (A メジャー)
  float fin = (float)BAR_FINAL * TICKS_PER_BAR;
  addNote(fin, 6, rA, V_BASS, 1.2f);
  addNote(fin, 6, rA + 12, V_BASS, 0.6f);
  const int finChord[] = {69, 73, 76, 81};
  for (int m : finChord) addNote(fin, 6, m, V_STAB, 1.0f);
  addNote(fin, 6, 81, V_MELODY, 1.1f);
}

// ---------------------------------------------------------------- 合成
constexpr int TAB_BITS = 12;
constexpr int TAB_SIZE = 1 << TAB_BITS;
float*        g_sin    = nullptr;

inline float tabSin(uint32_t phase) { return g_sin[phase >> (32 - TAB_BITS)]; }
inline float tri(uint32_t phase) {
  float x = (float)phase * (1.0f / 4294967296.0f);
  return 1.0f - 4.0f * fabsf(x - 0.5f);
}

inline void mixInto(int32_t idx, float v) {
  if (idx < 0 || (size_t)idx >= g_len) return;
  int32_t s = g_pcm[idx] + (int32_t)v;
  if (s > 32767) s = 32767;
  if (s < -32768) s = -32768;
  g_pcm[idx] = (int16_t)s;
}

void renderEvent(const Ev& e) {
  const float sr      = (float)SAMPLE_RATE;
  uint32_t    phase   = 0;
  uint32_t    inc     = (uint32_t)(e.freq * 4294967296.0f / sr);
  float       amp     = 0, tauDecay = 0.2f, sustain = 0, tauRel = 0.05f;
  switch (e.voice) {
    case V_MELODY: amp = 9000.0f; tauDecay = 0.28f; sustain = 0.3f; tauRel = 0.07f; break;
    case V_CHORD:  amp = 1700.0f; tauDecay = 0.10f; sustain = 0.0f; tauRel = 0.03f; break;
    case V_BASS:   amp = 5200.0f; tauDecay = 0.30f; sustain = 0.15f; tauRel = 0.05f; break;
    case V_STAB:   amp = 2600.0f; tauDecay = 0.60f; sustain = 0.1f; tauRel = 0.4f; break;
  }
  amp *= e.gain;

  const int32_t attack  = (int32_t)(0.004f * sr);
  const int32_t relLen  = (int32_t)(tauRel * 5.0f * sr);
  const int32_t total   = e.length + relLen;
  const float   decMul  = expf(-1.0f / (tauDecay * sr));
  const float   relMul  = expf(-1.0f / (tauRel * sr));
  float         dec     = 1.0f;   // 減衰カーブ (1 → 0)
  float         rel     = 1.0f;   // リリース (1 → 0)

  for (int32_t i = 0; i < total; ++i) {
    float env = sustain + (1.0f - sustain) * dec;
    if (i < attack) env *= (float)i / attack;
    if (i >= e.length) {
      env *= rel;
      rel *= relMul;
    }
    dec *= decMul;

    float v;
    switch (e.voice) {
      case V_MELODY: {
        // エレピ / チェレスタ風の FM。叩いた瞬間だけ明るい
        float    index = 0.25f + 1.6f * dec;
        uint32_t mod   = (uint32_t)(int32_t)(index * tabSin(phase * 2) * (4294967296.0f / 6.2831853f));
        v              = tabSin(phase + mod);
        break;
      }
      case V_CHORD:
        v = tri(phase);
        break;
      case V_BASS:
        // 小さいスピーカーでも聞こえるように倍音を足す
        v = tabSin(phase) + 0.45f * tabSin(phase * 2) + 0.25f * tabSin(phase * 3);
        break;
      default:
        v = tri(phase) * 0.6f + tabSin(phase * 2) * 0.4f;
        break;
    }
    mixInto(e.start + i, v * amp * env);
    phase += inc;
  }
}

}  // namespace

bool render(void (*progress)(float)) {
  if (g_pcm) return true;

  if (!g_sin) {
    g_sin = (float*)malloc(sizeof(float) * TAB_SIZE);
    if (!g_sin) return false;
    for (int i = 0; i < TAB_SIZE; ++i) g_sin[i] = sinf(6.2831853f * i / TAB_SIZE);
  }

  buildScore();

  const float tailMs = 1800.0f;
  g_len = (size_t)((tickToMs(TOTAL_TICKS) + tailMs) * SAMPLE_RATE / 1000.0f);
  g_pcm = (int16_t*)heap_caps_malloc(g_len * sizeof(int16_t), MALLOC_CAP_SPIRAM | MALLOC_CAP_8BIT);
  if (!g_pcm) {
    g_len = 0;
    return false;
  }
  memset(g_pcm, 0, g_len * sizeof(int16_t));

  const size_t n = g_events.size();
  for (size_t i = 0; i < n; ++i) {
    renderEvent(g_events[i]);
    if (progress && (i % 24) == 0) progress((float)i / n);
  }
  if (progress) progress(1.0f);
  g_events.clear();
  g_events.shrink_to_fit();
  return true;
}

const int16_t* pcm() { return g_pcm; }
size_t         pcmLength() { return g_len; }
float          lengthMs() { return (float)g_len * 1000.0f / SAMPLE_RATE; }

int             syllableCount() { return (int)g_syllables.size(); }
const Syllable& syllable(int i) { return g_syllables[i]; }

}  // namespace music
