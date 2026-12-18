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

typedef struct { int64_t bytes; int64_t entries; } TreeSize;
enum { TREE_REMOVE = 1, TREE_SPECIAL = 2 };
/// Measures, and with TREE_REMOVE deletes, the file or folder `name` inside the folder `parent`.
/// Never follows a symlink: `parent` is opened with O_NOFOLLOW_ANY and every level below is
/// opened relative to its parent's descriptor, so swapping a folder for a link mid-way fails
/// instead of escaping. Links inside the tree are removed themselves. The target must still
/// have inode `inode` (0 skips the check) and live on `device`. Sockets, pipes, devices and
/// other volumes reject the whole tree, unless TREE_SPECIAL allows sockets and pipes (removed as files). Calls `stop` every 256 entries; non-zero cancels.
/// Returns 0, or -1 with errno set (EPERM for a rejected tree, ECANCELED when stopped).
int treeWalk(const char *parent, const char *name, uint64_t inode, int32_t device, int flags,
             int (*stop)(void), TreeSize *size);
/// Best-effort size of a file or folder for the disk explorer: unreadable folders, other volumes
/// and special files are skipped. Never follows links. Returns -1 only when stopped or missing.
int treeMeasure(const char *path, int (*stop)(void), TreeSize *size);

typedef struct {
    int pid, parent;
    uint32_t uid;
    uint64_t start, resident;
    double seconds;
} ProcessRow;
typedef struct { int pid; uint16_t port; uint8_t proto, isLocal; } SocketRow;
// Caller frees both arrays. NULL indicates failure.
ProcessRow *processRows(int *count);
SocketRow *socketRows(const int *pids, int length, int *count);
