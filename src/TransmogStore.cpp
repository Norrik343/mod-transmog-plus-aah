#include "Transmog.h"
#include "TransmogAddonProtocol.h"
#include "Chat.h"
#include "Log.h"
#include "SpellScript.h"
#include "SpellScriptLoader.h"
#include <algorithm>

// AaH fork (2026-12-07, store S1): the transmog store.
//
// World tables (data/sql/world/mod_transmog_plus_aah_store.sql):
//   mod_transmog_plus_store       one row per store entry: section (1 weapons, 2 armor,
//                                 3 ensembles, 4 rewards), name, price in transmog points, icon
//                                 item, the Ensemble item that unlocks it (rewards), the Paragon
//                                 level whose reward unlocks it (rewards), a category label and
//                                 a sort number
//   mod_transmog_plus_store_item  the item appearances each entry unlocks
// Characters table: mod_transmog_plus_store_spent (points spent per account).
//
// Points: Transmog.Store.PointsTable names a characters-database table with the columns
// `account` and `earned` (mod-paragon-aah: paragon_transmog_points). This module only reads it;
// the balance is earned minus spent. Nothing here calls another module.
//
// Addon protocol (prefix "transmog"):
//   GetStore        -> StoreBegin:<balance>:<hasPoints>:<storeOn>
//                      StoreEntry:<id>:<section>:<price>:<iconItem>:<rewardLevel>:<flags>:
//                                 <classMask>:<armorType>:<faction>:<parent>:<item,item,...>:<category>:<name>
//                         flags: 1 owned (every piece collected), 2 usable by this character,
//                                4 a piece is a weapon (S2.1: Rewards page tab)
//                      StoreEnd:<count>
//   GetStorePoints  -> StorePoints:<balance>:<hasPoints>
//   StoreBuy:<id>   -> StoreBought:<id> or StoreBuyFailed:<id>, then StorePoints
// Chat lines: "Ensemble: <name> has been added to your collection." (ensembles, rewards via the
// Ensemble item) or "<name> has been added to your collection." (weapons, armor). S1.1: colon.
//
// S2 (2026-12-08): several entries can name the same Ensemble item; using it unlocks all of them
// (the P22 reward: six capital city guard sets) and the chat line names the item. Entries whose
// pieces only the other faction can use aren't sent to a character and can't be bought by it.
//
// S5 (2026-12-17): variants. Column `parent` (added by mod_transmog_plus_aah_store_041_s5.sql) names the
// main entry a colour or tier variant belongs to (0 = a main entry). StoreEntry gains a <parent> field
// after <faction>. A variant can be bought, in any section (Rewards included), once every piece of its
// main entry is in the collection; Ensemble items unlock main entries only (variants have none).
//
// S6 (2026-12-23): <armorType> also tells the weapon type, for the store's Weapons categories: 100 + the
// subclass of the entry's first weapon, or 150 for an entry of shields and held off-hands only.

namespace
{
    constexpr uint32 ALLIANCE_RACES = 0x44D;   // human, dwarf, night elf, gnome, draenei
    constexpr uint32 HORDE_RACES = 0x2B2;      // orc, undead, tauren, troll, blood elf
    constexpr uint32 ALL_CLASSES = 0x5FF;      // the ten 3.3.5 classes

    std::string Clean(std::string text)
    {
        std::replace(text.begin(), text.end(), ':', '-');
        std::replace(text.begin(), text.end(), '\t', ' ');
        return text;
    }

    std::string AddedLine(Transmog::StoreEntry const& entry)
    {
        if (entry.section == 3 || entry.section == 4)
            return "Ensemble: " + entry.name + " has been added to your collection.";
        return entry.name + " has been added to your collection.";
    }
}

