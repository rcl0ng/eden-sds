SDS Arcade4 - Launch, Native Audio and Stall Diagnostics - Windows x64 Test1
Incremental update for the installed SDS Stability3 build, not a clean install.

INSTALL
1. Exit SDS from the tray, RetroBat and all games before running Install.bat.
2. Extract the whole ZIP. Keep its files together. Run Install.bat.
3. Setup checks the installed host and helper/launcher hashes, verifies the new
   payload, and saves byte-verified backups before replacing files.
4. Start SDS normally. Fresh-session starter and Resume behavior are retained.

CHANGES
- Native TeknoParrot games (MKDX/Sonic and native candidates) switch audio capture
  from the UI root to the actual detected game process tree. This is a targeted
  fix attempt, not hardware proof that all native audio paths now work.
- SF Rush and other emulator-core entries retain their existing audio selection.
  SF Rush audio is user-confirmed working; linked gameplay is not confirmed.
- At launch, P1's game is raised above the verified SDS RetroBat frontend without
  persistent topmost or simulated clicks. Bounded activation retries apply only
  when SDS/RetroBat already owns focus. A main-desktop app retains focus.
  No frontend is hidden or terminated by the handoff.
- Core networking stays unchanged, but passive bind/send/receive endpoint and
  result logging is now enabled. Native loopback routing stays unchanged.
  Pending async sends are counted as accepted requests; asynchronous receive
  completions are NOT counted. Zero counters do not prove no network traffic.
- Named and ordinal XInput calls log bounded result/button transitions, including
  unsupported logical-index requests, to investigate Manx P2 coin input.
- Every five seconds, game-health logs record CPU deltas, window responsiveness,
  thread wait-reason counts and foreground PID. Low CPU does not itself mean hang.
- Capture-Arcade-Stall.bat captures small dumps from both currently published,
  validated SDS arcade game processes, plus current disk log tails. Use WHILE the
  game is stalled, before Select+Start. It writes a ZIP to the Windows desktop.
  It also installs to D:\RetroBatLink\SunshineDualScreen.

RETAINED
Existing SDS host, pairings, drivers, Resume, duplicated HDMI, Select+Start timing,
SF Rush core audio path, Flycast/Xenia input routing, widescreen settings, all
profiles/collections and completed game copies. Nothing is downloaded or recopied
by this updater. Existing first-run preparation behavior is not changed.
No new originals/shared-asset mode: keep working stock game folders untouched.

NEXT TESTS
1. MKDX: check game above loading artwork and audible gameplay on both handhelds.
   If either stalls, run Capture-Arcade-Stall.bat before exiting the game.
2. Sonic: check both audio paths, launch placement, and linked gameplay stability.
3. Manx TT: press P2 coin and steering/start separately, then export current logs.
4. SF Rush: confirm its working audio is retained; try link and export logs.
   This update adds evidence for link investigation; it does not claim a LAN fix.

LOG/DUMP PRIVACY
Small dumps include stack memory and can contain incidental private data. They
are not full-heap dumps. Logs include local paths/endpoints. Review before public
sharing. The collector does not intentionally copy ROMs, keys, saves or account
profiles. Capturing a dump may briefly pause a game.

ROLLBACK
Close SDS/RetroBat/games, then run Rollback.bat from this extracted package.
The rollback path is saved in Last-Backup.txt. All replaced helper/launcher files
are backed up and verified. Unexpected later changes stop rollback for review.

LIMITS
The MKDX/Sonic stall causes, Manx P2 coin failure and missing LAN sessions remain
unproven. The new logging and stall dump are designed to identify them. Hardware
focus/audio/link verification is still needed on the two handhelds.
