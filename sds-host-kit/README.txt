SDS Audio3 Windows x64 test update

Exit SDS using the tray, RetroBat and the test emulators. Extract this folder,
then run Install.bat. Start SDS normally and test Tetris DX for 20 seconds on
both handhelds. Use Select+Start to exit the game, then run Collect-Audio.bat.
Upload the desktop SDS-Audio3-*.zip if either side remains silent.

This updates the verified Stability 024 host, adding the exact Gearboy,
Gearlynx, Gearsystem and approved TeknoParrot core seat paths to its existing
process-loopback audio permission list. Each PID must still match its seat's
p1.pid or p2.pid. There is no desktop-mix audio fallback. It retains existing
silent endpoint selection, controller code, fullscreen settings and Resume.
Audio capture statistics are appended to config/audio1.log and audio2.log.

If TeknoParrot's SDS manifest is installed, repair both frontend definitions
and rebuild its custom-teknoparrot.cfg from the existing approved entries whose
game paths are present. No emulator recopy, additional game profiles or ROMs.
No changes to the working handheld collections, saves, HIDHide or drivers.

Undo.bat restores only this update's verified snapshot under
D:\RetroBatLink\SDS-backups\SDS-Audio3-*.

Sonic Drift 2's check-cartridge link error remains under investigation.
Windows device/stream behavior must be verified on the host PC.
Corresponding modified host source is included; upstream GPLv3 license applies.

Select+Start: 100 ms hold with 25 ms polling in recognized installed game-pair
launchers. Originals are backed up and restored by Undo. Emulator shutdown can
take longer than the hold threshold. Frontend and Resume scripts are retained.
