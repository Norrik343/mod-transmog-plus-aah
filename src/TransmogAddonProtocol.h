#ifndef DEF_TRANSMOG_ADDON_PROTOCOL_H
#define DEF_TRANSMOG_ADDON_PROTOCOL_H

#include "Player.h"
#include <string>
#include <string_view>

namespace TransmogAddon
{
    constexpr char const* PREFIX = "transmog";

    void SendOpen(Player* player);

    // Notify tooltip clients that an appearance became collected.
    void SendCollectionUpdated(Player* player, uint32 itemId);

    void Dispatch(Player* player, std::string const& message);

    // AaH fork: shared by the store (TransmogStore.cpp).
    void SendToClient(Player* player, std::string const& payload);
    bool ParseUint32(std::string_view text, uint32& value);
    void HandleGetStore(Player* player, std::string const& args);
    void HandleStoreBuy(Player* player, std::string const& args);
    void SendStorePoints(Player* player);
}

#endif
