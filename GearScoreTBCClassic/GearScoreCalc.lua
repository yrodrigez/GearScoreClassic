GearScoreCalc = {}


GEAR_SCORE_CACHE = {}

-- Create frames for character and inspect windows
scoreFrame = nil
inspectScoreFrame = nil
local _, PLAYER_CLASS = UnitClass("player")

IS_MANUAL_INSPECT_ACTIVE = false

local floor = math.floor

-- ---------------------------------------------------------------------------
-- Secret values
-- ---------------------------------------------------------------------------
-- Newer clients (e.g. Forever 1.60.x) can hand addon code "secret" values (unit
-- tokens, GUIDs, item links) in restricted situations. Passing one to a gated API
-- such as C_Item.GetItemInfo, or comparing/indexing with it, raises a Lua error.
-- Every value that comes from the game is checked with IsSecret before use, and
-- gated calls are wrapped in pcall.
local function IsSecret(v)
    if type(v) == "nil" then return false end
    local isSecretFn = _G.issecretvalue
    if type(isSecretFn) == "function" then
        local ok, isSec = pcall(isSecretFn, v)
        if not ok or isSec == true then return true end
    end
    local canAccessFn = _G.canaccessvalue
    if type(canAccessFn) == "function" then
        local ok, canAcc = pcall(canAccessFn, v)
        if not ok or canAcc == false then return true end
    end
    return false
end

-- Calls a unit API safely: returns nothing if the unit is secret, the call fails,
-- or one of the first two results is secret.
local function SafeUnitCall(fn, unit, ...)
    if type(fn) ~= "function" or type(unit) ~= "string" or IsSecret(unit) then return nil end
    local ok, a, b, c = pcall(fn, unit, ...)
    if not ok or IsSecret(a) or IsSecret(b) then return nil end
    return a, b, c
end

local function SafeUnitGUID(unit)
    local guid = SafeUnitCall(UnitGUID, unit)
    if type(guid) == "string" then return guid end
    return nil
end

local function SafeUnitClass(unit)
    return SafeUnitCall(UnitClass, unit)
end

local function SafeInventoryItemLink(unit, slot)
    local link = SafeUnitCall(GetInventoryItemLink, unit, slot)
    if type(link) == "string" then return link end
    return nil
end

local function SafeInventoryItemID(unit, slot)
    return SafeUnitCall(GetInventoryItemID, unit, slot)
end

GearScoreCalc.IsSecret = IsSecret
GearScoreCalc.SafeUnitCall = SafeUnitCall
GearScoreCalc.SafeUnitGUID = SafeUnitGUID

-- Client compatibility: newer clients (e.g. Forever, interface 16xxx) move item
-- APIs into C_Item; older Classic clients keep the globals.
local RawGetItemInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
local RawGetItemInfoInstant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
local RawGetItemStats = (C_Item and C_Item.GetItemStats) or GetItemStats
local RawIsEquippableItem = (C_Item and C_Item.IsEquippableItem) or IsEquippableItem
local RawRequestLoadItemDataByID = C_Item and C_Item.RequestLoadItemDataByID

local function IsUsableLink(link)
    return type(link) == "string" and not IsSecret(link)
end

local function SafeGetItemInfo(link)
    if not IsUsableLink(link) or type(RawGetItemInfo) ~= "function" then return nil end
    local ok, name, itemLink, rarity, level, minLevel, itemType, subType, stackCount, equipLoc =
        pcall(RawGetItemInfo, link)
    if not ok or IsSecret(itemLink) or IsSecret(rarity) or IsSecret(level) or IsSecret(equipLoc) then
        return nil
    end
    return name, itemLink, rarity, level, minLevel, itemType, subType, stackCount, equipLoc
end

local function SafeGetItemInfoInstant(link)
    if not IsUsableLink(link) or type(RawGetItemInfoInstant) ~= "function" then return nil end
    local ok, itemID, itemType, subType, equipLoc, icon, classID, subClassID = pcall(RawGetItemInfoInstant, link)
    if not ok or IsSecret(classID) or IsSecret(subClassID) then return nil end
    return itemID, itemType, subType, equipLoc, icon, classID, subClassID
end

local function SafeGetItemStats(link)
    if not IsUsableLink(link) or type(RawGetItemStats) ~= "function" then return nil end
    local ok, stats = pcall(RawGetItemStats, link)
    if not ok or type(stats) ~= "table" then return nil end
    return stats
end

local function SafeIsEquippableItem(link)
    if not IsUsableLink(link) or type(RawIsEquippableItem) ~= "function" then return false end
    local ok, equippable = pcall(RawIsEquippableItem, link)
    return ok and not IsSecret(equippable) and equippable == true
end

local function RequestItemData(link)
    if not IsUsableLink(link) or type(RawRequestLoadItemDataByID) ~= "function" then return end
    local itemID = tonumber(link:match("item:(%d+)"))
    if itemID then
        pcall(RawRequestLoadItemDataByID, itemID)
    end
end

local TOC_VERSION = select(4, GetBuildInfo()) or 0
local IS_FOREVER = TOC_VERSION >= 16000 and TOC_VERSION < 20000

local fontPath = "Fonts\\FRIZQT__.TTF"  -- Standard WoW font

-- ---------------------------------------------------------------------------
-- GearScore formula
-- ---------------------------------------------------------------------------
-- Matches TacoTip's GearScore module (AcidBomb's multi-engine fork, the TacoTip
-- build published for WoW Forever), itself based on GearScoreLite.
--   Bracket size: Classic Era & Forever 200, TBC 400, everything else 1000.
local BRACKET_SIZE = 1000
if TOC_VERSION < 20000 then
    BRACKET_SIZE = 200
elseif TOC_VERSION < 30000 then
    BRACKET_SIZE = 400
