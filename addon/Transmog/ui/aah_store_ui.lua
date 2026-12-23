-- AaH fork (Norrik343/mod-transmog-plus-aah, package S1, 2026-12-07): page tabs and the store.
--   * Page tabs down the window's right edge, like the spellbook's: Collection, Sets, Store
--     (the Items / Sets buttons along the top are hidden).
--   * Store page: Weapons / Armor / Ensembles (S2.1: Rewards is its own page), bought with transmog points (shared by
--     the account; earned through Paragon). The character pane stays on the left: clicking an
--     entry puts it on the preview; Buy (with a Yes/No) unlocks it into the collection.
--   * Search box (name, category or item ID), Filters menu (class, armor type, faction, usable
--     only) and "Hide owned".
-- S1.1 (Tom, 2026-12-07): page tabs moved in against the window; section tabs in the original
-- tab style; one action button centred at the bottom (Buy, or Apply Set / Apply for owned
-- entries, which puts the pieces on the preview like a click in the Sets tab; none on unclaimed
-- Rewards), its reason when greyed in a tooltip; Rewards read "Claimed"; no Source filter.
-- S2.1 (Tom, 2026-12-08): Rewards is its own page (page tabs Collection / Sets / Rewards /
-- Store) with Weapons / Armor tabs; the Store page keeps Weapons / Armor / Ensembles. A reward
-- goes under Weapons when any of its pieces is a weapon (server flag 4), else under Armor. Both
-- pages share this code: Transmog.tab is 'store' for either, store.view says which.
-- Server side: GetStore / StoreBuy / GetStorePoints (src/TransmogStore.cpp).
-- Loaded after ui/aah_collection_ui.lua.

local Transmog = _G.Transmog

-- Section tabs per page (S2.1). Store sections are the server's 1-3; Rewards entries (server
-- section 4) are split into 1 Weapons / 2 Armor by their pieces.
local SECTIONS = {
    store = { { id = 1, label = "Weapons" }, { id = 2, label = "Armor" }, { id = 3, label = "Ensembles" } },
    rewards = { { id = 1, label = "Weapons" }, { id = 2, label = "Armor" } },
}
local MAX_SECTIONS = 3
local ROWS_PER_COLUMN = 8
local PER_PAGE = ROWS_PER_COLUMN * 2
local ROW_WIDTH = 232
local ROW_HEIGHT = 42

local CLASS_BITS = {
    { bit = 1, name = "Warrior" }, { bit = 2, name = "Paladin" }, { bit = 4, name = "Hunter" },
    { bit = 8, name = "Rogue" }, { bit = 16, name = "Priest" }, { bit = 32, name = "Death Knight" },
    { bit = 64, name = "Shaman" }, { bit = 128, name = "Mage" }, { bit = 256, name = "Warlock" },
    { bit = 1024, name = "Druid" },
}
local CLASS_BIT_BY_TOKEN = {
    WARRIOR = 1, PALADIN = 2, HUNTER = 4, ROGUE = 8, PRIEST = 16, DEATHKNIGHT = 32,
    SHAMAN = 64, MAGE = 128, WARLOCK = 256, DRUID = 1024,
}
local ARMOR_NAMES = { [1] = "Cloth", [2] = "Leather", [3] = "Mail", [4] = "Plate" }
local FACTION_NAMES = { [1] = "Alliance", [2] = "Horde" }

Transmog.store = {
    entries = {},
    loaded = false,
    balance = 0,
    hasPoints = false,
    open = false,
    view = 'store',                       -- S2.1: 'store' or 'rewards'
    section = 1,
    sectionByView = { store = 1, rewards = 2 },
    page = 1,
    pages = 1,
    selected = nil,
    filter = { class = 0, armor = 0, faction = 0, usable = false },
    hideOwned = false,
    drill = nil,                          -- S5: id of the main entry whose colours and tiers are listed
    rewardLevel = 0,                      -- S5: Rewards page: only this Paragon level's rewards (0 = all)
}
local store = Transmog.store
local incoming

local function band(a, b)
    if bit and bit.band then
        return bit.band(a, b)
    end
    -- fallback (not used in game: the 3.3.5 client has the bit library)
    local result, value = 0, 1
    while a > 0 and b > 0 do
        if a % 2 == 1 and b % 2 == 1 then
            result = result + value
        end
        a, b, value = math.floor(a / 2), math.floor(b / 2), value * 2
    end
    return result
end

----------------------------------------------------------------------------------------------
-- Page tabs (right edge)
----------------------------------------------------------------------------------------------

