SDS Stability3 - Input, Crash and Widescreen Test1 - Windows x64
UPDATE FOR THE EXISTING D:\RetroBatLink TEST2 INSTALLATION, NOT A CLEAN INSTALLER.

INSTALL
1. Exit SDS from its tray, RetroBat and all SDS games. Keep the entire extracted
   package together. Run Install.bat. No administrator prompt or new drivers.
2. Setup verifies the Test2 host, all payload hashes and required existing files,
   then saves a verified rollback copy before committing changes.
3. Start SDS normally. Connect the initiating handheld first, then the second.
   Fresh-session initiator remains P1; Resume retains the existing seats.
4. Run Collect-Stability-Logs.bat if something fails, even if SDS has crashed.
   It also installs into D:\RetroBatLink\SunshineDualScreen.

WHAT CHANGES
- Xenia and TeknoParrot core games receive one private logical XInput controller
  at index 0 in each process: P1 physical slot 0, P2 physical slot 1.
  State, extended state, capabilities, rumble and keystrokes are isolated.
- Native arcade games keep their existing private network/IPC routing. Emulator
  cores and Xenia keep their own networking; the input shim does not rewrite it.
- TeknoParrot XML launch support selects the matching configured SDS profile.
  Both UI instances can coexist; stock installations remain visible/unmodified.
- Both players' configured 18 native + 17 core arcade profiles use logical pad 0
  and borderless fullscreen fields. A game may still require its own video mode.
- First-run game-folder copies show P1 a progress window and write progress to
  live logs. Completed independent copies are reused, partial copies can resume.
- Exit cleanup closes owned child games before their TeknoParrot UI.
- Frontend handoff neutralizes retained pads, reattaches feedback and gates held
  inputs until released. It does not repeatedly take focus from your PC work.
  If you clicked your main desktop, click RetroBat when you want to control it.
- Automatic small crash dumps and metadata under config\crash-dumps, including
  watchdog debug traps. This diagnoses the crash; it is not proof it is fixed.
- Web log exports include snapshot UTC. Offline collector reads actual disk logs,
  Windows crash events and newest crash dumps without needing a live web server.

WIDESCREEN
- Dreamcast: built-in game-specific widescreen profiles enabled, generic expansion
  disabled to avoid applying both. Per-title support varies.
- DuckStation: geometry widescreen enabled and display aspect 16:9. Existing
  per-game settings remain authoritative; verify HUD/culling visually.
- PCSX2: built-in matching widescreen patches enabled. No GT4 network changes.
- GameCube: game-ID-specific official Dolphin Gecko codes for USA 1080 Avalanche
  GTEE01 and Kirby Air Ride GKYE01 only, temporarily applied to both portable
  copies while playing. Original settings are restored after exit. Interrupted
  changes have an on-disk recovery journal, restored at next GC launch/rollback.
- STOCK DOUBLE DASH AND DOUBLE DASH LAN EDITION ARE LEFT ALONE.
- No new unlocks, health codes or broad unsupported per-game hacks.

TEST ORDER
1. Xenia: each handheld controls only its own game. Exit; check RetroBat without
   disconnecting. If PC focus was moved intentionally, click RetroBat first.
2. Manx TT: P2 can insert credits and steer independently; check link and exit.
3. Sonic Racing: allow first-run copy; watch P1 progress/live logs; check launch,
   independent controls/audio and linked game. Do not assume copy completion is
   game compatibility proof.
4. Regression: Flycast controls, fresh P1 roles, Resume, Select+Start and duplicated
   HDMI switch recovery. Flycast LAN has NOT been verified.
5. Visual check 1080/Kirby widescreen and PS1/PS2/DC matching profiles.

ROLLBACK
Close SDS/RetroBat/games. Run Rollback.bat in this extracted package. It uses
Last-Backup.txt written by Install.bat. Current mutable XML/CFG/INI/TOML files
are retained in the rollback snapshot before original bytes are restored.
Unexpected later changes to scripts/binaries stop rollback for review.
No ROMs, saves, BIOS, keys, original RetroBat or drivers are replaced.

SHARING LOGS
Small dumps contain process stack memory and may include incidental private data.
The collector does not deliberately copy ROMs, BIOS, keys, saves or account XMLs.
Review before sharing publicly. Logs may contain game/folder/usernames.

See CHECKLIST.md for hardware-tested status and TEST-RESULTS.txt for automated tests.
