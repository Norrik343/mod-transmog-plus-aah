#include "Transmog.h"
#include "Creature.h"
#include "GameObject.h"
#include "Group.h"
#include "LootMgr.h"
#include "Log.h"
#include "Map.h"
#include "ObjectAccessor.h"
#include <algorithm>
#include <vector>

// AaH fork (2026-12-04): boss loot collects appearances for everyone who witnessed the kill.
//
// Transmog.WitnessSpell = a spell id (Paragon perk Witness to Glory teaches 343014; 0 = off).
// When the loot of a dungeon or raid boss (or a chest in a dungeon or raid, e.g. a boss cache),
// or of a world boss in the open world (Transmog.Witness.WorldBosses), is generated, every
// character in the looter's group (or the looter alone) that the core counts for group loot
// (inside instances: anyone in the instance, a dead character by its corpse; outside: within
// MaxGroupXPDistance) and that knows the spell collects the appearance of each armor or weapon
// item in it that binds on pickup (Transmog.Witness.BindOnEquip adds the others), whoever
// loots it. One character per account (the collection is shared by the account), preferring
// a character with a client connection so the played character gets the message (P7b.1: an
// altbot of the same account in the group had taken it). Same rules, message and addon update
// as the equip unlock (Transmog::CollectAppearance). One worldserver log line per checked kill.
//
// Core hook: MiscScript::OnAfterLootTemplateProcess, called by Loot::FillLoot right after the
// loot table is rolled (creatures: at death; chests: when first opened). The loot's source is
// loot->sourceWorldObjectGUID (set by Creature / GameObject).
class TransmogWitnessScript : public MiscScript
{
public:
    TransmogWitnessScript() : MiscScript("TransmogWitnessScript", {
        MISCHOOK_ON_AFTER_LOOT_TEMPLATE_PROCESS
    }) { }

    void OnAfterLootTemplateProcess(Loot* loot, LootTemplate const* /*tab*/, LootStore const& store, Player* lootOwner,
        bool /*personal*/, bool /*noEmptyError*/, uint16 /*lootMode*/) override
    {
        uint32 const spell = sTransmog->WitnessSpell;
        if (!spell || !loot || !lootOwner || !lootOwner->IsInWorld())
            return;
        if (&store != &LootTemplates_Creature && &store != &LootTemplates_Gameobject)
            return;
        Map* map = lootOwner->GetMap();
        if (!map)
            return;
        bool const instance = map->IsDungeon();   // dungeons and raids

        WorldObject* source = ObjectAccessor::GetWorldObject(*lootOwner, loot->sourceWorldObjectGUID);
        if (!source)
            return;
        if (Creature* creature = source->ToCreature())
        {
            if (instance ? !(creature->IsDungeonBoss() || creature->isWorldBoss())
                         : !(sTransmog->WitnessWorldBosses && creature->isWorldBoss()))
                return;
        }
        else if (GameObject* go = source->ToGameObject())
        {
            if (!instance || go->GetGoType() != GAMEOBJECT_TYPE_CHEST)
                return;
        }
        else
            return;

        // Who witnessed it: the group within loot range (as the core shares group loot).
        std::vector<Player*> witnesses;
        auto consider = [&](Player* p)
        {
            if (!p || !p->IsInWorld() || p->GetMap() != map || !p->GetSession() || p->GetSession()->PlayerLogout())
                return;
            if (!p->HasSpell(spell) || !p->IsAtLootRewardDistance(source))
                return;
            uint32 const account = p->GetSession()->GetAccountId();
            for (Player*& w : witnesses)
                if (w->GetSession()->GetAccountId() == account)
                {
                    // one character per account; the played one (client connection) gets the line
                    if (w->GetSession()->IsSocketClosed() && !p->GetSession()->IsSocketClosed())
                        w = p;
                    return;
                }
            witnesses.push_back(p);
        };
        if (Group* group = lootOwner->GetGroup())
        {
            for (GroupReference* ref = group->GetFirstMember(); ref; ref = ref->next())
                consider(ref->GetSource());
        }
        else
            consider(lootOwner);
        if (witnesses.empty())
            return;

        std::vector<uint32> items;
        for (LootItem const& item : loot->items)
        {
            ItemTemplate const* proto = sObjectMgr->GetItemTemplate(item.itemid);
            if (!proto || (!sTransmog->WitnessBindOnEquip && proto->Bonding != BIND_WHEN_PICKED_UP))
                continue;   // bind on pickup only, unless BindOnEquip is on
            if (std::find(items.begin(), items.end(), item.itemid) == items.end())
                items.push_back(item.itemid);
        }

        uint32 added = 0;
        for (Player* p : witnesses)
            for (uint32 itemId : items)
                if (sTransmog->CollectAppearance(p, itemId, true))
                    ++added;

        LOG_INFO("module", "Transmog Witness: {} ({}) on map {}: {} item(s), {} account(s), {} new appearance(s).",
            source->GetName(), source->GetEntry(), map->GetId(), items.size(), witnesses.size(), added);
    }
};

void AddSC_TransmogWitness()
{
    new TransmogWitnessScript();
}
