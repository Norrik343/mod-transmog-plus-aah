-- AaH fork (Norrik343/mod-transmog-plus-aah, 2026-12-06): collection interface additions.
--   * "Collected" bar moved above the character preview
--   * rarity check boxes to the right of the tabs (items and sets)
--   * search box (items: name or item ID; sets: set name, piece name or piece ID)
--   * Sets tab: item sets (ItemSet.dbc) with at least one collected piece, as decided by the
--     server (GetSets, needs the fork's server side). Hover lists collected and missing pieces;
--     click puts the collected pieces this character can use on the preview (Apply still needed).
-- Loaded after transmog.xml, so every frame it touches already exists.

local Transmog = _G.Transmog

local TAB_ACTIVE = "Interface\\AddOns\\Transmog\\assets\\tab_active"
local TAB_INACTIVE = "Interface\\AddOns\\Transmog\\assets\\tab_inactive"

-- Item qualities that get a check box (6 = Artifact has no wearable items in 3.3.5).
local QUALITY_ORDER = { 0, 1, 2, 3, 4, 5, 7 }
local QUALITY_LABELS = {
    [0] = "Poor", [1] = "Common", [2] = "Uncommon", [3] = "Rare",
    [4] = "Epic", [5] = "Legendary", [6] = "Artifact", [7] = "Heirloom",
}

-- Client inventory slot (1-based, as Transmog.inventorySlots) for each equip location.
local SLOT_BY_INVTYPE = {
    INVTYPE_HEAD = 1, INVTYPE_SHOULDER = 3, INVTYPE_CHEST = 5, INVTYPE_ROBE = 5,
    INVTYPE_WAIST = 6, INVTYPE_LEGS = 7, INVTYPE_FEET = 8, INVTYPE_WRIST = 9,
    INVTYPE_HAND = 10, INVTYPE_CLOAK = 15,
    INVTYPE_WEAPON = 16, INVTYPE_WEAPONMAINHAND = 16, INVTYPE_2HWEAPON = 16,
    INVTYPE_WEAPONOFFHAND = 17, INVTYPE_HOLDABLE = 17, INVTYPE_SHIELD = 17,
    INVTYPE_RANGED = 18, INVTYPE_RANGEDRIGHT = 18, INVTYPE_THROWN = 18,
}

local SETS_PER_PAGE = 15

Transmog.searchText = ""
Transmog.sets = {}
Transmog.setsLoaded = false
Transmog.setsDirty = true
Transmog.setPage = 1
Transmog.setPages = 1
Transmog.SetButtons = {}

-- Saved settings (account-wide). Saved variables are only filled in after this file has run,
-- so this is read lazily and the check boxes are synced at PLAYER_LOGIN.
local function db()
    if type(TransmogAaHDB) ~= "table" then
        TransmogAaHDB = {}
    end
    if type(TransmogAaHDB.hiddenQualities) ~= "table" then
        TransmogAaHDB.hiddenQualities = {}
    end
    return TransmogAaHDB
end

----------------------------------------------------------------------------------------------
-- Filters
----------------------------------------------------------------------------------------------

function Transmog:QualityShown(quality)
    return not db().hiddenQualities[quality or 0]
end

-- Search text is already lower-case. An item ID matches from its first digit ("402" finds 40255).
local function matchesSearch(text, itemId, name)
    if text == "" then
        return true
    end
    if itemId and string.find(tostring(itemId), text, 1, true) == 1 then
        return true
    end
    if name and string.find(string.lower(name), text, 1, true) then
        return true
    end
    return false
end

-- Used by renderAvailableTransmogs (ui/appearance_list.lua).
function Transmog:FilteredItemList(items)
    local out = {}
    if not items then
        return out
    end
    local text = self.searchText or ""
    for _, item in ipairs(items) do
        local isHidden = item.id == self.HIDDEN_ITEM_ID
        if (isHidden or self:QualityShown(item.quality)) and
                matchesSearch(text, (not isHidden) and item.id or nil, item.name) then
            table.insert(out, item)
        end
    end
    return out
end

local noMatches = TransmogFrame:CreateFontString("TransmogFrameNoMatches", "ARTWORK", "GameFontNormal")
noMatches:SetPoint("CENTER", TransmogFrame, "TOPLEFT", 488, -260)
noMatches:SetText("Nothing matches the search or rarity filter.")
noMatches:Hide()

function Transmog:ShowNoMatches(show)
    if show then
        noMatches:Show()
    else
        noMatches:Hide()
    end
end

function Transmog:FiltersChanged()
    self.currentPage = 1
    self.setPage = 1
    if not TransmogFrame:IsShown() then
        return
    end
    if self.tab == 'sets' then
        self:RenderSets()
    elseif self.currentTransmogSlot and self.currentTransmogItemClass then
        self:renderAvailableTransmogs(self.currentTransmogSlot, self.currentTransmogItemClass)
    end
end

----------------------------------------------------------------------------------------------
-- Layout: collected bar, Sets tab button, rarity check boxes, search box
----------------------------------------------------------------------------------------------

-- "Collected" bar above the character preview (was to the right of the Items tab). T1.2: its
-- border ends where the preview ends (the border sticks out 5 px past the bar's right edge).
TransmogFrameCollected:ClearAllPoints()
TransmogFrameCollected:SetPoint("TOPRIGHT", TransmogFramePlayerModel, "TOPRIGHT", -5, 55)
TransmogFrameCollected:SetWidth(168)
TransmogFrameCollectedBorder:SetWidth(178)

local function styleTab(button, active, label)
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
        text:SetText((active and HIGHLIGHT_FONT_COLOR_CODE or NORMAL_FONT_COLOR_CODE) .. label)
    end
end

local setsButton = CreateFrame("Button", "TransmogFrameSetsButton", TransmogFrame, "UIPanelButtonTemplate")
setsButton:SetWidth(81)
setsButton:SetHeight(32)
setsButton:SetPoint("LEFT", TransmogFrameItemsButton, "RIGHT", 2, 0)
setsButton:SetScript("OnClick", function()
    Transmog_switchTab('sets')
end)
styleTab(setsButton, false, "Sets")

local function setTabLook(tab)
    styleTab(TransmogFrameItemsButton, tab ~= 'sets', "Items")
    styleTab(setsButton, tab == 'sets', "Sets")
end

local rarityBoxes = {}
for index, quality in ipairs(QUALITY_ORDER) do
    local box = CreateFrame("CheckButton", "TransmogFrameRarity" .. quality, TransmogFrame, "UICheckButtonTemplate")
    box:SetWidth(24)
    box:SetHeight(24)
    box:SetPoint("TOPLEFT", TransmogFrame, "TOPLEFT", 425 + (index - 1) * 40, -50)
    box.quality = quality

    local r, g, b = GetItemQualityColor(quality)
    local swatch = box:CreateTexture(nil, "OVERLAY")
    swatch:SetTexture(r, g, b)
    swatch:SetWidth(9)
    swatch:SetHeight(9)
    swatch:SetPoint("LEFT", box, "RIGHT", -2, 0)

    box:SetScript("OnClick", function(self)
        db().hiddenQualities[self.quality] = (not self:GetChecked()) or nil
        Transmog:FiltersChanged()
    end)
    box:SetScript("OnEnter", function(self)
        local qr, qg, qb = GetItemQualityColor(self.quality)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText(QUALITY_LABELS[self.quality], qr, qg, qb)
        GameTooltip:AddLine("Show or hide " .. string.lower(QUALITY_LABELS[self.quality]) .. " items and sets.", 1, 1, 1)
        GameTooltip:Show()
    end)
    box:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    box:SetChecked(true)
    rarityBoxes[quality] = box
end

local function syncRarityBoxes()
    for quality, box in pairs(rarityBoxes) do
        box:SetChecked(Transmog:QualityShown(quality))
    end
end

local searchBox = CreateFrame("EditBox", "TransmogFrameSearchBox", TransmogFrame, "InputBoxTemplate")
searchBox:SetWidth(130)
searchBox:SetHeight(20)
searchBox:SetAutoFocus(false)
searchBox:SetMaxLetters(40)
-- Top centre, over the middle column of previews (column 3 of 5: x 263 + 2 * 90 + 45 = 488),
-- halfway between the tab row (ends y -79) and the preview frames (start about y -96). T1.2.
searchBox:SetPoint("CENTER", TransmogFrame, "TOPLEFT", 488, -88)

local searchHint = searchBox:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
searchHint:SetPoint("LEFT", searchBox, "LEFT", 2, 0)
searchHint:SetText("Search")

local function updateSearchHint(self)
    if (self:GetText() or "") == "" and not self.hasFocus then
        searchHint:Show()
    else
        searchHint:Hide()
    end
end

searchBox:SetScript("OnTextChanged", function(self)
    local text = string.lower(strtrim(self:GetText() or ""))
    updateSearchHint(self)
    if text ~= Transmog.searchText then
        Transmog.searchText = text
        Transmog:FiltersChanged()
    end
end)
searchBox:SetScript("OnEditFocusGained", function(self)
    self.hasFocus = true
    updateSearchHint(self)
end)
searchBox:SetScript("OnEditFocusLost", function(self)
    self.hasFocus = nil
    updateSearchHint(self)
end)
searchBox:SetScript("OnEscapePressed", function(self)
    self:ClearFocus()
end)
searchBox:SetScript("OnEnterPressed", function(self)
    self:ClearFocus()
end)
searchBox:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText("Search")
    GameTooltip:AddLine("Items tab: item name or item ID.", 1, 1, 1)
    GameTooltip:AddLine("Sets tab: set name, piece name or piece ID.", 1, 1, 1)
    GameTooltip:Show()
end)
searchBox:SetScript("OnLeave", function()
    GameTooltip:Hide()
end)

-- Page number centred under the middle column, like the search box (T1.2), with the arrows on
-- either side of it (T1.1).
TransmogFramePageText:ClearAllPoints()
TransmogFramePageText:SetPoint("BOTTOM", TransmogFrame, "BOTTOMLEFT", 488, 10)
TransmogFrameLeftArrow:ClearAllPoints()
TransmogFrameLeftArrow:SetPoint("RIGHT", TransmogFramePageText, "LEFT", 0, 0)
TransmogFrameRightArrow:ClearAllPoints()
TransmogFrameRightArrow:SetPoint("LEFT", TransmogFramePageText, "RIGHT", 0, 0)

-- Start every visit with an empty search.
TransmogFrame:HookScript("OnHide", function()
    searchBox:SetText("")
    searchBox:ClearFocus()
end)

----------------------------------------------------------------------------------------------
-- Sets tab: data from the server
----------------------------------------------------------------------------------------------

local incoming

local function parseSetLine(message)
    local id, quality, pieces, name = string.match(message, "^Set:(%d+):(%d+):([%d%.,]*):(.*)$")
    if not id then
        return nil
    end
    local set = { id = tonumber(id), quality = tonumber(quality), name = name, pieces = {}, collected = 0, total = 0 }
    for itemId, flags in string.gmatch(pieces, "(%d+)%.(%d+)") do
        flags = tonumber(flags)
        local piece = {
            id = tonumber(itemId),
            collected = (flags % 2) == 1,
            usable = (math.floor(flags / 2) % 2) == 1,
            worn = (math.floor(flags / 4) % 2) == 1,
        }
        table.insert(set.pieces, piece)
        set.total = set.total + 1
        if piece.collected then
            set.collected = set.collected + 1
        end
    end
    set.complete = set.total > 0 and set.collected == set.total
    return set
end

-- Load item data for every set piece a few at a time (names for search and the tooltip,
-- models for the preview cells), then redraw the Sets tab once.
local cacheQueue = {}
local cacheFrame = CreateFrame("Frame")
cacheFrame:Hide()
cacheFrame.elapsed = 0
cacheFrame:SetScript("OnUpdate", function(self, elapsed)
    self.elapsed = self.elapsed + (elapsed or 0)
    if self.elapsed < 0.1 then
        return
    end
    self.elapsed = 0
    for _ = 1, 10 do
        local itemId = table.remove(cacheQueue)
        if not itemId then
            break
        end
        Transmog:cacheItem(itemId)
    end
    if #cacheQueue == 0 then
        self:Hide()
        if Transmog.tab == 'sets' and TransmogFrame:IsShown() then
            Transmog:RenderSets()
        end
    end
end)

function Transmog:QueueSetPieces()
    for _, set in ipairs(self.sets) do
        for _, piece in ipairs(set.pieces) do
            if not GetItemInfo(piece.id) then
                table.insert(cacheQueue, piece.id)
            end
        end
    end
    if #cacheQueue > 0 then
        cacheFrame:Show()
    end
end

local function sortSets(a, b)
    if a.quality ~= b.quality then
        return a.quality > b.quality
    end
    return a.name < b.name
end

function Transmog:RequestSets()
    self.setsDirty = false
    SendAddonMessage(self.prefix, "GetSets", "WHISPER", UnitName("player"))
end

-- S1: several new appearances at once (a store purchase, an Ensemble) refresh the lists once.
local refreshFrame = CreateFrame("Frame")
refreshFrame:Hide()
refreshFrame:SetScript("OnUpdate", function(self, elapsed)
    self.wait = (self.wait or 0) - (elapsed or 0)
    if self.wait > 0 then
        return
    end
    self:Hide()
    if not TransmogFrame:IsShown() then
        return
    end
    Transmog:aSend("GetAvailableTransmogs")
    if Transmog.tab == 'sets' then
        Transmog:RequestSets()
    end
end)

function Transmog:QueueCollectionRefresh()
    refreshFrame.wait = 0.5
    refreshFrame:Show()
end

local events = CreateFrame("Frame")
events:RegisterEvent("CHAT_MSG_ADDON")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
events:RegisterEvent("UNIT_MODEL_CHANGED")
events:SetScript("OnEvent", function(_, event, prefix, message)
    if event == "PLAYER_LOGIN" then
        db()
        syncRarityBoxes()
        return
    end
    if event == "PLAYER_ENTERING_WORLD" then
        Transmog.setsDirty = true
        return
    end
    if event == "PLAYER_EQUIPMENT_CHANGED" then
        -- What the character wears decides which pieces are usable (T1.1).
        Transmog.setsDirty = true
        if Transmog.tab == 'sets' and TransmogFrame:IsShown() then
            Transmog:RequestSets()
        end
        return
    end
    if event == "UNIT_MODEL_CHANGED" then
        -- The client redraws "player" models with the character's own gear (T1.1).
        if prefix == "player" and Transmog.tab == 'sets' and TransmogFrame:IsShown() then
            Transmog:QueueSetRedress(0.2)
        end
        return
    end
    if prefix ~= Transmog.prefix or not message then
        return
    end
    if string.sub(message, 1, 18) == "CollectionUpdated:" then
        -- A new appearance: the per-slot lists the Apply checks use are out of date (T1.1).
        Transmog.setsDirty = true
        if TransmogFrame:IsShown() then
            -- S1: a store purchase sends one of these per piece; ask once, half a second later.
            Transmog:QueueCollectionRefresh()
        end
        return
    end
    if message == "SetsBegin" then
        incoming = {}
    elseif string.sub(message, 1, 4) == "Set:" then
        local set = parseSetLine(message)
        if set and incoming then
            table.insert(incoming, set)
        end
    elseif string.sub(message, 1, 8) == "SetsEnd:" then
        Transmog.sets = incoming or {}
        incoming = nil
        table.sort(Transmog.sets, sortSets)
        Transmog.setsLoaded = true
        Transmog:QueueSetPieces()
        if Transmog.tab == 'sets' and TransmogFrame:IsShown() then
            Transmog:RenderSets()
        end
    end
end)

----------------------------------------------------------------------------------------------
-- Sets tab: drawing
----------------------------------------------------------------------------------------------

local function setMatchesSearch(set, text)
    if text == "" then
        return true
    end
    if string.find(string.lower(set.name or ""), text, 1, true) then
        return true
    end
    for _, piece in ipairs(set.pieces) do
        if matchesSearch(text, piece.id, (GetItemInfo(piece.id))) then
            return true
        end
    end
    return false
end

function Transmog:FilteredSets()
    local out = {}
    local text = self.searchText or ""
    for _, set in ipairs(self.sets) do
        if self:QualityShown(set.quality) and setMatchesSearch(set, text) then
            table.insert(out, set)
        end
    end
    return out
end

function Transmog:ShowSetTooltip(button)
    local set = button.set
    if not set then
        return
    end
    FashionTooltip:SetOwner(button, "ANCHOR_RIGHT")
    local r, g, b = GetItemQualityColor(set.quality)
    FashionTooltip:AddLine(set.name, r, g, b)
    FashionTooltip:AddLine(set.collected .. " of " .. set.total .. " pieces collected", 1, 1, 1)
    for _, piece in ipairs(set.pieces) do
        local name = GetItemInfo(piece.id) or ("Item " .. piece.id)
        if piece.collected and piece.usable then
            FashionTooltip:AddLine("  " .. name, 0.12, 1, 0)
        elseif piece.collected then
            FashionTooltip:AddLine("  " .. name .. " (can't use on this character)", 1, 0.5, 0.25)
        else
            FashionTooltip:AddLine("  " .. name, 0.5, 0.5, 0.5)
        end
    end
    FashionTooltip:AddLine(" ")
    FashionTooltip:AddLine("Click to put your collected pieces on the preview.", 1, 0.82, 0)
    FashionTooltip:Show()
end

function Transmog:GetSetCell(index)
    local cell = self.SetButtons[index]
    if cell then
        return cell
    end
    local name = 'TransmogSetLook' .. index
    cell = CreateFrame('Frame', name, TransmogFrame, 'TransmogFrameLookTemplate')
    local button = getglobal(name .. 'Button')
    button:SetScript("OnClick", function(self)
        Transmog:StageSet(self.set)
    end)
    button:SetScript("OnEnter", function(self)
        Transmog:ShowSetTooltip(self)
    end)
    button:SetScript("OnLeave", function()
        FashionTooltip:Hide()
    end)
    self.SetButtons[index] = cell
    return cell
end

function Transmog:HideSetCells()
    for _, cell in ipairs(self.SetButtons) do
        cell:Hide()
    end
    self:ShowNoMatches(false)
end

function Transmog:RenderSets()
    self:hideItems(true)
    self:HideSetCells()
    TransmogFrameSplash:Hide()
    TransmogFrameInstructions:Hide()
    TransmogFrameNoTransmogs:Hide()

    local complete = 0
    for _, set in ipairs(self.sets) do
        if set.complete then
            complete = complete + 1
        end
    end
    self:setProgressBar(0, 0) -- same bar colours as the Items tab (T1.1)
    TransmogFrameCollectedCollectedStatus:SetText("Sets Complete: " .. complete .. " / " .. #self.sets)
    TransmogFrameCollected:Show()

    local list = self:FilteredSets()
    self:ShowNoMatches(#self.sets > 0 and #list == 0)

    self.setPages = math.max(1, self:ceil(#list / SETS_PER_PAGE))
    self.setPage = math.max(1, math.min(self.setPage, self.setPages))

    local first = (self.setPage - 1) * SETS_PER_PAGE
    for i = 1, SETS_PER_PAGE do
        local set = list[first + i]
        if not set then
            break
        end
        local cell = self:GetSetCell(i)
        local name = cell:GetName()
        local row = math.floor((i - 1) / 5)
        local col = (i - 1) % 5
        cell:ClearAllPoints()
        cell:SetPoint("TOPLEFT", TransmogFrame, "TOPLEFT", 263 + col * 90, -105 - 120 * row)

        local button = getglobal(name .. 'Button')
        button.set = set
        button:SetNormalTexture('Interface\\AddOns\\Transmog\\assets\\item_bg_normal')
        getglobal(name .. 'ButtonRevert'):Hide()
        if set.complete then
            getglobal(name .. 'ButtonCheck'):Show()
        else
            getglobal(name .. 'ButtonCheck'):Hide()
        end

        local model = getglobal(name .. 'ItemModel')
        model:SetUnit("player")
        model:SetRotation(0.61)
        model.set = set
        self:DressSetModel(model)

        cell:Show()
    end

    TransmogFramePageText:SetText("Page " .. self.setPage .. "/" .. self.setPages)
    if self.setPage <= 1 then
        TransmogFrameLeftArrow:Disable()
    else
        TransmogFrameLeftArrow:Enable()
    end
    if self.setPage >= self.setPages then
        TransmogFrameRightArrow:Disable()
    else
        TransmogFrameRightArrow:Enable()
    end
    if self.setPages > 1 then
        self:showPagination()
    else
        self:hidePagination()
    end

    -- Dress again a moment later: a SetUnit model that is still loading re-applies the
    -- character's own gear when it finishes, which wiped the set pieces (T1.1).
    self:QueueSetRedress(0.15)
end

function Transmog:DressSetModel(model)
    if not model or not model.set then
        return
    end
    model:Undress()
    for _, piece in ipairs(model.set.pieces) do
        model:TryOn(piece.id)
    end
end

local redressFrame = CreateFrame("Frame")
redressFrame:Hide()
redressFrame:SetScript("OnUpdate", function(self, elapsed)
    self.wait = (self.wait or 0) - (elapsed or 0)
    if self.wait > 0 then
        return
    end
    self:Hide()
    if Transmog.tab ~= 'sets' or not TransmogFrame:IsShown() then
        return
    end
    for index, cell in ipairs(Transmog.SetButtons) do
        if cell:IsShown() then
            Transmog:DressSetModel(getglobal('TransmogSetLook' .. index .. 'ItemModel'))
        end
    end
end)

function Transmog:QueueSetRedress(delay)
    redressFrame.wait = delay or 0.15
    redressFrame:Show()
end

----------------------------------------------------------------------------------------------
-- Sets tab: putting a set on the preview (the outfit loader's rules, per piece)
----------------------------------------------------------------------------------------------

function Transmog:StageAppearance(slot, itemId, invType)
    local _, _, _, _, _, _, _, _, _, tex = GetItemInfo(itemId)
    local frame = self:frameFromInvType(invType, slot)
    if frame then
        getglobal(frame:GetName() .. "ItemIcon"):SetTexture(tex or "Interface\\Icons\\INV_Misc_QuestionMark")
        if self.transmogStatusToServer[slot] ~= itemId then
            getglobal(frame:GetName() .. 'BorderHi'):Show()
            getglobal(frame:GetName() .. 'AutoCast'):SetAlpha(0.3)
        end
    end
    self.transmogStatusToServer[slot] = itemId
    if frame then
        self:UpdateSlotGlow(frame:GetName(), slot)
    end
end

-- Only collected pieces this character may use on what it wears (server flags), in a slot whose
-- equipped item accepts that appearance (the same check saved outfits use). T1.1: the chat line
-- gives the reasons pieces were skipped; a second click on the same set within half a second
-- is ignored.
function Transmog:StageSet(set)
    if not set then
        return
    end
    local now = GetTime()
    if self.lastStagedSet == set and self.lastStagedAt and (now - self.lastStagedAt) < 0.5 then
        return
    end
    self.lastStagedSet = set
    self.lastStagedAt = now

    local staged, missing, cantUse, notMatching, worn = 0, 0, 0, 0, 0
    self:hideItemBorders()
    for _, piece in ipairs(set.pieces) do
        local _, _, _, _, _, _, _, _, invType = GetItemInfo(piece.id)
        local slot = invType and SLOT_BY_INVTYPE[invType]
        if not piece.collected then
            missing = missing + 1
        elseif piece.worn then
            worn = worn + 1
        elseif not piece.usable then
            cantUse = cantUse + 1
        elseif slot and GetInventoryItemLink('player', slot) and self:IsOutfitAppearanceCompatible(slot, piece.id) then
            self:StageAppearance(slot, piece.id, invType)
            staged = staged + 1
        else
            notMatching = notMatching + 1
        end
    end
    self:RefreshPreviewModel()
    self:calculateCost()
    self:EnableOutfitSaveButton()

    local text = set.name .. ": " .. staged .. " piece(s) put on the preview"
    local reasons = {}
    if worn > 0 then table.insert(reasons, worn .. " already worn") end
    if missing > 0 then table.insert(reasons, missing .. " not collected") end
    if cantUse > 0 then table.insert(reasons, cantUse .. " can't be used on this character") end
    if notMatching > 0 then table.insert(reasons, notMatching .. " don't match what you're wearing") end
    if #reasons > 0 then
        text = text .. " (" .. table.concat(reasons, ", ") .. ")"
    end
    if staged > 0 then
        text = text .. ". Click Apply to keep them."
    else
        text = text .. "."
    end
    -- Only with /transmogdebug on (T1.2).
    twfdebug(text)
end

----------------------------------------------------------------------------------------------
-- Tabs, page arrows and slot clicks
----------------------------------------------------------------------------------------------

function Transmog:ShowSetsTab()
    self:hideItems(true)
    self:hideItemBorders()
    self:hidePagination()
    if self.currentTransmogSlotName then
        getglobal(self.currentTransmogSlotName .. 'BorderSelected'):Hide()
    end
    if self.setsDirty or not self.setsLoaded then
        self:RequestSets()
    end
    self:RenderSets()
end

local baseSwitchTab = Transmog_switchTab
function Transmog_switchTab(to)
    if to == 'sets' then
        Transmog.tab = 'sets'
        setTabLook('sets')
        Transmog:ShowSetsTab()
        return
    end
    Transmog:HideSetCells()
    baseSwitchTab(to)
    setTabLook(to)
end

local baseChangePage = Transmog_ChangePage
function Transmog_ChangePage(dir)
    if Transmog.tab == 'sets' then
        local nextPage = math.max(1, math.min(Transmog.setPage + dir, Transmog.setPages))
        if nextPage ~= Transmog.setPage then
            PlaySound("igAbiliityPageTurn")
        end
        Transmog.setPage = nextPage
        Transmog:RenderSets()
        return
    end
    baseChangePage(dir)
end

-- Clicking an equipment slot while the Sets tab is open goes back to the Items tab.
local baseSelectSlot = selectTransmogSlot
function selectTransmogSlot(InventorySlotId, slotName)
    if Transmog.tab == 'sets' and InventorySlotId ~= -1 then
        Transmog.tab = 'items'
        Transmog:HideSetCells()
        setTabLook('items')
    end
    return baseSelectSlot(InventorySlotId, slotName)
end
