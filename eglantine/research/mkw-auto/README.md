# Mario Kart World automatic frame rate

This is a source-only draft of the timing controller. It is independent of the
Eglantine executable and adds no settings or Ninja targets. The controller and
probe are derived from mkw-recomp revision
6373597e910628d6c7e921213f81198b76bfd4c8 under the accompanying MIT license.

At a 60 Hz simulation rate, the controller returns intervals 1, 2, 3, and 4,
which correspond to 60, 30, 20, and 15 FPS. Its inputs are the measured frame
work, real period, and game time advanced, in milliseconds. Out-of-race
updates must cap the controller at interval 2, and the caller must preserve
the original movie and cup-opening timing.

The integration still needs a validated Windows x64 guest callback for the
1.8.0 frame-update hook, plus race-scene entry and exit signals. Model inputs
in the probe cannot establish multiplayer correctness. Use the real guest
clock when validating the integrated hook. Compare both seats streaming on
the same linked race with Odin hosting, with frame generation initially off.

To run the standalone probe on a C11 host:

    cc -std=c11 -Wall -Wextra -Werror fps_auto.c fps_auto_probe.c -o fps_auto_probe
    ./fps_auto_probe steady
    ./fps_auto_probe cap
    ./fps_auto_probe startup

At the pinned revision the expected outputs are `3 0 1`, `2`, and `4 1`.

## Read-only hook check on a loose dump

If the matching 1.8.0 dump already has a loose `exefs\main`, run:

    py -3 inspect_mkw_hooks.py "D:\path\to\exefs\main"

The checker accepts the build ID observed on both SDS seats. It reads the
existing NSO, resolves the relative relocation records for the update slot
and scene entry slots, and prints JSON. An executable target that is shared
by two scenes is a reason to distinguish them at the vtable slot rather than
by function address. The checker does not establish which scenes execute
during a wireless race. Keep the game file local. The JSON contains module
offsets and checks with no game bytes, keys or save data.