end
local MAX_SCORE = BRACKET_SIZE * 7
local GS_SCALE = 1.8618               -- GearScoreLite base scale factor
local ITEM_BAND_SCALE = 11.25         -- item scores are coloured on the character-total scale
local HUNTER_MELEE_WEIGHT = 0.3164
local HUNTER_RANGED_WEIGHT = 5.3224
local TOOLTIP_DETAIL_INDENT = "   "
local SPONSOR_GUILD_NAME = "Everlasting Vendetta"
local SPONSOR_GUILD_RECRUITMENT = "Pala&Druid Heal and shadow priest"
local SPONSOR_NAMEPLATE_TEXT = "Addon Sponsor"
local SPONSOR_NAMEPLATE_RETRY_DELAY = 0.25
local SPONSOR_NAMEPLATE_MAX_RETRIES = 8
local SPONSOR_NAMEPLATES = {}
local MAX_RETRIES = 3
local INSPECT_RETRY_DELAY = 0.2
local INSPECT_RETRIES = {}
local FRAME_RETRY_DELAY = 0.5
local FRAME_MAX_RETRIES = 5
local ADDON_VERSION = "1.3.1"

print("|cFFFFFF00" .. "GearScoreTBCClassic+ " .. "|r" .. "|cFF00FF00" .. ADDON_VERSION .. "|r" .. "|cFFFFFF00" .. " by " .. "|r" .. "|cFFFFA500" .. "gk646" .. "|r")

-- { slot modifier, enchantable } -- slot modifiers as in TacoTip/GearScoreLite.
-- Equip locations not listed here (tabard, ammo, bags...) score 0 with item level 0.
local itemTypeInfo = {
    ["INVTYPE_RELIC"] = { 0.3164, false },
    ["INVTYPE_TRINKET"] = { 0.5625, false },
    ["INVTYPE_2HWEAPON"] = { 2.000, true },
    ["INVTYPE_WEAPONMAINHAND"] = { 1.0000, true },
    ["INVTYPE_WEAPONOFFHAND"] = { 1.0000, true },
    ["INVTYPE_RANGED"] = { 0.3164, true },
    ["INVTYPE_THROWN"] = { 0.3164, false },
    ["INVTYPE_RANGEDRIGHT"] = { 0.3164, true },
    ["INVTYPE_SHIELD"] = { 1.0000, true },
    ["INVTYPE_WEAPON"] = { 1.0000, true },
    ["INVTYPE_HOLDABLE"] = { 1.0000, false },
    ["INVTYPE_HEAD"] = { 1.0000, true },
    ["INVTYPE_NECK"] = { 0.5625, false },
    ["INVTYPE_SHOULDER"] = { 0.7500, true },
    ["INVTYPE_CHEST"] = { 1.0000, true },
    ["INVTYPE_ROBE"] = { 1.0000, true },
    ["INVTYPE_WAIST"] = { 0.7500, false },
    ["INVTYPE_LEGS"] = { 1.0000, true },
    ["INVTYPE_FEET"] = { 0.75, true },
    ["INVTYPE_WRIST"] = { 0.5625, true },
    ["INVTYPE_HAND"] = { 0.7500, true },
    ["INVTYPE_FINGER"] = { 0.5625, false },
    ["INVTYPE_CLOAK"] = { 0.5625, true },
    ["INVTYPE_BODY"] = { 0, false },
}

local equipmentSlotsByType = {
    ["INVTYPE_HEAD"] = { 1 },
    ["INVTYPE_NECK"] = { 2 },
    ["INVTYPE_SHOULDER"] = { 3 },
    ["INVTYPE_BODY"] = { 4 },
    ["INVTYPE_CHEST"] = { 5 },
    ["INVTYPE_ROBE"] = { 5 },
    ["INVTYPE_WAIST"] = { 6 },
    ["INVTYPE_LEGS"] = { 7 },
    ["INVTYPE_FEET"] = { 8 },
    ["INVTYPE_WRIST"] = { 9 },
    ["INVTYPE_HAND"] = { 10 },
    ["INVTYPE_FINGER"] = { 11, 12 },
    ["INVTYPE_TRINKET"] = { 13, 14 },
    ["INVTYPE_CLOAK"] = { 15 },
    ["INVTYPE_WEAPON"] = { 16, 17 },
    ["INVTYPE_WEAPONMAINHAND"] = { 16 },
    ["INVTYPE_2HWEAPON"] = { 16, 17 },
    ["INVTYPE_WEAPONOFFHAND"] = { 17 },
    ["INVTYPE_SHIELD"] = { 17 },
    ["INVTYPE_HOLDABLE"] = { 17 },
    ["INVTYPE_RANGED"] = { 18 },
    ["INVTYPE_THROWN"] = { 18 },
    ["INVTYPE_RANGEDRIGHT"] = { 18 },
    ["INVTYPE_RELIC"] = { 18 },
}

local socketStatKeys = {
    "EMPTY_SOCKET_META",
    "EMPTY_SOCKET_RED",
    "EMPTY_SOCKET_YELLOW",
    "EMPTY_SOCKET_BLUE",
    "EMPTY_SOCKET_PRISMATIC",
}

local enchantableRangedSubclasses = {
    [2] = true,  -- Bows
    [3] = true,  -- Guns
    [18] = true, -- Crossbows
}

-- GearScoreLite formula tables, selected by rarity and item level (see ScoreItem).
local GS_Formula = {
    A = {
        [4] = { A = 91.4500, B = 0.6500 },
        [3] = { A = 81.3750, B = 0.8125 },
        [2] = { A = 73.0000, B = 1.0000 },
    },
    B = {
        [4] = { A = 26.0000, B = 1.2000 },
        [3] = { A = 0.7500, B = 1.8000 },
        [2] = { A = 8.0000, B = 2.0000 },
        [1] = { A = 0.0000, B = 2.2500 },
    },
    C = {
        [4] = { A = 0.2500, B = 1.6275 },
    },
}

-- Solid colour per bracket (TacoTip).
local GS_Quality = {
    [BRACKET_SIZE]     = { r = 0.50, g = 0.50, b = 0.50, label = "Trash" },
    [BRACKET_SIZE * 2] = { r = 1.00, g = 1.00, b = 1.00, label = "Common" },
    [BRACKET_SIZE * 3] = { r = 0.12, g = 0.81, b = 0.04, label = "Uncommon" },
    [BRACKET_SIZE * 4] = { r = 0.12, g = 0.40, b = 0.83, label = "Superior" },
    [BRACKET_SIZE * 5] = { r = 0.63, g = 0.20, b = 0.83, label = "Epic" },
    [BRACKET_SIZE * 6] = { r = 1.00, g = 0.63, b = 0.00, label = "Legendary" },
    [BRACKET_SIZE * 7] = { r = 0.92, g = 0.10, b = 0.10, label = "Artifact" },
}

