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
-- S6 (Tom, 2026-12-23): store tabs in the order Armor, Ensembles, Weapons; Ensembles and Weapons open
-- on a page of categories (classes, then armor types; weapon types), then list that category's
-- entries; Back button; page tabs redrawn with art cut from the window's own border.
-- S8 (Tom, 2026-12-23): Options shows an entry's colors and tiers like the Sets page: a preview of the
-- full armor per option, with its color and price under it.
-- Server side: GetStore / StoreBuy / GetStorePoints (src/TransmogStore.cpp).
-- Loaded after ui/aah_collection_ui.lua.

local Transmog = _G.Transmog

-- Section tabs per page (S2.1). Store sections are the server's 1-3; Rewards entries (server
-- section 4) are split into 1 Weapons / 2 Armor by their pieces.
local SECTIONS = {
    store = { { id = 2, label = "Armor" }, { id = 3, label = "Ensembles" }, { id = 1, label = "Weapons" } },
    rewards = { { id = 1, label = "Weapons" }, { id = 2, label = "Armor" } },
}
local MAX_SECTIONS = 3
local ROWS_PER_COLUMN = 8
local PER_PAGE = ROWS_PER_COLUMN * 2
local LOOKS_PER_PAGE = 10                 -- S8: previews on an Options page (two lines of five)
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

-- S6: category pages of the store's Ensembles (3) and Weapons (1) tabs, listed left to right: the ten
-- classes in the first five lines, then the sets any class can use. A set with a class restriction
-- shows under its class only, one without under its armor type only.
local CLASS_ART = "Interface\\Glues\\CharacterCreate\\UI-CharacterCreate-Classes"
local ICONS = "Interface\\Icons\\"
local CATEGORIES = {
    [3] = {
        { key = "warrior", label = "Warrior", class = 1, art = { 0, 0.25, 0, 0.25 } },
        { key = "paladin", label = "Paladin", class = 2, art = { 0, 0.25, 0.5, 0.75 } },
        { key = "deathknight", label = "Death Knight", class = 32, art = { 0.25, 0.496, 0.5, 0.75 } },
        { key = "hunter", label = "Hunter", class = 4, art = { 0, 0.25, 0.25, 0.5 } },
        { key = "shaman", label = "Shaman", class = 64, art = { 0.25, 0.496, 0.25, 0.5 } },
        { key = "druid", label = "Druid", class = 1024, art = { 0.742, 0.988, 0, 0.25 } },
        { key = "rogue", label = "Rogue", class = 8, art = { 0.496, 0.742, 0, 0.25 } },
        { key = "mage", label = "Mage", class = 128, art = { 0.25, 0.496, 0, 0.25 } },
        { key = "priest", label = "Priest", class = 16, art = { 0.496, 0.742, 0.25, 0.5 } },
        { key = "warlock", label = "Warlock", class = 256, art = { 0.742, 0.988, 0.25, 0.5 } },
        { key = "plate", label = "Plate", armor = 4, icon = ICONS .. "INV_Chest_Plate16" },
        { key = "mail", label = "Mail", armor = 3, icon = ICONS .. "INV_Chest_Chain_05" },
        { key = "leather", label = "Leather", armor = 2, icon = ICONS .. "INV_Chest_Leather_08" },
        { key = "cloth", label = "Cloth", armor = 1, icon = ICONS .. "INV_Chest_Cloth_17" },
        { key = "misc", label = "Miscellaneous", armor = 0, icon = ICONS .. "INV_Misc_Bag_10" },
        { key = "all", label = "All Ensembles", all = true, icon = ICONS .. "INV_Misc_Book_09" },
    },
    [1] = {
        { key = "axe1", label = "One-Handed Axes", weapon = 0, icon = ICONS .. "INV_Axe_01" },
        { key = "axe2", label = "Two-Handed Axes", weapon = 1, icon = ICONS .. "INV_Axe_09" },
        { key = "mace1", label = "One-Handed Maces", weapon = 4, icon = ICONS .. "INV_Mace_01" },
        { key = "mace2", label = "Two-Handed Maces", weapon = 5, icon = ICONS .. "INV_Hammer_09" },
        { key = "sword1", label = "One-Handed Swords", weapon = 7, icon = ICONS .. "INV_Sword_04" },
        { key = "sword2", label = "Two-Handed Swords", weapon = 8, icon = ICONS .. "INV_Sword_27" },
        { key = "dagger", label = "Daggers", weapon = 15, icon = ICONS .. "INV_Weapon_ShortBlade_05" },
        { key = "fist", label = "Fist Weapons", weapon = 13, icon = ICONS .. "INV_Gauntlets_04" },
        { key = "polearm", label = "Polearms", weapon = 6, icon = ICONS .. "INV_Spear_06" },
        { key = "staff", label = "Staves", weapon = 10, icon = ICONS .. "INV_Staff_13" },
        { key = "bow", label = "Bows", weapon = 2, icon = ICONS .. "INV_Weapon_Bow_05" },
        { key = "crossbow", label = "Crossbows", weapon = 18, icon = ICONS .. "INV_Weapon_Crossbow_02" },
        { key = "gun", label = "Guns", weapon = 3, icon = ICONS .. "INV_Weapon_Rifle_01" },
        { key = "thrown", label = "Thrown", weapon = 16, icon = ICONS .. "INV_ThrowingKnife_02" },
        { key = "wand", label = "Wands", weapon = 19, icon = ICONS .. "INV_Wand_07" },
        { key = "offhand", label = "Shields & Off-hands", offhand = true, icon = ICONS .. "INV_Shield_06" },
    },
}
local WEAPON_NAMES = {}
for _, info in ipairs(CATEGORIES[1]) do
    if info.weapon then WEAPON_NAMES[info.weapon] = info.label end