local PAGE_TABS = {
    { tab = 'items', label = "Collection", icon = "Interface\\Icons\\INV_Chest_Cloth_17",
      text = "Every appearance you have collected, slot by slot." },
    { tab = 'sets', label = "Sets", icon = "Interface\\Icons\\INV_Chest_Plate16",
      text = "Item sets with at least one piece collected." },
    { tab = 'rewards', label = "Rewards", icon = "Interface\\Icons\\Spell_Holy_PowerInfusion",
      text = "Appearances unlocked by Paragon rewards." },
    { tab = 'store', label = "Store", icon = "Interface\\Icons\\INV_Misc_Coin_02",
      text = "Weapons, armor and Ensembles for transmog points." },
}
local pageTabs = {}
-- S1.1: against the window's right edge. S1.2 (Tom): -18 -48, and the tabs use the transmog
-- window's own slot border (transmog_border; border_2 when selected, border_3 on hover) and sit
-- one frame level BELOW the window, so its edge art covers their inner side and they look
-- attached. They are children of UIParent for that (a child frame always draws above its
-- parent's art) and follow the window's show / hide and level.
-- /transmogtabs <x> <y> still moves them live (not saved).
local TAB_X, TAB_Y = -18, -48
local ASSETS = "Interface\\AddOns\\Transmog\\assets\\"

for index, info in ipairs(PAGE_TABS) do
    local tab = CreateFrame("CheckButton", "TransmogFramePageTab" .. index, UIParent)
    tab:Hide()
    tab:SetWidth(36)
    tab:SetHeight(36)
    tab:SetPoint("TOPLEFT", TransmogFrame, "TOPRIGHT", TAB_X, TAB_Y - (index - 1) * 48)

    local icon = tab:CreateTexture(nil, "BORDER")
    icon:SetTexture(info.icon)
    icon:SetWidth(30)
    icon:SetHeight(30)
    icon:SetPoint("CENTER", tab, "CENTER", 0, 0)

    -- the same frame as the equipment slots (48 around a 26 icon there: scaled for 30)
    local border = tab:CreateTexture(nil, "ARTWORK")
    border:SetTexture(ASSETS .. "transmog_border")
    border:SetWidth(55)
    border:SetHeight(55)
    border:SetPoint("CENTER", icon, "CENTER", 1, 0)

    local hover = tab:CreateTexture(nil, "HIGHLIGHT")
    hover:SetTexture(ASSETS .. "border_3")
    hover:SetBlendMode("ADD")
    hover:SetAllPoints(border)

    local selected = tab:CreateTexture(nil, "OVERLAY")
    selected:SetTexture(ASSETS .. "border_2")
    selected:SetAllPoints(border)
    selected:Hide()
    tab.selected = selected

    tab.info = info
    tab:SetScript("OnClick", function(self)
        PlaySound("igCharacterInfoTab")
        Transmog_switchTab(self.info.tab)
    end)
    tab:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self.info.label)
        GameTooltip:AddLine(self.info.text, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    tab:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    pageTabs[index] = tab
end

-- Keep the tabs just under the window (same strata, one level lower) and shown with it.
local function syncPageTabs()
    local level = math.max(0, TransmogFrame:GetFrameLevel() - 1)
    for _, tab in ipairs(pageTabs) do
        tab:SetFrameStrata(TransmogFrame:GetFrameStrata())
        tab:SetFrameLevel(level)
        if TransmogFrame:IsShown() then
            tab:Show()
        else
            tab:Hide()
        end
    end
end
TransmogFrame:HookScript("OnShow", syncPageTabs)
TransmogFrame:HookScript("OnHide", syncPageTabs)
TransmogFrame:HookScript("OnMouseDown", syncPageTabs)   -- the window rises when clicked (toplevel)

local function placePageTabs(x, y)
    for index, tab in ipairs(pageTabs) do
        tab:ClearAllPoints()
        tab:SetPoint("TOPLEFT", TransmogFrame, "TOPRIGHT", x, y - (index - 1) * 48)
    end
end

SLASH_TRANSMOGTABS1 = "/transmogtabs"
SlashCmdList["TRANSMOGTABS"] = function(msg)
    local x, y = string.match(msg or "", "^%s*(%-?%d+)%s+(%-?%d+)")
    if not x then
        DEFAULT_CHAT_FRAME:AddMessage("Usage: /transmogtabs <x> <y>   (now " .. TAB_X .. " " .. TAB_Y .. "; not saved)")
        return
    end
    TAB_X, TAB_Y = tonumber(x), tonumber(y)
    placePageTabs(TAB_X, TAB_Y)
end

local function updatePageTabs(current)
    for _, tab in ipairs(pageTabs) do
        local on = tab.info.tab == current
        tab:SetChecked(on)
        if on then tab.selected:Show() else tab.selected:Hide() end
    end
end

-- The tabs along the top are replaced by the page tabs.
local function hideTopTabs()
    TransmogFrameItemsButton:Hide()
    if TransmogFrameSetsButton then
        TransmogFrameSetsButton:Hide()
    end
end

----------------------------------------------------------------------------------------------
-- Store page widgets
----------------------------------------------------------------------------------------------

local storeWidgets = {}

local function track(widget)
    table.insert(storeWidgets, widget)
    widget:Hide()
    return widget
end

-- Section tabs in the original transmog tab style (S1.1), where the Items / Sets tabs sit.
local TAB_ACTIVE = "Interface\\AddOns\\Transmog\\assets\\tab_active"
local TAB_INACTIVE = "Interface\\AddOns\\Transmog\\assets\\tab_inactive"
local function styleSectionTab(button, active)
    local file = active and TAB_ACTIVE or TAB_INACTIVE
    button:SetNormalTexture(file)
    button:SetPushedTexture(file)
    for _, tex in ipairs({ button:GetNormalTexture(), button:GetPushedTexture() }) do
        if tex then
            tex:SetTexCoord(0, 1, 0, 1)
            tex:ClearAllPoints()
            tex:SetPoint("TOPLEFT", button, "TOPLEFT", 0, 0)
            tex:SetWidth(128)
            tex:SetHeight(32)
        end
    end
    local text = getglobal(button:GetName() .. "Text")
    if text then
        text:SetText((active and HIGHLIGHT_FONT_COLOR_CODE or NORMAL_FONT_COLOR_CODE) .. button.label)
    end
end

local sectionButtons = {}
for index = 1, MAX_SECTIONS do
    local section = SECTIONS.store[index]
    local button = track(CreateFrame("Button", "TransmogStoreSection" .. index, TransmogFrame, "UIPanelButtonTemplate"))
    button:SetWidth(81)
    button:SetHeight(32)
    if index == 1 then
        button:SetPoint("TOPLEFT", TransmogFrameItemsButton, "TOPLEFT", 0, 0)
    else
        button:SetPoint("LEFT", sectionButtons[index - 1], "RIGHT", 2, 0)
    end
    button.label = section.label
    styleSectionTab(button, false)
    button.section = section.id
    button:SetScript("OnClick", function(self)
        store.section = self.section
        store.sectionByView[store.view] = self.section
        store.page = 1
        store.selected = nil
        store.drill = nil
        Transmog:RenderStore()
    end)
    sectionButtons[index] = button
end

local pointsText = track(TransmogFrame:CreateFontString("TransmogStorePoints", "ARTWORK", "GameFontNormal"))
pointsText:SetPoint("TOPRIGHT", TransmogFramePlayerModel, "TOPRIGHT", -5, 50)

local filterMenu = CreateFrame("Frame", "TransmogStoreFilterMenu", TransmogFrame, "UIDropDownMenuTemplate")
filterMenu:Hide()
local filterButton = track(CreateFrame("Button", "TransmogStoreFilterButton", TransmogFrame, "UIPanelButtonTemplate"))
filterButton:SetWidth(80)
filterButton:SetHeight(22)
filterButton:SetPoint("RIGHT", TransmogFrameSearchBox, "LEFT", -18, 0)
filterButton:SetText("Filters")

local ownedBox = track(CreateFrame("CheckButton", "TransmogStoreHideOwned", TransmogFrame, "UICheckButtonTemplate"))
ownedBox:SetWidth(24)
ownedBox:SetHeight(24)
ownedBox:SetPoint("LEFT", TransmogFrameSearchBox, "RIGHT", 12, 0)
local ownedLabel = ownedBox:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
ownedLabel:SetPoint("LEFT", ownedBox, "RIGHT", 0, 1)
ownedLabel:SetText("Hide owned")
ownedBox:SetScript("OnClick", function(self)
    store.hideOwned = self:GetChecked() and true or false
    store.page = 1
    Transmog:RenderStore()
end)

local emptyText = track(TransmogFrame:CreateFontString("TransmogStoreEmpty", "ARTWORK", "GameFontNormal"))
emptyText:SetPoint("CENTER", TransmogFrame, "TOPLEFT", 497, -280)
emptyText:SetWidth(420)

-- One action button, centred under the list above the page arrows (S1.1): Buy, or Apply Set /
-- Apply for owned entries; hidden for Rewards not claimed yet. Why it's greyed: its tooltip.
local buyButton = track(CreateFrame("Button", "TransmogStoreBuyButton", TransmogFrame, "UIPanelButtonTemplate"))
buyButton:SetWidth(110)
buyButton:SetHeight(24)
buyButton:SetPoint("BOTTOM", TransmogFrame, "BOTTOMLEFT", 488, 30)
buyButton:SetText("Buy")
buyButton:SetScript("OnEnter", function(self)
    if self.reason and self.reason ~= "" then
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(self.reason, 1, 1, 1, 1, true)
        GameTooltip:Show()
    end
end)
buyButton:SetScript("OnLeave", function()
    GameTooltip:Hide()
end)

-- S5: Options (N) opens a main entry's colours and tiers; in that list the same button reads Back.
local variantButton = track(CreateFrame("Button", "TransmogStoreVariantButton", TransmogFrame, "UIPanelButtonTemplate"))
variantButton:SetWidth(110)
variantButton:SetHeight(24)
variantButton:SetPoint("RIGHT", buyButton, "LEFT", -8, 0)
variantButton:SetText("Options")

local drillText = track(TransmogFrame:CreateFontString("TransmogStoreDrillText", "ARTWORK", "GameFontNormal"))
drillText:SetPoint("BOTTOM", TransmogFrame, "BOTTOMLEFT", 488, 58)
drillText:SetWidth(460)

-- S5: Rewards page: one button per Paragon reward level (All first), right of the section tabs.
local MAX_REWARD_BUTTONS = 10
local rewardButtons = {}
for index = 1, MAX_REWARD_BUTTONS do
    local button = track(CreateFrame("Button", "TransmogStoreReward" .. index, TransmogFrame, "UIPanelButtonTemplate"))
    button:SetWidth(40)
    button:SetHeight(22)
    button:SetScript("OnClick", function(self)
        store.rewardLevel = self.level
        store.page = 1
        store.selected = nil
        store.drill = nil
        Transmog:RenderStore()
    end)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(self.level == 0 and "All rewards" or ("Paragon Level " .. self.level .. " reward"), 1, 1, 1)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    rewardButtons[index] = button
end

-- Rows: icon, name, price line; lock or check on the icon.
local rows = {}
local function getRow(index)
    if rows[index] then
        return rows[index]
    end
    local row = CreateFrame("Button", "TransmogStoreRow" .. index, TransmogFrame)
    row:SetFrameStrata("HIGH")
    row:SetWidth(ROW_WIDTH)
    row:SetHeight(ROW_HEIGHT - 2)
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")

    row.selectedTex = row:CreateTexture(nil, "BACKGROUND")
    row.selectedTex:SetAllPoints(row)
    row.selectedTex:SetTexture("Interface\\QuestFrame\\UI-QuestLogTitleHighlight")
    row.selectedTex:SetBlendMode("ADD")
    row.selectedTex:SetVertexColor(0.9, 0.75, 0.2, 0.6)
    row.selectedTex:Hide()

    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetWidth(36)
    row.icon:SetHeight(36)
    row.icon:SetPoint("LEFT", row, "LEFT", 2, 0)

    row.lock = row:CreateTexture(nil, "OVERLAY")
    row.lock:SetTexture("Interface\\LFGFrame\\UI-LFG-ICON-LOCK")
    row.lock:SetWidth(16)
    row.lock:SetHeight(16)
    row.lock:SetPoint("BOTTOMRIGHT", row.icon, "BOTTOMRIGHT", 2, -2)

    row.check = row:CreateTexture(nil, "OVERLAY")
    row.check:SetTexture("Interface\\RaidFrame\\ReadyCheck-Ready")
    row.check:SetWidth(18)
    row.check:SetHeight(18)
    row.check:SetPoint("BOTTOMRIGHT", row.icon, "BOTTOMRIGHT", 3, -3)

    row.name = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 6, -3)
    row.name:SetWidth(ROW_WIDTH - 50)
    row.name:SetJustifyH("LEFT")

    row.sub = row:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
    row.sub:SetPoint("BOTTOMLEFT", row.icon, "BOTTOMRIGHT", 6, 3)
    row.sub:SetWidth(ROW_WIDTH - 50)
    row.sub:SetJustifyH("LEFT")

    row:SetScript("OnClick", function(self)
        Transmog:SelectStoreEntry(self.entry)
    end)
    -- S5: double-click a main entry with variants to list them
    row:SetScript("OnDoubleClick", function(self)
        if self.entry and not store.drill and (self.entry.variants or 0) > 0 then
            Transmog:OpenVariants(self.entry)
        end
    end)
    row:SetScript("OnEnter", function(self)
        Transmog:ShowStoreTooltip(self)
    end)
    row:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    rows[index] = row
    return row
