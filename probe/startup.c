// startup <runs> <path> [args...]: spawns and waits; prints wall p50/p95, user+sys cpu, instructions, peak footprint
#include <spawn.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/resource.h>
#include <sys/wait.h>
#include <time.h>
#include <fcntl.h>
#include <libproc.h>
#include <unistd.h>
extern char **environ;
static int cmp(const void*a,const void*b){double x=*(double*)a,y=*(double*)b;return x<y?-1:x>y;}
int main(int c,char**v){int n=atoi(v[1]);double*w=calloc(n,8),*u=calloc(n,8),*in=calloc(n,8),*m=calloc(n,8);
 posix_spawn_file_actions_t fa;posix_spawn_file_actions_init(&fa);posix_spawn_file_actions_addopen(&fa,1,"/dev/null",O_WRONLY,0);posix_spawn_file_actions_addopen(&fa,2,"/dev/null",O_WRONLY,0);
 for(int i=-5;i<n;i++){pid_t p;struct timespec a,b;clock_gettime(CLOCK_MONOTONIC,&a);
  if(posix_spawn(&p,v[2],&fa,0,v+2,environ))return 1;
  siginfo_t si;waitid(P_PID,p,&si,WEXITED|WNOWAIT);clock_gettime(CLOCK_MONOTONIC,&b);
  struct rusage_info_v6 r={0};proc_pid_rusage(p,RUSAGE_INFO_V6,(rusage_info_t*)&r);
  struct rusage ru;int st;wait4(p,&st,0,&ru);if(i<0)continue;
  w[i]=(b.tv_sec-a.tv_sec)*1e3+(b.tv_nsec-a.tv_nsec)/1e6;
  u[i]=(ru.ru_utime.tv_sec+ru.ru_stime.tv_sec)*1e3+(ru.ru_utime.tv_usec+ru.ru_stime.tv_usec)/1e3;
  in[i]=r.ri_instructions/1e6;m[i]=r.ri_lifetime_max_phys_footprint/1048576.0;usleep(3000);}
 qsort(w,n,8,cmp);qsort(u,n,8,cmp);qsort(in,n,8,cmp);qsort(m,n,8,cmp);
 printf("wall p50 %.2f p95 %.2f ms | cpu p50 %.2f ms | instr p50 %.2f M | peak %.2f MB\n",w[n/2],w[n*95/100],u[n/2],in[n/2],m[n/2]);}