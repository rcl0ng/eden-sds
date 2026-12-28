SDS Arcade6 - Coordinated 1080p / Aspect / Input IPC / Exit Diagnostics Test1
Windows x64 test UPDATE for the installed Arcade5 package. No emulator downloads.

INSTALL
Exit SDS from the tray, RetroBat and all games. Extract the whole ZIP, then run
Install.bat. Setup verifies the existing host/helper/launcher and payload hashes,
backs up original files/configs and verifies every committed replacement.
Keep this extracted package; Rollback.bat restores the verified original bytes.

COORDINATED DISPLAYS
The host now creates and recovers both owned virtual displays at 1920x1080.
P1 goes immediately right of the existing non-SDS desktop; P2 goes right of P1.
For a 2560-wide physical desktop, P1 starts at X=2560 and P2 at X=4480.
Capture routing and placement resolve actual 1080p monitor rectangles. A stale
720p owned route is rejected and repaired rather than accepted as ready.
Existing physical display paths, shared clone sources and modes are retained.
The monitor+HDMI-dongle duplication is not intentionally changed.
Moonlight may still request a 720p encode; the source virtual desktop stays 1080p.
Hardware validation of capture/scaling, headless dongle and switch recovery needed.

ASPECT POLICY
All 35 configured SDS arcade entries (70 player profiles) receive an aspect audit.
- Keep existing Widescreen and True Widescreen selections and internal multipliers.
- Model 2/3 with Widescreen enabled retain their working fullscreen presentation.
- Vegas True Widescreen remains selected; proportional/fit presentation stays on
  so a revision mismatch falling back to 4:3 cannot silently force widescreen.
- Other entries are not given a stretch flag solely to fill a 16:9 display.
- Existing custom pixel width/height pairs are 1920x1080; custom toggles enabled.
Audit: SunshineDualScreen\config\Arcade-Aspect-Audit.csv
An enabled patch option is not proof of runtime patch activation. Confirm visually.
Rush 2049 does have its experimental True Widescreen option; it is retained.

MODEL 2 INPUT CANDIDATE
Private logical pad 0 and matching UI binding names remain in both instances.
The private JVS bridge now covers ANSI shared-memory opens/creates and named
mutex/event opens as well as the existing wide-character paths. New IPC tests
verify per-seat mappings through real child processes and x86/x64 injection.
This fixes missing bridge coverage, but it is NOT proof that it caused Manx P2
coin failure. Test P2 coin/start/steering and export fresh Live Logs.
Capability, controller selector and namespace diagnostics remain enabled.

EXIT LIFETIME AND LOGGING
Previously a UI root exit closed the entire owned job, including a live game.
The runner now retains live owned children after UI handoff. An atomic members
file keeps the actual game selectable even after its UI or loader has exited.
A live handoff test verifies the child survives UI exit and explicit quit cleans
only the owned job. Process exit codes, root handoff, cleanup reason and ownership
are logged. The launcher records the pair's state BEFORE cleanup, so a partner
closed by cleanup can be distinguished from the first process to exit.
A 5-second owned-game handoff grace period precedes partner cleanup. The missing
window timeout is 300 seconds, with the reason recorded.
Logs: SDS Live Logs / config\launcher.log and config\arcade-exits.jsonl.
The existing offline and arcade-stall collectors remain available.

RETAINED
Working native/core audio routing; fresh-starter roles and Resume; 100 ms
Select+Start; pairings; game copies; separate saves; drivers; regular RetroBat.
Rush adapter verification remains guarded by both installed cores' interface lists.
Read config\Rush-NetworkCheck.txt for its result. No linked-gameplay fix is claimed.
Xenia independent controls remain; 007 Reloaded lobby discovery is still unresolved.
Dreamcast/PS2 LAN and VMU/memory-card investigation are separate follow-up work.

TEST ORDER
1. Connect Odin+Magmi first. Confirm whole desktops/games visible at 1080p.
2. Manx TT: P2 coin/start/steering, widescreen view and separate audio.
3. Sonic: both games survive the second window appearing; audio/link regression.
4. MKDX: whole frame visible, no cropped corner. Its LAN discovery remains pending.
5. Rush 2049: compare both views/patch behavior and try link; export current logs.
6. Test Shield as P2 after the handheld baseline. Record any explicit reset versus
   Resume so process cleanup can be matched to the event.

LIMITS
Automated geometry, IPC, lifecycle, profile and rollback checks cannot validate
actual Windows display-driver transitions or real linked games on the host.
If a regression blocks play, exit SDS/games and run Rollback.bat from this package.
