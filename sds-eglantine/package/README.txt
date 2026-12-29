SDS Eglantine v1.2.1 and Flycast Battle Cable test

Requires the SDS Quit App Test and existing SDS native input runner.
Close SDS and RetroBat Link, then run Install.bat. The installer downloads
and verifies the official Eglantine ZIP. Download-Eglantine.bat can cache
it separately. Rollback.bat restores the host, launcher, and frontend
files and archives the two portable profiles.

Prepare your own game and system data in each portable profile using the
stock Eglantine UI. Use Setup-Eglantine-Seat.bat 1 and then 2 before the
first game. Close the setup windows when done. The two portable folders
are D:\RetroBatLink\emulators\SDS-NX2-P1\user and SDS-NX2-P2\user.
Put your game in D:\RetroBatLink\roms\switch2-eglantine. Both seats must
use matching game versions.

In RetroBat Link choose Switch 2 - Eglantine Link. The stock SDL frontend joins an unlisted room on 127.0.0.1:24873.
The Windows release omits room hosting. The installer includes a local-only
companion built from the Eglantine v1.2.1 room sources. In Mario
Kart World hold the L/R bumpers and click the left stick at mode
selection, then
use LAN Play and create/join the race. The first full race is the test.
The triggers map to Pro Controller ZL/ZR. Select+Start on P1 returns to
RetroBat Link.

For Virtual-On, F355, Aero Dancing F/i, Sega Tetris and Hell Gate filenames,
the existing Flycast launcher applies direct Battle Cable peer addresses
at runtime. Both copies must already be Flycast 2.3 or newer. Existing
Flycast executable files and INI files are preserved. Virtual-On's link
menu opens with L+R+A+Start at its title screen.
