local UA = UltraAssistant
local Utils, Events, ItemKinds = UA.Utils, UA.Events, UA.ItemKinds

-- Worker (crafting stations)
--   refine:   refines raw materials (backpack and craft bag)
--   deconstruct: weapons / armor / jewelry by the same quality x trait grid as junk, glyphs by quality
--   research: after that, starts the research of the items chosen by the Research module
--   then leaves the station, if wanted
local QUALITY_OFF = -1

local Worker = UA:RegisterModule({
    name = "Worker",
    defaults = {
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
    if item.isResearchReserved then return false end -- it will be researched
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

local steps, stepIndex, hasWorked = {}, 0, false
local isStartingResearch = false
local RunNextStep

local function StopWaiting()
    Events.Unregister("WorkerCraftCompleted", EVENT_CRAFT_COMPLETED)
    Events.Unregister("WorkerResearchStarted", EVENT_SMITHING_TRAIT_RESEARCH_STARTED)
end

local function OnStepDone()
    StopWaiting()
    Events.CallLater("WorkerNextStep", 300, RunNextStep)
end

-- The game is still busy (a big deconstruction can take longer than the timeout): wait for it
local function OnStepTimeout()
    if IsAwaitingCraftingProcessResponse() then
        return Events.CallLater("WorkerNextStep", 500, OnStepTimeout)
    end
    StopWaiting()
    RunNextStep()
end

RunNextStep = function()
    isStartingResearch = false
    if IsAwaitingCraftingProcessResponse() then
        return Events.CallLater("WorkerNextStep", 300, RunNextStep)
    end
    stepIndex = stepIndex + 1
    local step = steps[stepIndex]
    if not step then
        if GetSettings().exitStation and hasWorked then
            Events.CallLater("WorkerExit", 500, function() SCENE_MANAGER:ShowBaseScene() end)
        end
        return
    end
    Events.Register("WorkerCraftCompleted", EVENT_CRAFT_COMPLETED, OnStepDone)
    Events.CallLater("WorkerNextStep", STEP_TIMEOUT_MS, OnStepTimeout)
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
-- Planned only when its turn comes, so it sees the bags as they are after deconstructing.

-- Crafting writs do not hold it back: it needs no materials and only uses items kept for research. It just takes turns
-- with an add-on that crafts the writ at the same time.

local RESEARCH_WAIT_MS = 300
local RESEARCH_MAX_TRIES = 3
local RESEARCH_MAX_WAITS = 50 -- 15 seconds: the "crafting" flag of another add-on can get stuck

local function IsCraftingBusy()
    return IsAwaitingCraftingProcessResponse() or (LibLazyCrafting ~= nil and LibLazyCrafting:IsPerformingCraftProcess() == true)
end

local function StartResearch(entry, try, waits)
    if not UA.Research.IsStillPlanned(entry) then return OnStepDone() end
    if waits < RESEARCH_MAX_WAITS and IsCraftingBusy() then
        return Events.CallLater("WorkerNextStep", RESEARCH_WAIT_MS, function() StartResearch(entry, try, waits + 1) end)
    end
    Events.Register("WorkerResearchStarted", EVENT_SMITHING_TRAIT_RESEARCH_STARTED, function()
        hasWorked = true
        if GetSettings().chat.show then Utils.Print(SI_ULTRAASSISTANT_WORKER_CHAT_RESEARCH, entry.link) end
        OnStepDone()
    end)
    Events.CallLater("WorkerNextStep", STEP_TIMEOUT_MS, function()
        if try < RESEARCH_MAX_TRIES then return StartResearch(entry, try + 1, waits) end
        Utils.Print(SI_ULTRAASSISTANT_WORKER_CHAT_RESEARCH_FAILED, entry.link)
        OnStepDone()
    end)
    isStartingResearch = true
    CallProtected("ResearchSmithingTrait", entry.bagId, entry.slotIndex)
end

-- When a craft ends without items the game alerts "No usable items found", unless its Research tab is open. Research
-- started here runs on any tab, so the game is told that this one makes no items.
local function HookCraftingResults()
    local function OnCraftProcessStarted(craftingResults)
        if isStartingResearch then craftingResults.craftingProcessProducesItems = false end
    end
    if CRAFTING_RESULTS then SecurePostHook(CRAFTING_RESULTS, "StartCraftProcess", OnCraftProcessStarted) end
    if GAMEPAD_CRAFTING_RESULTS then SecurePostHook(GAMEPAD_CRAFTING_RESULTS, "StartCraftProcess", OnCraftProcessStarted) end
end

local function AddResearchStep(craftingType)
    steps[#steps + 1] = function()
        local plan, waiting = UA.Research.GetPlan(craftingType)
        if GetSettings().chat.show then
            if waiting.markOnly > 0 then Utils.Print(SI_ULTRAASSISTANT_WORKER_CHAT_RESEARCH_MARK_ONLY, waiting.markOnly) end
            for index = 1, zo_min(#waiting.busy, 5) do
                local entry = waiting.busy[index]
                Utils.Print(SI_ULTRAASSISTANT_WORKER_CHAT_RESEARCH_BUSY, entry.link, UA.Research.GetWaitText(entry))
            end
        end
        for _, entry in ipairs(plan) do
            steps[#steps + 1] = function()
                -- only the start of the research ends this step, not a craft of another add-on
                Events.Unregister("WorkerCraftCompleted", EVENT_CRAFT_COMPLETED)
                StartResearch(entry, 1, 0)
            end
        end
        OnStepDone()
    end
end

-- Refine and deconstruct (both go through the game's deconstruct message) ----------------------------------------

local function AddMessageStep(entries, chatId)
    for first = 1, #entries, MAX_ITEMS_PER_MESSAGE do
        local chunk = {}
        for index = first, zo_min(first + MAX_ITEMS_PER_MESSAGE - 1, #entries) do chunk[#chunk + 1] = entries[index] end
        steps[#steps + 1] = function()
            PrepareDeconstructMessage()
            local count = 0
            for _, entry in ipairs(chunk) do
                if AddItemToDeconstructMessage(entry.bagId, entry.slotIndex, entry.quantity) then count = count + 1 end
            end
            if count == 0 then return OnStepDone() end
            SendDeconstructMessage()
            hasWorked = true
            if GetSettings().chat.show then Utils.Print(chatId, count) end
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
local function IsWritCraftingTime(isUniversal)
    if isUniversal then return false end
    return Utils.HasCraftingWrit() or (LibLazyCrafting ~= nil and LibLazyCrafting:IsPerformingCraftProcess())
end

local function OnStationOpened(_, craftingType)
    local settings = GetSettings()
    steps, stepIndex, hasWorked = {}, 0, false
    -- universal deconstruction (assistant) has no crafting type of its own, and only deconstructs
    local isUniversal = GetCraftingInteractionMode() == CRAFTING_INTERACTION_MODE_UNIVERSAL_DECONSTRUCTION
    local isSmithing = SMITHING_TYPES[craftingType] and not isUniversal
    local isWritTime = IsWritCraftingTime(isUniversal)
    if isSmithing and UA.Research.IsAutomatic() and settings.chat.show then UA.Research.PrintLeftOut(craftingType) end
    if isSmithing and settings.refine.enabled and not isWritTime then AddRefineSteps(craftingType) end
    if settings.deconstruct.enabled and not isWritTime
            and (isSmithing or isUniversal or craftingType == CRAFTING_TYPE_ENCHANTING) then
        AddDeconstructSteps(craftingType)
    end
    -- research comes last: after the deconstruction, or at once when there is none
    if isSmithing and UA.Research.IsAutomatic() then
        AddResearchStep(craftingType)
    end
    if isWritTime and (settings.refine.enabled or settings.deconstruct.enabled) then
        Utils.Print(SI_ULTRAASSISTANT_WORKER_CHAT_WRITS)
    end
    if #steps > 0 then RunNextStep() end
end

local function OnStationClosed()
    steps, stepIndex = {}, 0
    isStartingResearch = false
    Events.Cancel("WorkerNextStep")
    Events.Cancel("WorkerExit")
    StopWaiting()
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Setup

function Worker.UpdateEventRegistrations()
    local settings = GetSettings()
    local isOn = UA.Research.IsAutomatic() or settings.refine.enabled or settings.deconstruct.enabled
    Events.SetRegistered(isOn, "WorkerStationOpened", EVENT_CRAFTING_STATION_INTERACT, OnStationOpened)
    Events.SetRegistered(isOn, "WorkerStationClosed", EVENT_END_CRAFTING_STATION_INTERACT, OnStationClosed)
end

function Worker:Initialize()
    HookCraftingResults()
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