local DEFAULT_CHAR_POS = { x = 73, y = 240 }
local DEFAULT_INSPECT_POS = { x = 73, y = 145 }
local isUnlocked = false

local function CreateGearScoreFrame(name, parentFrame, defaultX, defaultY)
    local frame = CreateFrame("Frame", name, parentFrame)
    frame:SetSize(220, 50)
    frame:SetPoint("BOTTOMLEFT", parentFrame, "BOTTOMLEFT", defaultX, defaultY)

    -- Highlight shown only while the frame is unlocked for movement.
    frame.bg = frame:CreateTexture(nil, "BACKGROUND")
    frame.bg:SetPoint("LEFT", frame, "LEFT", 5, 0)
    frame.bg:SetPoint("RIGHT", frame, "RIGHT", -5, 0)
    frame.bg:SetHeight(24)
    frame.bg:SetColorTexture(1, 0.82, 0, 0.14)
    frame.bg:Hide()

    -- Forever draws the display over the 3D model, so add a dark strip for readability.
    frame.shade = frame:CreateTexture(nil, "BACKGROUND", nil, -1)
    frame.shade:SetPoint("LEFT", frame, "LEFT", 5, 0)
    frame.shade:SetPoint("RIGHT", frame, "RIGHT", -5, 0)
    frame.shade:SetHeight(24)
    frame.shade:SetColorTexture(0, 0, 0, 0.6)
    frame.shade:SetShown(IS_FOREVER)

    frame.scoreValueText = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    frame.scoreValueText:SetFont(fontPath, 14)
    frame.scoreValueText:SetTextColor(1, 1, 1)
    frame.scoreValueText:SetPoint("RIGHT", frame, "CENTER", -5, 0)

    frame.text = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    frame.text:SetFont(fontPath, 11)
    frame.text:SetTextColor(1, 0.82, 0)
    frame.text:SetPoint("RIGHT", frame.scoreValueText, "LEFT", -4, 0)
    frame.text:SetText("GearScore:")

    frame.avgItemLevelLabel = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    frame.avgItemLevelLabel:SetFont(fontPath, 11)
    frame.avgItemLevelLabel:SetTextColor(1, 0.82, 0)
    frame.avgItemLevelLabel:SetPoint("LEFT", frame, "CENTER", 20, 0)
    frame.avgItemLevelLabel:SetText("iLvl:")

    frame.avgItemLevelText = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    frame.avgItemLevelText:SetFont(fontPath, 13)
    frame.avgItemLevelText:SetTextColor(1, 1, 1)
    frame.avgItemLevelText:SetPoint("LEFT", frame.avgItemLevelLabel, "RIGHT", 4, 0)

    -- Draggable setup (mouse disabled by default, enabled via /gs)
    frame:SetMovable(true)
    frame:SetClampedToScreen(true)
    frame:EnableMouse(false)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function(self)
        self:StartMoving()
    end)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        self.usesDefaultPosition = false
        -- Reanchor relative to parent
        local parent = self:GetParent()
        if parent and parent:GetLeft() and self:GetLeft() then
            local x = self:GetLeft() - parent:GetLeft()
            local y = self:GetBottom() - parent:GetBottom()
            self:ClearAllPoints()
            self:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", x, y)
        end
    end)

    return frame
end

-- Newer clients (e.g. Forever) draw the character/inspect model at a higher frame
-- level than our frame, hiding the text. Keep the frame above any model frame.
local function RaiseAboveModels(frame)
    if not frame then return end
    local parent = frame:GetParent()
    if not parent then return end
    local level = parent:GetFrameLevel()
    local models = { CharacterModelScene, CharacterModelFrame, InspectModelScene, InspectModelFrame }
    for i = 1, #models do
        local model = models[i]
        if model and model.GetFrameLevel then
            level = math.max(level, model:GetFrameLevel())
        end
    end
    frame:SetFrameLevel(level + 10)
end

local function GetModelFrame(isInspect)
    local candidates = isInspect and { InspectModelFrame, InspectModelScene }
        or { CharacterModelScene, CharacterModelFrame }
    local fallback
    for i = 1, #candidates do
        local model = candidates[i]
        if model and model.GetCenter then
            if model:IsShown() then return model end
            fallback = fallback or model
        end
    end
    return fallback
end

-- Default position. On Forever the character/inspect layout differs from Classic,
-- so sit just above the weapon slot row, horizontally centred on the model.
local function ApplyDefaultPosition(frame, isInspect)
    if not frame then return end
    local parent = frame:GetParent()
    local weaponSlot = isInspect and InspectSecondaryHandSlot or CharacterSecondaryHandSlot
    local pos = isInspect and DEFAULT_INSPECT_POS or DEFAULT_CHAR_POS
    frame:ClearAllPoints()
    if IS_FOREVER and weaponSlot then
        -- The weapon row is not centred in the panel, so shift to the model's centre.
        local xOffset = 0
        local model = GetModelFrame(isInspect)
        local modelX = model and model:GetCenter()
        local slotX = weaponSlot:GetCenter()
        if modelX and slotX then
            xOffset = modelX - slotX
        end
        frame:SetPoint("BOTTOM", weaponSlot, "TOP", xOffset, 2)
    else
        frame:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", pos.x, pos.y)
    end
    frame.usesDefaultPosition = true
end

