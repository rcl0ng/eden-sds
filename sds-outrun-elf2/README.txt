OutRun 2 SP SDX ElfLdr2 update for SDS Arcade6

1. Close SDS, RetroBat and both TeknoParrot copies.
2. Extract the full ZIP and run Install.bat.
3. Open your usual OutRun entry in RetroBat. SDS selects the new ElfLdr2
   profile for each player while keeping the existing game copy directories.
4. Test driving, audio, and linking in both seats. Use fresh SDS Live Logs
   if ElfLdr2 fails to start or the cabinets cannot see each other.

Both SDS TeknoParrot copies must already expose GameProfiles\or2spdlxelf2.xml
at revision 8 or newer. The updater uses the installed definition and validates
it against the supplied template. It does not install TeknoParrot components.

The upgrade carries compatible settings and first-seat driving bindings from
each old OutRun profile. Both SDS seats use logical XInput slot 0 internally.
Cabinet IPs are P1 127.0.0.2 and P2 127.0.0.3. This preserves the same-PC
networking scheme. Topology and actual linked play need an in-game test.
Configured ElfLdr2 XInput profiles keep their existing game settings. Blank
ElfLdr2 profiles are filled from the corresponding old SDS profile.

L3 maps to Test and R3 to the primary Service action where those controls
exist on the SDS XInput profiles. The updater reports missing actions and
any existing stick-click overlaps in
D:\RetroBatLink\SunshineDualScreen\config\Arcade-Service-Bindings.txt.
OutRun also exposes a separate operator Test Mode launch in the UI. L3 binds
the in-game Test input and does not launch that separate program.

Backups go into D:\RetroBatLink\SDS-backups. To restore the previous profiles
and launcher, close SDS and games and run Rollback.bat from this folder.
