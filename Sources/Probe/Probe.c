#include "Probe.h"
#include <libproc.h>
#include <string.h>
#include <sys/proc.h>
#include <sys/sysctl.h>
#include <sys/resource.h>
#include <mach/mach.h>
#include <mach/mach_time.h>
#include <sys/attr.h>
#include <sys/vnode.h>
#include <stdlib.h>

static int bsdInfo(int pid, struct proc_bsdinfo *b) {
    return proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, b, sizeof *b) == sizeof *b;
}

uint64_t birth(int pid) {
    struct proc_bsdinfo b;
    if (!bsdInfo(pid, &b)) return 0;
    return b.pbi_start_tvsec * 1000000ULL + b.pbi_start_tvusec;
}

int executablePath(int pid, char *buffer) {
    return proc_pidpath(pid, buffer, PROC_PIDPATHINFO_MAXSIZE);
}

int workingPath(int pid, char *buffer) {
    struct proc_vnodepathinfo v;
    if (proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &v, sizeof v) != sizeof v) return 0;
    return (int)strlcpy(buffer, v.pvi_cdir.vip_path, 4096);
}

int usageOf(int pid, ProcUsage *usage) {
    struct rusage_info_v2 r;
    if (proc_pid_rusage(pid, RUSAGE_INFO_V2, (rusage_info_t *)&r) != 0) return -1;
    static mach_timebase_info_data_t tb;
    if (tb.denom == 0) mach_timebase_info(&tb);
    /* On Apple silicon these times are in mach ticks, not nanoseconds. */
    usage->cpu = (r.ri_user_time + r.ri_system_time) * tb.numer / tb.denom;
    usage->read = r.ri_diskio_bytesread;
    usage->written = r.ri_diskio_byteswritten;
    return 0;
}

int isGone(int pid, uint64_t start) {
    struct proc_bsdinfo b;
    if (!bsdInfo(pid, &b)) return 1;
    if (b.pbi_start_tvsec * 1000000ULL + b.pbi_start_tvusec != start) return 1;
    return b.pbi_status == SZOMB;
}

int cpuTicks(CPUTicks *t) {
    host_cpu_load_info_data_t info;
    mach_msg_type_number_t count = HOST_CPU_LOAD_INFO_COUNT;
    mach_port_t host = mach_host_self();
    kern_return_t kr = host_statistics(host, HOST_CPU_LOAD_INFO, (host_info_t)&info, &count);
    mach_port_deallocate(mach_task_self(), host);
    if (kr != KERN_SUCCESS) return -1;
    t->user = info.cpu_ticks[CPU_STATE_USER];
    t->system = info.cpu_ticks[CPU_STATE_SYSTEM];
    t->idle = info.cpu_ticks[CPU_STATE_IDLE];
    t->nice = info.cpu_ticks[CPU_STATE_NICE];
    return 0;
}

int memoryInfo(MemoryInfo *m) {
    vm_statistics64_data_t vm;
    mach_msg_type_number_t count = HOST_VM_INFO64_COUNT;
    mach_port_t host = mach_host_self();
    kern_return_t kr = host_statistics64(host, HOST_VM_INFO64, (host_info64_t)&vm, &count);
    mach_port_deallocate(mach_task_self(), host);
    if (kr != KERN_SUCCESS) return -1;
    uint64_t page = vm_kernel_page_size;
    size_t size = sizeof m->total;
    if (sysctlbyname("hw.memsize", &m->total, &size, NULL, 0) != 0) return -1;
    /* Same split as Activity Monitor: used = app + wired + compressed. */
    m->app = (vm.internal_page_count - vm.purgeable_count) * page;
    m->wired = vm.wire_count * page;
    m->compressed = vm.compressor_page_count * page;
    m->cached = (vm.external_page_count + vm.purgeable_count) * page;
    struct xsw_usage swap;
    size = sizeof swap;
    if (sysctlbyname("vm.swapusage", &swap, &size, NULL, 0) == 0) {
        m->swapTotal = swap.xsu_total;
        m->swapUsed = swap.xsu_used;
    } else {
        m->swapTotal = m->swapUsed = 0;
    }
    return 0;
}

#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/stat.h>

#ifndef O_NOFOLLOW_ANY
#define O_NOFOLLOW_ANY 0x20000000
#endif

