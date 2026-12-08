#include "Transmog.h"
#include "TransmogAddonProtocol.h"
#include "ScriptMgr.h"
#include "Chat.h"
#include "Player.h"
#include "WorldSession.h"
#include "Util.h"
#include "Tokenize.h"
#include "DBCStores.h"
#include <map>
#include <mutex>
#include <sstream>
#include <vector>
#include <string>
#include <string_view>
#include <algorithm>
#include <charconv>
#include <system_error>

// The addon protocol is carried through player chat messages using colon-delimited fields.
namespace TransmogAddon
{
    constexpr size_t MAX_IDS_PER_CHUNK = 20;

    // Reject partial numeric tokens so malformed addon requests cannot be accepted.
    bool ParseUint32(std::string_view text, uint32& value)
    {
        if (text.empty())
            return false;

        auto parsed = std::from_chars(text.data(), text.data() + text.size(), value, 10);
        return parsed.ec == std::errc{} && parsed.ptr == text.data() + text.size();
    }

// Prefix every response so the addon can distinguish module traffic from normal chat.
    void SendToClient(Player* player, std::string const& payload)
    {
        if (!player || !player->GetSession())
            return;

        std::string full = std::string(PREFIX) + "\t" + payload;

        WorldPacket data;
        ChatHandler::BuildChatPacket(data, CHAT_MSG_WHISPER, LANG_ADDON, player, player, full);
        player->GetSession()->SendPacket(&data);
    }

    void SendOpen(Player* player)
    {
        SendToClient(player, "Open");
    }

    // Invalidate a client-side tooltip result when the server records a new appearance.
    void SendCollectionUpdated(Player* player, uint32 itemId)
    {
        SendToClient(player, "CollectionUpdated:" + std::to_string(itemId));
    }

// Status contains only non-empty slot overrides for compact client synchronization.
    void SendStatus(Player* player)
    {
        std::ostringstream out;
        uint32 count = 0;
        for (uint8 slot = EQUIPMENT_SLOT_START; slot < EQUIPMENT_SLOT_END; ++slot)
        {
            uint32 fakeEntry = sTransmog->GetSlotAppearance(player->GetGUID(), slot);
            if (fakeEntry == 0)
                continue;

            out << ":" << uint32(slot) << "," << fakeEntry;
            ++count;
        }

        if (count == 0)
        {
            SendToClient(player, "TransmogStatus:0");
            return;
        }

        SendToClient(player, "TransmogStatus:" + std::to_string(count) + out.str());
    }

// Send one slot in bounded chunks because appearance lists can be large.
    void SendAvailableForSlot(Player* player, uint8 slot)
    {
        Item* targetItem = player->GetItemByPos(INVENTORY_SLOT_BAG_0, slot);
        ItemTemplate const* targetTemplate = targetItem ? targetItem->GetTemplate() : nullptr;
        uint32 bucket = targetTemplate ? uint32(targetTemplate->Class) + uint32(targetTemplate->SubClass) : 0;

        std::vector<ItemTemplate const*> appearances = Transmog::GetValidAppearances(player, targetTemplate);
        uint32 amount = static_cast<uint32>(appearances.size());

        std::string header = "AvailableTransmogs:" + std::to_string(uint32(slot)) + ":" + std::to_string(bucket) + ":" + std::to_string(amount) + ":";

        SendToClient(player, header + "start");

        size_t i = 0;
        while (i < appearances.size())
        {
            std::ostringstream chunk;
            // Send appearance IDs in bounded chunks to match the addon protocol.
            size_t end = std::min(i + MAX_IDS_PER_CHUNK, appearances.size());
            for (size_t j = i; j < end; ++j)
            {
                if (j != i)
                    chunk << ":";
                chunk << appearances[j]->ItemId;
            }
            SendToClient(player, header + chunk.str());
            i = end;
        }

        SendToClient(player, header + "end");
    }

