// StickS3 と同じ曲・譜面を、スマホアプリ用に書き出す
//   app/assets/song.wav   … 伴奏 (44.1kHz / 16bit / mono)
//   app/assets/chart.json … 譜面と歌詞
// 使い方: tools/export_assets.sh
// 曲や譜面は src/music.cpp と src/game.cpp だけを直せばよい (ここは同じコードを Mac でビルドしている)

#include <stdio.h>
#include <string.h>

#include <string>

#include "../src/game.h"
#include "../src/music.h"

static void writeLe32(FILE* f, uint32_t v) { fwrite(&v, 4, 1, f); }
static void writeLe16(FILE* f, uint16_t v) { fwrite(&v, 2, 1, f); }

static bool writeWav(const char* path) {
  FILE* f = fopen(path, "wb");
  if (!f) return false;
  const uint32_t n     = (uint32_t)music::pcmLength();
  const uint32_t bytes = n * 2;
  fwrite("RIFF", 1, 4, f);
  writeLe32(f, 36 + bytes);
  fwrite("WAVEfmt ", 1, 8, f);
  writeLe32(f, 16);
  writeLe16(f, 1);   // PCM
  writeLe16(f, 1);   // mono
  writeLe32(f, music::SAMPLE_RATE);
  writeLe32(f, music::SAMPLE_RATE * 2);
  writeLe16(f, 2);
  writeLe16(f, 16);
  fwrite("data", 1, 4, f);
  writeLe32(f, bytes);
  fwrite(music::pcm(), 2, n, f);
  fclose(f);
  return true;
}

static std::string jsonEscape(const char* s) {
  std::string o;
  for (; *s; ++s) {
    if (*s == '"' || *s == '\\') o += '\\';
    o += *s;
  }
  return o;
}

static bool writeChart(const char* path, const Game& game) {
  FILE* f = fopen(path, "w");
  if (!f) return false;
  fprintf(f, "{\n  \"tickMs\": %.6f,\n  \"ticksPerBar\": %d,\n  \"totalTicks\": %d,\n", music::TICK_MS,
          music::TICKS_PER_BAR, music::TOTAL_TICKS);
  const Rules& r = game.rules();
  fprintf(f, "  \"difficulty\": \"%s\",\n", game.difficulty() == DIFF_EASY ? "easy" : "normal");
  fprintf(f, "  \"windows\": {\"perfect\": %.1f, \"great\": %.1f, \"good\": %.1f},\n", r.perfect, r.great, r.good);
  fprintf(f, "  \"strongCap\": %s,\n", r.strongCap ? "true" : "false");
  fprintf(f, "  \"notes\": [\n");
  const auto& notes = game.notes();
  for (size_t i = 0; i < notes.size(); ++i) {
    const Note& n = notes[i];
    const char* type = n.type == NOTE_TAP ? "tap" : n.type == NOTE_STRONG ? "strong" : "hold";
    fprintf(f, "    {\"t\": %.3f, \"end\": %.3f, \"type\": \"%s\", \"holdNeed\": %d}%s\n", n.tMs, n.endMs, type,
            n.holdNeed, i + 1 < notes.size() ? "," : "");
  }
  fprintf(f, "  ],\n  \"syllables\": [\n");
  const int ns = music::syllableCount();
  for (int i = 0; i < ns; ++i) {
    const auto& s = music::syllable(i);
    fprintf(f, "    {\"tick\": %d, \"text\": \"%s\", \"wordEnd\": %s, \"lineEnd\": %s}%s\n", s.tick,
            jsonEscape(s.text).c_str(), (s.flags & music::SYL_WORD_END) ? "true" : "false",
            (s.flags & music::SYL_LINE_END) ? "true" : "false", i + 1 < ns ? "," : "");
  }
  fprintf(f, "  ]\n}\n");
  fclose(f);
  return true;
}

int main(int argc, char** argv) {
  const char* outDir = argc > 1 ? argv[1] : "app/assets";
  if (!music::render(nullptr)) {
    fprintf(stderr, "render failed\n");
    return 1;
  }
  Game game;
  game.setDifficulty(DIFF_NORMAL);
  Game easy;
  easy.setDifficulty(DIFF_EASY);
  std::string wav = std::string(outDir) + "/song.wav";
  std::string js  = std::string(outDir) + "/chart.json";
  std::string jsE = std::string(outDir) + "/chart_easy.json";
  if (!writeWav(wav.c_str()) || !writeChart(js.c_str(), game) || !writeChart(jsE.c_str(), easy)) {
    fprintf(stderr, "write failed\n");
    return 1;
  }
  printf("song.wav: %zu samples (%.1f s) @ %d Hz\nchart.json: %d notes / chart_easy.json: %d notes, %d syllables\n",
         music::pcmLength(), music::lengthMs() / 1000.0f, music::SAMPLE_RATE, game.totalNotes(), easy.totalNotes(),
         music::syllableCount());
  return 0;
}
