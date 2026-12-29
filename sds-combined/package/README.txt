SDS GBA Loopback and Shutdown Test for Windows x64

Close SDS, RetroBat Link, and running games. Run Install.bat on top of
Shutdown Test 2. Run Rollback.bat with SDS and the games closed to restore
the preceding host and GBA launcher. The two existing vbam.ini files and
the stock VBA-M executables are kept in place.

Launch Mario Kart: Super Circuit in RetroBat Link with both seats active.
The launcher waits for P1 to listen on 127.0.0.1:5738 before starting P2.
Wait for both title screens, then choose Multiplayer and Multi-Pak.
SDS Live Logs record LISTENING, CONNECTED or ERROR.

For the host change, try Quit App with GB Tetris open on both handhelds.
Also test Disconnect and Resume. A blocked graphics release is allowed
to finish on its owning worker after the capture loop stops. If it is
still pending, SDS will reject capture on that seat until release finishes.
Restart SDS if that persists. Logs identify that recovery condition.