    void SendAvailableAll(Player* player)
    {
        for (uint8 slot = EQUIPMENT_SLOT_START; slot < EQUIPMENT_SLOT_END; ++slot)
        {
            if (Transmog::GetSlotName(slot).empty())
                continue;

            SendAvailableForSlot(player, slot);
        }
    }

// The client receives either a failure flag or the applied slot and entry pair.
    void SendApplyResult(Player* player, bool success, uint8 slot, uint32 itemEntry)
    {
        if (!success)
        {
            SendToClient(player, "ApplyTransmogResult:0");
            return;
        }

        SendToClient(player, "ApplyTransmogResult:1:" + std::to_string(uint32(slot)) + "," + std::to_string(itemEntry));
    }

    void SendCost(Player* player, uint32 cost)
    {
        uint32 canPurchase = player->GetMoney() >= cost ? 1 : 0;
        SendToClient(player, "TransmogCost:" + std::to_string(cost) + ":" + std::to_string(canPurchase));
    }

    void HandleGetTransmogStatus(Player* player, std::string const&)
    {
        SendStatus(player);
    }

    // Answer collection-status requests from the account collection cache.
    void HandleGetCollectionStatus(Player* player, std::string const& args)
    {
        uint32 itemId;
        if (!ParseUint32(args, itemId) || itemId == 0)
            return;

        ItemTemplate const* itemTemplate = sObjectMgr->GetItemTemplate(itemId);
        if (!itemTemplate ||
            (itemTemplate->Class != ITEM_CLASS_ARMOR && itemTemplate->Class != ITEM_CLASS_WEAPON) ||
            TransmogRules_CanNeverTransmog(itemTemplate))
        {
            SendToClient(player, "CollectionStatus:" + std::to_string(itemId) + ":2");
            return;
        }

        uint32 accountId = player->GetSession()->GetAccountId();
        sTransmog->LoadCollectionForAccount(accountId);

        bool collected = false;
        {
            std::shared_lock<std::shared_mutex> lock(sTransmog->collectionMutex);
            auto accountIt = sTransmog->collectionCache.find(accountId);
            collected = accountIt != sTransmog->collectionCache.end() && accountIt->second.contains(itemId);
        }

        SendToClient(player, "CollectionStatus:" + std::to_string(itemId) + ":" + (collected ? "1" : "0"));
    }

    // AaH fork (2026-12-06, T1.1): Sets tab.
    // Sets are built from the item data (item_template.itemset), not from ItemSet.dbc, whose
    // 10-item list names only one version of many sets. Each set is split into versions by the
    // words in front of the piece names ("Sanctified", "Savage", "Valorous") and the heroic flag
    // (T1.2: not by item level, which differs per piece in older tier sets), and each version is
    // counted per equipment slot.
    // One reply line per version that has a collected piece and a piece usable on this character:
    //   Set:<key>:<highest quality>:<itemId>.<flags>,...:<name>
    //   one entry per slot; flags: 1 = collected, 2 = usable on this character, 4 = worn now
    // framed by SetsBegin and SetsEnd:<count>.
    struct SetIndex
    {
        std::unordered_map<uint32, std::vector<ItemTemplate const*>> itemsBySet;
    };

    SetIndex const& GetSetIndex()
    {
        static SetIndex index;
        static std::once_flag once;
        std::call_once(once, []()
        {
            for (auto const& [entry, proto] : *sObjectMgr->GetItemTemplateStore())
            {
                if (!proto.ItemSet)
                    continue;
                if (proto.Class != ITEM_CLASS_ARMOR && proto.Class != ITEM_CLASS_WEAPON)
                    continue;
                if (TransmogRules_CanNeverTransmog(&proto))
                    continue;
                index.itemsBySet[proto.ItemSet].push_back(&proto);
            }
        });
        return index;
    }