-- Forever: lay the texts out as one centred line and size the dark strip to fit.
local function LayoutCentered(frame)
    if not IS_FOREVER or not frame then return end
    local gap = 14
    local labelW = frame.text:GetStringWidth() or 0
    local scoreW = frame.scoreValueText:GetStringWidth() or 0
    local ilvlLabelW = frame.avgItemLevelLabel:GetStringWidth() or 0
    local ilvlW = frame.avgItemLevelText:GetStringWidth() or 0
    local total = labelW + 4 + scoreW + gap + ilvlLabelW + 4 + ilvlW

    frame.text:ClearAllPoints()
    frame.text:SetPoint("LEFT", frame, "CENTER", -total / 2, 0)
    frame.scoreValueText:ClearAllPoints()
    frame.scoreValueText:SetPoint("LEFT", frame.text, "RIGHT", 4, 0)
    frame.avgItemLevelLabel:ClearAllPoints()
    frame.avgItemLevelLabel:SetPoint("LEFT", frame.scoreValueText, "RIGHT", gap, 0)

    frame.shade:ClearAllPoints()
    frame.shade:SetPoint("CENTER", frame, "CENTER", 0, 0)
    frame.shade:SetSize(total + 16, 24)
end

scoreFrame = CreateGearScoreFrame("GearScoreDisplay", PaperDollFrame, DEFAULT_CHAR_POS.x, DEFAULT_CHAR_POS.y)
ApplyDefaultPosition(scoreFrame, false)
-- The inspect frame is created once Blizzard_InspectUI has loaded (see EnsureInspectFrame),
-- because InspectFrame does not exist yet when this file runs.

-- Position management
local function SaveFramePosition(frame, key)
    if not GearScoreTBCClassicDB or not frame:GetLeft() then return end
    -- Not moved by the user: keep following the (auto-centred) default position
    if frame.usesDefaultPosition then return end
    local parent = frame:GetParent()
    if not parent or not parent:GetLeft() then return end
    local x = frame:GetLeft() - parent:GetLeft()
    local y = frame:GetBottom() - parent:GetBottom()
    GearScoreTBCClassicDB[key] = { x = x, y = y }
end

local function RestoreFramePosition(frame, key)
    if not GearScoreTBCClassicDB then return end
    local pos = GearScoreTBCClassicDB[key]
    if pos and pos.x and pos.y then
        frame:ClearAllPoints()
        frame:SetPoint("BOTTOMLEFT", frame:GetParent(), "BOTTOMLEFT", pos.x, pos.y)
        frame.usesDefaultPosition = false
    end
end

function GearScoreCalc.InitSavedVars()
    if not GearScoreTBCClassicDB then
        GearScoreTBCClassicDB = {}
    end
    if GearScoreTBCClassicDB.showTooltipDetails == nil then
        GearScoreTBCClassicDB.showTooltipDetails = false
    end
    RestoreFramePosition(scoreFrame, "characterPos")
    if inspectScoreFrame and InspectFrame then
        RestoreFramePosition(inspectScoreFrame, "inspectPos")
    end
end

-- Creates the inspect GearScore frame inside InspectFrame (load-on-demand UI).
-- Safe to call repeatedly; returns the frame or nil if InspectFrame is not loaded yet.
function GearScoreCalc.EnsureInspectFrame()
    if inspectScoreFrame then
        return inspectScoreFrame
    end
    if not InspectFrame then
        return nil
    end
    inspectScoreFrame = CreateGearScoreFrame("InspectGearScoreDisplay", InspectFrame,
        DEFAULT_INSPECT_POS.x, DEFAULT_INSPECT_POS.y)
    ApplyDefaultPosition(inspectScoreFrame, true)
    RestoreFramePosition(inspectScoreFrame, "inspectPos")
    if isUnlocked then
        inspectScoreFrame:EnableMouse(true)
        inspectScoreFrame.bg:Show()
        inspectScoreFrame:SetFrameStrata("DIALOG")
    end
    return inspectScoreFrame
end

function GearScoreCalc.CreateOptionsPanel()
    if GearScoreTBCClassicOptionsPanel then return end

    local panel = CreateFrame("Frame", "GearScoreTBCClassicOptionsPanel")
    panel.name = "GearScoreTBCClassic"

    local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText("GearScoreTBCClassic")

    local description = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    description:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)
    description:SetWidth(600)
    description:SetJustifyH("LEFT")
    description:SetText("Choose how much GearScore information is shown in item tooltips.")

    local checkboxName = "GearScoreTBCClassicShowTooltipDetailsCheckButton"
    -- InterfaceOptionsCheckButtonTemplate is gone in newer clients; fall back to UICheckButtonTemplate.
    local checkboxTemplate = "InterfaceOptionsCheckButtonTemplate"
    if C_XMLUtil and C_XMLUtil.GetTemplateInfo and not C_XMLUtil.GetTemplateInfo(checkboxTemplate) then
        checkboxTemplate = "UICheckButtonTemplate"
    end
    local checkbox = CreateFrame("CheckButton", checkboxName, panel, checkboxTemplate)
    checkbox:SetPoint("TOPLEFT", description, "BOTTOMLEFT", -2, -16)
    local checkboxLabel = checkbox.Text or _G[checkboxName .. "Text"]
    if checkboxLabel then
        checkboxLabel:SetText("Show detailed item GearScore tooltip")
    end
    checkbox:SetScript("OnClick", function(self)
        GearScoreTBCClassicDB.showTooltipDetails = self:GetChecked() and true or false
    end)

    panel:SetScript("OnShow", function()
        checkbox:SetChecked(GearScoreTBCClassicDB and GearScoreTBCClassicDB.showTooltipDetails)
    end)

    if Settings and Settings.RegisterCanvasLayoutCategory then
        local category = Settings.RegisterCanvasLayoutCategory(panel, panel.name)
        Settings.RegisterAddOnCategory(category)
    elseif InterfaceOptions_AddCategory then
        InterfaceOptions_AddCategory(panel)
    end
end

local function SetUnlocked(unlock)
    isUnlocked = unlock
    local frames = { scoreFrame }
    if inspectScoreFrame then
        table.insert(frames, inspectScoreFrame)
    end
    for _, frame in ipairs(frames) do
        frame:EnableMouse(unlock)
        if unlock then
            frame.bg:Show()
            frame:SetFrameStrata("DIALOG")
        else
            frame.bg:Hide()
            frame:SetFrameStrata("MEDIUM")
        end
        RaiseAboveModels(frame)
    end
    if not unlock then
        SaveFramePosition(scoreFrame, "characterPos")
        if inspectScoreFrame and InspectFrame then
            SaveFramePosition(inspectScoreFrame, "inspectPos")
        end
    end
end

