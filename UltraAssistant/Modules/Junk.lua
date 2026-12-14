local UA = UltraAssistant
local Utils, Events = UA.Utils, UA.Events

-- Junk
--   marks new items as junk by rules (or destroys them, if wanted), keeps a list of items that are
--   always junk ("permanent junk"), sells junk at merchants and stolen junk at fences
local QUALITY_OFF = -1

local Junk = UA:RegisterModule({
    name = "Junk",
    defaults = {
        rules = {
            enabled = true,
            trash = true,
            treasures = false,
            ornate = false,
            weaponsQuality = QUALITY_OFF,
            armorQuality = QUALITY_OFF,
            jewelryQuality = QUALITY_OFF,
            keepSets = true,
            keepResearchable = true,
            keepUncollectedSetPieces = true,
            stolenTrash = true,
            stolenTreasures = false,
        },
        companion = { action = "none", quality = ITEM_DISPLAY_QUALITY_MAGIC },
        permanent = { enabled = true, items = {} }, -- items: [itemId] = item link
        sell = { merchant = true, fence = false },
        destroy = { worthlessJunk = false },
        chat = { showMarked = true },
    },
})

Junk.ACTION_NONE = "none"
Junk.ACTION_JUNK = "junk"
Junk.ACTION_DESTROY = "destroy"

local SELL_DELAY_MS = 150

local function GetSettings()
    return UA.settings.Junk
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Rules (no game calls in here; the facts about the item are collected by GetItemFacts)

local GEAR_QUALITY_SETTING = {
    weapon = "weaponsQuality",
    armor = "armorQuality",
    jewelry = "jewelryQuality",
}

local function IsUpToQuality(quality, threshold)
    return threshold ~= QUALITY_OFF and quality <= threshold
end

-- item: table with itemType, gearType ("weapon"/"armor"/"jewelry"/nil), quality, isStolen, isSet,
--       isCrafted, isLocked, isProtected (FCO ItemSaver), isCompanion, traitInformation,
--       isUncollectedSetPiece, isPermanentJunk, sellValue, isFromExcludedSource
-- Returns Junk.ACTION_JUNK, Junk.ACTION_DESTROY or nil.
function Junk.Evaluate(item, settings)
    if item.isCrafted or item.isLocked or item.isProtected then return nil end
    -- items taken from the bank, mail, guild store or bought back: only the player's own permanent junk list applies
    if item.isFromExcludedSource and not item.isPermanentJunk then return nil end

    local action
    if item.isCompanion then
        local companion = settings.companion
        if companion.action ~= Junk.ACTION_NONE and item.quality <= companion.quality then
            return companion.action
        end
        return nil
    elseif item.isPermanentJunk and settings.permanent.enabled then
        action = Junk.ACTION_JUNK
    elseif settings.rules.enabled then
        local rules = settings.rules
        if item.itemType == ITEMTYPE_TRASH then
            if item.isStolen and rules.stolenTrash or not item.isStolen and rules.trash then action = Junk.ACTION_JUNK end
        elseif item.itemType == ITEMTYPE_TREASURE then
            if item.isStolen and rules.stolenTreasures or not item.isStolen and rules.treasures then action = Junk.ACTION_JUNK end
        elseif item.gearType then
            local isKept = (item.isUncollectedSetPiece and rules.keepUncollectedSetPieces)
                    or (item.isSet and rules.keepSets)
                    or (item.traitInformation == ITEM_TRAIT_INFORMATION_CAN_BE_RESEARCHED and rules.keepResearchable)
            if not isKept then
                if (item.traitInformation == ITEM_TRAIT_INFORMATION_ORNATE and rules.ornate)
                        or IsUpToQuality(item.quality, rules[GEAR_QUALITY_SETTING[item.gearType]]) then
                    action = Junk.ACTION_JUNK
                end
            end
        end
    end

    if action == Junk.ACTION_JUNK and item.sellValue == 0 and settings.destroy.worthlessJunk and not item.isFromExcludedSource then
        return Junk.ACTION_DESTROY
    end
    return action
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Facts about an item in a bag