end

----------------------------------------------------------------------------------------------
-- Data
----------------------------------------------------------------------------------------------

-- StoreEntry:<id>:<section>:<price>:<icon>:<rewardLevel>:<flags>:<classMask>:<armorType>:<faction>:<parent>:<items>:<category>:<name>
-- (S5: <parent> = the main entry a colour or tier variant belongs to, 0 for a main entry)
local function parseEntry(message)
    local id, section, price, icon, rewardLevel, flags, classMask, armorType, faction, parent, items, category, name =
        string.match(message, "^StoreEntry:(%d+):(%d+):(%d+):(%d+):(%d+):(%d+):(%d+):(%d+):(%d+):(%d+):([%d,]*):([^:]*):(.*)$")
    if not id then
        return nil
    end
    local entry = {
        id = tonumber(id), section = tonumber(section), price = tonumber(price), iconItem = tonumber(icon),
        rewardLevel = tonumber(rewardLevel), classMask = tonumber(classMask), armorType = tonumber(armorType),
        faction = tonumber(faction), category = category, name = name, items = {},
        parent = tonumber(parent), variants = 0,
    }
    local f = tonumber(flags)
    entry.owned = (f % 2) == 1
    entry.usable = (math.floor(f / 2) % 2) == 1
    entry.weapon = (math.floor(f / 4) % 2) == 1      -- S2.1: a piece is a weapon
    -- the tab it shows under: store entries by their section, rewards by their pieces
    if entry.section == 4 then
        entry.view, entry.tabSection = 'rewards', entry.weapon and 1 or 2
    else
        entry.view, entry.tabSection = 'store', entry.section
    end
    for itemId in string.gmatch(items, "%d+") do
        table.insert(entry.items, tonumber(itemId))
    end
    return entry
