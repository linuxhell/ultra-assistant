local UA = UltraAssistant
local Utils, Events = UA.Utils, UA.Events

-- Junk
--   marks new items as junk by detailed rules (separately for stolen and not stolen items), keeps a list
--   of items that are always junk ("permanent junk"), sells junk at merchants and stolen junk at fences,
--   and can destroy junk instead of marking it (by value and quality)
local QUALITY_OFF = -1

local function GearDefaults()
    return {
        weapons = { noTrait = QUALITY_OFF, withTrait = QUALITY_OFF },
        armor = { noTrait = QUALITY_OFF, withTrait = QUALITY_OFF },
        jewelry = { noTrait = QUALITY_OFF, withTrait = QUALITY_OFF },
    }
end

local function RuleGroupDefaults(isStolen)
    local group = GearDefaults()
    group.trash = true
    group.treasures = false
    group.ornate = false
    group.intricate = false
    group.glyphs = QUALITY_OFF
    if isStolen then
        group.categories = {
            materials = false, boosters = false, runes = false, glyphs = false, furnishings = false, soulGems = false,
            lockpicks = false, tools = false, trophies = false, containers = false, recipes = false, motifs = false,
            potions = false, foodAndDrinks = false, ingredients = false, lures = false,
        }
    end
    return group
end

local Junk = UA:RegisterModule({
    name = "Junk",
    defaults = {
        rules = {
            enabled = true,
            notStolen = RuleGroupDefaults(false),
            stolen = RuleGroupDefaults(true),
            keepSets = true,
            keepResearchable = true,
            keepUncollectedSetPieces = true,
        },
        companion = { action = "none", quality = ITEM_DISPLAY_QUALITY_MAGIC },
        permanent = { enabled = true, items = {} }, -- items: [itemId] = item link
        sell = { merchant = true, fence = false },
        destroy = {
            junk = { enabled = false, maxValue = 0, maxQuality = ITEM_DISPLAY_QUALITY_NORMAL },
            stolen = { enabled = false, maxValue = 0, maxQuality = ITEM_DISPLAY_QUALITY_NORMAL },
        },
        keys = { destroyMaxQuality = ITEM_DISPLAY_QUALITY_NORMAL },
        chat = { showMarked = true },
    },
})

Junk.ACTION_NONE = "none"
Junk.ACTION_JUNK = "junk"
Junk.ACTION_DESTROY = "destroy"

local SELL_DELAY_MS = 150

-- item type -> category of "other stolen items"
local STOLEN_CATEGORY_BY_ITEM_TYPE = {}
local function AddCategory(category, ...)
    for _, itemType in ipairs({ ... }) do STOLEN_CATEGORY_BY_ITEM_TYPE[itemType] = category end
end
AddCategory("materials", ITEMTYPE_RAW_MATERIAL, ITEMTYPE_BLACKSMITHING_MATERIAL, ITEMTYPE_BLACKSMITHING_RAW_MATERIAL,
        ITEMTYPE_CLOTHIER_MATERIAL, ITEMTYPE_CLOTHIER_RAW_MATERIAL, ITEMTYPE_WOODWORKING_MATERIAL, ITEMTYPE_WOODWORKING_RAW_MATERIAL,
        ITEMTYPE_JEWELRYCRAFTING_MATERIAL, ITEMTYPE_JEWELRYCRAFTING_RAW_MATERIAL, ITEMTYPE_STYLE_MATERIAL, ITEMTYPE_ARMOR_TRAIT,
        ITEMTYPE_WEAPON_TRAIT, ITEMTYPE_JEWELRY_TRAIT, ITEMTYPE_JEWELRY_RAW_TRAIT, ITEMTYPE_REAGENT, ITEMTYPE_POTION_BASE,
        ITEMTYPE_POISON_BASE, ITEMTYPE_FURNISHING_MATERIAL)
