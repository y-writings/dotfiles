#import <AppKit/AppKit.h>
#include <libproc.h>
#include <mach/mach.h>
#include <sys/resource.h>
#include <sys/stat.h>
#include <sys/sysctl.h>
#include <time.h>
#include <unistd.h>
#include "metrics.h"

static NSString *pressure(void) {
    uint32_t level;
    size_t size = sizeof(level);
    if (sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, NULL, 0))
        return @"?";
    switch (level) {
        case DISPATCH_MEMORYPRESSURE_NORMAL: return @"normal";
        case DISPATCH_MEMORYPRESSURE_WARN: return @"warn";
        case DISPATCH_MEMORYPRESSURE_CRITICAL: return @"critical";
        default: return @"?";
    }
}

static NSNumber *compressed(pid_t pid) {
    mach_port_t name;
    if (task_name_for_pid(mach_task_self(), pid, &name) != KERN_SUCCESS ||
        !MACH_PORT_VALID(name)) return nil;
    task_vm_info_data_t info;
    mach_msg_type_number_t count = TASK_VM_INFO_COUNT;
    kern_return_t result = task_info(name, TASK_VM_INFO, (task_info_t)&info, &count);
    mach_port_deallocate(mach_task_self(), name);
    return result == KERN_SUCCESS ? @(info.compressed) : nil;
}

// Group nested Helper.app executables under the outer bundle. Never emit the path.
static NSString *groupName(pid_t pid) {
    char path[PROC_PIDPATHINFO_MAXSIZE];
    if (proc_pidpath(pid, path, sizeof(path)) > 0) {
        for (NSString *part in [NSString stringWithUTF8String:path].pathComponents)
            if ([part.pathExtension isEqual:@"app"]) return part;
    }
    char name[128];
    if (proc_name(pid, name, sizeof(name)) > 0)
        return [NSString stringWithUTF8String:name];
    return nil;
}

@interface Group : NSObject {
@public
    uint64_t sums[4];
    int known[4], count;
    NSMutableString *rows;
}
@end
@implementation Group
@end

static void addProcess(Group *g, pid_t pid, NSArray *values) {
    if (!g->rows) g->rows = [NSMutableString string];
    [g->rows appendFormat:@" %d=", pid];
    g->count++;
    for (int i = 0; i < 4; i++) {
        id value = values[i];
        if (value != NSNull.null) {
            g->sums[i] += [value unsignedLongLongValue];
            g->known[i]++;
        }
        [g->rows appendFormat:@"%@%@", i ? @"/" : @"", value == NSNull.null ? @"?" : value];
    }
}

// A denied or vanished process cannot establish an identity.
static uint64_t readUsage(pid_t pid, struct rusage_info_v2 *usage) {
    if (proc_pid_rusage(pid, RUSAGE_INFO_V2, (rusage_info_t *)usage)) return 0;
    return usage->ri_proc_start_abstime;
}

// XNU may return vnode data without a usable path. Never resolve a relative
// or potentially truncated value against the agent's own working directory.
static char directoryState(pid_t pid, const struct vnode_info_path *cwd) {
    const char *path = cwd->vip_path;
    if (path[0] != '/' || strnlen(path, MAXPATHLEN) >= MAXPATHLEN - 1) return '?';
    struct vinfo_stat held = cwd->vip_vi.vi_stat;
    struct stat first = {0}, second = {0};
    int error = stat(path, &first) ? errno : 0;
    char state = pathState(held.vst_dev, held.vst_ino, error, first.st_dev, first.st_ino);
    if (state != '!' && state != '*') return state;

    // A chdir, rename or replacement between observations makes a stale
    // indication ambiguous. Confirm both the held vnode and the lookup.
    struct proc_vnodepathinfo again;
    if (proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &again, sizeof(again)) != sizeof(again))
        return '?';
    struct vinfo_stat now = again.pvi_cdir.vip_vi.vi_stat;
    if (held.vst_dev != now.vst_dev || held.vst_ino != now.vst_ino ||
        held.vst_gen != now.vst_gen || strcmp(path, again.pvi_cdir.vip_path)) return '?';
    int retry = stat(path, &second) ? errno : 0;
    if (retry != error || (!retry && (first.st_dev != second.st_dev || first.st_ino != second.st_ino)))
        return '?';
    return state;
}

