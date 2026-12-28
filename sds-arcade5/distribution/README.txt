SDS Arcade5 - Model 2 Binding / Rush Network / 1080p Aspect Test1 - Windows x64
Incremental test update for the installed Arcade4 package. No downloads.

BEFORE INSTALL
Exit SDS from the tray, RetroBat and all SDS games. Extract the entire ZIP and
run Install.bat. Existing host/helper/launcher versions and payload hashes are
checked. All replaced files and the 70 current player XMLs receive verified
backups before changes commit. Rollback.bat restores those original bytes.

CONTROLLERS
Both players' configured arcade profiles use private logical XInput 0. Their
BindNameXi and BindName text is normalized to Input Device 0 too. Missing names
are generated from existing button/axis flags; coin/button mappings are retained.
The launch script repeats normalization before TeknoParrot starts each core.
This resolves the contradictory P2 labels and actual indices seen in Manx TT.
It is a Model 2 input FIX CANDIDATE: hardware confirmation of P2 coin is required.
Stale display names alone have not been proved to cause the missing core input.
The helper now logs bounded XInput capability probes and selected controller/
network child-launch switches to expose any remaining core-side selection issue.

VIDEO
Stretch to Fullscreen is disabled wherever that existing field is present.
Existing Widescreen and True Widescreen selections are preserved, including
working Model 2/3 hacks. Internal Resolution multipliers are unchanged.
Existing explicit custom-resolution width/height pairs become 1920x1080; an
existing CustomResolution toggle is enabled. Unrecognized fields are not added.
For 4:3 output, the emulator must retain proportions/pillarboxes, not stretch.
The existing host placement, virtual display and stream resolutions are retained.
True widescreen may still fall back to 4:3 for unsupported game revisions.

RUSH NETWORK CHECK
Setup runs each installed TeknoVegas with its documented interface-list switch
(--list-network-interfaces), without a ROM or game profile. The bounded probe
closes only its own process if it times out. Windows adapters/routes aren't changed.
An active physical IPv4 adapter candidate is selected by interface metric, avoiding
Hyper-V/VPN/tunnel interfaces. Both cores must list that exact IPv4 successfully
before the Rush profiles receive it as an explicit Network Interface.
If verification fails, current interface values stay unchanged. The installer
still applies the binding/video repair and leaves a report explaining the result.
Read: D:\RetroBatLink\SunshineDualScreen\config\Rush-NetworkCheck.txt
Pair cabinet IDs, ports, separate save/state roots and diagnostics are retained.
This is a networking CHECK, not a claim that all Rush editions now link.

RETAINED
The existing host, fresh-player roles, Resume, Select+Start, duplicated HDMI,
working native/core audio paths and game copies. Sonic's working network/game
settings remain intact except the requested binding labels and video normalization.
No ROMs, saves, BIOS, keys or Windows driver/network settings are replaced.
Dreamcast and PS2 launchers/collections/cards are not changed; LAN testing there
is separate work. VMU/memory-card inspection can follow this arcade build.

TEST ORDER
1. Manx TT: check P2 controller labels now say Device 0. Test P2 Back for coin,
   then Start and steering. Export fresh Live Logs after the attempt.
2. Virtual On: test P2 coin/start, then both controls.
3. Rush: review Rush-NetworkCheck.txt, check correct proportions and attempt link.
4. Regression: Sonic linked play/audio, MKDX audio and no stalls.
   MKDX's service-menu cabinet settings remain a separate unresolved issue.
Use the existing Capture-Arcade-Stall.bat if a game stalls; keep the game running
until capture completes. Retain this package to run Rollback.bat if necessary.
