local UA = UltraAssistant
local Utils, Events, ItemKinds = UA.Utils, UA.Events, UA.ItemKinds

-- Worker (crafting stations)
--   research: starts researching traits you do not know, as long as research slots are free
--   refine:   refines raw materials (backpack and craft bag)
--   deconstruct: weapons / armor / jewelry by the same quality x trait grid as junk, glyphs by quality
--   then leaves the station, if wanted
local QUALITY_OFF = -1

local Worker = UA:RegisterModule({
    name = "Worker",
    defaults = {
        research = { enabled = false, skipSets = true },
        refine = { enabled = false, craftBag = true },
        deconstruct = {
            enabled = false,
            gear = { weapons = ItemKinds.NewGrid(), armor = ItemKinds.NewGrid(), jewelry = ItemKinds.NewGrid() },
            ornate = false,
            intricate = true,
            glyphs = QUALITY_OFF,
            keepSets = true,
            keepResearchable = true,
            keepUncollectedSetPieces = true,
            keepCrafted = true,
            includeJunk = true,
            includeBank = false,
        },
        exitStation = false,
        chat = { show = true },
    },
})

local SMITHING_TYPES = {
    [CRAFTING_TYPE_BLACKSMITHING] = true, [CRAFTING_TYPE_CLOTHIER] = true,
    [CRAFTING_TYPE_WOODWORKING] = true, [CRAFTING_TYPE_JEWELRYCRAFTING] = true,
}
local IS_GLYPH = {}
for _, itemType in ipairs({ ITEMTYPE_GLYPH_ARMOR, ITEMTYPE_GLYPH_JEWELRY, ITEMTYPE_GLYPH_WEAPON }) do IS_GLYPH[itemType] = true end
local IS_RAW_MATERIAL = {}
for _, itemType in ipairs({ ITEMTYPE_BLACKSMITHING_RAW_MATERIAL, ITEMTYPE_CLOTHIER_RAW_MATERIAL, ITEMTYPE_WOODWORKING_RAW_MATERIAL,
                            ITEMTYPE_JEWELRYCRAFTING_RAW_MATERIAL, ITEMTYPE_JEWELRYCRAFTING_RAW_BOOSTER, ITEMTYPE_JEWELRY_RAW_TRAIT }) do
    IS_RAW_MATERIAL[itemType] = true
end
local MAX_ITEMS_PER_MESSAGE = 100
local STEP_TIMEOUT_MS = 2500

local function GetSettings()
    return UA.settings.Worker
end

local function CallProtected(functionName, ...)
    if IsProtectedFunction(functionName) then
        return CallSecureProtected(functionName, ...)
    end
    return _G[functionName](...)
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Which items to deconstruct (no game calls in here; item = facts from Junk.GetItemFacts)

function Worker.ShouldDeconstruct(item, settings)
    if item.isLocked or item.isDeconstructionProtected then return false end
    if item.isCrafted and settings.keepCrafted then return false end
    if item.isJunk and not settings.includeJunk then return false end
    if IS_GLYPH[item.itemType] then
        return settings.glyphs ~= QUALITY_OFF and item.quality <= settings.glyphs
    end
    if not item.gearType then return false end
    if UA.Junk.IsGearKept(item, settings) then return false end
    return UA.Junk.MatchesGearRules(item, settings, settings)
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Steps at the station, one after the other (each waits for the game to finish the previous one)

local steps, stepIndex = {}, 0
local RunNextStep

local function OnStepDone()
    Events.Unregister("WorkerCraftCompleted", EVENT_CRAFT_COMPLETED)
    Events.CallLater("WorkerNextStep", 300, RunNextStep)
end

RunNextStep = function()
    stepIndex = stepIndex + 1
    local step = steps[stepIndex]
    if not step then
        if GetSettings().exitStation and stepIndex > 1 then
            Events.CallLater("WorkerExit", 500, function() SCENE_MANAGER:ShowBaseScene() end)
        end
        return
    end
    Events.Register("WorkerCraftCompleted", EVENT_CRAFT_COMPLETED, OnStepDone)
    Events.CallLater("WorkerNextStep", STEP_TIMEOUT_MS, function()
        Events.Unregister("WorkerCraftCompleted", EVENT_CRAFT_COMPLETED)
        RunNextStep()
    end)
    step()
end

