// once <program> [args]: runs it once, and prints when the first byte arrived and when it ended.
#include <spawn.h>
#include <stdio.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>
extern char **environ;
static double now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec * 1e3 + t.tv_nsec / 1e6; }
int main(int c, char **v) {
    int p[2]; pipe(p); posix_spawn_file_actions_t f; posix_spawn_file_actions_init(&f);
    posix_spawn_file_actions_adddup2(&f, p[1], 1); posix_spawn_file_actions_addclose(&f, p[0]);
    double a = now(), first = 0; pid_t pid; posix_spawnp(&pid, v[1], &f, 0, v + 1, environ); close(p[1]);
    char b[65536]; long n, all = 0; while ((n = read(p[0], b, sizeof b)) > 0) { if (!first) first = now() - a; all += n; }
    int s; waitpid(pid, &s, 0);
    printf("first byte %.1f ms, end %.1f ms, %ld bytes, status %d\n", first, now() - a, all, WEXITSTATUS(s));
}