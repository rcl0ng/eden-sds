SDS Eglantine settings picker
============================

Extract the whole ZIP and run SDS-Settings.bat. It uses the installed
matched-room SDS launcher in D:\RetroBatLink and preserves the current
settings when opened. For another installation, run:
  SDS-Settings.bat -Root "E:\RetroBatLink"

Main menu
  1-5  Readiness delay, pipeline-build cap, shared shader allowance,
       pressure eviction, and shader cache seed.
  R    Switch between Matched and Legacy room.
  F/G  Turn frame gen on/off on both seats.
  V    Open graphics presets and NVN cache budget.
  S    Open the startup tester and worker-count presets.
  M    Capture a memory snapshot, including GPU memory when available.
  Q    Quit.

Graphics menu
  1-5  The existing presets for both NVN or one Emulated GPU seat.
  6-7  Set or remove the NVN cache budget override for both seats.
  8    Switch only P1 to Emulated GPU without changing its other values.
  R    Restore the original graphics values saved by the graphics tester.
  Q    Return to the main menu.

Startup tester
  1    Remove the startup-test override.
  2-4  Shader translation worker limit, fixed P2 delay, or both.
  5-6  Translation limit plus a pipeline-build or deferred pool limit.
  Q    Return to the main menu.

A fixed P2 delay can add to the main menu's P1-readiness delay. Use one
delay at a time for an A/B test. The graphics presets explicitly set
frame generation, so apply a preset before using F or G for a comparison.
Snapshot files go beside the extracted picker. The graphics and startup
tools retain their usual backups under D:\RetroBatLink\SDS-backups.
They can be used with both game windows closed. Memory snapshots can be
taken during gameplay.

L collects a memory snapshot, both seats' logs, live SDS and Sunshine logs,
room and launcher logs, and the SunshineDualScreen config tree, including
older session traces. It also captures selected renderer, CPU, core and system
settings for both seats, including Mario Kart World overrides when present.
Seat INIs show saved settings at collection time. Match launcher and emulator
logs to the relevant session for effective launch settings and race behavior.
Known credential and key paths are skipped.
LF includes private config for a local-only copy, including pairing state.
The ZIP goes under SDS-Diagnostics next to the settings picker. You can
collect while the game is running. Collection.txt records file timestamps
and any omissions. Review the archive before sharing it.

The rolling network trace saves .recent.log snapshots beside the room and
seat logs when an LDN disconnect is observed. It records packet sizes, routes,
socket outcomes and phase markers. Packet contents are excluded.

For a short CPU/GPU recording, open SDS-Settings.bat as administrator and
choose TRACE from pregame. Choose STOPTRACE just after the race or disconnect,
then L. L includes the latest completed recording from the SDS config folder.
The recording contains system-wide CPU samples and GPU activity. Windows
Performance Analyzer can show process activity and CPU stacks. Exact emulator
function names depend on matching symbols from the build.

X lists matching SDS processes and asks for YES before force-quitting.
This disconnects both streams and can interrupt saves. It targets Sunshine
Dual Screen, the two SDS Eglantine paths, and the legacy SDS room path.
