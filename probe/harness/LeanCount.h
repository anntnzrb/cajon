#pragma once
#include <stdint.h>
struct LeanUsage { double cpu_ms, instructions, footprint_mb, peak_mb, written_kb; };
void lean_usage(struct LeanUsage *out);
void lean_malloc_start(void);
void lean_malloc_stop(uint64_t *count, uint64_t *bytes);