#include "Transmog.h"
#include "TransmogAddonProtocol.h"
#include "Chat.h"
#include "ObjectAccessor.h"
#include "QueryHolder.h"

// Player hooks maintain account collections and slot state across lifecycle events.
class TransmogPlayerScript : public PlayerScript
{
public:
    TransmogPlayerScript() : PlayerScript("TransmogPlayerScript", {
        PLAYERHOOK_ON_LOGIN,
        PLAYERHOOK_ON_LOGOUT,
        PLAYERHOOK_ON_DELETE,
        PLAYERHOOK_ON_EQUIP,
        PLAYERHOOK_ON_UNEQUIP_ITEM,
        PLAYERHOOK_ON_LEARN_SPELL,
        PLAYERHOOK_ON_AFTER_SET_VISIBLE_ITEM_SLOT,
        PLAYERHOOK_ON_PLAYER_COMPLETE_QUEST
    }) { }

    // AaH: every reward a quest offered to choose from (the one taken included).
    static uint32 CollectQuestChoices(Player* player, Quest const* quest, bool notify)
    {
        uint32 added = 0;
        for (uint8 i = 0; i < QUEST_REWARD_CHOICES_COUNT; ++i)
            if (quest->RewardChoiceItemId[i] && sTransmog->CollectAppearance(player, quest->RewardChoiceItemId[i], notify))
                ++added;
        return added;
    }

    // AaH: once per character (mod_transmog_plus_quest_backlog), the choice rewards of the
    // quests it completed before Transmog.QuestChoices.Enable was switched on.
    static void RunQuestBacklog(Player* player)
    {
        ObjectGuid const guid = player->GetGUID();
        player->GetSession()->GetQueryProcessor().AddCallback(CharacterDatabase.AsyncQuery(Acore::StringFormat(
            "SELECT q.quest FROM character_queststatus_rewarded q WHERE q.guid = {} "
            "AND NOT EXISTS (SELECT 1 FROM mod_transmog_plus_quest_backlog b WHERE b.guid = {})",
            guid.GetCounter(), guid.GetCounter())).WithCallback([guid](QueryResult result)
            {
                Player* p = ObjectAccessor::FindConnectedPlayer(guid);
                if (!p || !p->IsInWorld() || !p->GetSession() || p->GetSession()->PlayerLogout())
                    return;   // not marked done: tried again at the next login
                uint32 quests = 0, added = 0;
                if (result)
                {
                    do
                    {
                        if (Quest const* quest = sObjectMgr->GetQuestTemplate((*result)[0].Get<uint32>()))
                        {
                            ++quests;
                            added += CollectQuestChoices(p, quest, false);
                        }
                    } while (result->NextRow());
                }
                CharacterDatabase.Execute("INSERT IGNORE INTO mod_transmog_plus_quest_backlog (guid) VALUES ({})", guid.GetCounter());
                if (added)
                    ChatHandler(p->GetSession()).PSendSysMessage("|cffff80ffTransmog:|r {} appearance(s) added from completed quest rewards.", added);
            }));
    }

    // AaH: a completed quest collects all the rewards it offered to choose from.
    void OnPlayerCompleteQuest(Player* player, Quest const* quest) override
    {
        if (!sTransmog->QuestChoices || !quest || !player)
            return;
        CollectQuestChoices(player, quest, true);
    }

// Load shared account data before applying stored visible appearances.
    void OnPlayerLogin(Player* player) override
    {
        uint32 accountId = player->GetSession()->GetAccountId();
        sTransmog->LoadCollectionForAccount(accountId);

        {
            std::unique_lock<std::shared_mutex> lock(sTransmog->collectionMutex);
            // Keep the account cache alive until the last character using it logs out.
            ++sTransmog->collectionRefCounts[accountId];
        }

        sTransmog->LoadPlayerSlots(player->GetGUID());
        sTransmog->RefreshAllSlots(player);

        // Not for bots (no client connection): thousands of random bots log in at startup. An
        // altbot's backlog runs the next time the character is played.
        if (sTransmog->QuestChoices && sTransmog->QuestChoicesBacklog && !player->GetSession()->IsSocketClosed())
            RunQuestBacklog(player);
    }

// Release both per-player state and the account cache reference.
    void OnPlayerLogout(Player* player) override
    {
        sTransmog->UnloadPlayerSlots(player->GetGUID());
        sTransmog->ClearSelection(player->GetGUID());
        sTransmog->UnrefCollectionForAccount(player->GetSession()->GetAccountId());
    }

// Character-owned slot records must not survive character deletion.
    void OnPlayerDelete(ObjectGuid guid, uint32) override
    {
        CharacterDatabase.Execute("DELETE FROM mod_transmog_plus WHERE Owner = {}", guid.GetCounter());
    }

// Re-evaluate the stored appearance against the newly equipped item.
    void OnPlayerEquip(Player* player, Item* item, uint8, uint8, bool) override
    {
        if (!item)
            return;

        // AaH: same behaviour as before, through the shared path.
        sTransmog->CollectAppearance(player, item->GetEntry(), true);
    }

// Clear the visible override while the equipment slot is empty.
    void OnPlayerUnequip(Player* player, Item*) override
    {
        if (!sTransmog->Enable)
            return;

        ObjectGuid guid = player->GetGUID();
        for (uint8 slot = EQUIPMENT_SLOT_START; slot < EQUIPMENT_SLOT_END; ++slot)
        {
            if (!player->GetItemByPos(INVENTORY_SLOT_BAG_0, slot) && sTransmog->GetSlotAppearance(guid, slot) != 0)
                sTransmog->RefreshSlot(player, slot);
        }
    }

// New armor proficiency can make additional collected tiers valid.
    void OnPlayerLearnSpell(Player* player, uint32 spellId) override
    {
        if (!sTransmog->Enable)
            return;

        if (TransmogRules_IsArmorProficiencySpell(spellId))
            sTransmog->RefreshAllSlots(player);
    }

// Reapply after core visibility updates so the client keeps the transmog display.
    void OnPlayerAfterSetVisibleItemSlot(Player* player, uint8 slot, Item* item) override
    {
        if (!sTransmog->Enable)
            return;

        sTransmog->ApplySlot(player, slot, item);
    }
};

void AddSC_TransmogPlayerScript()
{
    new TransmogPlayerScript();
}
