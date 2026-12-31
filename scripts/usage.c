// What a running process uses in a number of seconds. It reads counters of the kernel, and does
// not stop the process: usage <pid> <seconds>. Prints the instructions and the memory in bytes.
#include <libproc.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

int main(int count, char **arguments) {
    if (count != 3) return 2;
    int pid = atoi(arguments[1]), seconds = atoi(arguments[2]);
    struct rusage_info_v6 a, b;
    if (proc_pid_rusage(pid, RUSAGE_INFO_V6, (rusage_info_t *)&a)) return 1;
    sleep(seconds);
    if (proc_pid_rusage(pid, RUSAGE_INFO_V6, (rusage_info_t *)&b)) return 1;
    printf("%llu %llu\n",
        (unsigned long long)(b.ri_instructions - a.ri_instructions),
        (unsigned long long)b.ri_phys_footprint);
    return 0;
}
