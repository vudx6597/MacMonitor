#include <stdint.h>

typedef struct { uint64_t cpu; uint64_t read; uint64_t written; } ProcUsage;
typedef struct { uint64_t user, system, idle, nice; } CPUTicks;
typedef struct { uint64_t total, app, wired, compressed, cached, swapTotal, swapUsed; } MemoryInfo;

uint64_t birth(int pid);
int executablePath(int pid, char *buffer);
int workingPath(int pid, char *buffer);
/// CPU time (ns) and disk bytes of a process. Returns 0 on success.
int usageOf(int pid, ProcUsage *usage);
/// 1 when the process with this start time no longer runs (exited, reused PID or zombie).
int isGone(int pid, uint64_t start);
/// Machine-wide CPU ticks since boot. Returns 0 on success.
int cpuTicks(CPUTicks *ticks);
/// Machine-wide memory, in bytes. Returns 0 on success.
int memoryInfo(MemoryInfo *info);
