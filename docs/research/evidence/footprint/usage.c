// What a running process uses in a number of seconds. It reads counters of the kernel, and does
// not stop the process: usage <pid> <seconds>
#include <libproc.h>
#include <mach/mach_time.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

int main(int count, char **arguments) {
    if (count != 3) return 2;
    int pid = atoi(arguments[1]), seconds = atoi(arguments[2]);
    struct rusage_info_v6 a, b;
    mach_timebase_info_data_t time;
    mach_timebase_info(&time);
    if (proc_pid_rusage(pid, RUSAGE_INFO_V6, (rusage_info_t *)&a)) return 1;
    sleep(seconds);
    if (proc_pid_rusage(pid, RUSAGE_INFO_V6, (rusage_info_t *)&b)) return 1;
#define D(field) ((double)(b.field - a.field))
    printf("%d s: %.0f M instructions, %.0f ms processor, %.0f wakeups, %.1f MB now, %.1f MB at most\n",
        seconds, D(ri_instructions) / 1e6,
        (D(ri_user_time) + D(ri_system_time)) * time.numer / time.denom / 1e6,
        D(ri_interrupt_wkups), b.ri_phys_footprint / 1048576.0,
        b.ri_lifetime_max_phys_footprint / 1048576.0);
}