local function ResetPositions()
    ApplyDefaultPosition(scoreFrame, false)
    if inspectScoreFrame and InspectFrame then
        ApplyDefaultPosition(inspectScoreFrame, true)
    end
    if GearScoreTBCClassicDB then
        GearScoreTBCClassicDB.characterPos = nil
        GearScoreTBCClassicDB.inspectPos = nil
    end
    print("|cFFFFFF00GearScore:|r Position reset to default.")
end

-- Slash commands
SLASH_GEARSCORE1 = "/gs"
SLASH_GEARSCORE2 = "/gearscore"
SlashCmdList["GEARSCORE"] = function(msg)
    msg = string.lower(strtrim(msg or ""))
    if msg == "reset" then
        ResetPositions()
        if isUnlocked then
            SetUnlocked(false)
        end
    elseif msg == "unlock" or msg == "move" then
        SetUnlocked(true)
        print("|cFFFFFF00GearScore:|r Unlocked. Drag to reposition, then type |cFF00FF00/gs lock|r to save.")
    elseif msg == "lock" then
        SetUnlocked(false)
        print("|cFFFFFF00GearScore:|r Position locked.")
    else
        -- Toggle unlock/lock
        if isUnlocked then
            SetUnlocked(false)
            print("|cFFFFFF00GearScore:|r Position locked.")
        else
            SetUnlocked(true)
            print("|cFFFFFF00GearScore:|r Unlocked. Open character panel and drag to reposition. Type |cFF00FF00/gs|r to lock.")
        end
    end
end


-- Bracket colour for a score (TacoTip GetQuality)
local function GetQuality(score)
    score = tonumber(score)
    if not score then
        return 0.5, 0.5, 0.5, "Trash"
    end
    if score > MAX_SCORE then
        score = MAX_SCORE
    end
    for i = 0, 6 do
        if score > i * BRACKET_SIZE and score <= (i + 1) * BRACKET_SIZE then
            local q = GS_Quality[(i + 1) * BRACKET_SIZE]
            return q.r, q.g, q.b, q.label
        end
    end
    return 0.5, 0.5, 0.5, "Trash"
end

-- Returns the color string which can be used in text formatting
local function GetColorForGearScoreText(gearScore)
    local r, g, b = GetQuality(gearScore)
    return string.format("|cff%02x%02x%02x", r * 255, g * 255, b * 255)
end

-- Scores a single item exactly like TacoTip (GearScoreLite formula).
-- Returns gearScore, itemLevel, r, g, b, equipLoc, ready.
-- ready is false while the item data is not cached yet (a load is requested).
local function ScoreItem(itemLink)
    if not IsUsableLink(itemLink) then
        return 0, 0, 0.1, 0.1, 0.1, nil, true
    end

    local _, linkOut, rarity, level, _, _, _, _, equipLoc = SafeGetItemInfo(itemLink)
    if not linkOut or not rarity or not level or not equipLoc then
        RequestItemData(itemLink)
        return 0, 0, 0.1, 0.1, 0.1, nil, false
    end

    local slotData = itemTypeInfo[equipLoc]
    if not slotData then
        return 0, 0, 0.1, 0.1, 0.1, equipLoc, true
    end

    local qualityScale = 1
    if rarity == 5 then        -- Legendary
        qualityScale = 1.3
        rarity = 4
    elseif rarity == 1 then    -- Common
        qualityScale = 0.005
        rarity = 2
    elseif rarity == 0 then    -- Poor
        qualityScale = 0.005
        rarity = 2
    elseif rarity == 7 then    -- Heirloom
        rarity = 3
        level = 187.05
    end

    local formulaTable
    if level < 100 and rarity == 4 then
        formulaTable = GS_Formula.C
    elseif level < 168 and rarity == 4 then
        formulaTable = GS_Formula.B
    elseif level < 148 and rarity == 3 then
        formulaTable = GS_Formula.B
    elseif level < 138 and rarity == 2 then
        formulaTable = GS_Formula.B
    elseif level <= 120 then
        formulaTable = GS_Formula.B
    else
        formulaTable = GS_Formula.A
    end

    if rarity >= 2 and rarity <= 4 then
        local formula = formulaTable[rarity]
        local gearScore = floor(((level - formula.A) / formula.B) * slotData[1] * GS_SCALE * qualityScale)
        -- Colour from the displayed score, on the character-total scale
        local r, g, b = GetQuality(gearScore * ITEM_BAND_SCALE)
        if level == 187.05 then
            level = 0   -- heirlooms do not count towards the average item level
        end
        if gearScore < 0 then
            gearScore = 0
            r, g, b = GetQuality(1)
        end
        return gearScore, level, r, g, b, equipLoc, true
    end

    return 0, 0, 0.1, 0.1, 0.1, equipLoc, true
end

-- Hunter item score shown in item tooltips (TacoTip GetItemHunterScore)
local function HunterItemScore(gearScore, equipLoc)
    if not gearScore or gearScore == 0 then
        return 0
    end
    if equipLoc == "INVTYPE_2HWEAPON" or equipLoc == "INVTYPE_WEAPONMAINHAND"
        or equipLoc == "INVTYPE_WEAPONOFFHAND" or equipLoc == "INVTYPE_WEAPON"
        or equipLoc == "INVTYPE_HOLDABLE" then
        return floor(gearScore * HUNTER_MELEE_WEIGHT)
    elseif equipLoc == "INVTYPE_RANGEDRIGHT" or equipLoc == "INVTYPE_RANGED" or equipLoc == "INVTYPE_THROWN" then
        return floor(gearScore * HUNTER_RANGED_WEIGHT)
    end
    return gearScore
end

-- ---------------------------------------------------------------------------
-- Enchant / gem information (tooltip details only, not part of the score)
-- ---------------------------------------------------------------------------

-- Tries to find the enchant id from an itemLink
local function GetEnchantIDFromItemLink(itemLink)
    local enchantID = itemLink:match("item:%d+:(%d+)")
    return tonumber(enchantID)  -- Convert to number, will be nil if no enchantment
end