// Only the vnode identity participates in the sample-local numbering.
// vn_getpath may fail even when XNU returns valid vnode statistics.
static NSDictionary *directoryLabels(NSDictionary *sample) {
    static dispatch_group_t pending;
    if (!pending) pending = dispatch_group_create();
    if (dispatch_group_wait(pending, DISPATCH_TIME_NOW)) return nil;

    // A stalled filesystem must not queue scans or stall wake notifications.
    const uint64_t budget = 100 * NSEC_PER_MSEC;
    uint64_t stop = clock_gettime_nsec_np(CLOCK_MONOTONIC) + budget;
    dispatch_time_t deadline = dispatch_time(DISPATCH_TIME_NOW, budget);
    __block NSDictionary *result;
    dispatch_group_async(pending, dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        @autoreleasepool {
            NSMutableDictionary *ids = [NSMutableDictionary dictionary];
            NSMutableDictionary *labels = [NSMutableDictionary dictionary];
            for (NSNumber *pid in sample) {
                if (clock_gettime_nsec_np(CLOCK_MONOTONIC) >= stop) break;
                struct proc_vnodepathinfo info;
                if (proc_pidinfo(pid.intValue, PROC_PIDVNODEPATHINFO, 0, &info, sizeof(info)) != sizeof(info))
                    continue;
                struct vinfo_stat s = info.pvi_cdir.vip_vi.vi_stat;
                if (!s.vst_ino || !S_ISDIR(s.vst_mode)) continue;
                NSArray *key = @[@(s.vst_dev), @(s.vst_ino), @(s.vst_gen)];
                if (!ids[key]) ids[key] = @(ids.count + 1);
                char state = directoryState(pid.intValue, &info.pvi_cdir);
                labels[pid] = state ? [NSString stringWithFormat:@"%@%c", ids[key], state]
                                    : [ids[key] stringValue];
            }
            result = labels;
        }
    });
    if (dispatch_group_wait(pending, deadline)) return nil;
    return result;
}

static uint64_t liveStart(NSNumber *pid, NSDictionary *sample) {
    IO saved = {0};
    [sample[pid] getValue:&saved size:sizeof(saved)];
    if (!saved.start) return 0;
    struct rusage_info_v2 usage = {0};
    uint64_t start = readUsage(pid.intValue, &usage);
    return sameLiveProcess(saved.start, start, usage.ri_proc_exit_abstime) ? start : 0;
}

static void printOrigins(NSDictionary *sample) {
    NSDictionary *directories = directoryLabels(sample);
    printf("origin");
    for (NSNumber *pid in sample) {
        struct proc_bsdinfo info;
        bool known = proc_pidinfo(pid.intValue, PROC_PIDTBSDINFO, 0, &info, sizeof(info)) == sizeof(info)
                     && info.pbi_uid == getuid() && !(info.pbi_flags & PROC_FLAG_INEXIT);
        uint64_t child = liveStart(pid, sample);
        NSString *parent = nil;
        const char *name = "?";
        if (known && child) {
            name = shortName(info.pbi_comm, sizeof(info.pbi_comm));
            NSNumber *ppid = @(info.pbi_ppid);
            if (verifiedParent(info.pbi_ppid, liveStart(ppid, sample), child))
                parent = ppid.stringValue;
        }
        NSString *cwd = child ? directories[pid] : nil;
        printf(" %d=%s/%s/%s", pid.intValue, (parent ?: @"?").UTF8String, name, (cwd ?: @"?").UTF8String);
    }
    putchar('\n');
}