void Transmog::LoadStore()
{
    storeEntries.clear();
    storeIndexById.clear();
    storeIndexByEnsembleItem.clear();

    QueryResult result = WorldDatabase.Query("SELECT id, section, name, price, icon_item, ensemble_item, reward_level, category, sort, parent "
                                             "FROM mod_transmog_plus_store ORDER BY section, sort, id");
    if (!result)
    {
        LOG_INFO("module", "Transmog store: no entries.");
        return;
    }

    do
    {
        Field* fields = result->Fetch();
        StoreEntry entry;
        entry.id = fields[0].Get<uint32>();
        entry.section = fields[1].Get<uint8>();
        entry.name = fields[2].Get<std::string>();
        entry.price = fields[3].Get<uint32>();
        entry.iconItem = fields[4].Get<uint32>();
        entry.ensembleItem = fields[5].Get<uint32>();
        entry.rewardLevel = fields[6].Get<uint32>();
        entry.category = Clean(fields[7].Get<std::string>());
        entry.sort = fields[8].Get<uint32>();
        entry.parent = fields[9].Get<uint32>();
        if (entry.section < 1 || entry.section > 4)
        {
            LOG_ERROR("module", "Transmog store: entry {} has section {} (1-4); skipped.", entry.id, entry.section);
            continue;
        }
        storeIndexById[entry.id] = storeEntries.size();
        storeEntries.push_back(std::move(entry));
    } while (result->NextRow());

    if (QueryResult items = WorldDatabase.Query("SELECT store_id, item_id FROM mod_transmog_plus_store_item ORDER BY store_id, item_id"))
    {
        do
        {
            uint32 storeId = (*items)[0].Get<uint32>();
            uint32 itemId = (*items)[1].Get<uint32>();
            auto it = storeIndexById.find(storeId);
            if (it == storeIndexById.end())
                continue;
            if (!IsCollectable(sObjectMgr->GetItemTemplate(itemId)))
            {
                LOG_ERROR("module", "Transmog store: entry {} lists item {}, which doesn't exist or can't be collected; skipped.", storeId, itemId);
                continue;
            }
            storeEntries[it->second].items.push_back(itemId);
        } while (items->NextRow());
    }

    // S5: a variant's main entry must exist and be a main entry itself; otherwise the variant stands alone.
    uint32 variants = 0;
    for (StoreEntry& entry : storeEntries)
    {
        if (!entry.parent)
            continue;
        auto it = storeIndexById.find(entry.parent);
        if (it == storeIndexById.end() || storeEntries[it->second].parent || entry.parent == entry.id)
        {
            LOG_ERROR("module", "Transmog store: entry {} names main entry {}, which doesn't exist or is itself a variant; shown on its own.",
                entry.id, entry.parent);
            entry.parent = 0;
            continue;
        }
        if (entry.ensembleItem)
        {
            LOG_ERROR("module", "Transmog store: variant {} has Ensemble item {}; variants are bought, so it is ignored.", entry.id, entry.ensembleItem);
            entry.ensembleItem = 0;
        }
        ++storeEntries[it->second].variants;
        ++variants;
    }

    uint32 ensembles = 0;
    for (size_t i = 0; i < storeEntries.size(); ++i)
    {
        StoreEntry& entry = storeEntries[i];
        uint32 classMask = ALL_CLASSES;
        uint32 raceMask = 0xFFFFFFFF;
        uint8 armorType = 0;
        bool mixed = false;
        uint8 weaponType = 0;
        bool offhand = false;
        for (uint32 itemId : entry.items)
        {
            ItemTemplate const* proto = sObjectMgr->GetItemTemplate(itemId);
            uint32 allowClass = proto->AllowableClass ? uint32(proto->AllowableClass) : ALL_CLASSES;
            uint32 allowRace = proto->AllowableRace ? uint32(proto->AllowableRace) : 0xFFFFFFFF;
            classMask &= allowClass;
            raceMask &= allowRace;
            if (proto->Class == ITEM_CLASS_WEAPON)
            {
                entry.hasWeapon = true;
                if (!weaponType)
                    weaponType = uint8(100 + proto->SubClass);
            }
            else if (proto->InventoryType == INVTYPE_SHIELD || proto->InventoryType == INVTYPE_HOLDABLE)
                offhand = true;
            if (proto->Class == ITEM_CLASS_ARMOR && TransmogRules_IsTieredArmorSubclass(proto->SubClass) && proto->InventoryType != INVTYPE_CLOAK)
            {
                if (armorType && armorType != proto->SubClass)
                    mixed = true;
                armorType = proto->SubClass;
            }
        }
        // S6: a set with armor pieces keeps its armor type even when it includes a weapon
        entry.armorType = mixed ? 0 : (armorType ? armorType : (weaponType ? weaponType : (offhand ? 150 : 0)));
        entry.classMask = (classMask & ALL_CLASSES) == ALL_CLASSES ? 0 : (classMask & ALL_CLASSES);
        bool alliance = raceMask & ALLIANCE_RACES;
        bool horde = raceMask & HORDE_RACES;
        entry.faction = (alliance && !horde) ? 1 : ((horde && !alliance) ? 2 : 0);
        if (!entry.iconItem && !entry.items.empty())
            entry.iconItem = entry.items.front();

        if (entry.ensembleItem)
        {
            if (!sObjectMgr->GetItemTemplate(entry.ensembleItem))
                LOG_ERROR("module", "Transmog store: entry {} names Ensemble item {}, which doesn't exist.", entry.id, entry.ensembleItem);
            else
            {
                std::vector<size_t>& list = storeIndexByEnsembleItem[entry.ensembleItem];
                if (list.empty())
                    ++ensembles;
                list.push_back(i);
            }
        }
        if (entry.items.empty())
            LOG_ERROR("module", "Transmog store: entry {} ({}) has no items.", entry.id, entry.name);
    }

    LOG_INFO("module", "Transmog store: {} entries ({} variants), {} Ensemble items; store {}, points table '{}'.",
        storeEntries.size(), variants, ensembles, StoreEnable ? "on" : "off", StorePointsTable);
}