-- Counts the number of gems socketed in an item from its itemLink
-- Item link format: item:itemID:enchantID:gemID1:gemID2:gemID3:gemID4:...
local function GetGemCountFromItemLink(itemLink)
    local gemCount = 0
    local gem1, gem2, gem3 = itemLink:match("item:%d+:%d*:(%d*):(%d*):(%d*)")
    if gem1 and gem1 ~= "" and tonumber(gem1) > 0 then gemCount = gemCount + 1 end
    if gem2 and gem2 ~= "" and tonumber(gem2) > 0 then gemCount = gemCount + 1 end
    if gem3 and gem3 ~= "" and tonumber(gem3) > 0 then gemCount = gemCount + 1 end
    return gemCount
end

local function GetSocketCount(itemLink)
    local itemStats = SafeGetItemStats(itemLink)
    if not itemStats then
        return 0
    end

    local socketCount = 0
    for _, statKey in ipairs(socketStatKeys) do
        socketCount = socketCount + (itemStats[statKey] or 0)
    end
    return socketCount
end

local function GetEnchantPolicy(itemLink, itemEquipLoc, defaultEnchantable)
    -- Ring enchants are profession-only: count an existing enchant, but do not flag one as missing.
    if itemEquipLoc == "INVTYPE_FINGER" then
        return true, false
    end

    if itemEquipLoc == "INVTYPE_RANGED" or itemEquipLoc == "INVTYPE_RANGEDRIGHT" then
        local _, _, _, _, _, itemClassID, itemSubClassID = SafeGetItemInfoInstant(itemLink)
        local canBeScoped = itemClassID == 2 and enchantableRangedSubclasses[itemSubClassID] == true
        return canBeScoped, canBeScoped
    end

    return defaultEnchantable, defaultEnchantable
end

-- Returns hasEnchant, showMissingEnchant, gemCount, socketCount for an item link.
local function GetItemEnhancements(itemLink, itemEquipLoc)
    local slotData = itemTypeInfo[itemEquipLoc]
    if not IsUsableLink(itemLink) or not slotData then
        return false, false, 0, 0
    end
    local supportsEnchant, showMissingEnchant = GetEnchantPolicy(itemLink, itemEquipLoc, slotData[2])
    local enchantID = supportsEnchant and GetEnchantIDFromItemLink(itemLink) or nil
    local hasEnchant = enchantID ~= nil and enchantID > 0
    local gemCount = GetGemCountFromItemLink(itemLink)
    local socketCount = math.max(GetSocketCount(itemLink), gemCount)
    return hasEnchant, showMissingEnchant, gemCount, socketCount
end

-- ---------------------------------------------------------------------------
-- Character totals (TacoTip GetScore)
-- ---------------------------------------------------------------------------

-- Returns gearScore, avgItemLevel, itemMissing.
-- itemMissing is true when an equipped item could not be read yet (not cached).
local function CalculateGearScoreAndAverageItemLevel(unit)
    local _, classToken = SafeUnitClass(unit)
    local isHunter = classToken == "HUNTER"
    local itemMissing = false

    -- Slots 1-18 without the shirt (4); the tabard (19) never counts.
    local links = {}
    for slot = 1, 18 do
        if slot ~= 4 then
            local link = SafeInventoryItemLink(unit, slot)
            if link then
                links[slot] = link
            elseif SafeInventoryItemID(unit, slot) then
                itemMissing = true
            end
        end
    end

    -- A hunter's melee weapons are only down-weighted while a ranged weapon is equipped.
    local hunterMeleeWeight = 1
    if isHunter and (links[18] or SafeInventoryItemID(unit, 18)) then
        hunterMeleeWeight = HUNTER_MELEE_WEIGHT
    end

    -- Titan's Grip: a two-hander next to an off-hand counts half.
    local mainHandGrip, offHandGrip = 1, 1
    if links[16] and links[17] then
        if select(9, SafeGetItemInfo(links[16])) == "INVTYPE_2HWEAPON" then
            mainHandGrip = 0.5
        end
        if select(9, SafeGetItemInfo(links[17])) == "INVTYPE_2HWEAPON" then
            offHandGrip = 0.5
        end
    end

    local totalScore, itemCount, levelTotal = 0, 0, 0
    for slot = 1, 18 do
        local link = links[slot]
        if link then
            local score, level, _, _, _, _, ready = ScoreItem(link)
            if not ready then
                itemMissing = true
            else
                if isHunter then
                    if slot == 16 or slot == 17 then
                        score = score * hunterMeleeWeight
                    elseif slot == 18 then
                        score = score * HUNTER_RANGED_WEIGHT
                    end
                end
                if slot == 16 then
                    score = score * mainHandGrip
                elseif slot == 17 then
                    score = score * offHandGrip
                end
                totalScore = totalScore + score
                itemCount = itemCount + 1
                levelTotal = levelTotal + level
            end
        end
    end

    if totalScore > 0 and itemCount > 0 then
        local shown = floor(totalScore)
        if shown < 1 then
            shown = 1   -- a positive total is still scored gear
        end
        return shown, floor(levelTotal / itemCount), itemMissing
    end
    return 0, 0, itemMissing
end

-- Hunter weighting of the player's own slots, used for the tooltip comparison.
local function GetPlayerSlotWeight(slot)
    if PLAYER_CLASS ~= "HUNTER" then
        return 1
    end
    if slot == 16 or slot == 17 then
        if SafeInventoryItemLink("player", 18) or SafeInventoryItemID("player", 18) then
            return HUNTER_MELEE_WEIGHT
        end
    elseif slot == 18 then
        return HUNTER_RANGED_WEIGHT
    end
    return 1
end

local function GetEquippedItemScore(slotID)
    local itemLink = SafeInventoryItemLink("player", slotID)
    if not itemLink then
        return 0
    end
    local score = ScoreItem(itemLink)
    return score * GetPlayerSlotWeight(slotID)
end

