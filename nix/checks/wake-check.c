#include <assert.h>
#include <string.h>
#include "metrics.h"

int main(void) {
    Schedule s = {0};
    Swap now = {.valid = true};
    assert(!strcmp(sampleReason(&s, now, "start"), "start"));
    for (int i = 1; i < 100; i++) {
        now.time = i * 3;
        assert(!strcmp(sampleReason(&s, now, NULL), "burst"));
    }
    now.time = 300;
    assert(!strcmp(sampleReason(&s, now, NULL), "periodic"));
    now.time += 3;
    now.in += 12 * 1048576;
    assert(!sampleReason(&s, now, NULL));
    now.time += 3;
    now.in += 24 * 1048576;
    now.out += 24 * 1048576;
    assert(!strcmp(sampleReason(&s, now, NULL), "swap"));
    now.time += 3;
    now.out += 48 * 1048576;
    assert(!strcmp(sampleReason(&s, now, NULL), "burst"));
    now.time += 57;
    assert(!strcmp(sampleReason(&s, now, NULL), "burst"));
    now.time += 3;
    assert(!strcmp(sampleReason(&s, now, NULL), "periodic"));
    now.time += 297;
    assert(!sampleReason(&s, now, NULL));
    now.time += 3;
    assert(!strcmp(sampleReason(&s, now, NULL), "periodic"));
    now.time += 1;
    assert(!strcmp(sampleReason(&s, now, "wake"), "wake"));
    now.time += 3;
    now.in += 99 * 1048576;
    assert(!strcmp(sampleReason(&s, now, NULL), "burst"));
    assert(s.until == now.time + 297);
    assert(!comparable((Swap){0}, now));
    assert(!comparable(now, (Swap){.valid = true, .time = now.time + 3}));

    assert(sameLiveProcess(1, 1, 0));
    assert(!sameLiveProcess(0, 0, 0)); // permission denied
    assert(!sameLiveProcess(1, 0, 0)); // disappeared during collection
    assert(!sameLiveProcess(1, 1, 2)); // zombie
    assert(!sameLiveProcess(1, 2, 0)); // PID reused during collection
    assert(verifiedParent(5, 20, 30));
    assert(!verifiedParent(1, 10, 30)); // adopted
    assert(!verifiedParent(5, 0, 30)); // absent, exited, denied or reused
    assert(!verifiedParent(5, 40, 30)); // newer than child
    assert(!verifiedParent(5, 20, 20)); // ambiguous
    assert(!verifiedParent(5, 20, 0));
    assert(!strcmp(shortName("nixd-eval", 10), "nixd-eval"));
    assert(!strcmp(shortName("abc", 3), "?"));
    assert(!strcmp(shortName("a/b", 4), "?"));
    assert(!strcmp(shortName("x\ny", 4), "?"));
    assert(pathState(1, 2, 0, 1, 2) == 0);
    assert(pathState(1, 2, 0, 2, 2) == '*');
    assert(pathState(1, 2, 0, 1, 3) == '*');
    assert(pathState(1, 2, ENOENT, 0, 0) == '!');
    assert(pathState(1, 2, EPERM, 0, 0) == '?');
    assert(pathState(1, 2, EACCES, 0, 0) == '?');
    assert(pathState(1, 2, EIO, 0, 0) == '?');
    IO old = {1, 500, 10};
    uint64_t r, w;
    assert(ioDelta(old, (IO){1, 500, 22}, &r, &w) && r == 0 && w == 12);
    assert(!ioDelta(old, (IO){2, 700, 30}, &r, &w)); // PID reused
    assert(!ioDelta(old, (IO){1, 499, 10}, &r, &w));
    assert(!ioDelta((IO){0}, old, &r, &w)); // absent or denied last time
}