AddCategory("boosters", ITEMTYPE_BLACKSMITHING_BOOSTER, ITEMTYPE_CLOTHIER_BOOSTER, ITEMTYPE_WOODWORKING_BOOSTER,
        ITEMTYPE_JEWELRYCRAFTING_BOOSTER, ITEMTYPE_JEWELRYCRAFTING_RAW_BOOSTER)
AddCategory("runes", ITEMTYPE_ENCHANTING_RUNE_ASPECT, ITEMTYPE_ENCHANTING_RUNE_ESSENCE, ITEMTYPE_ENCHANTING_RUNE_POTENCY)
AddCategory("glyphs", ITEMTYPE_GLYPH_ARMOR, ITEMTYPE_GLYPH_JEWELRY, ITEMTYPE_GLYPH_WEAPON)
AddCategory("furnishings", ITEMTYPE_FURNISHING)
AddCategory("soulGems", ITEMTYPE_SOUL_GEM)
AddCategory("lockpicks", ITEMTYPE_LOCKPICK)
AddCategory("tools", ITEMTYPE_TOOL)
AddCategory("trophies", ITEMTYPE_TROPHY)
AddCategory("containers", ITEMTYPE_CONTAINER, ITEMTYPE_CONTAINER_STACKABLE)
AddCategory("recipes", ITEMTYPE_RECIPE)
AddCategory("motifs", ITEMTYPE_RACIAL_STYLE_MOTIF)
AddCategory("potions", ITEMTYPE_POTION, ITEMTYPE_POISON)
AddCategory("foodAndDrinks", ITEMTYPE_FOOD, ITEMTYPE_DRINK)
AddCategory("ingredients", ITEMTYPE_INGREDIENT)
AddCategory("lures", ITEMTYPE_LURE)
Junk.STOLEN_CATEGORY_BY_ITEM_TYPE = STOLEN_CATEGORY_BY_ITEM_TYPE

local IS_GLYPH = { [ITEMTYPE_GLYPH_ARMOR] = true, [ITEMTYPE_GLYPH_JEWELRY] = true, [ITEMTYPE_GLYPH_WEAPON] = true }
local GEAR_GROUP_KEY = { weapon = "weapons", armor = "armor", jewelry = "jewelry" }

local function GetSettings()
    return UA.settings.Junk
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Rules (no game calls in here; the facts about the item are collected by GetItemFacts)

local function IsUpToQuality(quality, threshold)
    return threshold ~= QUALITY_OFF and quality <= threshold
end

local function EvaluateGear(item, group, rules)
    local isKept = (item.isUncollectedSetPiece and rules.keepUncollectedSetPieces)
            or (item.isSet and rules.keepSets)
            or (item.traitInformation == ITEM_TRAIT_INFORMATION_CAN_BE_RESEARCHED and rules.keepResearchable)
    if isKept then return false end
    if item.traitInformation == ITEM_TRAIT_INFORMATION_ORNATE and group.ornate then return true end
    if item.traitInformation == ITEM_TRAIT_INFORMATION_INTRICATE and group.intricate then return true end
    local thresholds = group[GEAR_GROUP_KEY[item.gearType]]
    return IsUpToQuality(item.quality, item.hasTrait and thresholds.withTrait or thresholds.noTrait)
end

local function EvaluateRules(item, rules)
    local group = item.isStolen and rules.stolen or rules.notStolen
    if item.itemType == ITEMTYPE_TRASH then return group.trash end
    if item.itemType == ITEMTYPE_TREASURE then return group.treasures end
    if item.gearType then return EvaluateGear(item, group, rules) end
    if IS_GLYPH[item.itemType] and IsUpToQuality(item.quality, group.glyphs) then return true end
    if item.isStolen then
        local category = STOLEN_CATEGORY_BY_ITEM_TYPE[item.itemType]
        return category ~= nil and group.categories[category] == true
    end
    return false
end

