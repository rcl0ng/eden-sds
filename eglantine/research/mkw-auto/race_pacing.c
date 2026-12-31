#include <math.h>
#include "race_pacing.h"

void mkw_race_pacing_reset(MkwRacePacing *state) {
    *state = (MkwRacePacing){0};
    fps_auto_reset(&state->controller);
}

// Adapted from the sequence-event approach in mkw-recomp's race_scene.c,
// commit 6373597e910628d6c7e921213f81198b76bfd4c8 (MIT).
// Limit this draft to ordinary linked races. Free roam and time trials
// retain their original timing.
void mkw_race_pacing_event(MkwRacePacing *state, MkwRaceEvent event) {
    const bool was_racing = state->racing;
    switch (event) {
    case MKW_RACE_WIRELESS_MODE:
        mkw_race_pacing_reset(state);
        state->wireless = true;
        break;
    case MKW_RACE_PREPARE:
        state->race_pending = state->wireless;
        state->racing = false;
        break;
    case MKW_RACE_INTRO:
        state->racing = false;
        break;
    case MKW_RACE_COUNTDOWN:
        if (state->race_pending) {
            state->race_pending = false;
            state->racing = true;
        }
        break;
    case MKW_RACE_FINISH:
        state->race_pending = false;
        state->racing = false;
        break;
    case MKW_RACE_MENU:
    case MKW_RACE_TIME_TRIAL:
        mkw_race_pacing_reset(state);
        break;
    }
    if (was_racing != state->racing) {
        fps_auto_reset(&state->controller);
    }
}

int mkw_race_pacing_interval(MkwRacePacing *state, double measured_ms,
                             double real_ms, double game_ms) {
    if (!state->racing || !isfinite(measured_ms) || measured_ms <= 0 ||
        !isfinite(real_ms) || real_ms <= 0 || !isfinite(game_ms) || game_ms <= 0) {
        return 0;
    }
    return fps_auto_step(&state->controller, measured_ms, real_ms, game_ms);
}
