local UA = UltraAssistant
local Utils, Events = UA.Utils, UA.Events

-- Loot
--   notifications: unknown recipes, plans, motifs, style pages, scribing items, researchable traits, uncollected set pieces
--   new items:     learn unknown recipes / plans / motifs / style pages / scripts / grimoires, bind uncollected set pieces,
--                  fillet common fish, combine fragments, mark known ones as junk, warn when the backpack runs full
--   auto loot:     loots for you and leaves recipes, scribing items and furnishings behind when they are worth less
--                  than a price you choose (Tamriel Trade Centre)
local Loot = UA:RegisterModule({
    name = "Loot",
    defaults = {
        notify = { recipes = true, motifs = true, stylePages = true, scribing = true, researchable = true, setCollection = true },
        learn = { recipes = false, furnishingPlans = false, motifs = false, stylePages = false, scripts = false, grimoires = false },
        junkKnown = { recipes = false, furnishingPlans = false, motifs = false, stylePages = false, scripts = false, grimoires = false,
                      keepForOtherCharacters = true },
        other = { bindUncollected = false, filletFish = false, combineFragments = false },
        space = { warning = true, threshold = 10 },
        autoLoot = { enabled = false, stealWhenConcealed = true, includePartialEye = true, skipStolenClothes = true, warnDetection = true,
                     closeWindow = true, showLeftBehind = true, gameAutoLootTurnedOff = false },
        priceFilter = { recipes = 0, scribing = 0, furnishings = 0, keepUnknown = true, keepWithoutPrice = true },
        icons = { enabled = true, unknown = true, known = false, setCollection = true, companion = true, size = 24, offsetX = 0 },
    },
})

Loot.CATEGORY_RECIPES = "recipes"
Loot.CATEGORY_SCRIBING = "scribing"
Loot.CATEGORY_FURNISHINGS = "furnishings"

local CATEGORY_BY_ITEM_TYPE = {
    [ITEMTYPE_RECIPE] = Loot.CATEGORY_RECIPES, -- recipes and furnishing plans
    [ITEMTYPE_CRAFTED_ABILITY_SCRIPT] = Loot.CATEGORY_SCRIBING, -- scripts
    [ITEMTYPE_CRAFTED_ABILITY] = Loot.CATEGORY_SCRIBING, -- grimoires
    [ITEMTYPE_FURNISHING] = Loot.CATEGORY_FURNISHINGS,
}

local FISHING_QUEST_ID = 7469 -- while this quest is active, fish are kept
local QUEUE_TICK_MS = 1000

local function GetSettings()
    return UA.settings.Loot
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Knowledge (no other game calls than the "is it known" questions)

-- Learnable kind of an item: "recipes", "furnishingPlans", "motifs", "stylePages", "scripts", "grimoires" or nil
function Loot.GetLearnKind(itemType, specializedItemType)
    if itemType == ITEMTYPE_RECIPE then
        if specializedItemType == SPECIALIZED_ITEMTYPE_RECIPE_PROVISIONING_STANDARD_FOOD
                or specializedItemType == SPECIALIZED_ITEMTYPE_RECIPE_PROVISIONING_STANDARD_DRINK then
            return "recipes"
        end
        return "furnishingPlans"
    end
    if itemType == ITEMTYPE_RACIAL_STYLE_MOTIF then return "motifs" end
    if specializedItemType ~= nil and (specializedItemType == SPECIALIZED_ITEMTYPE_CONTAINER_STYLE_PAGE
            or specializedItemType == SPECIALIZED_ITEMTYPE_COLLECTIBLE_STYLE_PAGE) then
        return "stylePages"
    end
    if itemType == ITEMTYPE_CRAFTED_ABILITY_SCRIPT then return "scripts" end
    if itemType == ITEMTYPE_CRAFTED_ABILITY then return "grimoires" end
end

-- Is the item known? nil when "known" does not apply to it.
function Loot.IsKnown(itemLink, learnKind)
    if learnKind == "recipes" or learnKind == "furnishingPlans" then return IsItemLinkRecipeKnown(itemLink) end
    if learnKind == "motifs" then return IsItemLinkBookKnown(itemLink) end
    if learnKind == "stylePages" then return IsCollectibleUnlocked(GetItemLinkContainerCollectibleId(itemLink)) end
    if learnKind == "scripts" then return IsCraftedAbilityScriptUnlocked(GetItemLinkItemUseReferenceId(itemLink)) end
    if learnKind == "grimoires" then return IsCraftedAbilityUnlocked(GetItemLinkItemUseReferenceId(itemLink)) end
