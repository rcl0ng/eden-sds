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

Performance options start off:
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

The report files are under SunshineDualScreen\config\eglantine-sessions.
Each session has per-seat socket logs. Matched mode adds a room relay log.
The traces log timestamps and packet metadata with capped event counts.
Start with matched room vs. legacy room and all five options off. Use the
same Peach selection in each run and retain the correlated log directory.

Build.ps1 compiles pinned Eglantine v1.2.1 from source on Windows x64 with
Visual Studio Build Tools, ClangCL, CMake, Ninja and the Vulkan SDK. The
drop-in Windows artifact already contains the compiled executable.

Keep _build/Eglantine and _build/win-x64 between builds. Build.bat
reuses the existing CMake configuration when its paths and options match.
Ninja still regenerates the build graph if a CMake input changes.
Run Build.bat -Explain to apply pending SDS patches and preview Ninja
steps and their rebuild reasons without compiling or replacing Payload.
Use Build.bat -Reconfigure to regenerate CMake explicitly.

VTX-HLE by Vortex727 (https://github.com/Vortex727/FUKKO)
