"""Enable a launcher-owned two-player loopback cable in VBA-M v2.2.3."""
from pathlib import Path

path = Path("src/wx/panel.cpp")
source = path.read_text(encoding="utf-8")
anchor = '#include "wx/wxvbam.h"'
if source.count(anchor) != 1:
    raise RuntimeError("Unexpected VBA-M panel include")
source = source.replace(anchor, anchor + """
#include <chrono>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <thread>
""")

marker = "void GameArea::SetFrameTitle()"
helper = """
#ifndef NO_LINK
static bool StartSdsLoopbackCable()
{
    const char* role = std::getenv("SDS_VBAM_TCP_ROLE");
    const char* statusPath = std::getenv("SDS_VBAM_TCP_STATUS");
    if (!role || !statusPath || !*statusPath)
        return false;

    const auto record = [statusPath](const char* status) {
        std::ofstream(statusPath, std::ios::app) << status << std::endl;
    };
    const bool server = std::strcmp(role, "server") == 0;
    if (!server && std::strcmp(role, "client") != 0) {
        record("ERROR invalid SDS cable role");
        return true;
    }

    CloseLink();
    IP_LINK_PORT = 5738;
    IP_LINK_BIND_ADDRESS = "127.0.0.1";
    SetLinkTimeout(2000);
    EnableSpeedHacks(false);
    EnableLinkServer(server, 1);
    if (!server && !SetLinkServerHost("127.0.0.1")) {
        record("ERROR invalid loopback address");
        return true;
    }

    auto state = InitLink(LINK_CABLE_SOCKET);
    if (state == LINK_NEEDS_UPDATE && server)
        record("LISTENING 127.0.0.1:5738");
    char message[256] = {};
    const auto deadline = std::chrono::steady_clock::now() + std::chrono::seconds(18);
    while (state == LINK_NEEDS_UPDATE && std::chrono::steady_clock::now() < deadline) {
        state = ConnectLinkUpdate(message, sizeof(message));
        if (state == LINK_NEEDS_UPDATE)
            std::this_thread::sleep_for(std::chrono::milliseconds(15));
    }
    if (state == LINK_OK) {
        record(server ? "CONNECTED player 1" : "CONNECTED player 2");
    } else {
        CloseLink();
        record("ERROR TCP cable setup failed or timed out");
        if (*message) record(message);
    }
    return true;
}
#endif

"""
boot = """    if (OPTION(kGBALinkAuto)) {
        BootLink(mf->GetConfiguredLinkMode(), UTF8(gopts.link_host),
                 gopts.link_timeout, OPTION(kGBALinkFast),
                 gopts.link_num_players);
    }"""
if source.count(boot) != 1 or source.count(marker) != 1:
    raise RuntimeError("Unexpected VBA-M load hook")
# Define the helper before the game-load function, which calls it.
pos = source.index(boot)
signature = source.rfind("\nvoid GameArea::", 0, pos)
if signature < 0:
    raise RuntimeError("VBA-M game-load function not found")
source = source[:signature] + "\n" + helper + source[signature:]
source = source.replace(boot, boot.replace("if (OPTION", "if (!(loaded == IMAGE_GBA && StartSdsLoopbackCable()) && OPTION")
                        + "\n    SetFrameTitle();\n    mf->EnableNetworkMenu();")
path.write_text(source, encoding="utf-8")