local function GetBagsToUse(includeBank)
    local bags = { BAG_BACKPACK }
    if includeBank then
        bags[#bags + 1] = BAG_BANK
        bags[#bags + 1] = BAG_SUBSCRIBER_BANK
    end
    return bags
end

-- Research ---------------------------------------------------------------------------------------------------------

local function GetResearchLineIndex(craftingType, lineName)
    for lineIndex = 1, GetNumSmithingResearchLines(craftingType) do
        if GetSmithingResearchLineInfo(craftingType, lineIndex) == lineName then return lineIndex end
    end
end

local function GetTraitIndex(craftingType, lineIndex, traitType)
    local _, _, numTraits = GetSmithingResearchLineInfo(craftingType, lineIndex)
    for traitIndex = 1, numTraits do
        if GetSmithingResearchLineTraitInfo(craftingType, lineIndex, traitIndex) == traitType then return traitIndex end
    end
end

-- Lines that are researching now, and how many research slots are used
local function GetBusyLines(craftingType)
    local busy, count = {}, 0
    for lineIndex = 1, GetNumSmithingResearchLines(craftingType) do
        local _, _, numTraits = GetSmithingResearchLineInfo(craftingType, lineIndex)
        for traitIndex = 1, numTraits do
            local durationSecs = GetSmithingResearchLineTraitTimes(craftingType, lineIndex, traitIndex)
            if durationSecs then
                busy[lineIndex] = true
                count = count + 1
                break
            end
        end
    end
    return busy, count
end

local function AddResearchSteps(craftingType)
    local settings = GetSettings()
    local busyLines, busyCount = GetBusyLines(craftingType)
    local freeSlots = GetMaxSimultaneousSmithingResearch(craftingType) - busyCount
    if freeSlots <= 0 then return end

    for _, bagId in ipairs(GetBagsToUse(true)) do
        Utils.ForEachSlot(bagId, function(slotIndex)
            if freeSlots <= 0 then return true end
            if GetItemTraitInformation(bagId, slotIndex) ~= ITEM_TRAIT_INFORMATION_CAN_BE_RESEARCHED then return end
            if IsItemPlayerLocked(bagId, slotIndex) or UA.FCOIS.IsLockedAt("IsResearchLocked", bagId, slotIndex) then return end
            if settings.research.skipSets and GetItemLinkSetInfo(GetItemLink(bagId, slotIndex)) then return end
            local itemCraftingType, lineName = GetRearchLineInfoFromRetraitItem(bagId, slotIndex)
            if itemCraftingType ~= craftingType then return end
            local lineIndex = GetResearchLineIndex(craftingType, lineName)
            if not lineIndex or busyLines[lineIndex] then return end
            local traitIndex = GetTraitIndex(craftingType, lineIndex, GetItemTrait(bagId, slotIndex))
            if not traitIndex then return end
            local _, _, isKnown = GetSmithingResearchLineTraitInfo(craftingType, lineIndex, traitIndex)
            if isKnown then return end

            busyLines[lineIndex] = true
            freeSlots = freeSlots - 1
            local itemLink = Utils.GetItemLink(bagId, slotIndex)
            steps[#steps + 1] = function()
                CallProtected("ResearchSmithingTrait", bagId, slotIndex)
                if settings.chat.show then Utils.Print(SI_ULTRAASSISTANT_WORKER_CHAT_RESEARCH, itemLink) end
                OnStepDone() -- research gives no "craft completed" event
            end
        end)
    end
end

-- Refine and deconstruct (both go through the game's deconstruct message) ----------------------------------------

local function AddMessageStep(entries, chatId)
    for first = 1, #entries, MAX_ITEMS_PER_MESSAGE do
        local chunk = {}
        for index = first, zo_min(first + MAX_ITEMS_PER_MESSAGE - 1, #entries) do chunk[#chunk + 1] = entries[index] end
        steps[#steps + 1] = function()
            PrepareDeconstructMessage()
            for _, entry in ipairs(chunk) do AddItemToDeconstructMessage(entry.bagId, entry.slotIndex, entry.quantity) end
            SendDeconstructMessage()
            if GetSettings().chat.show then Utils.Print(chatId, #chunk) end
        end
    end
end

local function AddRefineSteps(craftingType)
    local settings = GetSettings().refine
    local bags = { BAG_BACKPACK }
    if settings.craftBag and HasCraftBagAccess() then bags[#bags + 1] = BAG_VIRTUAL end
    local entries = {}
    local required = GetRequiredSmithingRefinementStackSize()
    for _, bagId in ipairs(bags) do
        Utils.ForEachSlot(bagId, function(slotIndex)
            if not IS_RAW_MATERIAL[GetItemType(bagId, slotIndex)] then return end
            if not CanItemBeSmithingExtractedOrRefined(bagId, slotIndex, craftingType) then return end
            if UA.FCOIS.IsLockedAt("IsRefinementLocked", bagId, slotIndex) then return end
            local quantity = zo_floor(GetSlotStackSize(bagId, slotIndex) / required) * required
            if quantity > 0 then entries[#entries + 1] = { bagId = bagId, slotIndex = slotIndex, quantity = quantity } end
        end)
    end
    AddMessageStep(entries, SI_ULTRAASSISTANT_WORKER_CHAT_REFINED)
end

local function AddDeconstructSteps(craftingType)
    local settings = GetSettings().deconstruct
    local entries = {}
    for _, bagId in ipairs(GetBagsToUse(settings.includeBank)) do
        Utils.ForEachSlot(bagId, function(slotIndex)
            if GetItemId(bagId, slotIndex) == 0 or not CanItemBeDeconstructed(bagId, slotIndex, craftingType) then return end
            local item = UA.Junk.GetItemFacts(bagId, slotIndex)
            item.isJunk = IsItemJunk(bagId, slotIndex)
            item.isDeconstructionProtected = UA.FCOIS.IsLockedAt("IsDeconstructionLocked", bagId, slotIndex)
            if Worker.ShouldDeconstruct(item, settings) then
                entries[#entries + 1] = { bagId = bagId, slotIndex = slotIndex, quantity = GetSlotStackSize(bagId, slotIndex) }
            end
        end)
    end
    AddMessageStep(entries, SI_ULTRAASSISTANT_WORKER_CHAT_DECONSTRUCTED)
end

-- Writ add-ons (Lazy Writ Crafter and others using LibLazyCrafting) craft at the station when it opens; refining and
-- deconstructing at the same time would get in their way (and could take what the writ needs), so both wait until
-- no crafting writ is active. Universal deconstruction is no writ station and always works. Research does not craft.
local function IsWritCraftingTime()
    if GetCraftingInteractionMode() == CRAFTING_INTERACTION_MODE_UNIVERSAL_DECONSTRUCTION then return false end
    return Utils.HasCraftingWrit() or (LibLazyCrafting ~= nil and LibLazyCrafting:IsPerformingCraftProcess())
end

local function OnStationOpened(_, craftingType)
    local settings = GetSettings()
    steps, stepIndex = {}, 0
    local isWritTime = IsWritCraftingTime()
    if SMITHING_TYPES[craftingType] then
        if settings.research.enabled then AddResearchSteps(craftingType) end
        if settings.refine.enabled and not isWritTime then AddRefineSteps(craftingType) end
    end
    if settings.deconstruct.enabled and not isWritTime and (SMITHING_TYPES[craftingType] or craftingType == CRAFTING_TYPE_ENCHANTING) then
        AddDeconstructSteps(craftingType)
    end
    if isWritTime and (settings.refine.enabled or settings.deconstruct.enabled) then
        Utils.Print(SI_ULTRAASSISTANT_WORKER_CHAT_WRITS)
    end
    if #steps > 0 then RunNextStep() end
end

local function OnStationClosed()
    steps, stepIndex = {}, 0
    Events.Cancel("WorkerNextStep")
    Events.Cancel("WorkerExit")
    Events.Unregister("WorkerCraftCompleted", EVENT_CRAFT_COMPLETED)
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Setup

function Worker.UpdateEventRegistrations()
    local settings = GetSettings()
    local isOn = settings.research.enabled or settings.refine.enabled or settings.deconstruct.enabled
    Events.SetRegistered(isOn, "WorkerStationOpened", EVENT_CRAFTING_STATION_INTERACT, OnStationOpened)
    Events.SetRegistered(isOn, "WorkerStationClosed", EVENT_END_CRAFTING_STATION_INTERACT, OnStationClosed)
end

function Worker:Initialize()
    Worker.UpdateEventRegistrations()
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Settings menu

function Worker:BuildMenu(controls)
    local Menu = UA.Menu
    local bind = Menu.Binder("Worker")
    local updateEvents = { onChange = Worker.UpdateEventRegistrations }
    local deconstruct = Menu.TableBinder(function() return GetSettings().deconstruct end, function() return UA.Settings.defaults.Worker.deconstruct end)
    local deconstructOff = { disabledBy = function() return not GetSettings().deconstruct.enabled end }

    local list = {
        Menu.Header(SI_ULTRAASSISTANT_WORKER_HEADER_RESEARCH),
        bind.Checkbox("research", "enabled", SI_ULTRAASSISTANT_WORKER_RESEARCH_ENABLED, SI_ULTRAASSISTANT_WORKER_RESEARCH_TOOLTIP, updateEvents),
        bind.Checkbox("research", "skipSets", SI_ULTRAASSISTANT_WORKER_RESEARCH_SKIP_SETS, nil, { disabledBy = "research" }),
        Menu.Header(SI_ULTRAASSISTANT_WORKER_HEADER_REFINE),
        bind.Checkbox("refine", "enabled", SI_ULTRAASSISTANT_WORKER_REFINE_ENABLED, nil, updateEvents),
        bind.Checkbox("refine", "craftBag", SI_ULTRAASSISTANT_WORKER_REFINE_CRAFT_BAG, nil, { disabledBy = "refine" }),
        Menu.Header(SI_ULTRAASSISTANT_WORKER_HEADER_DECONSTRUCT),
        Menu.Description(SI_ULTRAASSISTANT_WORKER_DECONSTRUCT_DESCRIPTION),
        bind.Checkbox("deconstruct", "enabled", SI_ULTRAASSISTANT_WORKER_DECONSTRUCT_ENABLED, nil, updateEvents),
        deconstruct.QualityDropdown(nil, "glyphs", SI_ULTRAASSISTANT_WORKER_GLYPHS, nil, deconstructOff),
    }
    UA.Junk.AddGearGridControls(list, deconstruct, "weapons", SI_ULTRAASSISTANT_GRID_HEADER_WEAPONS, deconstructOff)
    UA.Junk.AddGearGridControls(list, deconstruct, "armor", SI_ULTRAASSISTANT_GRID_HEADER_ARMOR, deconstructOff)
    UA.Junk.AddGearGridControls(list, deconstruct, "jewelry", SI_ULTRAASSISTANT_GRID_HEADER_JEWELRY, deconstructOff)
    local rest = {
        Menu.Header(SI_ULTRAASSISTANT_GRID_HEADER_TRAITS),
        deconstruct.Checkbox(nil, "ornate", SI_ULTRAASSISTANT_WORKER_ORNATE, nil, deconstructOff),
        deconstruct.Checkbox(nil, "intricate", SI_ULTRAASSISTANT_WORKER_INTRICATE, SI_ULTRAASSISTANT_WORKER_INTRICATE_TOOLTIP, deconstructOff),
        Menu.Header(SI_ULTRAASSISTANT_JUNK_HEADER_KEEP),
        deconstruct.Checkbox(nil, "keepSets", SI_ULTRAASSISTANT_JUNK_KEEP_SETS, nil, deconstructOff),
        deconstruct.Checkbox(nil, "keepResearchable", SI_ULTRAASSISTANT_JUNK_KEEP_RESEARCHABLE, nil, deconstructOff),
        deconstruct.Checkbox(nil, "keepUncollectedSetPieces", SI_ULTRAASSISTANT_JUNK_KEEP_SET_COLLECTION, nil, deconstructOff),
        deconstruct.Checkbox(nil, "keepCrafted", SI_ULTRAASSISTANT_WORKER_KEEP_CRAFTED, nil, deconstructOff),
        deconstruct.Checkbox(nil, "includeJunk", SI_ULTRAASSISTANT_WORKER_INCLUDE_JUNK, SI_ULTRAASSISTANT_WORKER_INCLUDE_JUNK_TOOLTIP, deconstructOff),
        deconstruct.Checkbox(nil, "includeBank", SI_ULTRAASSISTANT_WORKER_INCLUDE_BANK, nil, deconstructOff),
        Menu.Description(SI_ULTRAASSISTANT_WORKER_ALWAYS_KEPT),
        Menu.Header(SI_ULTRAASSISTANT_WORKER_HEADER_STATION),
        bind.Checkbox(nil, "exitStation", SI_ULTRAASSISTANT_WORKER_EXIT, SI_ULTRAASSISTANT_WORKER_EXIT_TOOLTIP),
        bind.Checkbox("chat", "show", SI_ULTRAASSISTANT_WORKER_CHAT_SHOW),
    }
    for _, control in ipairs(rest) do list[#list + 1] = control end
    Menu.AddSubmenu(controls, SI_ULTRAASSISTANT_WORKER_MENU, list)
end
