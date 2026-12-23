#ifndef DEF_TRANSMOG_H
#define DEF_TRANSMOG_H

#include "Player.h"
#include "ItemTemplate.h"
#include "Config.h"
#include "ScriptMgr.h"
#include "ObjectGuid.h"
#include "UpdateFields.h"
#include "ObjectMgr.h"
#include "Item.h"
#include "WorldSession.h"
#include "DatabaseEnv.h"
#include "GameEventMgr.h"
#include <array>
#include <set>
#include <unordered_map>
#include <unordered_set>
#include <vector>
#include <sstream>
#include <shared_mutex>
#include <mutex>

// Reserved entry used to hide an armor-slot appearance without an item template.
constexpr uint32 HIDDEN_ITEM_ID = 999999;
// Maximum appearance entries shown in one gossip page.
constexpr uint8 MAX_ITEMS_PER_PAGE = 20;

// Shared result codes keep gossip and addon failures consistent.
enum class TransmogApplyResult : uint8
{
    Success,
    AlreadyApplied,
    InvalidSlot,
    EmptySlot,
    InvalidAppearance,
    NotEnoughMoney
};

enum MenuId : uint32
{
    MENU_MAIN = 1000,
    MENU_SELECT_SLOT,
    MENU_HIDE_SLOT,
    MENU_REMOVE_SLOT,
    MENU_REMOVE_ALL,
    MENU_APPLY,
    MENU_PAGE
};

enum TransmogString : uint32
{
    LANG_TRANSMOG_OK = 1,
    LANG_TRANSMOG_INVALID_SRC,
    LANG_TRANSMOG_ALL_REMOVED,
    LANG_TRANSMOG_HIDDEN,
    LANG_TRANSMOG_SLOT_REMOVED,
    LANG_TRANSMOG_NO_MONEY,
    LANG_TRANSMOG_REMOVE_ALL,
    LANG_TRANSMOG_REMOVE_ALL_ASK,
    LANG_TRANSMOG_BACK,
    LANG_TRANSMOG_HIDE_SLOT,
    LANG_TRANSMOG_REMOVE_SLOT,
    LANG_TRANSMOG_NEXT_PAGE,
    LANG_TRANSMOG_PREVIOUS_PAGE,
    LANG_TRANSMOG_NO_APPEARANCES,
    LANG_TRANSMOG_APPEARANCE_ADDED,
    LANG_TRANSMOG_FREE,
    LANG_TRANSMOG_EMPTY_SLOT
};

inline std::string const& Tstr(WorldSession* session, uint32 id)
{
    return *session->GetModuleString("mod-transmog-plus", id);
}

class Transmog
{
public:
    static Transmog* instance();

    void LoadConfig();

    bool Enable;
    uint32 PriceCopper;
    std::set<uint32> Allowed;
    std::set<uint32> NotAllowed;

    bool AllowPoor;
    bool AllowCommon;
    bool AllowUncommon;
    bool AllowRare;
    bool AllowEpic;
    bool AllowLegendary;
    bool AllowArtifact;
    bool AllowHeirloom;

    bool AllowMixedArmorTypes;
    bool AllowMixedOffhandArmorTypes;
    bool AllowLowerTiers;
    bool AllowMixedWeaponHandedness;
    bool AllowFishingPoles;
    // 0 = strict, 1 = modern grouped weapons, 2 = unrestricted.
    uint8 AllowMixedWeaponTypes;

    bool IgnoreReqRace;
    bool IgnoreReqClass;
    bool IgnoreReqSkill;
    bool IgnoreReqSpell;
    bool IgnoreReqEvent;
    bool IgnoreReqStats;

    // AaH fork (2026-12-04): extra ways to collect appearances, all off by default.
    // WitnessSpell: characters who know this spell collect the appearances of everything a
    // dungeon or raid boss drops when they're within loot range of the kill, whoever loots
    // (Paragon perk Witness to Glory: 343014). QuestChoices: completing a quest collects every
    // reward it offered to choose from; QuestChoicesBacklog: once per character, at login,
    // the same for quests completed before the setting was on.
    uint32 WitnessSpell;
    bool WitnessBindOnEquip;    // P7b.1: also bind-on-equip / unbound items (default off: bind on pickup only)
    bool WitnessWorldBosses;    // P7b.1: world bosses in the open world too (default on)
    bool QuestChoices;
    bool QuestChoicesBacklog;

    // AaH fork (2026-12-07, store S1): the transmog store. Entries (weapons, armor pieces,
    // Ensembles, Paragon reward sets) come from the world tables mod_transmog_plus_store and
    // mod_transmog_plus_store_item, read at startup. Purchases cost transmog points: the balance
    // is the points another module records as earned for the account (StorePointsTable, a
    // characters-database table with the columns account and earned, e.g. mod-paragon-aah's
    // paragon_transmog_points; read only) minus what this module records as spent
    // (mod_transmog_plus_store_spent). An Ensemble item (spell 343015, script
    // spell_transmog_ensemble) unlocks its store entry's pieces when used. S2: several entries
    // can share one Ensemble item (the P22 reward unlocks six guard sets at once), and the store
    // list shows each character only the entries its faction can use.
    bool StoreEnable;
    std::string StorePointsTable;

