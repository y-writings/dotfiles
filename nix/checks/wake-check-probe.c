// Probe the test child's cwd without emitting any path or vnode identifier.
#include <errno.h>
#include <libproc.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>

int main(int argc, char **argv) {
    struct proc_vnodepathinfo info;
    if (argc != 2 || proc_pidinfo(atoi(argv[1]), PROC_PIDVNODEPATHINFO, 0,
                                  &info, sizeof(info)) != sizeof(info)) return 1;
    char expected[4096];
    if (!fgets(expected, sizeof(expected), stdin)) return 1;
    const char *path = info.pvi_cdir.vip_path;
    struct vinfo_stat cwd = info.pvi_cdir.vip_vi.vi_stat;
    struct stat st;
    if (*path != '/') puts("unavailable");
    else if (strcmp(path, expected)) puts("other-path");
    else if (stat(path, &st)) puts(errno == ENOENT ? "missing" : "unknown");
    else puts((uint32_t)st.st_dev == cwd.vst_dev && st.st_ino == cwd.vst_ino ? "same" : "different");
}
