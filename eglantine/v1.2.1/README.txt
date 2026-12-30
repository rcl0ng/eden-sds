SDS Eglantine v1.2.1 native FPS and adaptive cache test
=====================================================

The GitHub Actions Windows package includes Payload/eden-cli.exe and its hash.
Extract it, close both SDS games, and run Install.bat to install the built CLI.
A source-only checkout has no Payload. If you install from that checkout,
the first install compiles the CLI from pinned upstream source.

On Windows x64
--------------
1. Extract to a writable location with disk space for source and dependencies.
2. Have Git for Windows and current Visual Studio Build Tools with Desktop
   development with C++, the C++ Clang tools, a Windows SDK, CMake 3.31 or newer,
   and Ninja. Use the Clang toolset shipped with the Visual Studio installation
   or an equivalent clang-cl supporting C++26 and the installed MSVC STL.
3. Close both Eglantine seats. Run Install.bat. It builds the missing payload,
   verifies the x64 binary and its SHA-256, then backs up and replaces just the
   two existing eden-cli.exe files in D:\RetroBatLink\emulators\SDS-NX2-P1/P2.
4. Start via RetroBat Link. Use the existing Graphics Test Menu to set 720p and
   toggle frame generation. No portable settings or launcher scripts are edited
   by this installer.
5. Quit both games and run Rollback.bat to restore the previous binaries.

If you build on a different Windows PC, run Build.bat there and copy the entire
Payload folder back alongside Install.bat. The target PC can then install
without a compiler. Use -Root "E:\RetroBatLink" for a non-default SDS root.
Build.bat accepts -Jobs 2 to reduce memory use while compiling.

What to check
-------------
The in-renderer badge shows G for guest FPS and P for successful Vulkan present
calls per second. Generated frames can contribute to P. P is not a measurement
of how many frames reached the handheld or were scanned out by the display.
The counters update about twice a second, and the badge is drawn after game
composition and interpolation. It uses a small Vulkan render pass with clear
rectangles, with no font textures, screen capture hook or ETW dependency.

The NVN storage cache continues to react to the Vulkan budget. Its adaptive
target has a default ceiling of 1536 MiB per instance. The existing SDS Graphics
Test Menu option 6 can set a different ceiling through the existing environment
variable. The patched build interprets it as a ceiling. Option 7 removes the
menu override and returns to the custom build's 1536 MiB default.
For an explicit uncapped adaptive test, provide SDS_NX_CACHE_CAP_MIB=0 in the
environment inherited by SDS. This explicit variable takes precedence over
the old menu override. SDS_NX_FPS_HUD=0 disables the badge. Environment changes
apply at relaunch. This budget is for the NVN storage cache. It is not a hard
GPU-memory limit and does not change Switch 2 guest backing memory.

Compare both seats at the same title screen or race with frame gen off first.
Record dedicated and shared GPU memory, commit, in-game responsiveness, and both
FPS values. Then enable frame gen and repeat. The startup log should include
"[nvn] SDS adaptive budget" and the configured ceiling. Compare the displayed
guest FPS after a scene is stable rather than judging the loading transition.

Additional audit findings
-------------------------
- Existing NVN host-page warmup touches pages before some imports. Upstream
  already throttles one warmup path under low available RAM. Measure peak
  physical RAM and startup time before adding a more aggressive limit.
- Each process uses its own shader translation workers. If simultaneous
  startup causes CPU contention, a separate test can pass the existing
  EDEN_NX2_TRANSLATION_THREADS=6 to each process and compare stutter and startup
  time. No worker count is forced in this patch.
- Keep the existing two portable profiles and localhost room. A short launch
  stagger can be tested separately from the cache change. It can reduce startup
  overlap without lowering steady-state guest memory.
- Lowering the 12 GiB guest layout could break title assumptions. The Windows
  backing allocation also includes 2 GiB for the graphics server. Reducing
  eager commit would require a separate audit of direct, aliased and imported
  memory accesses.

Source
------
Upstream revision c627f65fb3a63d90b5db27df540c524c05e1f86d
https://github.com/Eglantine-Community/Eglantine/tree/v1.2.1
The corresponding changes are included as Eglantine-SDS-v1.2.1.patch.

Multi-instance startup tester
-----------------------------
Run Multi-Instance-Tests.bat with the game closed. This works with the
existing Eglantine binaries as well as the patched build. It backs up and
patches just a small block in the installed Launch-Eglantine.ps1. It leaves
the other launcher controls alone.

1 restores the startup baseline. 2 sets shader translation workers only
(default 6 per seat). 3 delays P2 only (default 8 seconds after the P1 process
is registered). Switching modes removes the previous test's settings.
M captures a seat-labeled memory report and GPU counters where available.

Keep render settings, frame gen, NVN cache ceiling and test scene the same
for all three. Compare time until both seats are responsive, FPS and stutter
after startup, peak shared GPU memory, and free physical RAM. If shader
compilation is already warm, mark that run as warm when comparing results.

Verification performed for this source kit
------------------------------------------
The changes were applied against the tagged source. The three modified C++
translation units passed syntax checks against upstream-compatible headers.
A native unit smoke test covered adaptive budget shrink, uncapped mode, and
separate 30 guest / 60 present FPS sampling. PowerShell tests exercised
both-seat install and rollback with fixture binaries, plus the startup tester
round-trip against a launcher carrying the nickname and cache-budget patches.
The full Windows build and live Vulkan presentation have not been run here.
