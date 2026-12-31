SDS Eglantine matched room and performance tests
================================================

Extract the Windows x64 release ZIP and close both game windows. Run
Install.bat, then launch through RetroBat Link as usual. The installer
backs up the two eden-cli.exe files and the main SDS Launch-Eglantine.ps1.
Rollback.bat restores the recorded files. It checks for later edits first.
Your original room executable and portable profiles stay in their folders.

SDS-Settings.bat
----------------
R switches between the matched room and the legacy room. Matched is the
default and runs a room-only mode of the same eden-cli.exe build as the
two seats. Legacy runs the existing emulators\SDS-NX2-Room\SDS-NX2-Room.exe.
Both modes listen only on UDP 127.0.0.1:24873. The existing controller
probe can still use its files under SDS-NX2-Room\InputProbe in either mode.

F turns frame generation on for both profiles. G turns it off. Start
the room comparison with frame generation off and keep render settings
the same in both runs. Existing seat configs supply the NVN/Emulated GPU
choice, render scale, and memory cap. Press R with both games closed.

A opens Odin (P1), B opens Magmi (P2). H selects NVN (VTX-HLE) and
E selects Emulated GPU. These keys change the renderer alone. Select
1/2/3 for 0.5x, 0.75x or 1x, or 4/5 for the NVN 720p or 1080p targets.
F/G inside a seat edit only that profile. Q returns to the main menu.
V retains the joint presets, NVN cache controls and original graphics
restore. S retains all startup modes including worker limits, delay and
combined tests. M reports memory. Values shown are requested settings.
Close the game windows before editing. The menu records settings for
the next launch. Existing saved options survive a launcher upgrade.

Performance options start off on a new installation.
1  P1 visual readiness launch delay. Start P2 after 120 accepted Vulkan
   presents on P1, or after waiting 45 seconds. This approximates visual
   readiness. It does not identify the title menu.
2  Cap the separate pipeline-build pool at four workers per seat.
3  Share one speculative background shader slot across both seats.
   This covers Emulated GPU deferred graphics and NVN library warmup.
4  Under host memory pressure, allow Emulated GPU pipelines to age out
   after 1,800 frames using existing Vulkan retirement fences.
5  Emulated GPU portable pipeline seed. With the option on, a completed
   run can publish a seed. A later run copies it only into empty cache
   slots. Read-only seed and per-seat writable caches are separate.
   The seed is keyed by installed build, game file identity, title cache
   path, GPU and driver. It excludes opaque driver pipeline binaries.
   Turn on before the first clean run. Existing caches are kept.

6  Request the same built-in dynamic FPS mode on both Vulkan paths for
   Mario Kart World. This uses the original loader checks. An explicit
   fixed 30 FPS setting in a profile still takes priority. Check both
   game logs for the actual result. Generated frames remain independent.
7  Limit NVN workers per seat. At most 4 async compilers, 1 helper and
   2/3/4 program warmup workers in normal/light/loading phases. Loader,
   movie, part and optimization pools are capped separately. S and option
   2 still control the generic pools. Cold loading can take longer.
8  Emulated GPU only. Retain normal age thresholds, retire at most 64 cold
   pipelines per pass. Options 4 and 8 are mutually exclusive. Earlier
   builds could silently enable 2 and 4 while OFF. Both now default off.
9  Two fixed NVN cache shares. Per seat, cap the adaptive image target
   at 1024 MiB and pool mirrors at 512 MiB. Lower image limits still win.
   No borrowing or driver memory cap. An Emulated GPU seat does not use
   these NVN limits. Smaller caches may cause more uploads.
10 Windows hint experiment. Pace voluntary cold hints under moderate
   pressure after 64 MiB per worker per 250 ms, completing whole ranges.
   Below 1 GiB available, keep upstream behavior. Logs report attempted
   and skipped hint bytes and worst call time, not disk I/O or page faults.
   This can increase resident RAM. Windows page file settings are untouched.

The report files are under SunshineDualScreen\config\eglantine-sessions.
Each session has per-seat socket logs. Matched mode adds a room relay log.
The traces log timestamps and packet metadata with capped event counts.
Start with matched room vs. legacy room and all ten options off. Use the
same Peach selection in each run and retain the correlated log directory.

Build.ps1 compiles pinned Eglantine v1.2.1 from source on Windows x64 with
Visual Studio Build Tools, ClangCL, CMake, Ninja and the Vulkan SDK. The
drop-in Windows artifact already contains the compiled executable.

Keep _build/Eglantine and _build/win-x64 between builds. Build.bat
reuses the existing CMake configuration when its paths and options match.
Ninja still regenerates the build graph if a CMake input changes.
Run Build.bat -Explain to apply pending SDS patches and preview Ninja
steps and their rebuild reasons without compiling or replacing Payload.
For an existing Windows checkout run Build.bat -Jobs 3 -MaxSteps 40.
This previews the graph and proceeds only for a compatible configuration
and a small plan. The threshold checks the preview, not changes during
compilation. See _build/ninja-explain.txt if the guard stops. A new
checkout requires a normal build without the guard. Do not delete _build.
Use Build.bat -Reconfigure to regenerate CMake explicitly.
Install.bat verifies the payload and dual build stamp before deployment.
Use the SDS-Settings.bat in this kit after installing the new executable.

VTX-HLE by Vortex727 (https://github.com/Vortex727/FUKKO)

Session performance controls
----------------------------
C  Under low physical RAM, trim completed reusable Vulkan image allocations
   and shorten the idle lifetime of texture scratch and MSAA buffers.
D  Cap the intermediate Vulkan presentation buffer pool at two. This can
   reduce queue depth, but can also limit generated frames or throughput.
   It is independent of the F/G switches. It is not NVIDIA Reflex.
W  Warm additional known Mario Kart World Emulated GPU graphics pipelines in
   both seat profiles during the next ordinary two-seat launch. This allows
   extra replay while the startup graphics queue is under 512 and RAM is
   not low. The native program ID selects the game. Empty profiles need a
   normal run to record pipelines. Recomp's offline shader output is not
   consumed by Eglantine. Turn W off after the warmup test.
T  Record rolling memory samples while the room process is running. Writes
   up to two CSV files of 60 samples each, at about two seconds per sample
   plus counter query time. L includes them alongside emulator and room
   logs. GPU columns show dedicated/shared usage, not the driver budget.
   Windows page reads count system-wide activity.

Auto graphics draft
-------------------
K requests automatic 60/30/20/15 FPS during linked Mario Kart World 1.8.0
races on the verified x64 build. Both seats start with the setting off.
The loader checks the full build ID, packed relocations and original
function targets before installing any hooks. Other revisions keep
their existing behavior. Use the guest speed log, not generated FPS,
to judge race timing. Leave K off for time trials or free roam.
J requests the existing NVIDIA Streamline DLSS path. The NVIDIA runtime
DLLs must already be usable by Eglantine. The setting permits temporal
upscaling when the renderer's pass has usable color, depth and motion
inputs. It does not guarantee a DLSS dispatch for the current title.
N requests NVIDIA Reflex using the Vulkan low latency extension when
supported. This draft paces the render-frame path and tags presentation.
It does not report simulation-to-input latency. Frame generation
temporarily skips the Reflex sleeps and markers while it is enabled.
C/D/T and F/G keep their existing functions. Leave D off for the first
test. Start with K + T, frame gen off, both seats Emulated GPU, Odin
hosting. Compare J and N individually using the same linked course.
