#ifndef SDS_MKW_RACE_PACING_H
#define SDS_MKW_RACE_PACING_H

#include <stdbool.h>
#include "fps_auto.h"

typedef enum {
    MKW_RACE_PREPARE,
    MKW_RACE_INTRO,
    MKW_RACE_COUNTDOWN,
    MKW_RACE_FINISH,
    MKW_RACE_MENU,
    MKW_RACE_TIME_TRIAL,
    MKW_RACE_WIRELESS_MODE
} MkwRaceEvent;

typedef struct {
    FpsAuto controller;
    bool wireless;
    bool race_pending;
    bool racing;
} MkwRacePacing;

void mkw_race_pacing_reset(MkwRacePacing *state);
void mkw_race_pacing_event(MkwRacePacing *state, MkwRaceEvent event);

// Return zero to use the original game's timing. Call before the next guest update.
// The caller supplies timing for the previous real guest frame, before frame generation.
int mkw_race_pacing_interval(MkwRacePacing *state, double measured_ms,
                             double real_ms, double game_ms);

#endif
