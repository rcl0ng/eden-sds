SUNSHINE DUAL SCREEN | TeknoParrot Native LAN | Test 1a | Windows x64

INSTALL
1. Extract this complete ZIP to a normal folder, not inside an active emulator.
2. Exit SDS from its tray, RetroBat Link and both TeknoParrot players.
3. Run Install.bat. Administrator elevation and driver downloads are not needed.
4. Run Preflight.bat, start SDS normally, and connect both handhelds.
   Mouse mode OFF; press a gamepad button on each handheld before selecting a game.
5. Test Sonic & SEGA All-Stars Racing first. Its controls are:
   left stick steering; A accelerate; RT brake; LT item;
   Start start, Back/Select credit, LS click test, RS click service.
6. Select+Start on P1 for 100 ms closes the owned game processes and returns
   to RetroBat. SDS and the Moonlight Resume session are retained.

WHAT THIS INSTALLS
18 paired native LAN candidate profiles, with paths checked on your PC:
Batman; Cars; Chase HQ 2; Dead Heat; Fast & Furious Drift; Super Bikes;
Super Bikes 2; Super Cars; H2Overdrive; Mario Kart Arcade GP DX USA 1.06;
Mario Kart Arcade GP DX 1.18; OutRun 2 SP SDX; Sega Rally 3;
Storm Racer G; Sonic & SEGA All-Stars Racing; Storm Rider; Wacky Races;
Daytona Championship USA / Daytona3NSE.

Your existing 17 core-based entries and their launcher remain available.
No Gauntlet/shared-screen profiles, unverified extras or unrelated systems added.
No game files, TeknoParrot subscriptions, ROM downloads, BIOS downloads,
Windows drivers, adapters, HIDHide or regular RetroBat changes are included.
Use your already copied working TeknoParrot installation in both SDS folders.
Normal TeknoParrot licensing/entitlement requirements still apply.

ACTIVE XML FOLDERS
D:\RetroBatLink\emulators\SDS-TEKNOPARROT-P1\UserProfiles
D:\RetroBatLink\emulators\SDS-TEKNOPARROT-P2\UserProfiles
Unused XMLs (including duplicate nested profiles) are archived only after
verified backups. Other files in UserProfiles are retained. Missing game paths
are staged and reported instead of being added as broken active entries.
Daytona's missing GamePath is filled only when exactly one Daytona.exe is found
under D:\Game Library\Large Roms\Arcade (TeknoParrot)\Daytona3.game.
Existing secondary image/CHD paths in each installed profile are retained.

FIRST-LAUNCH COPIES / SPACE
A native title's first launch makes TWO INDEPENDENT FULL COPIES of its .game
folder, under each player's emulators\SDS-TEKNOPARROT-Pn\Games\<id> folder.
Allow approximately twice that title's source-folder size in additional space.
Large copies can take several minutes: progress is in SDS Live Logs and
Games\<id>\SDS-Copy.log. The RetroBat loading artwork can remain during this.
Future launches reuse the copies; writable cabinet settings and saves stay separate.
Original game folders are not modified. No hardlinks or shared writable game copies.
Do not delete these Games folders casually: they may contain your new saves.

INPUT / AUDIO / NETWORK
The native helper exposes one logical XInput controller (index 0) INSIDE each
owned native process. Both native XMLs therefore intentionally say index 0:
P1 maps actual Windows XInput slot 0; P2 maps actual slot 1.
Core-based entries still use their established index 0 / 1 settings.
Only the launched player UI/game process tree receives the native helper.
Each game's visible process is registered for its own SDS virtual display.
Each seat's UI process tree is selected separately for Windows process-loopback
audio; desktop-mix audio is excluded and the silent playback endpoint retained.
The helper gives native game processes virtual cabinet IPs 127.0.0.2 / 127.0.0.3,
private per-seat MAC identities and private TeknoParrot pipe/object namespaces.
It redirects supported IPv4 LAN UDP discovery to the other local seat.
No Windows IP addresses, physical MAC addresses or firewall rules are changed.
Online matching and score-upload options exposed in these XMLs are disabled.

TEST STATUS / GAME OPERATOR SETTINGS
This is an EXPERIMENTAL TEST BUILD, not a claim that all 18 games work together
on one PC. Automated Windows x64/x86 tests exercise private pads, independent
pipes, loopback discovery/replies, adapter identities, child injection and cleanup.
Actual game compatibility and audio on both handhelds still need your testing.
Games that keep link enable/cabinet numbers in their internal test-menu storage
may require one setup visit per player: link ON, cabinet number 1 / 2, matching
revision/region/course settings. XML settings are configured where exposed;
unknown internal game save formats have not been guessed or patched.
A game-specific loader can replace API hooks or use an unsupported network path;
report the title and collect logs if it fails. Do not apply generic random IP fixes.
Fullscreen settings are used where exposed; SDS places the visible game window
on that player's screen. No new unverified widescreen or unlock codes are added.

LOGS / ROLLBACK
Native helper, per-player PID/window and launch errors appear as NativeLAN lines
in the normal SDS Live Logs. Audio1 / Audio2 logs report the selected capture PID.
After exiting a test, run Collect-Logs.bat to create a desktop ZIP.
The collector records sanitized profile summaries, not full XML credentials.
Backups and the install/path-readiness reports are under:
D:\RetroBatLink\SDS-backups\NativeLAN-<timestamp>-<id>
Unused-Profiles\P1 and P2 contain readable copies of archived XMLs.
To roll back: close SDS, RetroBat Link and the games, then run Undo.bat.
It restores the previous host, profiles, frontend and scripts. Independent Games
folders are deliberately retained so a rollback does not discard new saves.