end

function Transmog:RequestStore()
    self:aSend("GetStore")
end

local function cacheEntryItems()
    for _, entry in ipairs(store.entries) do
        if Transmog.cacheItem then
            Transmog:cacheItem(entry.iconItem)
            for _, itemId in ipairs(entry.items) do
                Transmog:cacheItem(itemId)
            end
        end
    end
end

local events = CreateFrame("Frame")
events:RegisterEvent("CHAT_MSG_ADDON")
events:SetScript("OnEvent", function(_, event, prefix, message)
    if prefix ~= Transmog.prefix or not message or string.sub(message, 1, 5) ~= "Store" then
        return
    end
    if string.sub(message, 1, 11) == "StoreBegin:" then
        local balance, hasPoints, open = string.match(message, "^StoreBegin:(%d+):(%d+):(%d+)")
        store.balance = tonumber(balance) or 0
        store.hasPoints = hasPoints == "1"
        store.open = open == "1"
        incoming = {}
    elseif string.sub(message, 1, 11) == "StoreEntry:" then
        local entry = parseEntry(message)
        if entry and incoming then
            table.insert(incoming, entry)
        end
    elseif string.sub(message, 1, 9) == "StoreEnd:" then
        store.entries = incoming or {}
        incoming = nil
        store.loaded = true
        -- S5: variants per main entry, and each variant's main entry
        local byId = {}
        for _, entry in ipairs(store.entries) do
            byId[entry.id] = entry
        end
        for _, entry in ipairs(store.entries) do
            local main = entry.parent ~= 0 and byId[entry.parent] or nil
            entry.main = main
            if main then
                main.variants = main.variants + 1
                if not entry.owned then
                    main.openVariants = true     -- Hide owned keeps a main entry with variants still to buy
                end
            elseif entry.parent ~= 0 then
                entry.parent = 0     -- main entry not sent (other faction): shown on its own
            end
        end
        if store.drill and not byId[store.drill] then
            store.drill = nil
        end
        cacheEntryItems()
        if store.selected then
            for _, entry in ipairs(store.entries) do
                if entry.id == store.selected.id then
                    store.selected = entry
                end
            end
        end
        if Transmog.tab == 'store' and TransmogFrame:IsShown() then
            Transmog:RenderStore()
        end
    elseif string.sub(message, 1, 12) == "StorePoints:" then
        local balance, hasPoints = string.match(message, "^StorePoints:(%d+):(%d+)")
        store.balance = tonumber(balance) or 0
        store.hasPoints = hasPoints == "1"
        if Transmog.tab == 'store' and TransmogFrame:IsShown() then
            Transmog:RenderStore()   -- prices turn red or white with the balance
        end
    elseif string.sub(message, 1, 12) == "StoreBought:" then
        PlaySound("LOOTWINDOWCOINSOUND")
        Transmog.setsDirty = true
        Transmog:RequestStore()   -- owned flags and points
    end
end)

