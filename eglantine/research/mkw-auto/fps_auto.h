/* Frame-rate controller declarations derived from mkw-recomp.
 * Copyright (c) 2026 Adrià. Distributed under LICENSE.mkw-recomp.
 */
#ifndef SDS_MKW_FPS_AUTO_H
#define SDS_MKW_FPS_AUTO_H

#ifdef __cplusplus
extern "C" {
#endif

#define FPS_AUTO_MAX 4
#define FPS_AUTO_HIST 120
typedef struct {
    double hist[FPS_AUTO_HIST], real[FPS_AUTO_HIST];   // real: one period per frame, newest at n_real-1
    unsigned head, n, since, n_real, hold, hold_s;
    int iv, downed;
    double stall_ms;   // how long the frames have been slower than any interval holds (fps_auto.c)
    int fits;          // the last frames before it fitted the interval
    int hz;            // the vsync rate the interval counts in, 0: 60 (set after fps_auto_reset)
    // trials toward a faster interval below 30 fps (fps_auto.c): the intervals that held HELD_S, frames left of the
    // trial under way (from: the interval it left), frames until the next one and its wait in seconds
    unsigned held, trial, trial_wait;
    int trial_from, trial_ok;   // trial_ok: one held, not yet HOLD_MIN_S without an up
    double trial_s;
    // game time the frames lost (real time past it), decayed over about two seconds: all frames, and those run at this
    // interval that a stall does not explain (fps_auto.c)
    double lost, lost_held;
    int cap;         // the slowest interval the caller uses now, 0: none (fps_auto_cap)
    int median_up;   // 1: up on the median alone, without the game time lost (the rule before it; set by the caller)
} FpsAuto;
void fps_auto_reset(FpsAuto *a);   // interval 1, no history
void fps_auto_cap(FpsAuto *a, int cap);   // the slowest interval in use now (out of a race: 30 fps), 0 none
// A frame's game measure, real period and game time (below 0: not known, its interval's) in, the interval to use out
int fps_auto_step(FpsAuto *a, double measured_ms, double real_ms, double game_ms);

#ifdef __cplusplus
}
#endif

#endif