Transmog::StoreEntry const* Transmog::GetStoreEntry(uint32 id) const
{
    auto it = storeIndexById.find(id);
    return it == storeIndexById.end() ? nullptr : &storeEntries[it->second];
}

std::vector<Transmog::StoreEntry const*> Transmog::GetStoreEntriesByEnsembleItem(uint32 itemId) const
{
    std::vector<StoreEntry const*> list;
    auto it = storeIndexByEnsembleItem.find(itemId);
    if (it != storeIndexByEnsembleItem.end())
        for (size_t index : it->second)
            if (!storeEntries[index].items.empty())
                list.push_back(&storeEntries[index]);
    return list;
}

bool Transmog::StoreEntryOtherFaction(Player const* player, StoreEntry const& entry)
{
    if (entry.faction == 1)
        return player->GetTeamId() != TEAM_ALLIANCE;
    if (entry.faction == 2)
        return player->GetTeamId() != TEAM_HORDE;
    return false;
}

uint32 Transmog::GetStoreBalance(uint32 accountId, bool& hasPoints) const
{
    hasPoints = false;
    if (StorePointsTable.empty())
        return 0;

    uint32 earned = 0;
    if (QueryResult result = CharacterDatabase.Query("SELECT earned FROM {} WHERE account = {}", StorePointsTable, accountId))
    {
        hasPoints = true;
        earned = (*result)[0].Get<uint32>();
    }

    uint32 spent = 0;
    if (QueryResult result = CharacterDatabase.Query("SELECT spent FROM mod_transmog_plus_store_spent WHERE account_id = {}", accountId))
        spent = (*result)[0].Get<uint32>();

    return earned > spent ? earned - spent : 0;
}

bool Transmog::StoreEntryOwned(uint32 accountId, StoreEntry const& entry)
{
    LoadCollectionForAccount(accountId);
    std::shared_lock<std::shared_mutex> lock(collectionMutex);
    auto it = collectionCache.find(accountId);
    if (it == collectionCache.end())
        return false;
    for (uint32 itemId : entry.items)
        if (!it->second.contains(itemId))
            return false;
    return !entry.items.empty();
}

uint32 Transmog::CollectStoreEntry(Player* player, StoreEntry const& entry)
{
    uint32 added = 0;
    for (uint32 itemId : entry.items)
    {
        if (CollectAppearance(player, itemId, false))
        {
            TransmogAddon::SendCollectionUpdated(player, itemId);
            ++added;
        }
    }
    return added;
}

namespace TransmogAddon
{
    void SendStorePoints(Player* player)
    {
        bool hasPoints = false;
        uint32 balance = sTransmog->GetStoreBalance(player->GetSession()->GetAccountId(), hasPoints);
        SendToClient(player, "StorePoints:" + std::to_string(balance) + ":" + (hasPoints ? "1" : "0"));
    }