    // Equipment slot a set piece would be worn in (robes count as chest).
    uint8 SetPieceSlot(ItemTemplate const* proto)
    {
        switch (proto->InventoryType)
        {
            case INVTYPE_HEAD: return EQUIPMENT_SLOT_HEAD;
            case INVTYPE_SHOULDERS: return EQUIPMENT_SLOT_SHOULDERS;
            case INVTYPE_CHEST:
            case INVTYPE_ROBE: return EQUIPMENT_SLOT_CHEST;
            case INVTYPE_WAIST: return EQUIPMENT_SLOT_WAIST;
            case INVTYPE_LEGS: return EQUIPMENT_SLOT_LEGS;
            case INVTYPE_FEET: return EQUIPMENT_SLOT_FEET;
            case INVTYPE_WRISTS: return EQUIPMENT_SLOT_WRISTS;
            case INVTYPE_HANDS: return EQUIPMENT_SLOT_HANDS;
            case INVTYPE_CLOAK: return EQUIPMENT_SLOT_BACK;
            case INVTYPE_WEAPON:
            case INVTYPE_WEAPONMAINHAND:
            case INVTYPE_2HWEAPON: return EQUIPMENT_SLOT_MAINHAND;
            case INVTYPE_WEAPONOFFHAND:
            case INVTYPE_HOLDABLE:
            case INVTYPE_SHIELD: return EQUIPMENT_SLOT_OFFHAND;
            case INVTYPE_RANGED:
            case INVTYPE_RANGEDRIGHT:
            case INVTYPE_THROWN: return EQUIPMENT_SLOT_RANGED;
            default: return EQUIPMENT_SLOT_END;
        }
    }

    // Can this piece be applied on this character? Against the item worn in that slot, with
    // the module's own rule (the same one that fills the Items tab); with nothing worn there,
    // the source rules plus the armor-type settings.
    bool SetPieceUsable(Player* player, ItemTemplate const* proto, bool& worn)
    {
        worn = false;
        uint8 slot = SetPieceSlot(proto);
        if (slot == EQUIPMENT_SLOT_END)
            return false;

        if (Item* equipped = player->GetItemByPos(INVENTORY_SLOT_BAG_0, slot))
        {
            ItemTemplate const* target = equipped->GetTemplate();
            if (target->ItemId == proto->ItemId || target->DisplayInfoID == proto->DisplayInfoID)
            {
                worn = true;
                return true;
            }
            return TransmogRules_CanTransmogrifyItemWithItem(player, target, proto);
        }

        if (!TransmogRules_SuitableForTransmogrification(player, proto))
            return false;

        if (proto->Class == ITEM_CLASS_ARMOR && proto->InventoryType != INVTYPE_CLOAK &&
            TransmogRules_IsTieredArmorSubclass(proto->SubClass) && !sTransmog->AllowMixedArmorTypes)
        {
            if (sTransmog->AllowLowerTiers)
                return TransmogRules_TierAvailable(player, proto->SubClass);
            uint32 highest = ITEM_SUBCLASS_ARMOR_CLOTH;
            TransmogRules_GetHighestArmorTier(player, highest);
            return proto->SubClass == highest;
        }
        return true;
    }

    // Words in front of the set name's first word in a piece's name ("Sanctified ", "Savage ");
    // empty when the name doesn't contain that word.
    std::string ItemPrefix(std::string const& firstWord, std::string const& itemName)
    {
        if (firstWord.empty())
            return "";
        size_t at = itemName.find(firstWord);
        if (at == std::string::npos || at == 0)
            return "";
        return itemName.substr(0, at);
    }