end

local function GetLearnKindOfLink(itemLink)
    local itemType, specializedItemType = GetItemLinkItemType(itemLink)
    return Loot.GetLearnKind(itemType, specializedItemType)
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Auto loot rule (no game calls in here)

-- entry: itemType, armorType, equipType, isQuest, isStolen, isKnown (true/false/nil), price (nil = no price data)
function Loot.ShouldTake(entry, settings, hidden)
    if entry.isStolen and not (settings.autoLoot.stealWhenConcealed and hidden) then return false end
    if entry.isQuest then return true end
    if entry.isStolen and settings.autoLoot.skipStolenClothes then
        if entry.itemType == ITEMTYPE_DISGUISE or entry.itemType == ITEMTYPE_COSTUME then return false end
        if UA.ItemKinds.IsCivilianClothing(entry.itemType, entry.armorType, entry.equipType) then return false end
    end

    local category = CATEGORY_BY_ITEM_TYPE[entry.itemType]
    local minimumPrice = category and settings.priceFilter[category] or 0
    if minimumPrice <= 0 then return true end

    local filter = settings.priceFilter
    if entry.isKnown == false and filter.keepUnknown then return true end
    if entry.price == nil then return filter.keepWithoutPrice end
    return entry.price >= minimumPrice
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Auto loot

local isLootWindowHandled = false

-- HIDDEN = crouched and unseen, STEALTH = invisible (Shadow Cloak, Shadowy Disguise, invisibility potions).
-- Both have a partly open eye too. Never infer safety from crouching alone or from the text, which may still be
-- fading out after detection.
local function CanSteal(auto, state)
    if not auto.stealWhenConcealed then return false end
    state = state or GetUnitStealthState("player")
    return state == STEALTH_STATE_HIDDEN or state == STEALTH_STATE_STEALTH
            or (auto.includePartialEye
                and (state == STEALTH_STATE_HIDDEN_ALMOST_DETECTED or state == STEALTH_STATE_STEALTH_ALMOST_DETECTED))
end

-- Follow the player's detection state, regardless of who is under the reticle.
-- This is not a prediction of who will witness a future Blade of Woe attack.
local warningLabel
local function UpdateStealthWarning(_, unitTag, state)
    if unitTag and unitTag ~= "player" then return end
    state = state or GetUnitStealthState("player")
    local detected = state == STEALTH_STATE_DETECTED
    local risk = state == STEALTH_STATE_HIDDEN_ALMOST_DETECTED or state == STEALTH_STATE_STEALTH_ALMOST_DETECTED
    local hiding = state == STEALTH_STATE_HIDING
    if not GetSettings().autoLoot.warnDetection or not (detected or risk or hiding) then
        if warningLabel then warningLabel:SetHidden(true) end
        return
    end
    if not warningLabel then
        warningLabel = WINDOW_MANAGER:CreateControl(nil, ZO_ReticleContainer, CT_LABEL)
        warningLabel:SetFont("ZoFontWinH3")
        warningLabel:SetAnchor(CENTER, ZO_ReticleContainer, CENTER, 0, -76)
    end
    local message = detected and SI_ULTRAASSISTANT_LOOT_DETECTED
            or (risk and SI_ULTRAASSISTANT_LOOT_WITNESS_RISK or SI_ULTRAASSISTANT_LOOT_HIDING)
    warningLabel:SetText(GetString(message))
    warningLabel:SetHidden(false)
end

-- Keep the initial candidates tied to this window. Never resume after being
-- spotted, even if concealment returns before the next timer fires.
local pending
local function CancelTheft()
    pending = nil
    Events.Cancel("HiddenLoot")
end

local function OnStealthChanged(event, unitTag, state)
    if unitTag ~= "player" then return end
    if not CanSteal(GetSettings().autoLoot, state) then CancelTheft() end
    UpdateStealthWarning(event, unitTag, state)
end

