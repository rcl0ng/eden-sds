Sunshine Dual Screen / Shutdown Test 2 / Windows x64

Update for SDS Display/GBA Test 1 or Shutdown Test 1. Close SDS and RetroBat Link, then run
Install.bat. Use Install.bat -Preflight to verify the baseline first or
Rollback.bat to restore the two updated files.

Quit App in Moonlight ends the game and stream. Backing out to Resume keeps
the emulator session. The tray Exit and Restart actions use the same
owned-emulator close stage. The host requests a normal emulator exit and
gives the pair a short shared grace period. A process that stalls can be
terminated after the deadline, so save progress before testing.
Live Logs label game, encoder and display capture shutdown. Test 2 makes the
display worker stop cooperatively and release its active DXGI frame before exit.

The host also keeps the RetroBat launch artwork behind the P1 game after a
monitor wake. LinkSession starts RetroBat windowed on the P1 display when
Windows identifies that display, using the requested display's dimensions.

Test in GB Tetris with both players in game:
- Back out of Moonlight and Resume. Both games and seat assignments survive.
- Quit App. Both game processes and SDS virtual monitors close.
- Tray Exit and Tray Restart. Wait for shutdown and, for Restart, a fresh host.
- With both streams and a game active, turn on the main display. Verify that
  the two games return to their seats and the physical desktop stays clear.
- Start fresh with the main monitor on and verify that the complete P1 menu
  fits. Confirm mixed resolutions and physical HDMI duplication.

The update does not require any emulator download or library import.
Source: https://github.com/rcl0ng/eden-sds/tree/sds-shutdown
