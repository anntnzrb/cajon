#include "LeanCount.h"
#include <libproc.h>
#include <mach/mach_time.h>
#include <stdatomic.h>
#include <unistd.h>
typedef void(malloc_logger_t)(uint32_t type, uintptr_t a1, uintptr_t a2, uintptr_t a3, uintptr_t result, uint32_t skip);
extern malloc_logger_t *malloc_logger;
static _Atomic uint64_t count, bytes;
static void note(uint32_t type, uintptr_t a1, uintptr_t a2, uintptr_t a3, uintptr_t result, uint32_t skip) {
    if (!(type & 2)) return; // stack_logging_type_alloc
    atomic_fetch_add(&count, 1);
    atomic_fetch_add(&bytes, (type & 4) ? a3 : a2); // realloc has the size third
}
void lean_malloc_start(void) { count = 0; bytes = 0; malloc_logger = note; }
void lean_malloc_stop(uint64_t *n, uint64_t *size) { malloc_logger = 0; *n = count; *size = bytes; }
void lean_usage(struct LeanUsage *out) {
    struct rusage_info_v6 r; static mach_timebase_info_data_t t; if (!t.denom) mach_timebase_info(&t);
    proc_pid_rusage(getpid(), RUSAGE_INFO_V6, (rusage_info_t *)&r);
    out->cpu_ms = (double)(r.ri_user_time + r.ri_system_time) * t.numer / t.denom / 1e6;
    out->instructions = r.ri_instructions / 1e6;
    out->footprint_mb = r.ri_phys_footprint / 1048576.0;
    out->peak_mb = r.ri_lifetime_max_phys_footprint / 1048576.0;
    out->written_kb = r.ri_logical_writes / 1024.0;
}