local function GetGearType(itemType, itemLink)
    if itemType == ITEMTYPE_WEAPON then return "weapon" end
    if itemType == ITEMTYPE_ARMOR then
        local equipType = GetItemLinkEquipType(itemLink)
        if equipType == EQUIP_TYPE_NECK or equipType == EQUIP_TYPE_RING then return "jewelry" end
        return "armor"
    end
end

local function IsItemFromExcludedSource()
    local interaction = GetInteractionType()
    return interaction == INTERACTION_BANK or interaction == INTERACTION_GUILDBANK or interaction == INTERACTION_TRADINGHOUSE
            or interaction == INTERACTION_VENDOR or SCENE_MANAGER:IsShowing("mailInbox") or SCENE_MANAGER:IsShowing("mailGamepad")
end

local function GetItemFacts(bagId, slotIndex)
    local itemLink = Utils.GetItemLink(bagId, slotIndex)
    local itemType = GetItemType(bagId, slotIndex)
    local hasSet = GetItemLinkSetInfo(itemLink)
    return {
        itemType = itemType,
        gearType = GetGearType(itemType, itemLink),
        quality = GetItemLinkDisplayQuality(itemLink),
        isStolen = IsItemStolen(bagId, slotIndex),
        isSet = hasSet,
        isCrafted = IsItemLinkCrafted(itemLink),
        isLocked = IsItemPlayerLocked(bagId, slotIndex),
        isProtected = UA.FCOIS.IsSellLocked(bagId, slotIndex),
        isCompanion = GetItemLinkActorCategory(itemLink) == GAMEPLAY_ACTOR_CATEGORY_COMPANION,
        traitInformation = GetItemTraitInformation(bagId, slotIndex),
        isUncollectedSetPiece = IsItemLinkSetCollectionPiece(itemLink) and not IsItemSetCollectionPieceUnlocked(GetItemLinkItemId(itemLink)),
        isPermanentJunk = GetSettings().permanent.items[GetItemId(bagId, slotIndex)] ~= nil,
        sellValue = GetItemSellValueWithBonuses(bagId, slotIndex),
        isFromExcludedSource = IsItemFromExcludedSource(),
    }, itemLink
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Actions

local function MarkAsJunk(bagId, slotIndex, itemLink)
    if IsItemJunk(bagId, slotIndex) or not CanItemBeMarkedAsJunk(bagId, slotIndex) then return end
    SetItemIsJunk(bagId, slotIndex, true)
    if GetSettings().chat.showMarked then
        Utils.Print(SI_ULTRAASSISTANT_JUNK_CHAT_MARKED, itemLink)
    end
end

local function Destroy(bagId, slotIndex, itemLink)
    if IsItemPlayerLocked(bagId, slotIndex) or UA.FCOIS.IsDestroyLocked(bagId, slotIndex) then return end
    local quantity = GetSlotStackSize(bagId, slotIndex)
    DestroyItem(bagId, slotIndex)
    Utils.Print(SI_ULTRAASSISTANT_JUNK_CHAT_DESTROYED, quantity, itemLink)
end

local function HandleItem(bagId, slotIndex)
    local facts, itemLink = GetItemFacts(bagId, slotIndex)
    local action = Junk.Evaluate(facts, GetSettings())
    if action == Junk.ACTION_JUNK then
        MarkAsJunk(bagId, slotIndex, itemLink)
    elseif action == Junk.ACTION_DESTROY then
        Destroy(bagId, slotIndex, itemLink)
    end
end

local function OnNewItem(_, bagId, slotIndex)
    HandleItem(bagId, slotIndex)
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Permanent junk

local function MarkAllStacksOf(itemId)
    Utils.ForEachSlot(BAG_BACKPACK, function(slotIndex)
        if GetItemId(BAG_BACKPACK, slotIndex) == itemId then
            MarkAsJunk(BAG_BACKPACK, slotIndex, Utils.GetItemLink(BAG_BACKPACK, slotIndex))
        end
    end)
end