----------------------------------------------------------------------------------------------
-- Filters
----------------------------------------------------------------------------------------------

local function playerClassBit()
    local _, token = UnitClass("player")
    return CLASS_BIT_BY_TOKEN[token or ""] or 0
end

local function matchesSearch(entry, text)
    if text == "" then
        return true
    end
    if string.find(string.lower(entry.name), text, 1, true) or string.find(string.lower(entry.category), text, 1, true) then
        return true
    end
    for _, itemId in ipairs(entry.items) do
        if string.find(tostring(itemId), text, 1, true) == 1 then
            return true
        end
        local itemName = GetItemInfo(itemId)
        if itemName and string.find(string.lower(itemName), text, 1, true) then
            return true
        end
    end
    return false
end

function Transmog:FilteredStore()
    local out = {}
    local f = store.filter
    local text = self.searchText or ""
    for _, entry in ipairs(store.entries) do
        local ok
        if store.drill then
            -- S5: a main entry's own list: the main entry first, then its variants (no filters but Hide owned)
            ok = entry.id == store.drill or entry.parent == store.drill
            if ok and entry.id ~= store.drill and store.hideOwned and entry.owned then ok = false end
            if ok then
                table.insert(out, entry)
            end
            ok = false
        else
            ok = entry.view == store.view and entry.tabSection == store.section
            -- variants stay under their main entry, except in search results
            if ok and entry.parent ~= 0 and text == "" then ok = false end
            if ok and store.view == 'rewards' and store.rewardLevel ~= 0 and entry.rewardLevel ~= store.rewardLevel then ok = false end
        end
        if ok and store.hideOwned and entry.owned and not entry.openVariants then ok = false end
        if ok and f.usable and not entry.usable then ok = false end
        if ok and f.class ~= 0 and entry.classMask ~= 0 and band(entry.classMask, f.class) == 0 then ok = false end
        if ok and f.armor ~= 0 and entry.armorType ~= f.armor then ok = false end
        if ok and f.faction ~= 0 and entry.faction ~= 0 and entry.faction ~= f.faction then ok = false end
        if ok and not matchesSearch(entry, text) then ok = false end
        if ok then
            table.insert(out, entry)
        end
    end
    return out
end

local function filtersActive()
    local f = store.filter
    return f.class ~= 0 or f.armor ~= 0 or f.faction ~= 0 or f.usable
end

local function setFilter(key, value)
    store.filter[key] = value
    store.page = 1
    CloseDropDownMenus()
    Transmog:RenderStore()
end

local function radio(text, key, value)
    return {
        text = text,
        checked = function() return store.filter[key] == value end,
        func = function() setFilter(key, value) end,
    }
end

local function buildFilterMenu()
    local classMenu = { radio("Any class", "class", 0), radio("My class", "class", playerClassBit()) }
    for _, info in ipairs(CLASS_BITS) do
        table.insert(classMenu, radio(info.name, "class", info.bit))
    end
    local armorMenu = { radio("Any armor type", "armor", 0) }
    for value = 1, 4 do
        table.insert(armorMenu, radio(ARMOR_NAMES[value], "armor", value))
    end
    local factionMenu = { radio("Both factions", "faction", 0), radio("Alliance", "faction", 1), radio("Horde", "faction", 2) }
    return {
        { text = "Filters", isTitle = true, notCheckable = true },
        { text = "Class", hasArrow = true, notCheckable = true, menuList = classMenu },
        { text = "Armor type", hasArrow = true, notCheckable = true, menuList = armorMenu },
        { text = "Faction", hasArrow = true, notCheckable = true, menuList = factionMenu },
        { text = "Usable by this character only", checked = function() return store.filter.usable end,
          func = function() setFilter("usable", not store.filter.usable) end, keepShownOnClick = false },
        { text = "Clear filters", notCheckable = true, func = function()
            store.filter = { class = 0, armor = 0, faction = 0, usable = false }
            store.page = 1
            CloseDropDownMenus()
            Transmog:RenderStore()
        end },
    }
end

filterButton:SetScript("OnClick", function(self)
    EasyMenu(buildFilterMenu(), filterMenu, self, 0, 0, "MENU")
end)

