SDS Quit App Test for Windows x64

Use on top of SDS GBA Loopback and Shutdown Test. Close SDS, RetroBat Link
and running games, then run Install.bat. Rollback.bat restores the previous
host. Only the SDS host executable is updated.

Run GB Tetris on both seats and choose Quit App in Moonlight while in game.
SDS asks the owned emulators and the RetroBat Link EmulationStation frontend
to close before waiting for the stream workers. After 1.5 seconds, SDS can
terminate an EmulationStation process it verified in the RetroBat Link folder
if it still has not exited.

Then run a game again, disconnect normally, and Resume. The frontend and
games should remain open. Live Logs identify frontend closure, encoder
destruction, final frame drain, capture reference release and stream joins.
If the stream still hangs, collect the last Live Logs or the disk-log ZIP.

The existing GBA launcher, VBA-M runtime, controller files and game files
are retained.
