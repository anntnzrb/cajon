// What a running process uses in a number of seconds. It reads counters of the kernel, and does
// not stop the process: usage <pid> <seconds>. Prints the processor time in microseconds, and the
// memory in bytes. The machines of GitHub are virtual, and do not count instructions.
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
    if (mach_timebase_info(&time)) return 1;
    if (proc_pid_rusage(pid, RUSAGE_INFO_V6, (rusage_info_t *)&a)) return 1;
    sleep(seconds);
    if (proc_pid_rusage(pid, RUSAGE_INFO_V6, (rusage_info_t *)&b)) return 1;
    unsigned long long used =
        (b.ri_user_time + b.ri_system_time) - (a.ri_user_time + a.ri_system_time);
    printf("%llu %llu\n", used * time.numer / time.denom / 1000,
        (unsigned long long)b.ri_phys_footprint);
    return 0;
}
