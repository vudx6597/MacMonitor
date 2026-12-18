#include "Probe.h"
#include <libproc.h>
#include <string.h>
#include <sys/proc.h>
#include <sys/sysctl.h>
#include <sys/resource.h>
#include <mach/mach.h>
#include <mach/mach_time.h>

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