    void HandleGetStore(Player* player, std::string const&)
    {
        uint32 accountId = player->GetSession()->GetAccountId();
        bool hasPoints = false;
        uint32 balance = sTransmog->GetStoreBalance(accountId, hasPoints);
        SendToClient(player, "StoreBegin:" + std::to_string(balance) + ":" + (hasPoints ? "1" : "0") + ":" + (sTransmog->StoreEnable ? "1" : "0"));

        uint32 count = 0;
        for (Transmog::StoreEntry const& entry : sTransmog->storeEntries)
        {
            if (entry.items.empty() || Transmog::StoreEntryOtherFaction(player, entry))
                continue;

            uint32 flags = entry.hasWeapon ? 4 : 0;
            if (sTransmog->StoreEntryOwned(accountId, entry))
                flags |= 1;
            for (uint32 itemId : entry.items)
            {
                if (TransmogRules_SuitableForTransmogrification(player, sObjectMgr->GetItemTemplate(itemId)))
                {
                    flags |= 2;
                    break;
                }
            }

            std::ostringstream items;
            for (size_t i = 0; i < entry.items.size(); ++i)
                items << (i ? "," : "") << entry.items[i];

            std::string line = "StoreEntry:" + std::to_string(entry.id) + ":" + std::to_string(entry.section) + ":" +
                std::to_string(entry.price) + ":" + std::to_string(entry.iconItem) + ":" + std::to_string(entry.rewardLevel) + ":" +
                std::to_string(flags) + ":" + std::to_string(entry.classMask) + ":" + std::to_string(entry.armorType) + ":" +
                std::to_string(entry.faction) + ":" + std::to_string(entry.parent) + ":" + items.str() + ":" + entry.category + ":";
            // Keep the whole message under the 255-character chat limit (prefix + tab included).
            std::string name = entry.name;
            size_t used = std::string(PREFIX).size() + 1 + line.size();
            size_t room = used < 240 ? 240 - used : 0;
            if (name.size() > room)
                name = name.substr(0, room);
            SendToClient(player, line + name);
            ++count;
        }

        SendToClient(player, "StoreEnd:" + std::to_string(count));
    }

    void HandleStoreBuy(Player* player, std::string const& args)
    {
        uint32 id = 0;
        if (!ParseUint32(args, id))
            return;

        ChatHandler chat(player->GetSession());
        auto fail = [&](std::string const& text)
        {
            if (!text.empty())
                chat.SendSysMessage(text);
            SendToClient(player, "StoreBuyFailed:" + std::to_string(id));
            SendStorePoints(player);
        };

        Transmog::StoreEntry const* entry = sTransmog->GetStoreEntry(id);
        if (!entry || entry->items.empty() || Transmog::StoreEntryOtherFaction(player, *entry))
            return fail("That isn't in the transmog store.");
        if (!sTransmog->StoreEnable)
            return fail("The transmog store is closed.");
        // S5: a variant needs its main entry first (Rewards variants included); a main Rewards entry
        // only comes from its Paragon reward.
        if (entry->parent)
        {
            Transmog::StoreEntry const* main = sTransmog->GetStoreEntry(entry->parent);
            if (!main || !sTransmog->StoreEntryOwned(player->GetSession()->GetAccountId(), *main))
                return fail(entry->name + " needs " + (main ? main->name : std::string("its main set")) + " in your collection first.");
        }
        else if (entry->section == 4)
            return fail(entry->name + " is a Paragon reward" +
                (entry->rewardLevel ? " (Paragon Level " + std::to_string(entry->rewardLevel) + ")." : "."));

        uint32 accountId = player->GetSession()->GetAccountId();
        if (sTransmog->StoreEntryOwned(accountId, *entry))
            return fail("You already have every appearance in " + entry->name + ".");

        std::lock_guard<std::mutex> guard(sTransmog->storeMutex);
        bool hasPoints = false;
        uint32 balance = sTransmog->GetStoreBalance(accountId, hasPoints);
        if (!hasPoints)
            return fail("The transmog store needs Paragon: transmog points come from Paragon levels and rewards.");
        if (balance < entry->price)
            return fail("Not enough transmog points: " + entry->name + " costs " + std::to_string(entry->price) +
                ", you have " + std::to_string(balance) + ".");

        if (entry->price)
            CharacterDatabase.DirectExecute("INSERT INTO mod_transmog_plus_store_spent (account_id, spent) VALUES ({}, {}) "
                                            "ON DUPLICATE KEY UPDATE spent = spent + {}", accountId, entry->price, entry->price);
        uint32 added = sTransmog->CollectStoreEntry(player, *entry);
        chat.SendSysMessage(AddedLine(*entry));
        LOG_INFO("module", "Transmog store: account {} ({}) bought {} ({}) for {} point(s); {} new appearance(s).",
            accountId, player->GetName(), entry->id, entry->name, entry->price, added);

        SendToClient(player, "StoreBought:" + std::to_string(id));
        SendStorePoints(player);
    }
}

