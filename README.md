# Eden SDS Windows test build

Based on Eden v0.2.1, commit 58c1e20ee58efa3900ba616207d460886214480b.
Upstream https://github.com/eden-emulator/mirror

The patch adds --sds-host and --sds-join to the Qt frontend.
P1 creates SDS Local in its own process, bound to 127.0.0.1:24872, reads
the selected game's title and ID, and registers Ronald as the host participant.
P2 joins that address as Connie. Each game starts after its own join succeeds.
The build disables web services and public room announcement is never invoked.
The existing SDS session wrapper continues to manage Resume.

The Windows workflow checks out the pinned upstream source, applies the patch,
builds the Qt frontend with clang-cl, and packages the executable, runtime
dependencies and installer. The launcher waits for P1's UDP listener before P2.
The installer backs up the existing portable emulator files and launcher.
It uses the pre-AutoRoom launcher backup from the existing setup and replaces
the dedicated-server path with the patched P1 and P2 arguments.

Current validation covers patch application against the pinned source and
PowerShell syntax. The workflow has not run. Compilation and Windows testing
remain pending. Source changes and build settings are experimental until then.
The first build may require dependency compatibility fixes.

After a successful build, download the Windows test artifact, extract it,
exit SDS/Eden/RetroBat, and run Install.bat. Undo.bat restores the backup.
The source kit itself is not installable and contains no emulator executable.