-- Adds the item to the list (and marks it everywhere in the backpack), or removes it again.
function Junk.TogglePermanentJunk(bagId, slotIndex)
    local itemId = GetItemId(bagId, slotIndex)
    if itemId == 0 then return end
    local items = GetSettings().permanent.items
    local itemLink = GetItemLink(bagId, slotIndex, LINK_STYLE_DEFAULT)
    if items[itemId] then
        items[itemId] = nil
        Utils.PrintAlways(SI_ULTRAASSISTANT_JUNK_CHAT_PERMANENT_REMOVED, itemLink)
    else
        items[itemId] = itemLink
        Utils.PrintAlways(SI_ULTRAASSISTANT_JUNK_CHAT_PERMANENT_ADDED, itemLink)
        MarkAllStacksOf(itemId)
    end
end

-- Keybinding: the inventory item under the mouse cursor
function Junk.TogglePermanentJunkUnderMouse()
    local bagId, slotIndex = Utils.GetBagAndSlotUnderMouse()
    if bagId and GetItemId(bagId, slotIndex) ~= 0 then
        Junk.TogglePermanentJunk(bagId, slotIndex)
    end
end

function Junk.PrintPermanentJunkList()
    local count = 0
    for _, itemLink in pairs(GetSettings().permanent.items) do
        count = count + 1
        Utils.PrintAlways(SI_ULTRAASSISTANT_JUNK_CHAT_PERMANENT_ENTRY, itemLink)
    end
    if count == 0 then Utils.PrintAlways(SI_ULTRAASSISTANT_JUNK_CHAT_PERMANENT_EMPTY) end
end

function Junk.ClearPermanentJunkList()
    ZO_ClearTable(GetSettings().permanent.items)
    Utils.PrintAlways(SI_ULTRAASSISTANT_JUNK_CHAT_PERMANENT_CLEARED)
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Selling

local soldCount, soldGold = 0, 0

local function OnSellReceipt(_, _, quantity, money)
    soldCount = soldCount + quantity
    soldGold = soldGold + money
    Events.CallLater("JunkSellSummary", 1000, function()
        if soldCount > 0 then
            Utils.Print(SI_ULTRAASSISTANT_JUNK_CHAT_SOLD, soldCount, Utils.FormatGold(soldGold))
        end
        soldCount, soldGold = 0, 0
        Events.Unregister("JunkSellReceipt", EVENT_SELL_RECEIPT)
    end)
end

local function StartSellSummary()
    soldCount, soldGold = 0, 0
    Events.Register("JunkSellReceipt", EVENT_SELL_RECEIPT, OnSellReceipt)
end

-- Sells the given slots one after the other (the server needs a moment between two sales).
local function SellSlots(slots)
    local index = 0
    local function SellNext()
        index = index + 1
        local slotIndex = slots[index]
        if not slotIndex then return end
        if IsItemJunk(BAG_BACKPACK, slotIndex) then
            SellInventoryItem(BAG_BACKPACK, slotIndex, GetSlotStackSize(BAG_BACKPACK, slotIndex))
        end
        Events.CallLater("JunkSellNext", SELL_DELAY_MS, SellNext)
    end
    SellNext()
end

