# Sunshine Dual Screen: native arcade test kit

This branch preserves SDS native cabinet isolation work, host patches, launchers,
paired profile templates, installer sources and Windows CI tests.

This is an **experimental update kit for an existing RetroBatLink/SDS install**,
not a complete clean-PC installer and not a claim that 18 native games have been
play-tested successfully. The current layout defaults to `D:\RetroBatLink` and the
profile manifest contains example game-library paths that must match the user's files.

## Source map

- `src`: per-process controller, cabinet network identity and IPC isolation helpers.
- `host-patches`: SDS process-tree audio and game-window routing.
- `installer`: tested launcher/setup source; CI exercises PowerShell 5.1 and 7.
- `distribution`: final BAT entry points, scripts, 36 sanitized XML templates,
  manifest, allowed host hashes, licenses and install notes.
- `tests`: synthetic Windows tests; no game ROMs or licensed TeknoParrot files.
- `../sds-host-kit/source`: complete baseline host source archive in chunks.

Windows native binaries are built in `.github/workflows/sds-native-lan.yml`.
Transactional installer tests run in `.github/workflows/sds-native-installer.yml`.
The final distributor supplies the verified host/helper build artifacts, reconstructs
`SDS-Audio3-Source.zip` from the baseline source chunks, includes the native source,
and regenerates all `payload/hashes.json` entries after assembling the package.

Test1a adds the previously omitted, independently verified Audio3a host hash to the
installer allowlist. It retains rejection of unknown host binaries.
No ROMs, game assets, firmware, console keys, tokens or account credentials belong
in this repository. XML secret/account identifier fields in these templates are blank.

Keep the normal Sunshine and RetroBat installations separate. Unused SDS profiles
are backed up and verified before removal from the active player folders; Undo
restores the previous files and retains independently copied game folders/saves.