static void processes(void) {
    static NSDictionary<NSNumber *, NSValue *> *previous;
    NSMutableDictionary *current = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSString *, Group *> *groups = [NSMutableDictionary dictionary];
    int capacity = proc_listpids(PROC_UID_ONLY, getuid(), NULL, 0);
    NSMutableData *data = capacity > 0 ? [NSMutableData dataWithLength:capacity] : nil;
    pid_t *pids = data.mutableBytes;
    int bytes = pids ? proc_listpids(PROC_UID_ONLY, getuid(), pids, capacity) : 0;
    if (bytes <= 0) puts("processes unavailable");
    for (int i = 0; i < bytes / (int)sizeof(pid_t); i++) {
        pid_t pid = pids[i];
        struct rusage_info_v2 usage = {0};
        uint64_t first = readUsage(pid, &usage);
        NSString *name = groupName(pid) ?: [NSString stringWithFormat:@"unknown-%d", pid];
        NSNumber *compressedBytes = compressed(pid);
        // Recheck identity across the separate name and Mach calls.
        uint64_t last = readUsage(pid, &usage);
        id footprint = NSNull.null, reads = NSNull.null, writes = NSNull.null;
        if (sameLiveProcess(first, last, usage.ri_proc_exit_abstime)) {
            footprint = @(usage.ri_phys_footprint);
            IO now = {last, usage.ri_diskio_bytesread, usage.ri_diskio_byteswritten};
            IO old = {0};
            [previous[@(pid)] getValue:&old size:sizeof(old)];
            current[@(pid)] = [NSValue valueWithBytes:&now objCType:@encode(IO)];
            uint64_t r, w;
            if (ioDelta(old, now, &r, &w)) {
                reads = @(r);
                writes = @(w);
            }
        } else {
            compressedBytes = nil;
        }
        Group *group = groups[name] ?: (groups[name] = [Group new]);
        addProcess(group, pid, @[footprint, (id)compressedBytes ?: NSNull.null, reads, writes]);
    }
    printOrigins(current);
    previous = current;
    puts("bytes footprint/compressed/read/write");
    NSMutableCharacterSet *allowed = NSCharacterSet.alphanumericCharacterSet.mutableCopy;
    [allowed addCharactersInString:@"._-"];
    for (NSString *name in groups) {
        Group *g = groups[name];
        NSString *label = [name stringByAddingPercentEncodingWithAllowedCharacters:allowed];
        printf("app=%s sum=", label.UTF8String);
        for (int i = 0; i < 4; i++) {
            if (i) putchar('/');
            if (!g->known[i]) putchar('?');
            else printf("%llu%s", g->sums[i], g->known[i] < g->count ? "+" : "");
        }
        puts(g->rows.UTF8String);
    }
}

static void tick(const char *event) {
    @autoreleasepool {
        static Schedule schedule;
        vm_statistics64_data_t vm;
        mach_msg_type_number_t count = HOST_VM_INFO64_COUNT;
        mach_port_t host = mach_host_self();
        bool ok = host_statistics64(host, HOST_VM_INFO64, (host_info64_t)&vm, &count) == KERN_SUCCESS;
        mach_port_deallocate(mach_task_self(), host);
        Swap now = {.time = clock_gettime_nsec_np(CLOCK_MONOTONIC) / 1e9, .valid = ok};
        if (ok) {
            now.in = vm.swapins * vm_page_size;
            now.out = vm.swapouts * vm_page_size;
        }
        const char *reason = sampleReason(&schedule, now, event);
        if (!reason) return;
        printf("%ld %s\n", (long)time(NULL), reason);
        printf("pressure=%s\n", pressure().UTF8String);
        Swap before = schedule.detail;
        if (comparable(before, now))
            printf("swap interval=%.3fs in=%.2fMiB out=%.2fMiB\n", now.time - before.time,
                   (now.in - before.in) / 1048576., (now.out - before.out) / 1048576.);
        else puts("swap interval=? in=? out=?");
        schedule.detail = now;
        if (ok) printf("compressor (MiB) %.2f\n", vm.compressor_page_count * (vm_page_size / 1048576.));
        else puts("compressor (MiB) ?");
        processes();
        puts("");
        if (fflush(stdout) || ferror(stdout)) exit(1);
    }
}

int main(void) {
    @autoreleasepool {
        NSNotificationCenter *center = NSWorkspace.sharedWorkspace.notificationCenter;
        [center addObserverForName:NSWorkspaceDidWakeNotification
                            object:nil
                             queue:NSOperationQueue.mainQueue
                        usingBlock:^(NSNotification *note) {
                            tick("wake");
                        }];
        [NSTimer scheduledTimerWithTimeInterval:3 repeats:YES block:^(NSTimer *timer) {
            tick(NULL);
        }];
        tick("start");
        [[NSRunLoop currentRunLoop] run];
    }
    return 1;
}