-- Junk slots in the backpack that may be sold (not protected by FCO ItemSaver), stolen or not.
local function GetSellableJunkSlots(stolen)
    local slots, hasProtectedJunk = {}, false
    Utils.ForEachSlot(BAG_BACKPACK, function(slotIndex)
        if IsItemJunk(BAG_BACKPACK, slotIndex) and IsItemStolen(BAG_BACKPACK, slotIndex) == stolen then
            if UA.FCOIS.IsSellLocked(BAG_BACKPACK, slotIndex) then
                hasProtectedJunk = true
            else
                slots[#slots + 1] = slotIndex
            end
        end
    end)
    return slots, hasProtectedJunk
end

function Junk.OnStoreOpened()
    if not GetSettings().sell.merchant then return false end
    local slots, hasProtectedJunk = GetSellableJunkSlots(false)
    if #slots == 0 then return false end

    StartSellSummary()
    if hasProtectedJunk then
        SellSlots(slots)
    else
        SellAllJunk()
    end
    return true
end

local function OnFenceOpened(_, canSell)
    if not canSell or not GetSettings().sell.fence then return end
    local slots = GetSellableJunkSlots(true)
    local totalSells, usedSells = GetFenceSellTransactionInfo()
    local remainingSells = totalSells - usedSells
    if #slots > remainingSells then
        for index = #slots, remainingSells + 1, -1 do slots[index] = nil end
        Utils.Print(SI_ULTRAASSISTANT_JUNK_CHAT_FENCE_LIMIT)
    end
    if #slots > 0 then
        StartSellSummary()
        SellSlots(slots)
    end
end

-- Stops selling when the store or fence window is closed before everything is sold.
function Junk.OnStoreClosed()
    Events.Cancel("JunkSellNext")
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Setup

function Junk.UpdateEventRegistrations()
    -- only brand-new stacks: a stack that grows keeps its junk state anyway
    Events.Register("JunkNewItem", EVENT_INVENTORY_SINGLE_SLOT_UPDATE, OnNewItem,
            REGISTER_FILTER_BAG_ID, BAG_BACKPACK,
            REGISTER_FILTER_INVENTORY_UPDATE_REASON, INVENTORY_UPDATE_REASON_DEFAULT,
            REGISTER_FILTER_IS_NEW_ITEM, true)
    Events.SetRegistered(GetSettings().sell.fence, "JunkFence", EVENT_OPEN_FENCE, OnFenceOpened)
end

function Junk:Initialize()
    Junk.UpdateEventRegistrations()
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Settings menu

function Junk:BuildMenu(controls)
    local Menu = UA.Menu
    local bind = Menu.Binder("Junk")
    local rulesOff = { disabledBy = "rules" }
    local companionNames = {
        GetString(SI_ULTRAASSISTANT_JUNK_COMPANION_ACTION_NONE),
        GetString(SI_ULTRAASSISTANT_JUNK_COMPANION_ACTION_JUNK),
        GetString(SI_ULTRAASSISTANT_JUNK_COMPANION_ACTION_DESTROY),
    }
    local companionValues = { Junk.ACTION_NONE, Junk.ACTION_JUNK, Junk.ACTION_DESTROY }
    local qualityNames, qualityValues = Menu.GetQualityChoices()
    table.remove(qualityNames, 1) -- the companion quality has no "off": the action dropdown turns it off
    table.remove(qualityValues, 1)

    Menu.AddSubmenu(controls, SI_ULTRAASSISTANT_JUNK_MENU, {
        Menu.Header(SI_ULTRAASSISTANT_JUNK_HEADER_RULES),
        bind.Checkbox("rules", "enabled", SI_ULTRAASSISTANT_JUNK_RULES_ENABLED, SI_ULTRAASSISTANT_JUNK_RULES_ENABLED_TOOLTIP),
        bind.Checkbox("rules", "trash", SI_ULTRAASSISTANT_JUNK_RULES_TRASH, nil, rulesOff),
        bind.Checkbox("rules", "treasures", SI_ULTRAASSISTANT_JUNK_RULES_TREASURES, SI_ULTRAASSISTANT_JUNK_RULES_TREASURES_TOOLTIP, rulesOff),
        bind.QualityDropdown("rules", "weaponsQuality", SI_ULTRAASSISTANT_JUNK_RULES_WEAPONS, SI_ULTRAASSISTANT_JUNK_RULES_GEAR_TOOLTIP, rulesOff),
        bind.QualityDropdown("rules", "armorQuality", SI_ULTRAASSISTANT_JUNK_RULES_ARMOR, SI_ULTRAASSISTANT_JUNK_RULES_GEAR_TOOLTIP, rulesOff),
        bind.QualityDropdown("rules", "jewelryQuality", SI_ULTRAASSISTANT_JUNK_RULES_JEWELRY, SI_ULTRAASSISTANT_JUNK_RULES_GEAR_TOOLTIP, rulesOff),
        bind.Checkbox("rules", "ornate", SI_ULTRAASSISTANT_JUNK_RULES_ORNATE, SI_ULTRAASSISTANT_JUNK_RULES_ORNATE_TOOLTIP, rulesOff),

        Menu.Header(SI_ULTRAASSISTANT_JUNK_HEADER_KEEP),
        bind.Checkbox("rules", "keepSets", SI_ULTRAASSISTANT_JUNK_KEEP_SETS, SI_ULTRAASSISTANT_JUNK_KEEP_SETS_TOOLTIP, rulesOff),
        bind.Checkbox("rules", "keepResearchable", SI_ULTRAASSISTANT_JUNK_KEEP_RESEARCHABLE, SI_ULTRAASSISTANT_JUNK_KEEP_RESEARCHABLE_TOOLTIP, rulesOff),
        bind.Checkbox("rules", "keepUncollectedSetPieces", SI_ULTRAASSISTANT_JUNK_KEEP_SET_COLLECTION, SI_ULTRAASSISTANT_JUNK_KEEP_SET_COLLECTION_TOOLTIP, rulesOff),
        Menu.Description(SI_ULTRAASSISTANT_JUNK_KEEP_ALWAYS),

        Menu.Header(SI_ULTRAASSISTANT_JUNK_HEADER_STOLEN),
        bind.Checkbox("rules", "stolenTrash", SI_ULTRAASSISTANT_JUNK_STOLEN_TRASH, nil, rulesOff),
        bind.Checkbox("rules", "stolenTreasures", SI_ULTRAASSISTANT_JUNK_STOLEN_TREASURES, SI_ULTRAASSISTANT_JUNK_STOLEN_TREASURES_TOOLTIP, rulesOff),

        Menu.Header(SI_ULTRAASSISTANT_JUNK_HEADER_COMPANION),
        bind.Dropdown("companion", "action", SI_ULTRAASSISTANT_JUNK_COMPANION_ACTION, SI_ULTRAASSISTANT_JUNK_COMPANION_ACTION_TOOLTIP, companionNames, companionValues),
        bind.Dropdown("companion", "quality", SI_ULTRAASSISTANT_JUNK_COMPANION_QUALITY, nil, qualityNames, qualityValues,
                { disabledBy = function() return GetSettings().companion.action == Junk.ACTION_NONE end }),

        Menu.Header(SI_ULTRAASSISTANT_JUNK_HEADER_PERMANENT),
        Menu.Description(SI_ULTRAASSISTANT_JUNK_PERMANENT_DESCRIPTION),
        bind.Checkbox("permanent", "enabled", SI_ULTRAASSISTANT_JUNK_PERMANENT_ENABLED),
        {
            type = "button",
            name = GetString(SI_ULTRAASSISTANT_JUNK_PERMANENT_SHOW),
            func = Junk.PrintPermanentJunkList,
            width = "half",
        },
        {
            type = "button",
            name = GetString(SI_ULTRAASSISTANT_JUNK_PERMANENT_CLEAR),
            func = Junk.ClearPermanentJunkList,
            isDangerous = true,
            warning = GetString(SI_ULTRAASSISTANT_JUNK_PERMANENT_CLEAR_WARNING),
            width = "half",
        },

        Menu.Header(SI_ULTRAASSISTANT_JUNK_HEADER_SELL),
        bind.Checkbox("sell", "merchant", SI_ULTRAASSISTANT_JUNK_SELL_MERCHANT, SI_ULTRAASSISTANT_JUNK_SELL_MERCHANT_TOOLTIP),
        bind.Checkbox("sell", "fence", SI_ULTRAASSISTANT_JUNK_SELL_FENCE, SI_ULTRAASSISTANT_JUNK_SELL_FENCE_TOOLTIP, { onChange = Junk.UpdateEventRegistrations }),

        Menu.Header(SI_ULTRAASSISTANT_JUNK_HEADER_DESTROY),
        bind.Checkbox("destroy", "worthlessJunk", SI_ULTRAASSISTANT_JUNK_DESTROY_WORTHLESS, SI_ULTRAASSISTANT_JUNK_DESTROY_WORTHLESS_TOOLTIP,
                { warningId = SI_ULTRAASSISTANT_JUNK_DESTROY_WARNING }),

        Menu.Header(SI_ULTRAASSISTANT_JUNK_HEADER_CHAT),
        bind.Checkbox("chat", "showMarked", SI_ULTRAASSISTANT_JUNK_CHAT_SHOW_MARKED),
    })
end
