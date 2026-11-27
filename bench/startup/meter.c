// Linux: same CLOCK_MONOTONIC as the Python parent. No I/O between marks.
#include <stdio.h>
#include <stdint.h>
#include <time.h>
#include <stdlib.h>
static struct sample { const char *name; int64_t ns; } samples[128];
static int n;
void bench_mark(const char *name) {
    struct timespec t;
    if (n == 128 || clock_gettime(CLOCK_MONOTONIC, &t)) abort();
    samples[n++] = (struct sample){name, (int64_t)t.tv_sec * 1000000000 + t.tv_nsec};
}
void bench_dump(void) {
    for (int i = 0; i < n; ++i)
        fprintf(stderr, "BENCH %s %lld\n", samples[i].name, (long long)samples[i].ns);
}
