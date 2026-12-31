/* From mkw-recomp's test_fps_auto.py at the same revision. See LICENSE.mkw-recomp. */

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "fps_auto.h"

static FpsAuto a;
static double tick_ms(void) { return 1000.0 / (a.hz > 0 ? a.hz : 60); }

// n frames measured ms each (real: the longer of it and the interval, game: the interval), the interval after
static int run(int n, double ms) {
    for (int i = 0; i < n; i++) {
        double game = a.iv * tick_ms(), real = ms > game ? ms : game;
        fps_auto_step(&a, ms, real, game);
    }
    return a.iv;
}

// #655's model: what the frame measures depends on the interval it runs at (the CPU's clock follows its load)
static int run_clocked(int n, const double by_iv[5]) {
    for (int i = 0; i < n; i++) {
        double ms = by_iv[a.iv], game = a.iv * tick_ms(), real = ms > game ? ms : game;
        fps_auto_step(&a, ms, real, game);
    }
    return a.iv;
}

int main(int argc, char **argv) {
    fps_auto_reset(&a);
    const char *s = argv[1];
    if (!strcmp(s, "steady")) {   // 36 ms frames for 30 s: 3, and how often it changed after settling
        run(60, 36);
        int changes = 0, last = a.iv;
        for (int i = 0; i < 600; i++) {
            run(1, 36);
            changes += a.iv != last, last = a.iv;
        }
        int settled = a.iv, fast = run(600, 12);   // each run in its own statement: argument order is unspecified
        printf("%d %d %d\n", settled, changes, fast);
    }
    if (!strcmp(s, "stall")) {    // 20 fps for 10 s, 2 s of 300 ms frames, then 20 fps again
        int before = run(200, 40);
        int during = run(7, 300);
        printf("%d %d %d\n", before, during, run(100, 40));
    }
    if (!strcmp(s, "late")) {     // 19 ms measured at 60 fps, the pacer catching up: real 16.7, no game time lost
        a.median_up = argc > 2;
        for (int i = 0; i < 600; i++) fps_auto_step(&a, 19, 1000.0 / 60, 1000.0 / 60);
        printf("%d\n", a.iv);
    }
    if (!strcmp(s, "clocked")) {  // #655: 20 fps held, a heavy stretch to 15, then the CPU's clock follows the interval
        int held = run(400, 45);
        int heavy = run(120, 80);
        const double by_iv[5] = {0, 30, 40, 45, 60};   // at 15 fps it measures 60 ms: never fits 20 by itself
        printf("%d %d %d\n", held, heavy, run_clocked(60 * 40, by_iv));
    }
    if (!strcmp(s, "cap")) {      // out of a race the slowest is 30 fps
        fps_auto_cap(&a, 2);
        printf("%d\n", run(300, 60));
    }
    if (!strcmp(s, "hz120")) {    // 120 Hz ticks: 36 ms frames are 5 ticks (24 fps), 15 fps at most is 8
        a.hz = 120;
        int at36 = run(300, 36), at100 = run(300, 100);   // gcc evaluates printf's arguments right to left
        printf("%d %d\n", at36, at100);
    }
    if (!strcmp(s, "hitch")) {   // 19 ms frames, then one 86 ms frame and a short burst: no forced 20 fps
        for (int i = 0; i < 300; i++) fps_auto_step(&a, 19, 19, 1000.0 / 60);
        int before = a.iv, worst = a.iv;
        const double burst[] = {86, 40, 40, 33, 33, 40, 50, 45};
        for (int i = 0; i < 8; i++) {
            fps_auto_step(&a, burst[i], burst[i], 1000.0 / 60);
            if (a.iv > worst) worst = a.iv;
        }
        for (int i = 0; i < 200; i++) {
            fps_auto_step(&a, 19, 19, 1000.0 / 60);
            if (a.iv > worst) worst = a.iv;
        }
        printf("%d %d\n", before, worst);
    }
    if (!strcmp(s, "miss30")) {   // 35 ms misses a 33.3 ms slot: still 20 fps
        printf("%d\n", run(400, 35));
    }
    if (!strcmp(s, "startup")) {   // 200 ms from the first frame: 15 fps within 2 s, one step
        int changes = 0, prev = a.iv;
        for (int i = 0; i < 10; i++) {
            double m = 200 + (i & 1 ? 5.0 : -5.0);
            int iv = fps_auto_step(&a, m, m, -1);
            changes += iv != prev;
            prev = iv;
        }
        printf("%d %d\n", a.iv, changes);
    }
    return 0;
}
