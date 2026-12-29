Sunshine Dual Screen / Display and GBA / Windows x64 Test 1

Close SDS from the tray and close RetroBat Link before installation.
This is an update for the verified Arcade6 host. Run Install.bat -Preflight
to check, then Install.bat to apply. Rollback.bat restores the previous host
and installed files. Keep the backup path printed by setup.

1080p is the default for SDS virtual monitors. Each client supplies its own
requested size. Driver-rejected modes may be streamed from a fallback virtual
mode. Check SDS Live Logs for requested, applied and encoded sizes. The
physical monitor and HDMI dongle arrangement belong to Windows. Test a
headless start and monitor wake with the hardware before relying on it.
The Restart Dual Screen tray entry disconnects streams and uses the same
quiet launcher after the old host exits. Quitting RetroBat leaves its SDS
session open on the virtual desktop. Quit App in Moonlight still ends it.

GBA setup
The installer merges es_systems-gba.cfg into RetroBat Link's es_systems.cfg.
It uses the GBA theme, your ROM path directly and your existing gamelist.
Windows x64 VBA-M 2.2.3 is installed into SDS-GBA-P1 and SDS-GBA-P2.
Each has its own vbam.ini, saves and states. The launcher enables VBA-M's
same-machine local cable and maps the PIDs to the existing SDS audio streams.
The initial bindings assume the two SDS XInput pads are the first two SDL
game controllers. If another controller claims a slot, use each VBA-M
copy's Input configuration to confirm which pad it sees.
Start with Mario Kart Super Circuit in Multi-Pak mode. Check one complete
race, distinct pads/audio, and P1 Select+Start. Attach SDS Live Logs if
anything fails. Library entries are launch candidates; individual games
may need a specific local multiplayer mode or may lack cable play entirely.

VBA-M is GPL-licensed. Upstream source and matching release:
https://github.com/visualboyadvance-m/visualboyadvance-m/tree/v2.2.3
https://github.com/visualboyadvance-m/visualboyadvance-m/releases/tag/v2.2.3