----------------------------------------------------------------------------------------------
-- Drawing
----------------------------------------------------------------------------------------------

local function entryIcon(entry)
    local icon = GetItemIcon and GetItemIcon(entry.iconItem)
    if not icon then
        icon = select(10, GetItemInfo(entry.iconItem))
    end
    return icon or "Interface\\Icons\\INV_Misc_QuestionMark"
end

local function variantNote(entry)
    if not store.drill and (entry.variants or 0) > 0 then
        return "  |cffaaaaaa+" .. entry.variants .. (entry.variants == 1 and " option|r" or " options|r")
    end
    return ""
end

local function priceLine(entry)
    if entry.owned then
        return (entry.section == 4 and entry.parent == 0 and "|cff20ff20Claimed|r" or "|cff20ff20Owned|r") .. variantNote(entry)
    end
    if entry.main and not entry.main.owned then
        return "|cff808080Needs the main set first|r"
    end
    if entry.section == 4 and entry.parent == 0 then
        if entry.rewardLevel > 0 then
            return "|cffffd100Paragon Level " .. entry.rewardLevel .. " reward|r" .. variantNote(entry)
        end
        return "|cffffd100Paragon reward|r" .. variantNote(entry)
    end
    if not store.hasPoints then
        return "|cff808080Requires Paragon|r"
    end
    local text = entry.price .. (entry.price == 1 and " point" or " points")
    if entry.price > store.balance then
        return "|cffff4040" .. text .. "|r" .. variantNote(entry)
    end
    return "|cffffffff" .. text .. "|r" .. variantNote(entry)
end

function Transmog:HideStore()
    for _, widget in ipairs(storeWidgets) do
        widget:Hide()
    end
    for _, row in ipairs(rows) do
        row:Hide()
    end
end

local function showCollectionWidgets(show)
    for quality = 0, 7 do
        local box = getglobal("TransmogFrameRarity" .. quality)
        if box then
            if show then box:Show() else box:Hide() end
        end
    end
    if show then
        TransmogFrameCollected:Show()
    else
        TransmogFrameCollected:Hide()
    end
end

function Transmog:UpdateStoreFooter()
    if store.hasPoints then
        pointsText:SetText("Transmog Points: |cffffffff" .. store.balance .. "|r")
    else
        pointsText:SetText("Transmog Points: |cff808080Requires Paragon|r")
    end

    local entry = store.selected
    local can, hint, label = false, "", "Buy"
    buyButton.mode = "buy"
    if entry and entry.owned then
        buyButton.mode = "apply"
        label = #entry.items > 1 and "Apply Set" or "Apply"
        if not entry.usable then
            hint = "This character can't use these appearances."
        else
            can = true
        end
    elseif not store.open then
        hint = "The store is closed."
    elseif not entry then
        hint = "Select an entry."
    elseif entry.main and not entry.main.owned then
        hint = "Needs " .. entry.main.name .. " in your collection first."
    elseif not store.hasPoints then
        hint = "Requires Paragon."
    elseif entry.price > store.balance then
        hint = "Not enough transmog points."
    else
        can = true
    end
    buyButton:SetText(label)
    buyButton.reason = hint
    if can then
        buyButton:Enable()
    else
        buyButton:Disable()
    end
    -- Rewards not claimed yet have no button: only their Paragon reward unlocks them. S5: their
    -- variants (colours and tiers) are bought like store entries.
    if store.view == 'rewards' and not (entry and (entry.owned or entry.parent ~= 0)) then
        buyButton:Hide()
    else
        buyButton:Show()
    end

    -- S5: Options (N) for a selected main entry with variants; Back in a variant list.
    if store.drill then
        variantButton:SetText("Back")
        variantButton:Show()
        local main
        for _, e in ipairs(store.entries) do
            if e.id == store.drill then main = e end
        end
        drillText:SetText(main and (main.name .. ": colours and tiers") or "")
        drillText:Show()
    elseif entry and entry.parent == 0 and (entry.variants or 0) > 0 then
        variantButton:SetText("Options (" .. entry.variants .. ")")
        variantButton:Show()
        drillText:Hide()
    else
        variantButton:Hide()
        drillText:Hide()
    end
end

function Transmog:OpenVariants(entry)
    store.drill = entry.id
    store.page = 1
    store.selected = entry
    self:RenderStore()
end

variantButton:SetScript("OnClick", function(self)
    if store.drill then
        local back = store.drill
        store.drill = nil
        store.page = 1
        for _, e in ipairs(store.entries) do
            if e.id == back then store.selected = e end
        end
        -- back to the page the main entry is on
        local list = Transmog:FilteredStore()
        for index, e in ipairs(list) do
            if e.id == back then store.page = math.ceil(index / PER_PAGE) end
        end
        Transmog:RenderStore()
    elseif store.selected then
        Transmog:OpenVariants(store.selected)
    end
end)