    struct StoreEntry
    {
        uint32 id = 0;
        uint8 section = 0;          // 1 weapons, 2 armor, 3 ensembles, 4 rewards
        std::string name;
        uint32 price = 0;
        uint32 iconItem = 0;
        uint32 ensembleItem = 0;    // item that unlocks this entry when used (0 = none)
        uint32 rewardLevel = 0;     // rewards section: the Paragon level whose reward unlocks it
        std::string category;
        std::vector<uint32> items;
        uint32 classMask = 0;       // 0 = any class
        uint8 faction = 0;          // 0 both, 1 Alliance, 2 Horde
        uint8 armorType = 0;        // armor subclass of the pieces (1-4), 0 = mixed or none; S6: 100 + weapon subclass, 150 off-hands
        bool hasWeapon = false;     // S2.1: a piece is a weapon (the Rewards page's Weapons tab)
        uint32 sort = 0;
        uint32 parent = 0;          // S5: the main entry this is a colour or tier variant of (0 = a main entry)
        uint32 variants = 0;        // S5: how many variants a main entry has
    };
    std::vector<StoreEntry> storeEntries;                       // in display order
    std::unordered_map<uint32, size_t> storeIndexById;
    std::unordered_map<uint32, std::vector<size_t>> storeIndexByEnsembleItem;   // S2: one item, several entries
    std::mutex storeMutex;                                      // one purchase at a time

    void LoadStore();
    StoreEntry const* GetStoreEntry(uint32 id) const;
    std::vector<StoreEntry const*> GetStoreEntriesByEnsembleItem(uint32 itemId) const;
    // S2: the entry is for the other faction (every piece is limited to the other faction's races).
    static bool StoreEntryOtherFaction(Player const* player, StoreEntry const& entry);
    // Account balance (earned - spent); hasPoints = the points table has a row for the account
    // (mod-paragon-aah writes one once Paragon is unlocked).
    uint32 GetStoreBalance(uint32 accountId, bool& hasPoints) const;
    // Collect every piece of an entry for the player's account (no per-item chat lines; addon
    // updates sent). Returns the number of new appearances.
    uint32 CollectStoreEntry(Player* player, StoreEntry const& entry);
    bool StoreEntryOwned(uint32 accountId, StoreEntry const& entry);

    // Account appearance data is shared while logged-in characters reference it.
    std::unordered_map<uint32, std::unordered_set<uint32>> collectionCache;
    std::unordered_map<uint32, uint32> collectionRefCounts;
    // Slot state is protected separately because it changes during equipment hooks.
    std::unordered_map<ObjectGuid, std::array<uint32, EQUIPMENT_SLOT_END>> slotMap;
    std::unordered_map<ObjectGuid, uint8> selectionCache;
    mutable std::shared_mutex slotMapMutex;
    mutable std::shared_mutex collectionMutex;

    // Player login and logout hooks own the collection cache lifecycle.
    void LoadCollectionForAccount(uint32 accountId);
    void UnrefCollectionForAccount(uint32 accountId);
    bool AddCollectedAppearance(uint32 accountId, uint32 itemId);
    // AaH: the one path for a new appearance (equip, boss loot, quest choices): checks that the
    // item can be collected at all, adds it to the account (cache + table) and, with notify,
    // sends the addon update and the "appearance added" line. True when it was new.
    bool CollectAppearance(Player* player, uint32 itemId, bool notify);
    static bool IsCollectable(ItemTemplate const* proto);
    uint32 GetAppearanceCost(uint32 fakeEntry) const;
    // Gossip and addon adapters use one server-side mutation path.
    TransmogApplyResult ApplyAppearance(Player* player, uint8 slot, uint32 fakeEntry);

    void LoadPlayerSlots(ObjectGuid guid);
    void UnloadPlayerSlots(ObjectGuid guid);
    void SetSlotAppearance(Player* player, uint8 slot, uint32 fakeEntry);
    uint32 GetSlotAppearance(ObjectGuid guid, uint8 slot) const;
    void ApplySlot(Player* player, uint8 slot, Item* item);
    // Refresh methods synchronize stored state with client-visible item fields.
    void RefreshSlot(Player* player, uint8 slot);
    void RefreshAllSlots(Player* player);
    void ClearAllSlots(Player* player);
    uint32 GetVisibleEntryForSlot(Player const* player, uint8 slot, Item const* item) const;

    uint8 GetSelectedSlot(ObjectGuid guid) const;
    void SetSelectedSlot(ObjectGuid guid, uint8 slot);
    void ClearSelection(ObjectGuid guid);

    static std::string GetSlotName(uint8 slot);
    static std::string GetSlotIcon(uint8 slot, uint32 width, uint32 height, int x, int y);
    static std::string GetItemIcon(uint32 entry, uint32 width, uint32 height, int x, int y);
    static std::string GetItemLink(uint32 entry, WorldSession* session);
    static std::string GetSlotGossipIcon(Player* player, uint8 slot);
    static uint16 GetVisibleItemIndex(uint8 slot);

    // Gossip and addon list responses share the same filtered appearance set.
    static std::vector<ItemTemplate const*> GetValidAppearances(Player* player, ItemTemplate const* targetTemplate);
};

#define sTransmog Transmog::instance()

bool TransmogRules_IsArmorSlot(uint8 slot);
bool TransmogRules_IsArmorProficiencySpell(uint32 spellId);
bool TransmogRules_IsAllowed(uint32 entry);
bool TransmogRules_IsValidOffhandArmor(uint32 subClass, uint32 invType);
bool TransmogRules_IsTieredArmorSubclass(uint32 subClass);
bool TransmogRules_TierAvailable(Player const* player, uint32 tier);
bool TransmogRules_GetHighestArmorTier(Player const* player, uint32& highest);
bool TransmogRules_IsRangedWeapon(uint32 itemClass, uint32 subClass);
bool TransmogRules_CanNeverTransmog(ItemTemplate const* proto);
bool TransmogRules_IsItemTransmogrifiable(Player const* player, ItemTemplate const* proto);
bool TransmogRules_SuitableForTransmogrification(Player const* player, ItemTemplate const* proto);
bool TransmogRules_CanTransmogrifyItemWithItem(Player const* player, ItemTemplate const* target, ItemTemplate const* source);

#endif