    void HandleGetSets(Player* player, std::string const&)
    {
        uint32 accountId = player->GetSession()->GetAccountId();
        sTransmog->LoadCollectionForAccount(accountId);

        std::unordered_set<uint32> collected;
        {
            std::shared_lock<std::shared_mutex> lock(sTransmog->collectionMutex);
            auto accountIt = sTransmog->collectionCache.find(accountId);
            if (accountIt != sTransmog->collectionCache.end())
                collected = accountIt->second;
        }

        LocaleConstant locale = player->GetSession()->GetSessionDbcLocale();
        SendToClient(player, "SetsBegin");

        uint32 count = 0;
        for (auto const& [setId, items] : GetSetIndex().itemsBySet)
        {
            ItemSetEntry const* setEntry = sItemSetStore.LookupEntry(setId);
            if (!setEntry)
                continue;
            std::string englishSetName = setEntry->name[0] ? setEntry->name[0] : "";
            std::string setName = setEntry->name[locale] && *setEntry->name[locale] ? setEntry->name[locale] : englishSetName;
            if (setName.empty())
                continue;

            // Versions: same name prefix and same heroic flag. Matched on the English item
            // names (Name1), so the set name's first word comes from the English set name.
            std::string firstWord = englishSetName.substr(0, englishSetName.find(' '));
            std::map<std::pair<std::string, bool>, std::vector<ItemTemplate const*>> versions;
            for (ItemTemplate const* proto : items)
                versions[{ ItemPrefix(firstWord, proto->Name1), proto->HasFlag(ITEM_FLAG_HEROIC_TOOLTIP) }].push_back(proto);

            uint32 versionIndex = 0;
            for (auto const& [version, versionItems] : versions)
            {
                ++versionIndex;
                // Per equipment slot: collected if any item is; the item shown is the one
                // owned and usable if there is one, then owned, then any.
                struct SlotPick { ItemTemplate const* proto = nullptr; uint32 flags = 0; int rank = -1; };
                std::map<uint8, SlotPick> slots;
                uint32 quality = 0;

                for (ItemTemplate const* proto : versionItems)
                {
                    uint8 slot = SetPieceSlot(proto);
                    if (slot == EQUIPMENT_SLOT_END)
                        continue;

                    bool worn = false;
                    uint32 flags = 0;
                    if (collected.contains(proto->ItemId))
                        flags |= 1;
                    if (SetPieceUsable(player, proto, worn))
                        flags |= 2;
                    if (worn)
                        flags |= 4;
                    int rank = ((flags & 1) ? 2 : 0) + ((flags & 2) ? 1 : 0);

                    SlotPick& pick = slots[slot];
                    if (rank > pick.rank || (rank == pick.rank && pick.proto && proto->ItemId < pick.proto->ItemId))
                    {
                        pick.proto = proto;
                        pick.flags = flags;
                        pick.rank = rank;
                    }
                    quality = std::max<uint32>(quality, proto->Quality);
                }

                bool anyCollected = false;
                bool anyUsable = false;
                std::ostringstream pieces;
                bool firstPiece = true;
                for (auto const& [slot, pick] : slots)
                {
                    if (pick.flags & 1)
                        anyCollected = true;
                    if (pick.flags & 2)
                        anyUsable = true;
                    pieces << (firstPiece ? "" : ",") << pick.proto->ItemId << "." << pick.flags;
                    firstPiece = false;
                }
                if (slots.empty() || !anyCollected || !anyUsable)
                    continue;

                std::string name = version.first + setName;
                if (version.second)
                    name = "Heroic " + name;

                // Numeric key unique per version: set and version number.
                uint32 key = setId * 100 + std::min<uint32>(versionIndex, 99);
                std::string line = "Set:" + std::to_string(key) + ":" + std::to_string(quality) + ":" + pieces.str() + ":";
                // Keep the whole addon message under the 255-character chat limit (prefix + tab included).
                size_t used = std::string(PREFIX).size() + 1 + line.size();
                size_t room = used < 240 ? 240 - used : 0;
                if (name.size() > room)
                    name = name.substr(0, room);
                SendToClient(player, line + name);
                ++count;
            }
        }

        SendToClient(player, "SetsEnd:" + std::to_string(count));
    }

    void HandleGetAvailableTransmogs(Player* player, std::string const&)
    {
        SendAvailableAll(player);
    }

// Parse and validate untrusted addon input before calling the shared apply path.
    void HandleApply(Player* player, std::string const& args)
    {
        std::vector<std::string_view> parts = Acore::Tokenize(args, ':', false);
        if (parts.size() != 2)
        {
            SendApplyResult(player, false, 0, 0);
            return;
        }

        uint32 parsedSlot;
        uint32 itemEntry;
        if (!ParseUint32(parts[0], parsedSlot) || !ParseUint32(parts[1], itemEntry) ||
            parsedSlot >= EQUIPMENT_SLOT_END || itemEntry == 0)
        {
            SendApplyResult(player, false, 0, 0);
            return;
        }

        uint8 slot = static_cast<uint8>(parsedSlot);
        TransmogApplyResult result = sTransmog->ApplyAppearance(player, slot, itemEntry);
        bool success = result == TransmogApplyResult::Success ||
            result == TransmogApplyResult::AlreadyApplied;
        SendApplyResult(player, success, slot, itemEntry);
    }

// Removal is a state reset and does not require an appearance collection check.
    void HandleRemove(Player* player, std::string const& args)
    {
        uint32 parsedSlot;
        if (!ParseUint32(args, parsedSlot) || parsedSlot >= EQUIPMENT_SLOT_END)
        {
            SendApplyResult(player, false, 0, 0);
            return;
        }

        uint8 slot = static_cast<uint8>(parsedSlot);

        sTransmog->SetSlotAppearance(player, slot, 0);
        sTransmog->RefreshSlot(player, slot);
        SendApplyResult(player, true, slot, 0);
    }