local function TakeNext()
    local auto = GetSettings().autoLoot
    if not pending or not CanSteal(auto) then return CancelTheft() end
    local item = table.remove(pending, 1)
    -- Arm before looting so a synchronous close or detection cancels the timer.
    if #pending > 0 then Events.CallLater("HiddenLoot", 25, TakeNext) else pending = nil end
    if item.currency then
        local amount, stolen = GetLootCurrency(item.currency)
        if stolen > 0 and (auto.enabled or amount == 0) then LootCurrency(item.currency) end
        return
    end
    for i = 1, GetNumLootItems() do
        local id, _, _, _, _, _, _, stolen = GetLootItemInfo(i)
        if id == item.id and stolen and GetLootItemLink(id, LINK_STYLE_BRACKETS) == item.link then
            LootItemById(id)
            return
        end
    end
end

local function LootCurrencies(auto, candidates)
    local stolenLeft = false
    for currencyType = CURT_ITERATION_BEGIN, CURT_ITERATION_END do
        local amount, stolenAmount = GetLootCurrency(currencyType)
        -- LootCurrency cannot select only the unowned part of a mixed amount.
        if stolenAmount ~= 0 then
            stolenLeft = true
            if stolenAmount and stolenAmount > 0 and candidates and (auto.enabled or amount == 0) then
                candidates[#candidates + 1] = { currency = currencyType }
            end
        elseif auto.enabled and amount > 0 then
            LootCurrency(currencyType)
        end
    end
    return stolenLeft
end

local function OnLootUpdated()
    if isLootWindowHandled then return end -- the event comes again after every looted item
    isLootWindowHandled = true

    local settings = GetSettings()
    local auto = settings.autoLoot

    local toTake, leftBehind = {}, {}
    local candidates = CanSteal(auto) and {} or nil
    local isStolenLeft = LootCurrencies(auto, candidates)
    for lootIndex = 1, GetNumLootItems() do
        local lootId, _, _, _, _, _, isQuest, isStolen, lootType = GetLootItemInfo(lootIndex)
        if isStolen ~= false then isStolenLeft = true end
        if (auto.enabled and isStolen == false) or (isStolen == true and candidates) then
            local itemLink = GetLootItemLink(lootId, LINK_STYLE_BRACKETS)
            local itemType, isKnown = ITEMTYPE_NONE, nil
            if lootType == LOOT_TYPE_ITEM then
                itemType = GetItemLinkItemType(itemLink)
                isKnown = Loot.IsKnown(itemLink, GetLearnKindOfLink(itemLink)) -- false must stay false (unknown), not become nil
            end
            local entry = {
                itemType = itemType,
                isQuest = isQuest or lootType == LOOT_TYPE_QUEST_ITEM,
                isStolen = isStolen,
                isKnown = isKnown,
                price = CATEGORY_BY_ITEM_TYPE[itemType] and UA.TTC.GetPrice(itemLink),
            }
            if isStolen and itemType == ITEMTYPE_ARMOR then
                entry.armorType = GetItemLinkArmorType(itemLink)
                entry.equipType = GetItemLinkEquipType(itemLink)
            end
            if Loot.ShouldTake(entry, settings, candidates ~= nil) then
                if isStolen then
                    candidates[#candidates + 1] = { id = lootId, link = itemLink }
                else
                    toTake[#toTake + 1] = lootId
                end
            elseif not isStolen then
                leftBehind[#leftBehind + 1] = { link = itemLink, price = entry.price }
            end
        end
    end

    if candidates and #candidates > 0 then
        pending = candidates
        Events.CallLater("HiddenLoot", 60, TakeNext)
    end
    for _, id in ipairs(toTake) do LootItemById(id) end

    if #leftBehind > 0 and settings.autoLoot.showLeftBehind then
        for _, item in ipairs(leftBehind) do
            if item.price then
                Utils.Print(SI_ULTRAASSISTANT_LOOT_CHAT_LEFT_BEHIND_PRICE, item.link, Utils.FormatGold(zo_round(item.price)))
            else
                Utils.Print(SI_ULTRAASSISTANT_LOOT_CHAT_LEFT_BEHIND, item.link)
            end
        end
    end
    if #leftBehind > 0 and not isStolenLeft and settings.autoLoot.closeWindow then
        EndLooting()
    end
end

local function OnLootClosed()
    CancelTheft()
    isLootWindowHandled = false
end

-- The game's own auto loot takes everything before Ultra Assistant can look at it, so it is turned off
-- while Ultra Assistant's auto loot is on, and turned on again afterwards (only if it was on before).
local function UpdateGameAutoLoot(isOurAutoLootEnabled)
    local autoLoot = GetSettings().autoLoot
    if isOurAutoLootEnabled then
        if GetSetting_Bool(SETTING_TYPE_LOOT, LOOT_SETTING_AUTO_LOOT) then
            SetSetting(SETTING_TYPE_LOOT, LOOT_SETTING_AUTO_LOOT, "false")
            autoLoot.gameAutoLootTurnedOff = true
            Utils.PrintAlways(SI_ULTRAASSISTANT_LOOT_CHAT_GAME_AUTO_LOOT_OFF)
        end
    elseif autoLoot.gameAutoLootTurnedOff then
        SetSetting(SETTING_TYPE_LOOT, LOOT_SETTING_AUTO_LOOT, "true")
        autoLoot.gameAutoLootTurnedOff = false
        Utils.PrintAlways(SI_ULTRAASSISTANT_LOOT_CHAT_GAME_AUTO_LOOT_ON)
    end
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Using items when the moment is right (learning, filleting, combining, binding are not allowed in combat,
-- while mounted or swimming, or with a menu open)

local queue = {} -- list of { bagId, slotIndex, itemId, action }

local function IsHudShowing()
    return SCENE_MANAGER:IsShowing("hud") or SCENE_MANAGER:IsShowing("hudui")
end

local function CanUseItemsNow(action)
    if IsUnitInCombat("player") or IsUnitDead("player") or IsMounted() or IsUnitSwimming("player") or not IsHudShowing() then
        return false
    end
    if action == "combine" then
        return not IsPlayerMoving() and not IsPlayerInAvAWorld() and not IsActiveWorldBattleground()
    end
    return true
end

local function IsFishingQuestActive()
    for questIndex = 1, MAX_JOURNAL_QUESTS do
        if IsValidQuestIndex(questIndex) and GetJournalQuestId(questIndex) == FISHING_QUEST_ID then return true end
    end
    return false
end

local hideBookUntil = 0
local function HideMotifBook()
    Events.Unregister("LootHideBook", EVENT_SHOW_BOOK)
    if GetFrameTimeMilliseconds() > hideBookUntil then return end -- a book the player opened later
    SCENE_MANAGER:ShowBaseScene()
end

local function BindItemSafely(bagId, slotIndex)
    if IsProtectedFunction("BindItem") then
        CallSecureProtected("BindItem", bagId, slotIndex)
    else
        BindItem(bagId, slotIndex)
    end
end

local ProcessQueue

local function RunEntry(entry)
    local bagId, slotIndex = entry.bagId, entry.slotIndex
    if GetItemId(bagId, slotIndex) ~= entry.itemId then return end -- moved or gone
    local itemLink = Utils.GetItemLink(bagId, slotIndex)
    if entry.action == "learn" then
        if Loot.IsKnown(itemLink, GetLearnKindOfLink(itemLink)) then return end
        if GetItemType(bagId, slotIndex) == ITEMTYPE_RACIAL_STYLE_MOTIF then
            Events.Register("LootHideBook", EVENT_SHOW_BOOK, HideMotifBook)
            hideBookUntil = GetFrameTimeMilliseconds() + 3000
        end
        if Utils.UseItem(bagId, slotIndex) then Utils.Print(SI_ULTRAASSISTANT_LOOT_CHAT_LEARNED, itemLink) end
    elseif entry.action == "fillet" then
        if Utils.UseItem(bagId, slotIndex) then Utils.Print(SI_ULTRAASSISTANT_LOOT_CHAT_FILLETED, itemLink) end
    elseif entry.action == "combine" then
        local collectibleId = GetItemLinkContainerCollectibleId(itemLink)
        local combinationId = GetCollectibleReferenceId(collectibleId)
        if CanCombinationFragmentBeUnlocked(collectibleId) and CheckPlayerCanPerformCombinationAndWarn(combinationId) then
            if Utils.UseItem(bagId, slotIndex) then Utils.Print(SI_ULTRAASSISTANT_LOOT_CHAT_COMBINED, itemLink) end
        end
    elseif entry.action == "bind" then
        if not IsItemBound(bagId, slotIndex) then
            BindItemSafely(bagId, slotIndex)
            Utils.Print(SI_ULTRAASSISTANT_LOOT_CHAT_BOUND, itemLink)
        end
    end
end

ProcessQueue = function()
    if #queue == 0 then
        EVENT_MANAGER:UnregisterForUpdate(UA.name .. "_LootQueue")
        return
    end
    -- the first entry that is possible now: e.g. fragments cannot be combined in Cyrodiil, but learning works there
    for index, entry in ipairs(queue) do
        if CanUseItemsNow(entry.action) then
            table.remove(queue, index)
            return RunEntry(entry)
        end
    end
end

local function Enqueue(bagId, slotIndex, action)
    queue[#queue + 1] = { bagId = bagId, slotIndex = slotIndex, itemId = GetItemId(bagId, slotIndex), action = action }
    EVENT_MANAGER:UnregisterForUpdate(UA.name .. "_LootQueue")
    EVENT_MANAGER:RegisterForUpdate(UA.name .. "_LootQueue", QUEUE_TICK_MS, ProcessQueue)
end

-- ---------------------------------------------------------------------------------------------------------------------
-- New items

local NOTIFY_TEXT = {
    recipes = SI_ULTRAASSISTANT_LOOT_CHAT_UNKNOWN_RECIPE, furnishingPlans = SI_ULTRAASSISTANT_LOOT_CHAT_UNKNOWN_RECIPE,
    motifs = SI_ULTRAASSISTANT_LOOT_CHAT_UNKNOWN_MOTIF, stylePages = SI_ULTRAASSISTANT_LOOT_CHAT_UNKNOWN_STYLE_PAGE,
    scripts = SI_ULTRAASSISTANT_LOOT_CHAT_UNKNOWN_SCRIBING, grimoires = SI_ULTRAASSISTANT_LOOT_CHAT_UNKNOWN_SCRIBING,
}
local NOTIFY_SETTING = {
    recipes = "recipes", furnishingPlans = "recipes", motifs = "motifs", stylePages = "stylePages", scripts = "scribing", grimoires = "scribing",
}

local function HandleLearnable(bagId, slotIndex, itemLink, learnKind)
    local settings = GetSettings()
    local isKnown = Loot.IsKnown(itemLink, learnKind)
    if isKnown then
        local isNeededElsewhere = settings.junkKnown.keepForOtherCharacters and UA.CharacterKnowledge.IsNeededByAnotherCharacter(itemLink)
        -- bought, mailed or withdrawn items are there on purpose (the junk rules skip them as well)
        if settings.junkKnown[learnKind] and not isNeededElsewhere and not UA.Junk.IsItemFromExcludedSource()
                and not UA.Junk.IsCrownItem(bagId, slotIndex) and CanItemBeMarkedAsJunk(bagId, slotIndex) and not IsItemJunk(bagId, slotIndex)
                and not IsItemPlayerLocked(bagId, slotIndex) and not UA.FCOIS.IsSellLocked(bagId, slotIndex) then
            SetItemIsJunk(bagId, slotIndex, true)
            Utils.Print(SI_ULTRAASSISTANT_LOOT_CHAT_KNOWN_JUNK, itemLink)
        end
        return
    end
    if settings.learn[learnKind] then
        Enqueue(bagId, slotIndex, "learn")
    elseif settings.notify[NOTIFY_SETTING[learnKind]] then
        Utils.Print(NOTIFY_TEXT[learnKind], itemLink)
    end
end

local lastFreeSlotsWarned

local function CheckBackpackSpace()
    local space = GetSettings().space
    if not space.warning then return end
    local freeSlots = GetNumBagFreeSlots(BAG_BACKPACK)
    if freeSlots <= space.threshold and freeSlots ~= lastFreeSlotsWarned then
        lastFreeSlotsWarned = freeSlots
        Utils.Print(freeSlots == 0 and SI_ULTRAASSISTANT_LOOT_CHAT_BACKPACK_FULL or SI_ULTRAASSISTANT_LOOT_CHAT_BACKPACK_LOW, freeSlots)
    elseif freeSlots > space.threshold then
        lastFreeSlotsWarned = nil
    end
end

local function OnNewItem(_, bagId, slotIndex)
    if GetItemId(bagId, slotIndex) == 0 then return end -- already destroyed by another rule
    local settings = GetSettings()
    local itemLink = Utils.GetItemLink(bagId, slotIndex)
    local itemType, specializedItemType = GetItemType(bagId, slotIndex)
    local learnKind = Loot.GetLearnKind(itemType, specializedItemType)

    if learnKind then
        HandleLearnable(bagId, slotIndex, itemLink, learnKind)
    elseif itemType == ITEMTYPE_WEAPON or itemType == ITEMTYPE_ARMOR then
        local isUncollected = IsItemLinkSetCollectionPiece(itemLink) and not IsItemSetCollectionPieceUnlocked(GetItemLinkItemId(itemLink))
        if isUncollected then
            if settings.other.bindUncollected then
                Enqueue(bagId, slotIndex, "bind")
            elseif settings.notify.setCollection then
                Utils.Print(SI_ULTRAASSISTANT_LOOT_CHAT_SET_COLLECTION, itemLink)
            end
        end
        if settings.notify.researchable and CanItemLinkBeTraitResearched(itemLink) then
            Utils.Print(SI_ULTRAASSISTANT_LOOT_CHAT_RESEARCHABLE, itemLink, GetString("SI_ITEMTRAITTYPE", GetItemLinkTraitInfo(itemLink)))
        end
    elseif itemType == ITEMTYPE_FISH then
        if settings.other.filletFish and GetItemFunctionalQuality(bagId, slotIndex) == ITEM_FUNCTIONAL_QUALITY_NORMAL
                and not IsFishingQuestActive() then
            Enqueue(bagId, slotIndex, "fillet")
        end
    elseif settings.other.combineFragments and GetItemLinkItemUseType(itemLink) == ITEM_USE_TYPE_COMBINATION then
        local collectibleId = GetItemLinkContainerCollectibleId(itemLink)
        if collectibleId ~= 0 and GetCollectibleReferenceId(collectibleId) ~= 0 and not IsCollectibleOwnedByDefId(collectibleId) then
            Enqueue(bagId, slotIndex, "combine")
        end
    end
    CheckBackpackSpace()
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Setup

function Loot.UpdateEventRegistrations()
    local auto = GetSettings().autoLoot
    local isAutoLootOn = auto.enabled or auto.stealWhenConcealed
    if not isAutoLootOn then isLootWindowHandled = false end
    CancelTheft()
    -- Native theft bypasses the filters. Never turn it back on automatically.
    if auto.stealWhenConcealed and GetSetting_Bool(SETTING_TYPE_LOOT, LOOT_SETTING_AUTO_LOOT_STOLEN) then
        SetSetting(SETTING_TYPE_LOOT, LOOT_SETTING_AUTO_LOOT_STOLEN, "0")
    end
    Events.SetRegistered(auto.warnDetection or auto.stealWhenConcealed, "LootStealthWarning", EVENT_STEALTH_STATE_CHANGED, OnStealthChanged)
    Events.SetRegistered(auto.warnDetection, "LootStealthOnLogin", EVENT_PLAYER_ACTIVATED, function() UpdateStealthWarning() end)
    UpdateStealthWarning()
    Events.SetRegistered(isAutoLootOn, "LootUpdated", EVENT_LOOT_UPDATED, OnLootUpdated)
    Events.SetRegistered(isAutoLootOn, "LootClosed", EVENT_LOOT_CLOSED, OnLootClosed)
    Events.Register("LootNewItem", EVENT_INVENTORY_SINGLE_SLOT_UPDATE, OnNewItem,
            REGISTER_FILTER_BAG_ID, BAG_BACKPACK,
            REGISTER_FILTER_INVENTORY_UPDATE_REASON, INVENTORY_UPDATE_REASON_DEFAULT,
            REGISTER_FILTER_IS_NEW_ITEM, true)
end

function Loot:Initialize()
    Loot.UpdateEventRegistrations()
    Loot.Icons.Initialize()
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Settings menu

local LEARN_KINDS = {
    { "recipes", SI_ULTRAASSISTANT_LOOT_KIND_RECIPES }, { "furnishingPlans", SI_ULTRAASSISTANT_LOOT_KIND_PLANS },
    { "motifs", SI_ULTRAASSISTANT_LOOT_KIND_MOTIFS }, { "stylePages", SI_ULTRAASSISTANT_LOOT_KIND_STYLE_PAGES },
    { "scripts", SI_ULTRAASSISTANT_LOOT_KIND_SCRIPTS }, { "grimoires", SI_ULTRAASSISTANT_LOOT_KIND_GRIMOIRES },
}

function Loot:BuildMenu(controls)
    local Menu = UA.Menu
    local bind = Menu.Binder("Loot")
    local autoLootOff = { disabledBy = "autoLoot" }
    local filtersOff = { disabledBy = function()
        local auto = GetSettings().autoLoot
        return not (auto.enabled or auto.stealWhenConcealed)
    end }
    local function PriceSlider(key, nameId)
        return bind.Slider("priceFilter", key, nameId, SI_ULTRAASSISTANT_LOOT_PRICE_TOOLTIP, 0, 100000, 50, filtersOff)
    end
    local list = {
        Menu.Header(SI_ULTRAASSISTANT_LOOT_HEADER_NOTIFY),
        bind.Checkbox("notify", "recipes", SI_ULTRAASSISTANT_LOOT_NOTIFY_RECIPES),
        bind.Checkbox("notify", "motifs", SI_ULTRAASSISTANT_LOOT_NOTIFY_MOTIFS),
        bind.Checkbox("notify", "stylePages", SI_ULTRAASSISTANT_LOOT_NOTIFY_STYLE_PAGES),
        bind.Checkbox("notify", "scribing", SI_ULTRAASSISTANT_LOOT_NOTIFY_SCRIBING),
        bind.Checkbox("notify", "researchable", SI_ULTRAASSISTANT_LOOT_NOTIFY_RESEARCHABLE),
        bind.Checkbox("notify", "setCollection", SI_ULTRAASSISTANT_LOOT_NOTIFY_SET_COLLECTION),
        Menu.Header(SI_ULTRAASSISTANT_LOOT_HEADER_LEARN),
        Menu.Description(SI_ULTRAASSISTANT_LOOT_LEARN_DESCRIPTION),
    }
    for _, kind in ipairs(LEARN_KINDS) do list[#list + 1] = bind.Checkbox("learn", kind[1], kind[2]) end
    list[#list + 1] = Menu.Header(SI_ULTRAASSISTANT_LOOT_HEADER_JUNK_KNOWN)
    list[#list + 1] = Menu.Description(SI_ULTRAASSISTANT_LOOT_JUNK_KNOWN_DESCRIPTION)
    for _, kind in ipairs(LEARN_KINDS) do list[#list + 1] = bind.Checkbox("junkKnown", kind[1], kind[2]) end
    list[#list + 1] = bind.Checkbox("junkKnown", "keepForOtherCharacters", SI_ULTRAASSISTANT_LOOT_KEEP_FOR_OTHERS, SI_ULTRAASSISTANT_LOOT_KEEP_FOR_OTHERS_TOOLTIP,
            { disabledBy = function() return not UA.CharacterKnowledge.IsInstalled() end })

    local rest = {
        Menu.Header(SI_ULTRAASSISTANT_LOOT_HEADER_OTHER),
        bind.Checkbox("other", "bindUncollected", SI_ULTRAASSISTANT_LOOT_BIND, SI_ULTRAASSISTANT_LOOT_BIND_TOOLTIP),
        bind.Checkbox("other", "filletFish", SI_ULTRAASSISTANT_LOOT_FILLET, SI_ULTRAASSISTANT_LOOT_FILLET_TOOLTIP),
        bind.Checkbox("other", "combineFragments", SI_ULTRAASSISTANT_LOOT_COMBINE, SI_ULTRAASSISTANT_LOOT_COMBINE_TOOLTIP),
        Menu.Header(SI_ULTRAASSISTANT_LOOT_HEADER_SPACE),
        bind.Checkbox("space", "warning", SI_ULTRAASSISTANT_LOOT_SPACE_WARNING),
        bind.Slider("space", "threshold", SI_ULTRAASSISTANT_LOOT_SPACE_THRESHOLD, nil, 0, 50, 1, { disabledBy = function() return not GetSettings().space.warning end }),

        Menu.Header(SI_ULTRAASSISTANT_LOOT_HEADER_AUTO_LOOT),
        Menu.Description(SI_ULTRAASSISTANT_LOOT_AUTO_LOOT_DESCRIPTION),
        bind.Checkbox("autoLoot", "enabled", SI_ULTRAASSISTANT_LOOT_AUTO_LOOT_ENABLED, SI_ULTRAASSISTANT_LOOT_AUTO_LOOT_ENABLED_TOOLTIP, {
            onChange = function(isEnabled)
                UpdateGameAutoLoot(isEnabled)
                Loot.UpdateEventRegistrations()
            end,
        }),
        bind.Checkbox("autoLoot", "stealWhenConcealed", SI_ULTRAASSISTANT_LOOT_AUTO_LOOT_STOLEN, SI_ULTRAASSISTANT_LOOT_STEAL_TOOLTIP,
                { onChange = Loot.UpdateEventRegistrations }),
        bind.Checkbox("autoLoot", "includePartialEye", SI_ULTRAASSISTANT_LOOT_PARTLY_OPEN, SI_ULTRAASSISTANT_LOOT_PARTLY_OPEN_TOOLTIP,
                { disabledBy = function() return not GetSettings().autoLoot.stealWhenConcealed end }),
        bind.Checkbox("autoLoot", "skipStolenClothes", SI_ULTRAASSISTANT_LOOT_SKIP_CLOTHES, SI_ULTRAASSISTANT_LOOT_SKIP_CLOTHES_TOOLTIP,
                { disabledBy = function() return not GetSettings().autoLoot.stealWhenConcealed end, onChange = CancelTheft }),
        bind.Checkbox("autoLoot", "warnDetection", SI_ULTRAASSISTANT_LOOT_WARN_DETECTION, SI_ULTRAASSISTANT_LOOT_WARN_DETECTION_TOOLTIP,
                { onChange = Loot.UpdateEventRegistrations }),
        bind.Checkbox("autoLoot", "closeWindow", SI_ULTRAASSISTANT_LOOT_AUTO_LOOT_CLOSE, SI_ULTRAASSISTANT_LOOT_AUTO_LOOT_CLOSE_TOOLTIP, autoLootOff),
        bind.Checkbox("autoLoot", "showLeftBehind", SI_ULTRAASSISTANT_LOOT_AUTO_LOOT_SHOW_LEFT, nil, autoLootOff),

        Menu.Header(SI_ULTRAASSISTANT_LOOT_HEADER_PRICE),
        {
            type = "description",
            text = function()
                return UA.TTC.IsAvailable() and GetString(SI_ULTRAASSISTANT_LOOT_PRICE_DESCRIPTION)
                        or GetString(SI_ULTRAASSISTANT_LOOT_PRICE_NO_TTC)
            end,
            width = "full",
        },
        PriceSlider("recipes", SI_ULTRAASSISTANT_LOOT_PRICE_RECIPES),
        PriceSlider("scribing", SI_ULTRAASSISTANT_LOOT_PRICE_SCRIBING),
        PriceSlider("furnishings", SI_ULTRAASSISTANT_LOOT_PRICE_FURNISHINGS),
        bind.Checkbox("priceFilter", "keepUnknown", SI_ULTRAASSISTANT_LOOT_PRICE_KEEP_UNKNOWN, SI_ULTRAASSISTANT_LOOT_PRICE_KEEP_UNKNOWN_TOOLTIP, filtersOff),
        bind.Checkbox("priceFilter", "keepWithoutPrice", SI_ULTRAASSISTANT_LOOT_PRICE_KEEP_NO_PRICE, SI_ULTRAASSISTANT_LOOT_PRICE_KEEP_NO_PRICE_TOOLTIP, filtersOff),
    }
    for _, control in ipairs(rest) do list[#list + 1] = control end
    if Loot.Icons then Loot.Icons.AddMenuControls(list, bind) end
    Menu.AddSubmenu(controls, SI_ULTRAASSISTANT_LOOT_MENU, list)
end