-- Returns equippedScore, targetSlot for an item of the given equip location.
local function GetEquippedComparisonScore(itemEquipLoc)
    local slots = equipmentSlotsByType[itemEquipLoc]
    if not slots then
        return nil
    end

    local mainHandEquipLoc = select(9, SafeGetItemInfo(SafeInventoryItemLink("player", 16)))

    -- A two-hand weapon, or an off-hand equipped beside one, replaces the full weapon setup.
    local replacesBothWeaponSlots = itemEquipLoc == "INVTYPE_2HWEAPON"
        or (mainHandEquipLoc == "INVTYPE_2HWEAPON"
            and (itemEquipLoc == "INVTYPE_WEAPON"
                or itemEquipLoc == "INVTYPE_WEAPONOFFHAND"
                or itemEquipLoc == "INVTYPE_SHIELD"
                or itemEquipLoc == "INVTYPE_HOLDABLE"))

    if replacesBothWeaponSlots then
        return GetEquippedItemScore(16) + GetEquippedItemScore(17), slots[1]
    end

    if itemEquipLoc == "INVTYPE_WEAPON" and (not CanDualWield or not CanDualWield()) then
        return GetEquippedItemScore(16), 16
    end

    local equippedScore = GetEquippedItemScore(slots[1])
    local targetSlot = slots[1]
    for i = 2, #slots do
        local slotScore = GetEquippedItemScore(slots[i])
        if slotScore < equippedScore then
            equippedScore = slotScore
            targetSlot = slots[i]
        end
    end

    return equippedScore, targetSlot
end

local function CalculateAndCacheGearScore(unit)
    local gearScore, avgItemLevel, itemMissing = CalculateGearScoreAndAverageItemLevel(unit)
    local guid = SafeUnitGUID(unit)
    if guid and gearScore and avgItemLevel then
        local cachedData = GEAR_SCORE_CACHE[guid]
        if not cachedData or cachedData[1] ~= gearScore or cachedData[2] ~= avgItemLevel then
            -- Update cache if it's a new entry or if the gear score or avg item level has changed
            GEAR_SCORE_CACHE[guid] = { gearScore, avgItemLevel }
        end
    end
    return gearScore, avgItemLevel, itemMissing
end

function GearScoreCalc.OnInspectFrameShow()
    IS_MANUAL_INSPECT_ACTIVE = true
end

function GearScoreCalc.OnInspectFrameHide()
    IS_MANUAL_INSPECT_ACTIVE = false
end

function GearScoreCalc.UpdateFrame(frame, unit)
    if not frame then return end
    RaiseAboveModels(frame)
    if IS_FOREVER and frame.usesDefaultPosition then
        -- Re-centre once the panel is laid out (positions are unknown before first show)
        ApplyDefaultPosition(frame, frame == inspectScoreFrame)
    end
    local score, avgItemLevel, itemMissing = CalculateAndCacheGearScore(unit)
    local r, g, b = GetQuality(score)

    -- Set the numerical gear score with color
    frame.scoreValueText:SetTextColor(r, g, b)
    frame.scoreValueText:SetText(score)

    -- Set the average item level text
    frame.avgItemLevelText:SetText(avgItemLevel)
    LayoutCentered(frame)

    -- Some item data was not cached yet: refresh shortly
    if itemMissing then
        frame.gsRetries = (frame.gsRetries or 0) + 1
        if frame.gsRetries <= FRAME_MAX_RETRIES then
            C_Timer.After(FRAME_RETRY_DELAY, function()
                if frame:IsVisible() then
                    GearScoreCalc.UpdateFrame(frame, unit)
                end
            end)
        end
    else
        frame.gsRetries = 0
    end
end

function GearScoreCalc.OnPlayerEquipmentChanged()
    GearScoreCalc.UpdateFrame(scoreFrame, "player")
end

function GearScoreCalc.AddGearScoreToTooltip(tooltip, unit)
    local guid = SafeUnitGUID(unit)
    if not guid then return end

    local gearScore
    local cachedData = GEAR_SCORE_CACHE[guid]
    if cachedData then
        gearScore = cachedData[1]
    end

    -- Display the gearscore
    if gearScore and gearScore > 0 then
        local color = GetColorForGearScoreText(gearScore)
        tooltip:AddLine("GearScore: " .. color .. gearScore .. "|r")
        tooltip:Show()  -- Force tooltip to refresh
    end
end

local function SafeGuildName(unit)
    local guildName = SafeUnitCall(GetGuildInfo, unit)
    if type(guildName) == "string" then return guildName end
    return nil
end

local function IsSponsorGuild(guildName)
    return guildName
        and string.lower(strtrim(guildName)) == string.lower(strtrim(SPONSOR_GUILD_NAME))
end

function GearScoreCalc.AddSponsorToTooltip(tooltip, unit)
    if not tooltip or not unit or not IsSponsorGuild(SafeGuildName(unit)) then return end

    local unitKey = SafeUnitGUID(unit) or SafeUnitCall(UnitName, unit)
    if unitKey and tooltip.gearScoreSponsorUnit == unitKey then
        return
    end
    tooltip.gearScoreSponsorUnit = unitKey

    tooltip:AddLine("Official Sponsor of GearScoreTBCClassic+", 1, 0.82, 0)
    if SPONSOR_GUILD_RECRUITMENT and strtrim(SPONSOR_GUILD_RECRUITMENT) ~= "" then
        tooltip:AddLine("|cffffd100Currently recruiting:|r " .. strtrim(SPONSOR_GUILD_RECRUITMENT), 1, 1, 1, true)
    end
    tooltip:Show()
end

local function GetSponsorNameplateBadge(namePlate)
    if namePlate.gearScoreSponsorBadge then
        return namePlate.gearScoreSponsorBadge
    end

    local badge = namePlate:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    badge:SetFont(fontPath, 10, "OUTLINE")
    badge:SetTextColor(1, 0.82, 0)
    badge:SetText(SPONSOR_NAMEPLATE_TEXT)
    badge:SetPoint("BOTTOM", namePlate, "TOP", 0, 2)
    badge:Hide()
    namePlate.gearScoreSponsorBadge = badge
    return badge
end

