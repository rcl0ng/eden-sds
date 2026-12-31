#include <assert.h>
#include <math.h>
#include "race_pacing.h"

static int simulate(MkwRacePacing *state, double work_ms) {
    int interval = 0;
    for (int frame = 0; frame < 400; ++frame) {
        const double game_ms = state->controller.iv * (1000.0 / 60.0);
        const double real_ms = work_ms > game_ms ? work_ms : game_ms;
        interval = mkw_race_pacing_interval(state, work_ms, real_ms, game_ms);
    }
    return interval;
}

int main(void) {
    MkwRacePacing odin, magmi;
    mkw_race_pacing_reset(&odin);
    mkw_race_pacing_reset(&magmi);
    mkw_race_pacing_event(&odin, MKW_RACE_PREPARE);
    mkw_race_pacing_event(&odin, MKW_RACE_COUNTDOWN);
    assert(simulate(&odin, 60.0) == 0);

    for (int seat = 0; seat < 2; ++seat) {
        MkwRacePacing *state = seat ? &magmi : &odin;
        mkw_race_pacing_event(state, MKW_RACE_WIRELESS_MODE);
        mkw_race_pacing_event(state, MKW_RACE_COUNTDOWN);
        assert(simulate(state, 60.0) == 0);
        mkw_race_pacing_event(state, MKW_RACE_PREPARE);
        mkw_race_pacing_event(state, MKW_RACE_INTRO);
        assert(simulate(state, 60.0) == 0);
        mkw_race_pacing_event(state, MKW_RACE_COUNTDOWN);
        assert(mkw_race_pacing_interval(state, NAN, 40.0, 33.3) == 0);
    }

    assert(simulate(&odin, 37.0) == 3);
    assert(simulate(&magmi, 59.0) == 4);
    assert(simulate(&odin, 12.0) == 1);
    assert(magmi.controller.iv == 4);

    mkw_race_pacing_event(&magmi, MKW_RACE_FINISH);
    assert(simulate(&magmi, 60.0) == 0);
    mkw_race_pacing_event(&magmi, MKW_RACE_TIME_TRIAL);
    mkw_race_pacing_event(&magmi, MKW_RACE_PREPARE);
    mkw_race_pacing_event(&magmi, MKW_RACE_COUNTDOWN);
    assert(simulate(&magmi, 60.0) == 0);

    mkw_race_pacing_event(&odin, MKW_RACE_FINISH);
    mkw_race_pacing_event(&odin, MKW_RACE_PREPARE);
    mkw_race_pacing_event(&odin, MKW_RACE_COUNTDOWN);
    assert(mkw_race_pacing_interval(&odin, 12.0, 16.7, 16.7) == 1);
}
