#include <errno.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <string.h>

typedef struct {
    double time;
    uint64_t in, out;
    bool valid;
} Swap;

typedef struct {
    Swap probe, detail;
    double until, next;
} Schedule;

static bool comparable(Swap before, Swap now) {
    return before.valid && now.valid && now.time > before.time &&
           now.in >= before.in && now.out >= before.out;
}

// Keep the three-second detector independent of the logged interval.
static const char *sampleReason(Schedule *s, Swap now, const char *event) {
    Swap last = s->probe;
    s->probe = now;
    if (event) {
        s->until = now.time + 300;
    } else if (comparable(last, now) &&
               (now.in - last.in) + (now.out - last.out) >=
                   (now.time - last.time) * 16 * 1048576) {
        if (now.time >= s->until) event = "swap";
        if (now.time + 60 > s->until) s->until = now.time + 60;
    }
    if (!event && now.time >= s->until && now.time < s->next) return NULL;
    s->next = now.time < s->until ? s->until : now.time + 300;
    return event ? event : now.time < s->until ? "burst" : "periodic";
}

static bool sameLiveProcess(uint64_t first, uint64_t last, uint64_t exitTime) {
    return first && first == last && !exitTime;
}

typedef struct {
    uint64_t start, read, written;
} IO;

static bool ioDelta(IO previous, IO current, uint64_t *read, uint64_t *written) {
    if (!current.start || previous.start != current.start ||
        previous.read > current.read || previous.written > current.written)
        return false;
    *read = current.read - previous.read;
    *written = current.written - previous.written;
    return true;
}

// PID 1 can be an adoption after the original parent exited.
static bool verifiedParent(uint32_t ppid, uint64_t parent, uint64_t child) {
    return ppid > 1 && parent && parent < child;
}

static const char *shortName(const char *comm, size_t capacity) {
    const char *safe = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_.-";
    if (!*comm || !memchr(comm, 0, capacity) || comm[strspn(comm, safe)]) return "?";
    return comm;
}

static char pathState(uint32_t dev, uint64_t ino, int error, uint32_t foundDev, uint64_t foundIno) {
    if (error) return error == ENOENT ? '!' : '?';
    return dev == foundDev && ino == foundIno ? 0 : '*';
}