function Transmog:RenderStore()
    if self.tab ~= 'store' then
        return
    end
    self:hideItems(true)
    self:HideSetCells()
    TransmogFrameSplash:Hide()
    TransmogFrameInstructions:Hide()
    TransmogFrameNoTransmogs:Hide()
    showCollectionWidgets(false)
    hideTopTabs()

    for _, widget in ipairs(storeWidgets) do
        widget:Show()
    end
    ownedBox:SetChecked(store.hideOwned)
    filterButton:SetText(filtersActive() and "Filters *" or "Filters")
    local sections = SECTIONS[store.view]
    local lastTab
    for index, button in ipairs(sectionButtons) do
        local section = sections[index]
        if section then
            lastTab = button
            button.section = section.id
            button.label = section.label
            styleSectionTab(button, button.section == store.section)
            button:Show()
        else
            button:Hide()
        end
    end

    -- S5: Paragon level buttons on the Rewards page (levels that have a reward entry on this tab)
    local levels, seen = {}, {}
    if store.view == 'rewards' and not store.drill then
        for _, entry in ipairs(store.entries) do
            if entry.view == 'rewards' and entry.tabSection == store.section and entry.parent == 0
                and entry.rewardLevel > 0 and not seen[entry.rewardLevel] then
                seen[entry.rewardLevel] = true
                table.insert(levels, entry.rewardLevel)
            end
        end
        table.sort(levels)
        if store.rewardLevel ~= 0 and not seen[store.rewardLevel] then
            store.rewardLevel = 0
        end
    end
    for index, button in ipairs(rewardButtons) do
        local level = (index == 1) and 0 or levels[index - 1]
        if #levels > 1 and level and lastTab then
            button.level = level
            button:SetText(level == 0 and "All" or ("P" .. level))
            button:ClearAllPoints()
            if index == 1 then
                button:SetPoint("LEFT", lastTab, "RIGHT", 12, 0)
            else
                button:SetPoint("LEFT", rewardButtons[index - 1], "RIGHT", 2, 0)
            end
            if store.rewardLevel == level then
                button:LockHighlight()
            else
                button:UnlockHighlight()
            end
            button:Show()
        else
            button:Hide()
        end
    end

    local list = self:FilteredStore()
    store.pages = math.max(1, math.ceil(#list / PER_PAGE))
    store.page = math.max(1, math.min(store.page, store.pages))

    if not store.loaded then
        emptyText:SetText("Loading the store...")
    elseif not store.open then
        emptyText:SetText("The transmog store is closed.")
    elseif #list == 0 then
        emptyText:SetText("Nothing here matches the search or filters.")
    else
        emptyText:SetText("")
    end

    local first = (store.page - 1) * PER_PAGE
    for i = 1, PER_PAGE do
        local row = getRow(i)
        local entry = store.open and list[first + i] or nil
        if entry then
            local col = math.floor((i - 1) / ROWS_PER_COLUMN)
            -- S5: the main entry heads its own variant list in gold
            local line = (i - 1) % ROWS_PER_COLUMN
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", TransmogFrame, "TOPLEFT", 262 + col * (ROW_WIDTH + 10), -112 - line * ROW_HEIGHT)
            row.entry = entry
            row.icon:SetTexture(entryIcon(entry))
            if entry.usable then
                row.icon:SetVertexColor(1, 1, 1)
            else
                row.icon:SetVertexColor(0.9, 0.35, 0.35)
            end
            if store.drill and entry.id == store.drill then
                row.name:SetText("|cffffd100" .. entry.name .. "|r")
            else
                row.name:SetText(entry.name)
            end
            row.sub:SetText(priceLine(entry))
            if entry.owned then
                row.check:Show()
                row.lock:Hide()
            else
                row.check:Hide()
                row.lock:Show()
            end
            if store.selected and store.selected.id == entry.id then
                row.selectedTex:Show()
            else
                row.selectedTex:Hide()
            end
            row:Show()
        else
            row.entry = nil
            row:Hide()
        end
    end

    TransmogFramePageText:SetText("Page " .. store.page .. "/" .. store.pages)
    if store.page <= 1 then TransmogFrameLeftArrow:Disable() else TransmogFrameLeftArrow:Enable() end
    if store.page >= store.pages then TransmogFrameRightArrow:Disable() else TransmogFrameRightArrow:Enable() end
    if store.pages > 1 then
        self:showPagination()
    else
        self:hidePagination()
    end

    self:UpdateStoreFooter()
end

-- Preview: the character as it looks now (staged transmogs included), with the entry tried on.
function Transmog:SelectStoreEntry(entry)
    if not entry then
        return
    end
    store.selected = entry
    self:RefreshPreviewModel()
    for _, itemId in ipairs(entry.items) do
        TransmogFramePlayerModel:TryOn(itemId)
    end
    self:RenderStore()
end

function Transmog:ShowStoreTooltip(row)
    local entry = row.entry
    if not entry then
        return
    end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    if #entry.items == 1 then
        GameTooltip:SetHyperlink("item:" .. entry.items[1] .. ":0:0:0:0:0:0:0")
        GameTooltip:AddLine(" ")
    else
        GameTooltip:SetText(entry.name, 1, 0.82, 0)
        for _, itemId in ipairs(entry.items) do
            local itemName, _, quality = GetItemInfo(itemId)
            local r, g, b = GetItemQualityColor(quality or 1)
            GameTooltip:AddLine(itemName or ("Item " .. itemId), r, g, b)
        end
    end
    if entry.category ~= "" then
        GameTooltip:AddLine(entry.category, 0.7, 0.7, 0.7)
    end
    if entry.section ~= 1 then
        if entry.armorType ~= 0 then
            GameTooltip:AddLine(ARMOR_NAMES[entry.armorType] .. " armor", 1, 1, 1)
        else
            GameTooltip:AddLine("Any armor type", 1, 1, 1)
        end
    end
    if entry.faction ~= 0 then
        GameTooltip:AddLine(FACTION_NAMES[entry.faction] .. " only", 1, 1, 1)
    end
    if entry.classMask ~= 0 then
        local names = {}
        for _, info in ipairs(CLASS_BITS) do
            if band(entry.classMask, info.bit) ~= 0 then
                table.insert(names, info.name)
            end
        end
        GameTooltip:AddLine("Classes: " .. table.concat(names, ", "), 1, 1, 1, true)
    end
    if entry.main then
        GameTooltip:AddLine("Option of " .. entry.main.name .. ".", 1, 0.82, 0, true)
        if not entry.main.owned and not entry.owned then
            GameTooltip:AddLine("Needs " .. entry.main.name .. " in your collection first.", 1, 0.3, 0.3, true)
        end
    elseif (entry.variants or 0) > 0 then
        GameTooltip:AddLine(entry.variants .. " more colours or tiers: Options, or double-click.", 1, 0.82, 0, true)
    end
    if entry.section == 4 and entry.parent == 0 then
        if entry.rewardLevel > 0 then
            GameTooltip:AddLine("Unlocked by the Paragon Level " .. entry.rewardLevel .. " reward.", 0.2, 1, 0.2, true)
        else
            GameTooltip:AddLine("Unlocked by a Paragon reward.", 0.2, 1, 0.2, true)
        end
    end
    if entry.owned then
        GameTooltip:AddLine((entry.section == 4 and entry.parent == 0) and "Claimed: in your collection." or "In your collection.", 0.2, 1, 0.2)
    elseif entry.section ~= 4 or entry.parent ~= 0 then
        GameTooltip:AddLine("Price: " .. entry.price .. " transmog point" .. (entry.price == 1 and "" or "s"), 1, 1, 1)
    end
    if not entry.usable then
        GameTooltip:AddLine("This character can't use these appearances.", 1, 0.3, 0.3, true)
    end
    GameTooltip:AddLine("Click to preview.", 0.6, 0.6, 0.6)
    GameTooltip:Show()
end

StaticPopupDialogs["TRANSMOG_STORE_BUY"] = {
    text = "Buy %s for %d transmog point(s)?",
    button1 = YES,
    button2 = NO,
    OnAccept = function(self, data)
        Transmog:aSend("StoreBuy:" .. data)
    end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
}

-- Apply Set: the pieces go on the preview the way a click in the Sets tab puts them there (same
-- checks per piece); Apply on the transmog window keeps them.
function Transmog:ApplyStoreEntry(entry)
    local set = { name = entry.name, pieces = {} }
    for _, itemId in ipairs(entry.items) do
        table.insert(set.pieces, { id = itemId, collected = true, usable = true, worn = false })
    end
    self:StageSet(set)
end

buyButton:SetScript("OnClick", function(self)
    local entry = store.selected
    if not entry then
        return
    end
    if self.mode == "apply" then
        Transmog:ApplyStoreEntry(entry)
        return
    end
    local dialog = StaticPopup_Show("TRANSMOG_STORE_BUY", entry.name, entry.price)
    if dialog then
        dialog.data = entry.id
    end
end)

----------------------------------------------------------------------------------------------
-- Page switching, paging and slot clicks
----------------------------------------------------------------------------------------------

local previousSwitchTab = Transmog_switchTab
function Transmog_switchTab(to)
    if to == 'store' or to == 'rewards' then
        if store.view ~= to then
            store.view = to
            store.section = store.sectionByView[to] or 1
            store.page = 1
            store.selected = nil
            store.drill = nil
        end
        Transmog.tab = 'store'
        Transmog:hideItems(true)
        Transmog:hideItemBorders()
        Transmog:HideSetCells()
        if Transmog.currentTransmogSlotName then
            getglobal(Transmog.currentTransmogSlotName .. 'BorderSelected'):Hide()
        end
        updatePageTabs(to)
        Transmog:RequestStore()
        Transmog:RenderStore()
        return
    end
    Transmog:HideStore()
    showCollectionWidgets(true)
    previousSwitchTab(to)
    hideTopTabs()
    updatePageTabs(to)
end

local previousChangePage = Transmog_ChangePage
function Transmog_ChangePage(dir)
    if Transmog.tab == 'store' then
        local nextPage = math.max(1, math.min(store.page + dir, store.pages))
        if nextPage ~= store.page then
            PlaySound("igAbiliityPageTurn")
        end
        store.page = nextPage
        Transmog:RenderStore()
        return
    end
    previousChangePage(dir)
end

-- Clicking an equipment slot on the store page goes back to the Collection page.
local previousSelectSlot = selectTransmogSlot
function selectTransmogSlot(InventorySlotId, slotName)
    if Transmog.tab == 'store' and InventorySlotId ~= -1 then
        Transmog:HideStore()
        showCollectionWidgets(true)
        Transmog.tab = 'items'
        updatePageTabs('items')
    end
    return previousSelectSlot(InventorySlotId, slotName)
end

-- Search box: the store reacts to it too.
local previousFiltersChanged = Transmog.FiltersChanged
function Transmog:FiltersChanged()
    if self.tab == 'store' then
        store.page = 1
        if (self.searchText or "") ~= "" then
            store.drill = nil
        end
        if TransmogFrame:IsShown() then
            self:RenderStore()
        end
        return
    end
    previousFiltersChanged(self)
end

TransmogFrame:HookScript("OnShow", function()
    hideTopTabs()
end)
TransmogFrame:HookScript("OnHide", function()
    Transmog:HideStore()
end)