-- item: table with itemType, gearType ("weapon"/"armor"/"jewelry"/nil), hasTrait, traitInformation, quality,
--       isStolen, isSet, isCrafted, isLocked, isProtected (FCO ItemSaver), isCompanion, isUncollectedSetPiece,
--       isPermanentJunk, sellValue, isFromExcludedSource
-- Returns Junk.ACTION_JUNK, Junk.ACTION_DESTROY or nil.
function Junk.Evaluate(item, settings)
    if item.isCrafted or item.isLocked or item.isProtected then return nil end
    -- items taken from the bank, mail or guild store, or bought: only the player's own permanent junk list applies
    if item.isFromExcludedSource and not item.isPermanentJunk then return nil end

    if item.isCompanion then
        local companion = settings.companion
        if companion.action ~= Junk.ACTION_NONE and item.quality <= companion.quality then
            return companion.action
        end
        return nil
    end

    local isJunk = (item.isPermanentJunk and settings.permanent.enabled)
            or (settings.rules.enabled and EvaluateRules(item, settings.rules))
    if not isJunk then return nil end

    local destroy = item.isStolen and settings.destroy.stolen or settings.destroy.junk
    if destroy.enabled and not item.isFromExcludedSource
            and item.sellValue <= destroy.maxValue and item.quality <= destroy.maxQuality then
        return Junk.ACTION_DESTROY
    end
    return Junk.ACTION_JUNK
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

-- Items the player moves in from the bank, mail, guild store or a crafting station, or buys, are not "found" items.
function Junk.IsItemFromExcludedSource()
    local interaction = GetInteractionType()
    return interaction == INTERACTION_BANK or interaction == INTERACTION_GUILDBANK or interaction == INTERACTION_TRADINGHOUSE
            or interaction == INTERACTION_VENDOR or interaction == INTERACTION_CRAFT
            or SCENE_MANAGER:IsShowing("mailInbox") or SCENE_MANAGER:IsShowing("mailGamepad")
end

