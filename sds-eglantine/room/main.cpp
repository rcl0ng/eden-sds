// SPDX-License-Identifier: GPL-3.0-or-later
#include <algorithm>
#include <iostream>
#include <memory>
#include <string>
#include "enet/enet.h"
#include "network/room.h"
#include "network/verify_user.h"

int main(int argc, char* argv[]) {
    if (argc != 2) {
        std::cerr << "Usage: SDS-NX2-Room.exe <32 lowercase hex password>\n";
        return 2;
    }
    const std::string password = argv[1];
    if (password.size() != 32 || !std::all_of(password.begin(), password.end(), [](char c) {
            return (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f');
        })) {
        std::cerr << "Invalid local room password\n";
        return 2;
    }
    if (enet_initialize() != 0) {
        std::cerr << "ENet initialization failed\n";
        return 3;
    }

    int result = 0;
    {
        Network::Room room;
        AnnounceMultiplayerRoom::GameInfo game{};
        game.name = "Mario Kart World";
        game.id = 0x0400C3F00006E000ULL;
        if (!room.Create("SDS NX2", "", "127.0.0.1", 24873, password, 2, "", game,
                         std::make_unique<Network::VerifyUser::NullBackend>())) {
            std::cerr << "Could not open the room on UDP 127.0.0.1:24873\n";
            result = 4;
        } else {
            std::cerr << "Private room listening on UDP 127.0.0.1:24873\n";
            std::string command;
            std::getline(std::cin, command);
            room.Destroy();
        }
    }
    enet_deinitialize();
    return result;
}
