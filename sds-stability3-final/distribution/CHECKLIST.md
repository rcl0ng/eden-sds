# SDS test checklist

User-reported hardware results; new Stability3 changes need regression testing.

| System / feature | Current status | Next check |
| --- | --- | --- |
| First handheld starts as P1 | Passed on both handhelds | Preserve with Resume |
| Resume | Passed | Keep session and seats |
| Duplicated monitor + HDMI dongle recovery | Passed switch test | Regression only |
| Touchscreen mouse | Reported working | Regression only |
| Select+Start, 100 ms | Working | Exit games, retain RetroBat/session |
| PSP OutRun 2006 / Wipeout Pure | Link, independent input/audio passed | Regression only |
| GB / GBC / Lynx / Game Gear | Link and independent audio passed | Regression only |
| DuckStation / PS1 | Input and link passed | Visual widescreen check |
| Flycast / Dreamcast | Independent input passed; LAN untested | Dedicated Quake III server later |
| GameCube Double Dash LAN Edition | Linked play passed; widescreen already present | Leave both Double Dash entries alone |
| GameCube 1080 / Kirby | Widescreen code integration tested automatically | Visual and linked-game checks |
| Eden / Switch | Cruis'n Blast linked play passed | MK8 communication errors unresolved |
| MKW recomp | Earlier pad cross-control reported | Separate isolation verification needed |
| xemu / Xbox | Linked play passed; TimeSplitters 2 also passed | Regression only |
| Xenia / Xbox 360 | Both pads controlled both games | Test new private-input helper |
| TeknoParrot Manx TT | Two instances/link connected; P2 input failed | Test new core-input mode |
| TeknoParrot Sonic Racing | Copy/launch not yet successful | Visible copy progress then launch/link |
| Remaining TeknoParrot entries | 18 native + 17 core candidates configured | Per-game compatibility unverified |
| PCSX2 / GT4 USA | Both running; waiting for connection | Network investigation still needed |
| RPCS3 | Earlier mouse-mode/input confusion; no confirmed linked result | Retest later with charged pads |
| RetroBat input after exit | Intermittent report; desktop focus is possible explanation | Lower priority, respect manual focus |
| Crash dumps | Automated crash probe passed | Capture next actual host crash |
| Rollback | Real host and fixture config restoration passed | Included in package |

No claim that every configured candidate supports working dual-instance LAN.
