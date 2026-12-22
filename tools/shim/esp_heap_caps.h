// Mac でビルドするための最小限の置き換え (tools/export_assets 用)
#pragma once
#include <stdlib.h>
#define MALLOC_CAP_SPIRAM 0
#define MALLOC_CAP_8BIT 0
inline void* heap_caps_malloc(size_t n, int) { return malloc(n); }
inline void* heap_caps_calloc(size_t n, size_t s, int) { return calloc(n, s); }
inline void  heap_caps_free(void* p) { free(p); }
