-- Event handling
local gearScoreFrame = CreateFrame("Frame")
gearScoreFrame:RegisterEvent("ADDON_LOADED")
gearScoreFrame:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
gearScoreFrame:RegisterEvent("INSPECT_READY")
gearScoreFrame:RegisterEvent("PLAYER_LOGIN")
gearScoreFrame:RegisterEvent("NAME_PLATE_UNIT_ADDED")
gearScoreFrame:RegisterEvent("NAME_PLATE_UNIT_REMOVED")

local inspectUILoaded = false

local function SetupInspectHooks()
    if InspectFrame and not inspectUILoaded then
        inspectUILoaded = true

        GearScoreCalc.EnsureInspectFrame()

        InspectFrame:HookScript("OnHide", GearScoreCalc.OnInspectFrameHide)

        InspectFrame:HookScript("OnShow", function()
            GearScoreCalc.OnInspectFrameShow()
            if type(InspectFrame.unit) == "string" and not GearScoreCalc.IsSecret(InspectFrame.unit) then
                GearScoreCalc.UpdateFrame(inspectScoreFrame, InspectFrame.unit)
            end
        end)
    end
end

gearScoreFrame:SetScript("OnEvent", function(self, event, arg1)
    if event == "ADDON_LOADED" then
        -- InspectFrame only exists once Blizzard's load-on-demand inspect UI is loaded
        if arg1 == "Blizzard_InspectUI" then
            SetupInspectHooks()
        end

    elseif event == "PLAYER_LOGIN" then
        -- Initialize saved variables and restore positions
        GearScoreCalc.InitSavedVars()
        GearScoreCalc.CreateOptionsPanel()

        -- Character frame hook
        CharacterFrame:HookScript("OnShow", function()
            GearScoreCalc.UpdateFrame(scoreFrame, "player")
        end)

        -- Try to setup inspect hooks (in case the inspect UI is already loaded)
        SetupInspectHooks()

    elseif event == "PLAYER_EQUIPMENT_CHANGED" then
        GearScoreCalc.OnPlayerEquipmentChanged()

    elseif event == "NAME_PLATE_UNIT_ADDED" then
        GearScoreCalc.OnNamePlateUnitAdded(arg1)

    elseif event == "NAME_PLATE_UNIT_REMOVED" then
        GearScoreCalc.OnNamePlateUnitRemoved(arg1)

    elseif event == "INSPECT_READY" then
        -- Setup inspect hooks if not done yet (InspectFrame loads on first inspect)
        if not inspectUILoaded then
            SetupInspectHooks()
        end

        C_Timer.After(0.2, function()
            GearScoreCalc.OnInspectReady(arg1)
        end)
    end
end)

-- Returns the tooltip's unit token, or nil if it is missing or secret.
local function GetTooltipUnit(tooltip)
    local ok, _, unit = pcall(tooltip.GetUnit, tooltip)
    if not ok or type(unit) ~= "string" or GearScoreCalc.IsSecret(unit) then
        return nil
    end
    return unit
end

local function OnUnitTooltip(self)
    local initialUnit = GetTooltipUnit(self)
    if initialUnit and GearScoreCalc.SafeUnitCall(UnitIsPlayer, initialUnit) then
        GearScoreCalc.AddSponsorToTooltip(self, initialUnit)

        if InCombatLockdown() then
            return
        end

        local guid = GearScoreCalc.SafeUnitGUID(initialUnit)
        local cachedData = guid and GEAR_SCORE_CACHE[guid]

        lastInspection = initialUnit
        GearScoreCalc.AddGearScoreToTooltip(self, initialUnit)

        if not IS_MANUAL_INSPECT_ACTIVE then
            if not InCombatLockdown() and not cachedData
                and GearScoreCalc.SafeUnitCall(CheckInteractDistance, initialUnit, "1") then
                C_Timer.After(0.2, function()
                    local currentUnit = GetTooltipUnit(self)
                    if currentUnit and currentUnit == initialUnit then
                        pcall(NotifyInspect, currentUnit)
                    end
                end)
            end
        end
    end
end

local function OnItemTooltip(self)
    GearScoreCalc.AppendItemScoreToTooltip(self)
end

-- Tooltip hooks: older clients use the OnTooltipSet* scripts; newer clients
-- (e.g. Forever) removed them in favour of TooltipDataProcessor.
if GameTooltip:HasScript("OnTooltipSetUnit") then
    GameTooltip:HookScript("OnTooltipSetUnit", OnUnitTooltip)
    GameTooltip:HookScript("OnTooltipSetItem", OnItemTooltip)
    ItemRefTooltip:HookScript("OnTooltipSetItem", OnItemTooltip)
elseif TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, function(tooltip)
        if tooltip == GameTooltip then
            OnUnitTooltip(tooltip)
        end
    end)
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip)
        if tooltip == GameTooltip or tooltip == ItemRefTooltip then
            OnItemTooltip(tooltip)
        end
    end)
end

if GameTooltip:HasScript("OnTooltipCleared") then
    GameTooltip:HookScript("OnTooltipCleared", function(self)
        self.gearScoreSponsorUnit = nil
    end)
end