local function GetItemFacts(bagId, slotIndex)
    local itemLink = Utils.GetItemLink(bagId, slotIndex)
    local itemType = GetItemType(bagId, slotIndex)
    local hasSet = GetItemLinkSetInfo(itemLink)
    return {
        itemType = itemType,
        gearType = GetGearType(itemType, itemLink),
        hasTrait = GetItemLinkTraitInfo(itemLink) ~= ITEM_TRAIT_TYPE_NONE,
        traitInformation = GetItemTraitInformation(bagId, slotIndex),
        quality = GetItemLinkDisplayQuality(itemLink),
        isStolen = IsItemStolen(bagId, slotIndex),
        isSet = hasSet,
        isCrafted = IsItemLinkCrafted(itemLink),
        isLocked = IsItemPlayerLocked(bagId, slotIndex),
        isProtected = UA.FCOIS.IsSellLocked(bagId, slotIndex),
        isCompanion = GetItemLinkActorCategory(itemLink) == GAMEPLAY_ACTOR_CATEGORY_COMPANION,
        isUncollectedSetPiece = IsItemLinkSetCollectionPiece(itemLink) and not IsItemSetCollectionPieceUnlocked(GetItemLinkItemId(itemLink)),
        isPermanentJunk = GetSettings().permanent.items[GetItemId(bagId, slotIndex)] ~= nil,
        sellValue = GetItemSellValueWithBonuses(bagId, slotIndex),
        isFromExcludedSource = Junk.IsItemFromExcludedSource(),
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

-- Destroys a whole slot unless the item is locked or protected by FCO ItemSaver. Returns true when destroyed.
function Junk.DestroySlot(bagId, slotIndex)
    if IsItemPlayerLocked(bagId, slotIndex) or UA.FCOIS.IsDestroyLocked(bagId, slotIndex) then return false end
    local itemLink = Utils.GetItemLink(bagId, slotIndex)
    local quantity = GetSlotStackSize(bagId, slotIndex)
    DestroyItem(bagId, slotIndex)
    Utils.Print(SI_ULTRAASSISTANT_JUNK_CHAT_DESTROYED, quantity, itemLink)
    return true
end

local function HandleItem(bagId, slotIndex)
    local facts, itemLink = GetItemFacts(bagId, slotIndex)
    local action = Junk.Evaluate(facts, GetSettings())
    if action == Junk.ACTION_JUNK then
        MarkAsJunk(bagId, slotIndex, itemLink)
    elseif action == Junk.ACTION_DESTROY then
        Junk.DestroySlot(bagId, slotIndex)
    end
end

local function OnNewItem(_, bagId, slotIndex)
    -- the slot can already be empty again, e.g. when Banking destroyed the item above a rule's amount first
    if GetItemId(bagId, slotIndex) == 0 then return end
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

function Junk.IsPermanentJunk(bagId, slotIndex)
    return GetSettings().permanent.items[GetItemId(bagId, slotIndex)] ~= nil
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
-- Key bindings (item under the mouse cursor)

local function GetItemUnderMouse()
    local bagId, slotIndex = Utils.GetBagAndSlotUnderMouse()
    if bagId and GetItemId(bagId, slotIndex) ~= 0 then return bagId, slotIndex end
end

function Junk.TogglePermanentJunkUnderMouse()
    local bagId, slotIndex = GetItemUnderMouse()
    if bagId then Junk.TogglePermanentJunk(bagId, slotIndex) end
end

function Junk.ToggleJunkUnderMouse()
    local bagId, slotIndex = GetItemUnderMouse()
    if not bagId or not CanItemBeMarkedAsJunk(bagId, slotIndex) then return end
    SetItemIsJunk(bagId, slotIndex, not IsItemJunk(bagId, slotIndex))
end

-- Only items in the backpack up to the quality chosen in the settings, never locked or protected ones.
function Junk.DestroyUnderMouse()
    local bagId, slotIndex = GetItemUnderMouse()
    if bagId ~= BAG_BACKPACK then return end
    local quality = GetItemLinkDisplayQuality(Utils.GetItemLink(bagId, slotIndex))
    if quality > GetSettings().keys.destroyMaxQuality then
        Utils.PrintAlways(SI_ULTRAASSISTANT_JUNK_CHAT_DESTROY_KEY_QUALITY)
        return
    end
    Junk.DestroySlot(bagId, slotIndex)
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

-- Settings of version 2.0.0 had one set of rules for all items.
local function MigrateSettings(settings)
    local rules = settings.rules
    if rules.trash ~= nil then
        rules.notStolen.trash, rules.notStolen.treasures, rules.notStolen.ornate = rules.trash, rules.treasures, rules.ornate
        rules.stolen.trash, rules.stolen.treasures = rules.stolenTrash, rules.stolenTreasures
        for oldKey, group in pairs({ weaponsQuality = "weapons", armorQuality = "armor", jewelryQuality = "jewelry" }) do
            rules.notStolen[group].noTrait = rules[oldKey]
            rules.notStolen[group].withTrait = rules[oldKey]
            rules[oldKey] = nil
        end
        rules.trash, rules.treasures, rules.ornate, rules.stolenTrash, rules.stolenTreasures, rules.includeSets = nil, nil, nil, nil, nil, nil
    end
    if settings.destroy.worthlessJunk ~= nil then
        settings.destroy.junk.enabled = settings.destroy.worthlessJunk
        settings.destroy.worthlessJunk = nil
    end
end
Junk.MigrateSettings = MigrateSettings

function Junk:Initialize()
    MigrateSettings(GetSettings())
    Junk.UpdateEventRegistrations()
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Settings menu

local STOLEN_CATEGORY_ORDER = {
    { "materials", SI_ULTRAASSISTANT_JUNK_CATEGORY_MATERIALS }, { "boosters", SI_ULTRAASSISTANT_JUNK_CATEGORY_BOOSTERS },
    { "runes", SI_ULTRAASSISTANT_JUNK_CATEGORY_RUNES }, { "glyphs", SI_ULTRAASSISTANT_JUNK_CATEGORY_GLYPHS },
    { "ingredients", SI_ULTRAASSISTANT_JUNK_CATEGORY_INGREDIENTS }, { "potions", SI_ULTRAASSISTANT_JUNK_CATEGORY_POTIONS },
    { "foodAndDrinks", SI_ULTRAASSISTANT_JUNK_CATEGORY_FOOD }, { "recipes", SI_ULTRAASSISTANT_JUNK_CATEGORY_RECIPES },
    { "motifs", SI_ULTRAASSISTANT_JUNK_CATEGORY_MOTIFS }, { "furnishings", SI_ULTRAASSISTANT_JUNK_CATEGORY_FURNISHINGS },
    { "soulGems", SI_ULTRAASSISTANT_JUNK_CATEGORY_SOUL_GEMS }, { "lockpicks", SI_ULTRAASSISTANT_JUNK_CATEGORY_LOCKPICKS },
    { "tools", SI_ULTRAASSISTANT_JUNK_CATEGORY_TOOLS }, { "trophies", SI_ULTRAASSISTANT_JUNK_CATEGORY_TROPHIES },
    { "containers", SI_ULTRAASSISTANT_JUNK_CATEGORY_CONTAINERS }, { "lures", SI_ULTRAASSISTANT_JUNK_CATEGORY_LURES },
}

local function IsRulesOff() return not GetSettings().rules.enabled end

-- Rule controls for one group of rules ("notStolen" or "stolen")
local function AddRuleGroupControls(list, groupKey)
    local Menu = UA.Menu
    local rulesOff = { disabledBy = IsRulesOff }
    local group = Menu.TableBinder(function() return GetSettings().rules[groupKey] end,
            function() return UA.Settings.defaults.Junk.rules[groupKey] end)

    list[#list + 1] = group.Checkbox(nil, "trash", SI_ULTRAASSISTANT_JUNK_RULES_TRASH, nil, rulesOff)
    list[#list + 1] = group.Checkbox(nil, "treasures", SI_ULTRAASSISTANT_JUNK_RULES_TREASURES, nil, rulesOff)
    for _, gear in ipairs({ { "weapons", SI_ULTRAASSISTANT_JUNK_RULES_WEAPONS_NO_TRAIT, SI_ULTRAASSISTANT_JUNK_RULES_WEAPONS_TRAIT },
                            { "armor", SI_ULTRAASSISTANT_JUNK_RULES_ARMOR_NO_TRAIT, SI_ULTRAASSISTANT_JUNK_RULES_ARMOR_TRAIT },
                            { "jewelry", SI_ULTRAASSISTANT_JUNK_RULES_JEWELRY_NO_TRAIT, SI_ULTRAASSISTANT_JUNK_RULES_JEWELRY_TRAIT } }) do
        list[#list + 1] = group.QualityDropdown(gear[1], "noTrait", gear[2], SI_ULTRAASSISTANT_JUNK_RULES_GEAR_TOOLTIP, rulesOff)
        list[#list + 1] = group.QualityDropdown(gear[1], "withTrait", gear[3], SI_ULTRAASSISTANT_JUNK_RULES_GEAR_TOOLTIP, rulesOff)
    end
    list[#list + 1] = group.Checkbox(nil, "ornate", SI_ULTRAASSISTANT_JUNK_RULES_ORNATE, SI_ULTRAASSISTANT_JUNK_RULES_ORNATE_TOOLTIP, rulesOff)
    list[#list + 1] = group.Checkbox(nil, "intricate", SI_ULTRAASSISTANT_JUNK_RULES_INTRICATE, SI_ULTRAASSISTANT_JUNK_RULES_INTRICATE_TOOLTIP, rulesOff)
    list[#list + 1] = group.QualityDropdown(nil, "glyphs", SI_ULTRAASSISTANT_JUNK_RULES_GLYPHS, nil, rulesOff)
end

local function GetQualityChoicesWithoutOff()
    local names, values = UA.Menu.GetQualityChoices()
    table.remove(names, 1)
    table.remove(values, 1)
    return names, values
end

local function AddDestroyControls(list, key, enabledNameId)
    local bind = UA.Menu.Binder("Junk")
    local qualityNames, qualityValues = GetQualityChoicesWithoutOff()
    local isOff = { disabledBy = function() return not GetSettings().destroy[key].enabled end }
    list[#list + 1] = bind.Checkbox({ "destroy", key }, "enabled", enabledNameId, SI_ULTRAASSISTANT_JUNK_DESTROY_ENABLED_TOOLTIP,
            { warningId = SI_ULTRAASSISTANT_JUNK_DESTROY_WARNING })
    list[#list + 1] = bind.Slider({ "destroy", key }, "maxValue", SI_ULTRAASSISTANT_JUNK_DESTROY_MAX_VALUE, SI_ULTRAASSISTANT_JUNK_DESTROY_MAX_VALUE_TOOLTIP, 0, 1000, 1, isOff)
    list[#list + 1] = bind.Dropdown({ "destroy", key }, "maxQuality", SI_ULTRAASSISTANT_JUNK_DESTROY_MAX_QUALITY, nil, qualityNames, qualityValues, isOff)
end

function Junk:BuildMenu(controls)
    local Menu = UA.Menu
    local bind = Menu.Binder("Junk")
    local rulesOff = { disabledBy = IsRulesOff }
    local companionNames = {
        GetString(SI_ULTRAASSISTANT_JUNK_COMPANION_ACTION_NONE),
        GetString(SI_ULTRAASSISTANT_JUNK_COMPANION_ACTION_JUNK),
        GetString(SI_ULTRAASSISTANT_JUNK_COMPANION_ACTION_DESTROY),
    }
    local companionValues = { Junk.ACTION_NONE, Junk.ACTION_JUNK, Junk.ACTION_DESTROY }
    local qualityNames, qualityValues = GetQualityChoicesWithoutOff()

    -- Junk (items that are not stolen)
    local junk = {
        Menu.Header(SI_ULTRAASSISTANT_JUNK_HEADER_RULES),
        bind.Checkbox("rules", "enabled", SI_ULTRAASSISTANT_JUNK_RULES_ENABLED, SI_ULTRAASSISTANT_JUNK_RULES_ENABLED_TOOLTIP),
        Menu.Description(SI_ULTRAASSISTANT_JUNK_RULES_DESCRIPTION),
    }
    AddRuleGroupControls(junk, "notStolen")

    local function Add(control) junk[#junk + 1] = control end
    Add(Menu.Header(SI_ULTRAASSISTANT_JUNK_HEADER_KEEP))
    Add(bind.Checkbox("rules", "keepSets", SI_ULTRAASSISTANT_JUNK_KEEP_SETS, SI_ULTRAASSISTANT_JUNK_KEEP_SETS_TOOLTIP, rulesOff))
    Add(bind.Checkbox("rules", "keepResearchable", SI_ULTRAASSISTANT_JUNK_KEEP_RESEARCHABLE, SI_ULTRAASSISTANT_JUNK_KEEP_RESEARCHABLE_TOOLTIP, rulesOff))
    Add(bind.Checkbox("rules", "keepUncollectedSetPieces", SI_ULTRAASSISTANT_JUNK_KEEP_SET_COLLECTION, SI_ULTRAASSISTANT_JUNK_KEEP_SET_COLLECTION_TOOLTIP, rulesOff))
    Add(Menu.Description(SI_ULTRAASSISTANT_JUNK_KEEP_ALWAYS))

    Add(Menu.Header(SI_ULTRAASSISTANT_JUNK_HEADER_COMPANION))
    Add(bind.Dropdown("companion", "action", SI_ULTRAASSISTANT_JUNK_COMPANION_ACTION, SI_ULTRAASSISTANT_JUNK_COMPANION_ACTION_TOOLTIP, companionNames, companionValues))
    Add(bind.Dropdown("companion", "quality", SI_ULTRAASSISTANT_JUNK_COMPANION_QUALITY, nil, qualityNames, qualityValues,
            { disabledBy = function() return GetSettings().companion.action == Junk.ACTION_NONE end }))

    Add(Menu.Header(SI_ULTRAASSISTANT_JUNK_HEADER_PERMANENT))
    Add(Menu.Description(SI_ULTRAASSISTANT_JUNK_PERMANENT_DESCRIPTION))
    Add(bind.Checkbox("permanent", "enabled", SI_ULTRAASSISTANT_JUNK_PERMANENT_ENABLED))
    Add({ type = "button", name = GetString(SI_ULTRAASSISTANT_JUNK_PERMANENT_SHOW), func = Junk.PrintPermanentJunkList, width = "half" })
    Add({ type = "button", name = GetString(SI_ULTRAASSISTANT_JUNK_PERMANENT_CLEAR), func = Junk.ClearPermanentJunkList,
          isDangerous = true, warning = GetString(SI_ULTRAASSISTANT_JUNK_PERMANENT_CLEAR_WARNING), width = "half" })

    Add(Menu.Header(SI_ULTRAASSISTANT_JUNK_HEADER_SELL))
    Add(bind.Checkbox("sell", "merchant", SI_ULTRAASSISTANT_JUNK_SELL_MERCHANT, SI_ULTRAASSISTANT_JUNK_SELL_MERCHANT_TOOLTIP))

    Add(Menu.Header(SI_ULTRAASSISTANT_JUNK_HEADER_DESTROY))
    AddDestroyControls(junk, "junk", SI_ULTRAASSISTANT_JUNK_DESTROY_JUNK)

    Add(Menu.Header(SI_ULTRAASSISTANT_JUNK_HEADER_KEYS))
    Add(Menu.Description(SI_ULTRAASSISTANT_JUNK_KEYS_DESCRIPTION))
    Add(bind.Dropdown("keys", "destroyMaxQuality", SI_ULTRAASSISTANT_JUNK_KEYS_DESTROY_QUALITY, SI_ULTRAASSISTANT_JUNK_KEYS_DESTROY_QUALITY_TOOLTIP, qualityNames, qualityValues))

    Add(Menu.Header(SI_ULTRAASSISTANT_JUNK_HEADER_CHAT))
    Add(bind.Checkbox("chat", "showMarked", SI_ULTRAASSISTANT_JUNK_CHAT_SHOW_MARKED))
    Menu.AddSubmenu(controls, SI_ULTRAASSISTANT_JUNK_MENU, junk)

    -- Stolen items
    local stolen = {
        Menu.Header(SI_ULTRAASSISTANT_JUNK_HEADER_STOLEN),
        Menu.Description(SI_ULTRAASSISTANT_JUNK_STOLEN_DESCRIPTION),
    }
    AddRuleGroupControls(stolen, "stolen")
    stolen[#stolen + 1] = Menu.Header(SI_ULTRAASSISTANT_JUNK_HEADER_STOLEN_OTHER)
    local categories = Menu.TableBinder(function() return GetSettings().rules.stolen.categories end,
            function() return UA.Settings.defaults.Junk.rules.stolen.categories end)
    for _, entry in ipairs(STOLEN_CATEGORY_ORDER) do
        stolen[#stolen + 1] = categories.Checkbox(nil, entry[1], entry[2], nil, rulesOff)
    end
    stolen[#stolen + 1] = Menu.Header(SI_ULTRAASSISTANT_JUNK_HEADER_FENCE)
    stolen[#stolen + 1] = bind.Checkbox("sell", "fence", SI_ULTRAASSISTANT_JUNK_SELL_FENCE, SI_ULTRAASSISTANT_JUNK_SELL_FENCE_TOOLTIP,
            { onChange = Junk.UpdateEventRegistrations })
    stolen[#stolen + 1] = Menu.Header(SI_ULTRAASSISTANT_JUNK_HEADER_DESTROY_STOLEN)
    AddDestroyControls(stolen, "stolen", SI_ULTRAASSISTANT_JUNK_DESTROY_STOLEN)
    Menu.AddSubmenu(controls, SI_ULTRAASSISTANT_STOLEN_MENU, stolen)
end