end

local ARMOR_NAMES = { [1] = "Cloth", [2] = "Leather", [3] = "Mail", [4] = "Plate" }
local FACTION_NAMES = { [1] = "Alliance", [2] = "Horde" }

Transmog.store = {
    entries = {},
    loaded = false,
    balance = 0,
    hasPoints = false,
    open = false,
    view = 'store',                       -- S2.1: 'store' or 'rewards'
    section = 2,
    sectionByView = { store = 2, rewards = 2 },
    page = 1,
    pages = 1,
    selected = nil,
    filter = { class = 0, armor = 0, faction = 0, usable = false },
    hideOwned = false,
    cat = nil,                            -- S6: the category opened on the Ensembles or Weapons tab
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
-- S6: like the spellbook's page tabs, but with art cut from this window's own border
-- (assets/page_tab_active and page_tab_inactive, 64 x 64, drawn one to one): the same silver edge,
-- cut corners and stone. The selected tab opens into the window: its art covers the window's silver
-- line there, so the two outlines run into each other. The icon's selected and hover glows are the
-- spellbook's. TAB_X, TAB_Y: the art's top left corner from the window's top right corner; the art
-- lines up with the border at these numbers. /transmogtabs <x> <y> moves them live (not saved).
local TAB_X, TAB_Y, TAB_STEP = -28, -66, 52
local ASSETS = "Interface\\AddOns\\Transmog\\assets\\"

local function placePageTabs(x, y)
    for index, tab in ipairs(pageTabs) do
        tab:ClearAllPoints()
        tab:SetPoint("TOPLEFT", TransmogFrame, "TOPRIGHT", x + 10, y - 7 - (index - 1) * TAB_STEP)
    end
end

for index, info in ipairs(PAGE_TABS) do
    local tab = CreateFrame("CheckButton", "TransmogFramePageTab" .. index, TransmogFrame)
    tab:SetWidth(45)
    tab:SetHeight(49)

    local art = tab:CreateTexture(nil, "BACKGROUND")
    art:SetWidth(64)
    art:SetHeight(64)
    art:SetPoint("TOPLEFT", tab, "TOPLEFT", -10, 7)
    art:SetTexture(ASSETS .. "page_tab_inactive")
    tab.art = art

    local icon = tab:CreateTexture(nil, "ARTWORK")
    icon:SetTexture(info.icon)
    icon:SetTexCoord(0.06, 0.94, 0.06, 0.94)
    icon:SetWidth(32)
    icon:SetHeight(32)
    icon:SetPoint("TOPLEFT", art, "TOPLEFT", 15, -15)
    tab.icon = icon

    local hover = tab:CreateTexture(nil, "HIGHLIGHT")
    hover:SetTexture("Interface\\Buttons\\ButtonHilight-Square")
    hover:SetBlendMode("ADD")
    hover:SetAllPoints(icon)

    local selected = tab:CreateTexture(nil, "OVERLAY")
    selected:SetTexture("Interface\\Buttons\\CheckButtonHilight")
    selected:SetBlendMode("ADD")
    selected:SetAllPoints(icon)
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
placePageTabs(TAB_X, TAB_Y)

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
        tab.art:SetTexture(ASSETS .. (on and "page_tab_active" or "page_tab_inactive"))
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
        store.cat = nil          -- S6: the tab always opens on its categories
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

-- S5: Options (N) opens a main entry's colors and tiers. S6: Back leaves that list or a category.
-- S7 (Tom): Back left of the action button, Options right of it.
local variantButton = track(CreateFrame("Button", "TransmogStoreVariantButton", TransmogFrame, "UIPanelButtonTemplate"))
variantButton:SetWidth(110)
variantButton:SetHeight(24)
variantButton:SetPoint("LEFT", buyButton, "RIGHT", 8, 0)
variantButton:SetText("Options")

local backButton = track(CreateFrame("Button", "TransmogStoreBackButton", TransmogFrame, "UIPanelButtonTemplate"))
backButton:SetWidth(80)
backButton:SetHeight(24)
backButton:SetPoint("RIGHT", buyButton, "LEFT", -8, 0)
backButton:SetText("Back")

-- S6: what is listed (a category, or an entry's colors and tiers), between the search box and the rows
local drillText = track(TransmogFrame:CreateFontString("TransmogStoreDrillText", "ARTWORK", "GameFontNormalSmall"))
drillText:SetPoint("CENTER", TransmogFrame, "TOPLEFT", 488, -105)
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
        if self.cat then
            Transmog:OpenCategory(self.cat)
            return
        end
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
-- S8: previews of an entry's colors and tiers (the Options page), in the Sets page's cells
----------------------------------------------------------------------------------------------

local looks = {}

-- Try an entry's pieces on. A set can hold two helms or two pairs of shoulders (Radiant Lightbringer):
-- the first one shows.
local function tryOnItems(model, items)
    local seen = {}
    for _, itemId in ipairs(items) do
        local slot = select(9, GetItemInfo(itemId))
        local single = slot == "INVTYPE_HEAD" or slot == "INVTYPE_SHOULDER"
        if not (single and seen[slot]) then
            model:TryOn(itemId)
        end
        if single then
            seen[slot] = true
        end
    end
end

-- "7th Legion Plate Tier 2 Helm & Shoulders (Dark Gold)" -> "Dark Gold", "2"
local function colorAndTier(entry)
    return string.match(entry.name, "%(([^()]*)%)$"), string.match(entry.name, "Tier (%d)")
end

-- The set an option of only a few pieces (helm and shoulders of another tier) is shown with: the full
-- set of the same color, else the main entry.
local function bodyFor(entry)
    if #entry.items >= 5 then
        return nil
    end
    local color = colorAndTier(entry)
    local best
    for _, other in ipairs(store.entries) do
        if other.id ~= entry.id and (other.id == store.drill or other.parent == store.drill)
            and #other.items > #(best or entry).items and color and colorAndTier(other) == color then
            best = other
        end
    end
    return best or (entry.main and #entry.main.items >= 5 and entry.main) or nil
end

local function dressLook(cell)
    if not cell.entry then
        return
    end
    cell.model:Undress()
    local body = bodyFor(cell.entry)
    if body then
        tryOnItems(cell.model, body.items)
    end
    tryOnItems(cell.model, cell.entry.items)
end

-- The client puts the character's own gear back on a model that has just loaded, or when the
-- character changes: dress the previews again a moment later (as the Sets page does).
local lookTimer = CreateFrame("Frame")
lookTimer:Hide()
lookTimer:SetScript("OnUpdate", function(self, elapsed)
    self.wait = (self.wait or 0) - (elapsed or 0)
    if self.wait > 0 then
        return
    end
    self:Hide()
    if Transmog.tab ~= 'store' or not store.drill or not TransmogFrame:IsShown() then
        return
    end
    for _, cell in ipairs(looks) do
        if cell:IsShown() then
            dressLook(cell)
        end
    end
end)

local function queueLooks(delay)
    lookTimer.wait = delay
    lookTimer:Show()
end

local function hideLooks()
    for _, cell in ipairs(looks) do
        cell.shownId = nil
        cell:Hide()
    end
end

local function getLook(index)
    if looks[index] then
        return looks[index]
    end
    local name = "TransmogStoreLook" .. index
    local cell = CreateFrame("Frame", name, TransmogFrame, "TransmogFrameLookTemplate")
    cell.button = getglobal(name .. "Button")
    cell.model = getglobal(name .. "ItemModel")
    cell.check = getglobal(name .. "ButtonCheck")
    getglobal(name .. "ButtonRevert"):Hide()
    cell.label = cell:CreateFontString(name .. "Label", "OVERLAY", "GameFontHighlightSmall")
    cell.label:SetPoint("TOP", cell, "TOP", -2, -116)
    cell.label:SetWidth(90)
    cell.price = cell:CreateFontString(name .. "Price", "OVERLAY", "GameFontNormalSmall")
    cell.price:SetPoint("TOP", cell.label, "BOTTOM", 0, -1)
    cell.price:SetWidth(90)
    cell.button:SetScript("OnClick", function(self)
        PlaySound("igMainMenuOptionCheckBoxOn")
        Transmog:SelectStoreEntry(self.entry)
    end)
    cell.button:SetScript("OnEnter", function(self)
        Transmog:ShowStoreTooltip(self)
    end)
    cell.button:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    looks[index] = cell
    return cell
end

local function lookLabel(entry)
    local color, tier = colorAndTier(entry)
    if entry.parent == 0 and not color then
        return "|cffffd100Main set|r"
    end
    local text = (tier and ("Tier " .. tier .. " ") or "") .. (color or entry.name)
    return entry.parent == 0 and ("|cffffd100" .. text .. "|r") or text
end

local function lookPrice(entry)
    if entry.owned then
        return (entry.section == 4 and entry.parent == 0) and "|cff20ff20Claimed|r" or "|cff20ff20Owned|r"
    end
    if entry.section == 4 and entry.parent == 0 then
        return entry.rewardLevel > 0 and ("|cffffd100Level " .. entry.rewardLevel .. "|r") or "|cffffd100Reward|r"
    end
    local text = entry.price .. (entry.price == 1 and " point" or " points")
    if not store.hasPoints or (entry.main and not entry.main.owned) then
        return "|cff808080" .. text .. "|r"
    end
    return (entry.price > store.balance and "|cffff4040" or "|cffffffff") .. text .. "|r"
end

local function drawLook(index, entry)
    local cell = getLook(index)
    if not entry then
        cell.shownId = nil
        cell.entry, cell.button.entry = nil, nil
        cell:Hide()
        return
    end
    cell.entry, cell.button.entry = entry, entry
    cell:ClearAllPoints()
    cell:SetPoint("TOPLEFT", TransmogFrame, "TOPLEFT", 263 + ((index - 1) % 5) * 90, -125 - math.floor((index - 1) / 5) * 143)
    local selected = store.selected and store.selected.id == entry.id
    cell.button:SetNormalTexture("Interface\\AddOns\\Transmog\\assets\\" .. (selected and "item_bg_selected" or "item_bg_normal"))
    if entry.owned then cell.check:Show() else cell.check:Hide() end
    cell.label:SetText(lookLabel(entry))
    cell.price:SetText(lookPrice(entry))
    cell:Show()
    -- only a cell that shows something new is dressed, so a click doesn't redraw every preview
    if cell.shownId ~= entry.id then
        cell.shownId = entry.id
        cell.model:SetUnit("player")
        cell.model:SetRotation(0.61)
        dressLook(cell)
        queueLooks(0.15)
    end
end

----------------------------------------------------------------------------------------------
-- Data
----------------------------------------------------------------------------------------------

-- StoreEntry:<id>:<section>:<price>:<icon>:<rewardLevel>:<flags>:<classMask>:<armorType>:<faction>:<parent>:<items>:<category>:<name>
-- (S6: <armorType> of an entry with weapons, or of a shield or off-hand, is 100 + the weapon subclass,
-- 150 for shields and held off-hands)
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
    if entry.armorType >= 100 then
        entry.weaponType, entry.armorType = entry.armorType - 100, 0
    end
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
events:RegisterEvent("UNIT_MODEL_CHANGED")
events:SetScript("OnEvent", function(_, event, prefix, message)
    if event == "UNIT_MODEL_CHANGED" then
        if prefix == "player" and Transmog.tab == 'store' and store.drill and TransmogFrame:IsShown() then
            queueLooks(0.2)
        end
        return
    end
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

-- S6: does an entry belong to a category? Weapon types without a category of their own go with the off-hands.
local function inCategory(entry, cat)
    if cat.all then
        return true
    end
    if cat.weapon then
        return entry.weaponType == cat.weapon
    elseif cat.offhand then
        return not WEAPON_NAMES[entry.weaponType or -1]
    end
    if entry.classMask ~= 0 then
        return cat.class ~= nil and band(entry.classMask, cat.class) ~= 0
    end
    return cat.armor == entry.armorType
end

local function categoryByKey(key)
    for _, cat in ipairs(CATEGORIES[store.section] or {}) do
        if cat.key == key then
            return cat
        end
    end
end

-- The categories to show now, or nil when entries are listed: a search looks through the whole tab.
local function shownCategories()
    if store.view == 'store' and not store.drill and not store.cat and (Transmog.searchText or "") == "" then
        return CATEGORIES[store.section]
    end
end

function Transmog:FilteredStore(only)
    local out = {}
    local f = store.filter
    local text = self.searchText or ""
    local cat = only
    if not cat and store.view == 'store' and store.cat and text == "" then
        cat = categoryByKey(store.cat)
    end
    for _, entry in ipairs(store.entries) do
        local ok
        if store.drill then
            -- S5: a main entry's own list: the main entry first, then its variants (no filters but Hide owned)
            ok = entry.id == store.drill or entry.parent == store.drill
            if ok and entry.id ~= store.drill and store.hideOwned and entry.owned then ok = false end
            if ok and entry.id == store.drill then
                table.insert(out, 1, entry)     -- S8.1: always first, whatever the store's sort numbers say
            elseif ok then
                table.insert(out, entry)
            end
            ok = false
        else
            ok = entry.view == store.view and entry.tabSection == store.section
            -- variants stay under their main entry, except in search results
            if ok and entry.parent ~= 0 and text == "" then ok = false end
            if ok and cat and not inCategory(entry, cat) then ok = false end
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
    hideLooks()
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
    -- variants (colors and tiers) are bought like store entries.
    if store.view == 'rewards' and not (entry and (entry.owned or entry.parent ~= 0)) then
        buyButton:Hide()
    else
        buyButton:Show()
    end

    -- S5: Options (N) for a selected main entry with variants. S6: Back in its list and in a category.
    if not store.drill and entry and entry.parent == 0 and (entry.variants or 0) > 0 then
        variantButton:SetText("Options (" .. entry.variants .. ")")
        variantButton:Show()
    else
        variantButton:Hide()
    end
    local title = ""
    if store.drill then
        for _, e in ipairs(store.entries) do
            if e.id == store.drill then title = e.name .. ": colors and tiers" end
        end
    elseif store.view == 'store' and store.cat and (self.searchText or "") == "" then
        local cat = categoryByKey(store.cat)
        title = cat and cat.label or ""
    end
    drillText:SetText(title)
    if title ~= "" then backButton:Show() else backButton:Hide() end
    if shownCategories() then
        buyButton:Hide()
        variantButton:Hide()
    end
end

function Transmog:OpenCategory(cat)
    PlaySound("igMainMenuOptionCheckBoxOn")
    store.cat = cat.key
    store.page = 1
    store.selected = nil
    self:RenderStore()
end

function Transmog:OpenVariants(entry)
    store.drill = entry.id
    store.page = 1
    store.selected = entry
    self:RenderStore()
end

variantButton:SetScript("OnClick", function()
    if store.selected then
        Transmog:OpenVariants(store.selected)
    end
end)

backButton:SetScript("OnClick", function()
    if store.drill then
        local back = store.drill
        store.drill = nil
        store.page = 1
        for _, e in ipairs(store.entries) do
            if e.id == back then store.selected = e end
        end
        -- back to the page the main entry is on
        for index, e in ipairs(Transmog:FilteredStore()) do
            if e.id == back then store.page = math.ceil(index / PER_PAGE) end
        end
    else
        store.cat = nil
        store.page = 1
        store.selected = nil
    end
    Transmog:RenderStore()
end)

-- S6: one line of a category page, left to right.
local function drawCategory(row, index, cat)
    local count = #Transmog:FilteredStore(cat)
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", TransmogFrame, "TOPLEFT", 262 + ((index - 1) % 2) * (ROW_WIDTH + 10),
        -112 - math.floor((index - 1) / 2) * ROW_HEIGHT)
    row.entry, row.cat = nil, cat
    if cat.art then
        row.icon:SetTexture(CLASS_ART)
        row.icon:SetTexCoord(unpack(cat.art))
    else
        row.icon:SetTexture(cat.icon)
        row.icon:SetTexCoord(0, 1, 0, 1)
    end
    local noun = store.section == 1 and "weapon" or "set"
    if count > 0 then
        row.icon:SetVertexColor(1, 1, 1)
        row.name:SetText("|cffffd100" .. cat.label .. "|r")
        row.sub:SetText("|cffffffff" .. count .. " " .. noun .. (count == 1 and "" or "s") .. "|r")
    else
        row.icon:SetVertexColor(0.45, 0.45, 0.45)
        row.name:SetText("|cff909090" .. cat.label .. "|r")
        row.sub:SetText("|cff707070No " .. noun .. "s|r")
    end
    row.check:Hide()
    row.lock:Hide()
    row.selectedTex:Hide()
    row:Show()
end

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

    local cats = store.loaded and store.open and shownCategories() or nil
    local list = cats and {} or self:FilteredStore()
    local perPage = store.drill and LOOKS_PER_PAGE or PER_PAGE
    store.pages = math.max(1, math.ceil(#list / perPage))
    store.page = math.max(1, math.min(store.page, store.pages))

    if not store.loaded then
        emptyText:SetText("Loading the store...")
    elseif not store.open then
        emptyText:SetText("The transmog store is closed.")
    elseif cats then
        emptyText:SetText("")
    elseif #list == 0 and store.view == 'store' and store.cat and not filtersActive() and not store.hideOwned
        and (self.searchText or "") == "" then
        emptyText:SetText("Nothing in this category yet.")
    elseif #list == 0 then
        emptyText:SetText("Nothing here matches the search or filters.")
    else
        emptyText:SetText("")
    end

    local first = (store.page - 1) * perPage
    if store.drill and store.open then
        for i = 1, LOOKS_PER_PAGE do
            drawLook(i, list[first + i])
        end
    else
        hideLooks()
    end
    for i = 1, PER_PAGE do
        local row = getRow(i)
        local entry = store.open and not store.drill and list[first + i] or nil
        if cats then
            if cats[i] then
                drawCategory(row, i, cats[i])
            else
                row.entry, row.cat = nil, nil
                row:Hide()
            end
        elseif entry then
            row.cat = nil
            row.icon:SetTexCoord(0, 1, 0, 1)
            local col = math.floor((i - 1) / ROWS_PER_COLUMN)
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
            row.name:SetText(entry.name)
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
            row.entry, row.cat = nil, nil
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
    tryOnItems(TransmogFramePlayerModel, entry.items)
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
    if entry.weaponType then
        GameTooltip:AddLine(WEAPON_NAMES[entry.weaponType] or "Shield or off-hand", 1, 1, 1)
    elseif entry.section ~= 1 then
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
        GameTooltip:AddLine(entry.variants .. " more colors or tiers: Options, or double-click.", 1, 0.82, 0, true)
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
            store.cat = nil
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