/* lenient: skip what cannot be read, other volumes and special files instead of failing. */
static int walkAt(int at, const char *name, dev_t device, int flags, int lenient, int depth,
                  int (*stop)(void), TreeSize *size) {
    int remove = flags & TREE_REMOVE;
    if (stop && (size->entries & 255) == 0 && stop()) { errno = ECANCELED; return -1; }
    if (depth > 200) { errno = ELOOP; return -1; }
    struct stat s;
    if (fstatat(at, name, &s, AT_SYMLINK_NOFOLLOW) != 0) return lenient ? 0 : -1;
    if (s.st_dev != device) { if (lenient) return 0; errno = EPERM; return -1; }
    int64_t own = (int64_t)s.st_blocks * 512;
    size->entries += 1;
    switch (s.st_mode & S_IFMT) {
    case S_IFREG:
    case S_IFLNK:
        break;
    case S_IFDIR:
        goto folder;
    default: /* socket, pipe or device: something is probably using it */
        if (flags & TREE_SPECIAL) break;
        if (lenient) return 0;
        errno = EPERM; return -1;
    }
    /* When removing, only what is really gone counts as freed. */
    if (remove && unlinkat(at, name, 0) != 0) return -1;
    size->bytes += own;
    return 0;

folder:;
    int fd = openat(at, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    if (fd < 0) return lenient ? 0 : -1;
    struct stat opened;
    if (fstat(fd, &opened) != 0 || opened.st_ino != s.st_ino || opened.st_dev != s.st_dev) {
        close(fd); errno = EPERM; return -1; /* replaced between the stat and the open */
    }
    DIR *dir = fdopendir(fd);
    if (!dir) { close(fd); return -1; }
    int result = 0, failed = 0;
    struct dirent *e;
    while ((errno = 0, e = readdir(dir)) != NULL) {
        if (strcmp(e->d_name, ".") == 0 || strcmp(e->d_name, "..") == 0) continue;
        if (walkAt(dirfd(dir), e->d_name, device, flags, lenient, depth + 1, stop, size) == 0) continue;
        if (errno == ECANCELED) { result = -1; break; }
        if (lenient) continue;
        /* Removing: one locked file must not keep the rest of the cache. Every entry is still
           checked on its own, so skipping one never reaches outside the target. */
        if (remove) { if (!failed) failed = errno ? errno : EIO; continue; }
        result = -1; break;
    }
    if (result == 0 && e == NULL && errno != 0 && !lenient) result = -1;
    int saved = errno;
    closedir(dir);
    errno = saved;
    if (result != 0) return -1;
    if (failed) { errno = failed; return -1; }
    if (remove && unlinkat(at, name, AT_REMOVEDIR) != 0) return -1;
    size->bytes += own;
    return 0;
}

/* Measuring only: getattrlistbulk returns a whole batch of entries per system call, where
   readdir + fstatat needs one call per entry. Same rules as walkAt without TREE_REMOVE. */
static int measureDir(int fd, dev_t device, int flags, int lenient, int depth,
                      int (*stop)(void), TreeSize *size) {
    if (depth > 200) { errno = ELOOP; return -1; }
    struct attrlist want = {
        .bitmapcount = ATTR_BIT_MAP_COUNT,
        .commonattr = ATTR_CMN_RETURNED_ATTRS | ATTR_CMN_NAME | ATTR_CMN_DEVID |
                      ATTR_CMN_OBJTYPE | ATTR_CMN_FILEID | ATTR_CMN_ERROR,
        .fileattr = ATTR_FILE_ALLOCSIZE,
    };
    enum { BUFFER = 32 * 1024 };
    char *buffer = malloc(BUFFER);
    if (!buffer) return -1;
    int result = 0;
    for (;;) {
        int count = getattrlistbulk(fd, &want, buffer, BUFFER, FSOPT_PACK_INVAL_ATTRS);
        if (count < 0) { result = lenient ? 0 : -1; break; }
        if (count == 0) break;
        char *entry = buffer;
        for (int i = 0; i < count && result == 0; i++) {
            uint32_t length; memcpy(&length, entry, 4);
            char *field = entry + 4;
            attribute_set_t got; memcpy(&got, field, sizeof got); field += sizeof got;
            uint32_t failure = 0;
            if (got.commonattr & ATTR_CMN_ERROR) { memcpy(&failure, field, 4); field += 4; }
            attrreference_t ref; memcpy(&ref, field, sizeof ref);
            const char *name = field + ref.attr_dataoffset; field += sizeof ref;
            dev_t dev; memcpy(&dev, field, sizeof dev); field += sizeof dev;
            fsobj_type_t type; memcpy(&type, field, sizeof type); field += sizeof type;
            uint64_t fileID; memcpy(&fileID, field, 8); field += 8;
            off_t allocated = 0; memcpy(&allocated, field, sizeof allocated);
            entry += length;

            if (stop && (size->entries & 255) == 0 && stop()) { errno = ECANCELED; result = -1; break; }
            if (failure) { if (!lenient) { errno = (int)failure; result = -1; } continue; }
            if (dev != device) { if (!lenient) { errno = EPERM; result = -1; } continue; }
            size->entries += 1;
            if (type == VREG || type == VLNK) { size->bytes += allocated; continue; }
            if (type != VDIR) {
                if (!(flags & TREE_SPECIAL) && !lenient) { errno = EPERM; result = -1; }
                continue;
            }
            int child = openat(fd, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
            if (child < 0) { if (!lenient) result = -1; continue; }
            struct stat opened;
            if (fstat(child, &opened) != 0 || opened.st_ino != fileID || opened.st_dev != device) {
                close(child);
                if (!lenient) { errno = EPERM; result = -1; } /* replaced while we looked */
                continue;
            }
            result = measureDir(child, device, flags, lenient, depth + 1, stop, size);
            int saved = errno;
            close(child);
            errno = saved;
            if (lenient && result != 0 && errno != ECANCELED) result = 0;
        }
        if (result != 0) break;
    }
    int saved = errno;
    free(buffer);
    errno = saved;
    return result;
}

/* Measures one entry of `at` the way walkAt would, using the bulk reader below directories. */
static int measureAt(int at, const char *name, dev_t device, int flags, int lenient,
                     int (*stop)(void), TreeSize *size) {
    struct stat s;
    if (fstatat(at, name, &s, AT_SYMLINK_NOFOLLOW) != 0) return lenient ? 0 : -1;
    if (s.st_dev != device) { if (lenient) return 0; errno = EPERM; return -1; }
    if ((s.st_mode & S_IFMT) != S_IFDIR) return walkAt(at, name, device, flags, lenient, 0, stop, size);
    size->bytes += (int64_t)s.st_blocks * 512;
    size->entries += 1;
    int fd = openat(at, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    if (fd < 0) return lenient ? 0 : -1;
    struct stat opened;
    int result;
    if (fstat(fd, &opened) != 0 || opened.st_ino != s.st_ino || opened.st_dev != s.st_dev) {
        errno = EPERM; result = -1;
    } else {
        result = measureDir(fd, device, flags, lenient, 1, stop, size);
    }
    int saved = errno;
    close(fd);
    errno = saved;
    return result;
}

int treeWalk(const char *parent, const char *name, uint64_t inode, int32_t device, int flags,
             int (*stop)(void), TreeSize *size) {
    size->bytes = 0; size->entries = 0;
    if (!name[0] || strchr(name, '/') || strcmp(name, ".") == 0 || strcmp(name, "..") == 0) {
        errno = EINVAL; return -1;
    }
    int fd = open(parent, O_RDONLY | O_DIRECTORY | O_NOFOLLOW_ANY | O_CLOEXEC);
    if (fd < 0) return -1;
    struct stat s;
    int result = -1;
    if (fstatat(fd, name, &s, AT_SYMLINK_NOFOLLOW) == 0) {
        int kind = s.st_mode & S_IFMT;
        if ((inode && s.st_ino != inode) || (kind != S_IFDIR && kind != S_IFREG)) errno = EPERM;
        else if (flags & TREE_REMOVE) result = walkAt(fd, name, (dev_t)device, flags, 0, 0, stop, size);
        else result = measureAt(fd, name, (dev_t)device, flags, 0, stop, size);
    }
    int saved = errno;
    close(fd);
    errno = saved;
    return result;
}

int treeMeasure(const char *path, int (*stop)(void), TreeSize *size) {
    size->bytes = 0; size->entries = 0;
    struct stat s;
    if (lstat(path, &s) != 0) return -1;
    int at = AT_FDCWD;
    errno = 0;
    int result = measureAt(at, path, s.st_dev, 0, 1, stop, size);
    return errno == ECANCELED ? -1 : result;
}

#include <netinet/in.h>

ProcessRow *processRows(int *count) {
    int mib[] = {CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0};
    for (int attempt = 0; attempt < 4; attempt++) {
        size_t size = 0;
        if (sysctl(mib, 4, NULL, &size, NULL, 0)) return NULL;
        size += 32 * sizeof(struct kinfo_proc);
        struct kinfo_proc *list = malloc(size);
        if (!list) return NULL;
        if (sysctl(mib, 4, list, &size, NULL, 0)) {
            int retry = errno == ENOMEM;
            free(list);
            if (retry) continue;
            return NULL;
        }
        *count = size / sizeof *list;
        ProcessRow *rows = calloc(*count, sizeof *rows);
        if (!rows) { free(list); return NULL; }
        mach_timebase_info_data_t tb;
        mach_timebase_info(&tb);
        uid_t me = getuid();
        for (int i = 0; i < *count; i++) {
            ProcessRow *r = rows + i;
            r->pid = list[i].kp_proc.p_pid;
            r->parent = list[i].kp_eproc.e_ppid;
            r->uid = list[i].kp_eproc.e_ucred.cr_uid;
            struct timeval t = list[i].kp_proc.p_starttime;
            r->start = t.tv_sec * 1000000ULL + t.tv_usec;
            struct proc_taskinfo task;
            if (r->uid == me && proc_pidinfo(r->pid, PROC_PIDTASKINFO, 0, &task, sizeof task) == sizeof task) {
                r->resident = task.pti_resident_size;
                r->seconds = (double)(task.pti_total_user + task.pti_total_system) * tb.numer / tb.denom / 1e9;
            }
        }
        free(list);
        return rows;
    }
    return NULL;
}

static int listener(int pid, struct socket_info *s, SocketRow *row) {
    struct in_sockinfo *in;
    if (s->soi_kind == SOCKINFO_TCP && s->soi_proto.pri_tcp.tcpsi_state == TSI_S_LISTEN)
        in = &s->soi_proto.pri_tcp.tcpsi_ini;
    else if (s->soi_kind == SOCKINFO_IN && s->soi_protocol == IPPROTO_UDP) {
        in = &s->soi_proto.pri_in;
        if (in->insi_fport || !IN6_IS_ADDR_UNSPECIFIED(&in->insi_faddr.ina_6)) return 0;
    } else return 0;
    if (!in->insi_lport || !(in->insi_vflag & (INI_IPV4 | INI_IPV6))) return 0;
    struct in6_addr *a = &in->insi_laddr.ina_6;
    int local = (in->insi_vflag & INI_IPV6) && IN6_IS_ADDR_LOOPBACK(a);
    if ((in->insi_vflag & INI_IPV4) || IN6_IS_ADDR_V4MAPPED(a))
        local |= a->s6_addr[12] == 127;
    *row = (SocketRow){pid, ntohs(in->insi_lport), s->soi_protocol, local};
    return 1;
}

SocketRow *socketRows(const int *pids, int length, int *count) {
    int capacity = 32, bytes = 0, readable = 0;
    SocketRow *rows = malloc(capacity * sizeof *rows);
    struct proc_fdinfo *fds = NULL;
    *count = 0;
    if (!rows) return NULL;
    for (int i = 0; i < length; i++) {
        int pid = pids[i], n = 0;
        do {
            if (!bytes || n == bytes) {
                bytes = bytes ? bytes * 2 : 128 * sizeof *fds;
                void *buf = realloc(fds, bytes);
                if (!buf) goto failed;
                fds = buf;
            }
            n = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, fds, bytes);
        } while (n == bytes);
        if (n > 0) readable = 1;
        for (int j = 0; j < n / (int)sizeof *fds; j++) {
            if (fds[j].proc_fdtype != PROX_FDTYPE_SOCKET) continue;
            struct socket_fdinfo info;
            if (proc_pidfdinfo(pid, fds[j].proc_fd, PROC_PIDFDSOCKETINFO, &info, sizeof info) != sizeof info) continue;
            SocketRow row;
            if (!listener(pid, &info.psi, &row)) continue;
            if (*count == capacity) {
                capacity *= 2;
                void *buf = realloc(rows, capacity * sizeof *rows);
                if (!buf) goto failed;
                rows = buf;
            }
            rows[(*count)++] = row;
        }
    }
    if (readable) { free(fds); return rows; }
failed:
    free(fds);
    free(rows);
    return NULL;
}