// Ensemble items: the item's spell (343015, dummy effect) unlocks every store entry whose
// ensemble_item is this item (S2: one item can unlock several sets); the item is used up
// (spellcharges -1). Refused when the account already has every piece, so the item isn't wasted.
class spell_transmog_ensemble : public SpellScript
{
    PrepareSpellScript(spell_transmog_ensemble);

    std::vector<Transmog::StoreEntry const*> Entries()
    {
        Item* item = GetCastItem();
        return item ? sTransmog->GetStoreEntriesByEnsembleItem(item->GetEntry()) : std::vector<Transmog::StoreEntry const*>();
    }

    // "Ensemble: <set> has been added to your collection." The item's own name is used (it
    // already starts with "Ensemble: "); one entry without the prefix gets it added.
    std::string AddedName(std::vector<Transmog::StoreEntry const*> const& entries)
    {
        Item* item = GetCastItem();
        std::string name = item ? item->GetTemplate()->Name1 : std::string();
        if (name.rfind("Ensemble: ", 0) == 0)
            return name;
        if (entries.size() == 1)
            return "Ensemble: " + entries.front()->name;
        return name.empty() ? std::string("Ensemble") : "Ensemble: " + name;
    }

    SpellCastResult CheckCast()
    {
        Player* player = GetCaster() ? GetCaster()->ToPlayer() : nullptr;
        if (!player || !player->GetSession())
            return SPELL_FAILED_DONT_REPORT;
        std::vector<Transmog::StoreEntry const*> entries = Entries();
        if (entries.empty())
        {
            ChatHandler(player->GetSession()).SendSysMessage("This Ensemble isn't set up in the transmog store.");
            return SPELL_FAILED_DONT_REPORT;
        }
        uint32 accountId = player->GetSession()->GetAccountId();
        bool allOwned = true;
        for (Transmog::StoreEntry const* entry : entries)
            if (!sTransmog->StoreEntryOwned(accountId, *entry))
                allOwned = false;
        if (allOwned)
        {
            ChatHandler(player->GetSession()).SendSysMessage("You have already collected this appearance.");   // S1.1 (Tom)
            return SPELL_FAILED_DONT_REPORT;
        }
        return SPELL_CAST_OK;
    }

    void HandleDummy(SpellEffIndex /*effIndex*/)
    {
        Player* player = GetCaster() ? GetCaster()->ToPlayer() : nullptr;
        std::vector<Transmog::StoreEntry const*> entries = Entries();
        if (!player || entries.empty())
            return;
        uint32 added = 0;
        for (Transmog::StoreEntry const* entry : entries)
            added += sTransmog->CollectStoreEntry(player, *entry);
        std::string name = AddedName(entries);
        ChatHandler(player->GetSession()).SendSysMessage(name + " has been added to your collection.");
        LOG_INFO("module", "Transmog store: {} used {} ({} store entr{}); {} new appearance(s).",
            player->GetName(), name, entries.size(), entries.size() == 1 ? "y" : "ies", added);
    }

    void Register() override
    {
        OnCheckCast += SpellCheckCastFn(spell_transmog_ensemble::CheckCast);
        OnEffectHit += SpellEffectFn(spell_transmog_ensemble::HandleDummy, EFFECT_0, SPELL_EFFECT_DUMMY);
    }
};

void AddSC_TransmogStore()
{
    RegisterSpellScript(spell_transmog_ensemble);
}