function GearScoreCalc.OnNamePlateUnitAdded(unit, attempt)
    if type(unit) ~= "string" or IsSecret(unit) or not C_NamePlate then return end
    if not SafeUnitCall(UnitExists, unit) or not SafeUnitCall(UnitIsPlayer, unit) then return end

    local okPlate, namePlate = pcall(C_NamePlate.GetNamePlateForUnit, unit)
    if not okPlate or not namePlate or (namePlate.IsForbidden and namePlate:IsForbidden()) then return end

    SPONSOR_NAMEPLATES[unit] = namePlate
    local badge = GetSponsorNameplateBadge(namePlate)
    local guildName = SafeGuildName(unit)
    if IsSponsorGuild(guildName) then
        badge:Show()
        return
    end

    badge:Hide()
    attempt = attempt or 0
    if not guildName and attempt < SPONSOR_NAMEPLATE_MAX_RETRIES then
        local guid = SafeUnitGUID(unit)
        C_Timer.After(SPONSOR_NAMEPLATE_RETRY_DELAY, function()
            if SPONSOR_NAMEPLATES[unit] == namePlate and guid and SafeUnitGUID(unit) == guid then
                GearScoreCalc.OnNamePlateUnitAdded(unit, attempt + 1)
            end
        end)
    end
end

function GearScoreCalc.OnNamePlateUnitRemoved(unit)
    if type(unit) ~= "string" or IsSecret(unit) then return end
    local namePlate = SPONSOR_NAMEPLATES[unit]
    if namePlate and namePlate.gearScoreSponsorBadge then
        namePlate.gearScoreSponsorBadge:Hide()
    end
    SPONSOR_NAMEPLATES[unit] = nil
end

function GearScoreCalc.OnInspectReady(inspectGUID)
    if type(inspectGUID) ~= "string" or IsSecret(inspectGUID) then return end
    if lastInspection and SafeUnitGUID(lastInspection) == inspectGUID then
        local gs, avg, itemMissing = CalculateGearScoreAndAverageItemLevel(lastInspection)

        if itemMissing then
            INSPECT_RETRIES[inspectGUID] = (INSPECT_RETRIES[inspectGUID] or 0) + 1

            if INSPECT_RETRIES[inspectGUID] <= MAX_RETRIES then
                C_Timer.After(INSPECT_RETRY_DELAY, function()
                    if lastInspection then
                        pcall(NotifyInspect, lastInspection)
                    end
                end)
            else
                GEAR_SCORE_CACHE[inspectGUID] = { gs, avg }
                GearScoreCalc.AddGearScoreToTooltip(GameTooltip, lastInspection)
                lastInspection = nil
                INSPECT_RETRIES[inspectGUID] = nil
            end
        else
            GEAR_SCORE_CACHE[inspectGUID] = { gs, avg }
            GearScoreCalc.AddGearScoreToTooltip(GameTooltip, lastInspection)
            INSPECT_RETRIES[inspectGUID] = nil
        end
    end
end

-- True when the inspected unit (Inspect window open) is a hunter.
local function IsInspectingHunter()
    if not InspectFrame or not InspectFrame:IsShown() then return false end
    local _, classToken = SafeUnitClass(InspectFrame.unit)
    return classToken == "HUNTER"
end

function GearScoreCalc.AppendItemScoreToTooltip(tooltip)
    local okItem, _, itemLink = pcall(tooltip.GetItem, tooltip)
    if not okItem or not IsUsableLink(itemLink) or not SafeIsEquippableItem(itemLink) then
        return
    end

    local score, itemLevel, r, g, b, itemEquipLoc, ready = ScoreItem(itemLink)
    if not ready or not itemEquipLoc or not score or score <= 1 then
        return
    end

    tooltip:AddLine("GearScore: " .. score, r, g, b)

    -- Hunter score, as TacoTip shows it for hunters (or with a modifier key held)
    if PLAYER_CLASS == "HUNTER" or IsModifierKeyDown() or IsInspectingHunter() then
        local hunterScore = HunterItemScore(score, itemEquipLoc)
        if hunterScore ~= score then
            tooltip:AddLine("HunterScore: " .. hunterScore, r, g, b)
        end
    end

    if GearScoreTBCClassicDB and GearScoreTBCClassicDB.showTooltipDetails then
        -- Enchants and gems are informational only: they do not change the score.
        local hasEnchant, showMissingEnchant, gemCount, socketCount = GetItemEnhancements(itemLink, itemEquipLoc)
        if hasEnchant then
            tooltip:AddLine(TOOLTIP_DETAIL_INDENT .. "Enchant: |cff00ff00yes|r")
        elseif showMissingEnchant then
            tooltip:AddLine(TOOLTIP_DETAIL_INDENT .. "Enchant: |cffff4040missing|r")
        end

        if socketCount > 0 then
            local missingGemCount = socketCount - gemCount
            if missingGemCount == 0 then
                tooltip:AddLine(TOOLTIP_DETAIL_INDENT .. "Gems: |cff00ff00" .. gemCount .. "/" .. socketCount .. "|r")
            else
                tooltip:AddLine(TOOLTIP_DETAIL_INDENT .. "Gems: |cffff4040" .. gemCount .. "/" .. socketCount
                    .. " (" .. missingGemCount .. " missing)|r")
            end
        end
        tooltip:AddLine(TOOLTIP_DETAIL_INDENT .. "iLvl: " .. itemLevel)

        local equippedScore, targetSlot = GetEquippedComparisonScore(itemEquipLoc)
        if equippedScore then
            local currentTotalScore = CalculateGearScoreAndAverageItemLevel("player")
            local itemScore = score * GetPlayerSlotWeight(targetSlot)
            local scoreDifference = itemScore - equippedScore
            local newTotalScore = currentTotalScore + scoreDifference

            tooltip:AddLine(TOOLTIP_DETAIL_INDENT .. "Equipped: " .. floor(equippedScore) .. " GS")
            if scoreDifference > 0 then
                tooltip:AddLine(TOOLTIP_DETAIL_INDENT .. "Upgrade: |cff00ff00+" .. floor(scoreDifference) .. " GS|r")
            elseif scoreDifference < 0 then
                tooltip:AddLine(TOOLTIP_DETAIL_INDENT .. "Loss: |cffff4040" .. floor(scoreDifference) .. " GS|r")
            else
                tooltip:AddLine(TOOLTIP_DETAIL_INDENT .. "No change: |cff9d9d9d0 GS|r")
            end
            tooltip:AddLine(TOOLTIP_DETAIL_INDENT .. "New total: " .. floor(newTotalScore) .. " GS")
        end
    end
    tooltip:Show()
end