    void HandleRemoveAll(Player* player, std::string const&)
    {
        sTransmog->ClearAllSlots(player);
        sTransmog->RefreshAllSlots(player);
        SendStatus(player);
    }

// Calculate the same per-entry pricing used by appearance application.
    void HandleCalculateCost(Player* player, std::string const& args)
    {
        uint32 totalCost = 0;

        for (std::string_view pairStr : Acore::Tokenize(args, ',', false))
        {
            if (pairStr.empty())
                continue;

            size_t colon = pairStr.find(':');
            if (colon == std::string_view::npos)
                continue;

            uint32 parsedSlot;
            uint32 itemEntry;
            if (!ParseUint32(pairStr.substr(0, colon), parsedSlot) ||
                !ParseUint32(pairStr.substr(colon + 1), itemEntry) ||
                parsedSlot >= EQUIPMENT_SLOT_END || itemEntry == 0)
                continue;

            totalCost += sTransmog->GetAppearanceCost(itemEntry);
        }

        SendCost(player, totalCost);
    }

// Dispatch only recognized module commands and ignore unrelated chat traffic.
    void Dispatch(Player* player, std::string const& message)
    {
        size_t colon = message.find(':');
        std::string command = colon == std::string::npos ? message : message.substr(0, colon);
        std::string args = colon == std::string::npos ? std::string() : message.substr(colon + 1);

        if (command == "GetTransmogStatus")
            HandleGetTransmogStatus(player, args);
        // Keep tooltip collection requests on the same authenticated addon channel.
        else if (command == "GetCollectionStatus")
            HandleGetCollectionStatus(player, args);
        else if (command == "GetAvailableTransmogs")
            HandleGetAvailableTransmogs(player, args);
        else if (command == "GetSets")
            HandleGetSets(player, args);
        else if (command == "Apply")
            HandleApply(player, args);
        else if (command == "Remove")
            HandleRemove(player, args);
        else if (command == "RemoveAll")
            HandleRemoveAll(player, args);
        else if (command == "CalculateCost")
            HandleCalculateCost(player, args);
        // AaH fork (2026-12-07, store S1)
        else if (command == "GetStore")
            HandleGetStore(player, args);
        else if (command == "StoreBuy")
            HandleStoreBuy(player, args);
        else if (command == "GetStorePoints")
            SendStorePoints(player);
    }
}

class TransmogAddonProtocolScript : public PlayerScript
{
public:
    TransmogAddonProtocolScript() : PlayerScript("TransmogAddonProtocolScript",
        {
            PLAYERHOOK_CAN_PLAYER_USE_PRIVATE_CHAT
        }) { }

// Consume addon whisper commands without interfering with ordinary player chat.
    bool OnPlayerCanUseChat(Player* player, uint32 /*type*/, uint32 lang, std::string& msg, Player* receiver) override
    {
        if (!sTransmog->Enable)
            return true;

        if (lang != LANG_ADDON || !receiver || receiver != player)
            return true;

        std::string const prefixTab = std::string(TransmogAddon::PREFIX) + "\t";
        if (msg.compare(0, prefixTab.size(), prefixTab) != 0)
            return true;

        TransmogAddon::Dispatch(player, msg.substr(prefixTab.size()));
        return false;
    }
};

void AddSC_TransmogAddonProtocol()
{
    new TransmogAddonProtocolScript();
}
