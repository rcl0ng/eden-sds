# xemu SDS receive-stall fix test 1

Based on xemu 0.8.141 commit 9896f073e739a46102d8f4b97c7eaa3bac54c1aa.
Upstream source: https://github.com/xemu-project/xemu/tree/9896f073e739a46102d8f4b97c7eaa3bac54c1aa
Full patched source is in the matching workflow artifact xemu-diagnostic-source.
Build workflow: .github/workflows/xemu-windows.yml, branch xemu-diagnostics.
Upstream licensing is retained in the included distribution license files.

This diagnostic records UDP recv/sendto results, errors, guest queue return
values, poll transitions, and async delivery callbacks. It records metadata,
without packet contents. Counters are sampled after the first 128 successful
calls (every 100 thereafter); errors and queue stalls are logged directly.
This test retries queued RX packets after guest register writes and link readiness,\nwhen RX, DMA, link and a receive descriptor are ready. It preserves the existing\nUDP completion callback and queue ordering. The in-game lobby result is unverified.\nAll new UDP diagnostic lines carry build=rxfix1.\nExpected recovery: guest-delivery-complete, read-poll-enable, then more udp-recv\nevents on the instance that previously stopped at rx=1.\nVersion: 0.8.141-0-sdsrxfix1.
File logging may affect timing.

## Install and test
1. Exit SDS, RetroBat and both xemu instances.
2. Extract the entire Windows artifact into a folder; run Install.bat.
   It backs up both xemu executables and Pair.ps1 under
   D:\RetroBatLink\SDS-backups and adds per-player logging environment variables.
   BIOS, EEPROM, HDD, controller and tunnel settings are preserved.
3. Start SDS normally; launch OutRun 2006 with both handhelds connected.
4. Host on Odin and search on Betty's handheld for about 20 seconds.
5. Run Collect.bat to create a diagnostic ZIP on the Windows Desktop.
   Run it while both instances are still running if possible.
6. Upload the ZIP. If testing reversed roles, collect a separate ZIP immediately.
7. Close SDS, RetroBat and both xemu instances; run Undo.bat to restore
   the latest original executables and launcher after testing.

Logs: D:\RetroBatLink\emulators\SDS-XBOX-P1\sds-net.log and P2 equivalent.
Logs append across launches; each instance's seat label is recorded.
The collector also includes xemu configs, existing xemu/SDS log tails,
process command lines and local UDP port ownership. Review before sharing.
