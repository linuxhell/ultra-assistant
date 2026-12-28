zo_ceil = math.ceil
-- Minimal simulation of the ESO game API used by Ultra Assistant (for tests outside the game).
-- Loaded into a fresh Lua 5.1 state before the add-on files.

local T = {}
_G.T = T
T.chat, T.calls = {}, {}

local function record(name, ...) T.calls[#T.calls + 1] = { name = name, args = { ... } } end
function T.CallsOf(name)
    local list = {}
    for _, call in ipairs(T.calls) do if call.name == name then list[#list + 1] = call.args end end
    return list
end

-- constants ------------------------------------------------------------------------------------------------------------
local nextConstant = 1000
local function const(name) _G[name] = nextConstant; nextConstant = nextConstant + 1 end
for _, name in ipairs({
    "ITEMTYPE_NONE", "ITEMTYPE_TRASH", "ITEMTYPE_TREASURE", "ITEMTYPE_WEAPON", "ITEMTYPE_ARMOR", "ITEMTYPE_RECIPE",
    "ITEMTYPE_RACIAL_STYLE_MOTIF", "ITEMTYPE_CRAFTED_ABILITY_SCRIPT", "ITEMTYPE_CRAFTED_ABILITY", "ITEMTYPE_FURNISHING",
    "ITEMTYPE_DISGUISE", "ITEMTYPE_COSTUME", "ARMORTYPE_NONE", "ARMORTYPE_LIGHT", "ARMORTYPE_HEAVY",
    "EQUIP_TYPE_HAND", "EQUIP_TYPE_FEET", "EQUIP_TYPE_HEAD", "EQUIP_TYPE_LEGS",
    "EQUIP_TYPE_SHOULDERS", "EQUIP_TYPE_WAIST", "EQUIP_TYPE_COSTUME",
    "ITEMTYPE_POTION", "EQUIP_TYPE_NECK", "EQUIP_TYPE_RING", "EQUIP_TYPE_CHEST",
    "ITEM_TRAIT_INFORMATION_NONE", "ITEM_TRAIT_INFORMATION_CAN_BE_RESEARCHED", "ITEM_TRAIT_INFORMATION_ORNATE",
    "GAMEPLAY_ACTOR_CATEGORY_PLAYER", "GAMEPLAY_ACTOR_CATEGORY_COMPANION",
    "INVENTORY_UPDATE_REASON_DEFAULT", "INVENTORY_UPDATE_REASON_DURABILITY_CHANGE", "INVENTORY_UPDATE_REASON_ITEM_CHARGE",
    "REGISTER_FILTER_BAG_ID", "REGISTER_FILTER_INVENTORY_UPDATE_REASON", "REGISTER_FILTER_IS_NEW_ITEM",
    "EVENT_ADD_ON_LOADED", "EVENT_INVENTORY_SINGLE_SLOT_UPDATE", "EVENT_OPEN_STORE", "EVENT_CLOSE_STORE", "EVENT_OPEN_FENCE",
    "EVENT_SELL_RECEIPT", "EVENT_LOOT_UPDATED", "EVENT_LOOT_CLOSED", "EVENT_PLAYER_ALIVE", "EVENT_PLAYER_COMBAT_STATE",
    "INTERACTION_NONE", "INTERACTION_BANK", "INTERACTION_GUILDBANK", "INTERACTION_TRADINGHOUSE", "INTERACTION_VENDOR",
    "LOOT_TYPE_ITEM", "LOOT_TYPE_QUEST_ITEM", "LOOT_TYPE_COLLECTIBLE", "SOUL_GEM_TYPE_FILLED",
    "SETTING_TYPE_LOOT", "LOOT_SETTING_AUTO_LOOT", "LINK_STYLE_DEFAULT", "LINK_STYLE_BRACKETS",
    "ZO_CURRENCY_FORMAT_AMOUNT_ICON", "CURRENCY_LOCATION_CHARACTER", "CURRENCY_LOCATION_BANK", "CURT_NONE",
    "ITEM_TRAIT_INFORMATION_INTRICATE", "ITEM_TRAIT_TYPE_NONE", "INTERACTION_CRAFT",
    "ITEMTYPE_RAW_MATERIAL", "ITEMTYPE_BLACKSMITHING_MATERIAL", "ITEMTYPE_BLACKSMITHING_RAW_MATERIAL", "ITEMTYPE_CLOTHIER_MATERIAL",
    "ITEMTYPE_CLOTHIER_RAW_MATERIAL", "ITEMTYPE_WOODWORKING_MATERIAL", "ITEMTYPE_WOODWORKING_RAW_MATERIAL", "ITEMTYPE_JEWELRYCRAFTING_MATERIAL",
    "ITEMTYPE_JEWELRYCRAFTING_RAW_MATERIAL", "ITEMTYPE_STYLE_MATERIAL", "ITEMTYPE_ARMOR_TRAIT", "ITEMTYPE_WEAPON_TRAIT", "ITEMTYPE_JEWELRY_TRAIT",
    "ITEMTYPE_JEWELRY_RAW_TRAIT", "ITEMTYPE_REAGENT", "ITEMTYPE_POTION_BASE", "ITEMTYPE_POISON_BASE", "ITEMTYPE_FURNISHING_MATERIAL",
    "ITEMTYPE_BLACKSMITHING_BOOSTER", "ITEMTYPE_CLOTHIER_BOOSTER", "ITEMTYPE_WOODWORKING_BOOSTER", "ITEMTYPE_JEWELRYCRAFTING_BOOSTER",
    "ITEMTYPE_JEWELRYCRAFTING_RAW_BOOSTER", "ITEMTYPE_ENCHANTING_RUNE_ASPECT", "ITEMTYPE_ENCHANTING_RUNE_ESSENCE", "ITEMTYPE_ENCHANTING_RUNE_POTENCY",
    "ITEMTYPE_GLYPH_ARMOR", "ITEMTYPE_GLYPH_JEWELRY", "ITEMTYPE_GLYPH_WEAPON", "ITEMTYPE_SOUL_GEM", "ITEMTYPE_LOCKPICK", "ITEMTYPE_TOOL",
    "ITEMTYPE_TROPHY", "ITEMTYPE_CONTAINER", "ITEMTYPE_CONTAINER_STACKABLE", "ITEMTYPE_POISON", "ITEMTYPE_FOOD", "ITEMTYPE_DRINK",
    "ITEMTYPE_INGREDIENT", "ITEMTYPE_LURE",
    "EVENT_OPEN_BANK", "EVENT_CLOSE_BANK", "EVENT_GUILD_BANK_ITEMS_READY", "EVENT_CLOSE_GUILD_BANK", "GUILD_PERMISSION_BANK_DEPOSIT",
    "ZO_COMBOBOX_SUPPRESS_UPDATE", "SI_DIALOG_CANCEL",
}) do const(name) end

-- every other game constant the add-on uses (checked against the game's UI source), one unique number each
for _, name in ipairs({
    "ACTION_NONE",
    "ACTION_TYPE_ITEM",
    "CRAFTING_TYPE_BLACKSMITHING",
    "CRAFTING_TYPE_CLOTHIER",
    "CRAFTING_TYPE_ENCHANTING",
    "CRAFTING_TYPE_JEWELRYCRAFTING",
    "CRAFTING_TYPE_WOODWORKING",
    "CT_TEXTURE",
    "CURRENCY_LOCATION_BANK",
    "CURRENCY_LOCATION_CHARACTER",
    "DIALOG_NEGATIVE",
    "DIALOG_PRIMARY",
    "DL_OVERLAY",
    "EQUIP_TYPE_NECK",
    "EQUIP_TYPE_RING",
    "EVENT_ADD_ON_LOADED",
    "EVENT_CLOSE_BANK",
    "EVENT_CLOSE_GUILD_BANK",
    "EVENT_CLOSE_STORE",
    "EVENT_CRAFTING_STATION_INTERACT",
    "EVENT_INVENTORY_FULL_UPDATE", "EVENT_MAIL_CLOSE_MAILBOX",
    "EVENT_CRAFT_COMPLETED",
    "EVENT_END_CRAFTING_STATION_INTERACT",
    "EVENT_GUILD_BANK_ITEMS_READY",
    "EVENT_INVENTORY_SINGLE_SLOT_UPDATE",
    "EVENT_LOOT_CLOSED",
    "EVENT_LOOT_UPDATED",
    "EVENT_OPEN_BANK",
    "EVENT_OPEN_FENCE",
    "EVENT_OPEN_STORE",
    "EVENT_PLAYER_ACTIVATED",
    "EVENT_PLAYER_ALIVE",
    "EVENT_PLAYER_COMBAT_STATE",
    "EVENT_SELL_RECEIPT",
    "EVENT_SHOW_BOOK",
    "GAMEPLAY_ACTOR_CATEGORY_COMPANION",
    "GUILD_PERMISSION_BANK_DEPOSIT",
    "HOTBAR_CATEGORY_QUICKSLOT_WHEEL",
    "INTERACTION_BANK",
    "INTERACTION_CRAFT",
    "INTERACTION_GUILDBANK",
    "INTERACTION_TRADINGHOUSE",
    "INTERACTION_VENDOR",
    "INTERFACE_COLOR_TYPE_TEXT_COLORS",
    "INTERFACE_TEXT_COLOR_DISABLED",
    "INTERFACE_TEXT_COLOR_NORMAL",
    "INVENTORY_UPDATE_REASON_DEFAULT",
    "INVENTORY_UPDATE_REASON_DURABILITY_CHANGE",
    "INVENTORY_UPDATE_REASON_ITEM_CHARGE",
    "ITEMTYPE_ARMOR",
    "ITEMTYPE_ARMOR_TRAIT",
    "ITEMTYPE_AVA_REPAIR",
    "ITEMTYPE_BLACKSMITHING_BOOSTER",
    "ITEMTYPE_BLACKSMITHING_MATERIAL",
    "ITEMTYPE_BLACKSMITHING_RAW_MATERIAL",
    "ITEMTYPE_CLOTHIER_BOOSTER",
    "ITEMTYPE_CLOTHIER_MATERIAL",
    "ITEMTYPE_CLOTHIER_RAW_MATERIAL",
    "ITEMTYPE_CONSUMABLE_ABILITY",
    "ITEMTYPE_CONTAINER",
    "ITEMTYPE_CONTAINER_CURRENCY",
    "ITEMTYPE_CONTAINER_STACKABLE",
    "ITEMTYPE_CRAFTED_ABILITY",
    "ITEMTYPE_CRAFTED_ABILITY_SCRIPT",
    "ITEMTYPE_CROWN_ITEM",
    "ITEMTYPE_DRINK",
    "ITEMTYPE_ENCHANTING_RUNE_ASPECT",
    "ITEMTYPE_ENCHANTING_RUNE_ESSENCE",
    "ITEMTYPE_ENCHANTING_RUNE_POTENCY",
    "ITEMTYPE_ENCHANTMENT_BOOSTER",
    "ITEMTYPE_FISH",
    "ITEMTYPE_FLAVORING",
    "ITEMTYPE_FOOD",
    "ITEMTYPE_FURNISHING",
    "ITEMTYPE_FURNISHING_MATERIAL",
    "ITEMTYPE_GLYPH_ARMOR",
    "ITEMTYPE_GLYPH_JEWELRY",
    "ITEMTYPE_GLYPH_WEAPON",
    "ITEMTYPE_INGREDIENT",
    "ITEMTYPE_JEWELRYCRAFTING_BOOSTER",
    "ITEMTYPE_JEWELRYCRAFTING_MATERIAL",
    "ITEMTYPE_JEWELRYCRAFTING_RAW_BOOSTER",
    "ITEMTYPE_JEWELRYCRAFTING_RAW_MATERIAL",
    "ITEMTYPE_JEWELRY_RAW_TRAIT",
    "ITEMTYPE_JEWELRY_TRAIT",
    "ITEMTYPE_LOCKPICK",
    "ITEMTYPE_LURE",
    "ITEMTYPE_MASTER_WRIT",
    "ITEMTYPE_NONE",
    "ITEMTYPE_POISON",
    "ITEMTYPE_POISON_BASE",
    "ITEMTYPE_POTION",
    "ITEMTYPE_POTION_BASE",
    "ITEMTYPE_RACIAL_STYLE_MOTIF",
    "ITEMTYPE_RAW_MATERIAL",
    "ITEMTYPE_REAGENT",
    "ITEMTYPE_RECIPE",
    "ITEMTYPE_SIEGE",
    "ITEMTYPE_SOUL_GEM",
    "ITEMTYPE_SPICE",
    "ITEMTYPE_STYLE_MATERIAL",
    "ITEMTYPE_TOOL",
    "ITEMTYPE_TRASH",
    "ITEMTYPE_TREASURE",
    "ITEMTYPE_WEAPON",
    "ITEMTYPE_WEAPON_TRAIT",
    "ITEMTYPE_WOODWORKING_BOOSTER",
    "ITEMTYPE_WOODWORKING_MATERIAL",
    "ITEMTYPE_WOODWORKING_RAW_MATERIAL",
    "ITEM_FUNCTIONAL_QUALITY_NORMAL",
    "ITEM_SELL_INFORMATION_PRIORITY_SELL",
    "ITEM_TRAIT_INFORMATION_CAN_BE_RESEARCHED",
    "ITEM_TRAIT_INFORMATION_INTRICATE",
    "ITEM_TRAIT_INFORMATION_ORNATE",
    "ITEM_TRAIT_TYPE_NONE",
    "ITEM_USE_TYPE_COMBINATION",
    "LINK_STYLE_BRACKETS",
    "LINK_STYLE_DEFAULT",
    "EVENT_STEALTH_STATE_CHANGED", "CT_LABEL", "CENTER", "STEALTH_STATE_STEALTH_ALMOST_DETECTED",
    "LOOT_SETTING_AUTO_LOOT_STOLEN", "STEALTH_STATE_HIDDEN", "STEALTH_STATE_HIDDEN_ALMOST_DETECTED",
    "STEALTH_STATE_HIDING", "STEALTH_STATE_DETECTED", "STEALTH_STATE_NONE", "STEALTH_STATE_STEALTH",
    "LOOT_SETTING_AUTO_LOOT",
    "LOOT_TYPE_ITEM",
    "LOOT_TYPE_QUEST_ITEM",
    "MAX_JOURNAL_QUESTS",
    "REGISTER_FILTER_BAG_ID",
    "SETTING_TYPE_LOOT",
    "SOUL_GEM_TYPE_FILLED",
    "SPECIALIZED_ITEMTYPE_COLLECTIBLE_STYLE_PAGE",
    "SPECIALIZED_ITEMTYPE_CONTAINER_STYLE_PAGE",
    "SPECIALIZED_ITEMTYPE_RECIPE_PROVISIONING_STANDARD_DRINK",
    "SPECIALIZED_ITEMTYPE_RECIPE_PROVISIONING_STANDARD_FOOD",
    "SPECIALIZED_ITEMTYPE_TROPHY_SURVEY_REPORT",
    "SPECIALIZED_ITEMTYPE_TROPHY_TREASURE_MAP",
    "TAG_CATEGORY_TREASURE_TYPE",
    "TEXT_TYPE_NUMERIC_UNSIGNED_INT",
    "ZO_COMBOBOX_SUPPRESS_UPDATE",
    "ZO_CURRENCY_FORMAT_AMOUNT_ICON",
}) do if _G[name] == nil then const(name) end end
ACTION_BAR_UTILITY_BAR_SIZE = 8
ITEM_FUNCTIONAL_QUALITY_NORMAL = 1
const("SPECIALIZED_ITEMTYPE_HOLIDAY_WRIT")
EQUIP_SLOT_POISON, EQUIP_SLOT_BACKUP_POISON = 13, 14
INVENTORY_BACKPACK, INVENTORY_BANK, INVENTORY_HOUSE_BANK, INVENTORY_GUILD_BANK, INVENTORY_CRAFT_BAG = 1, 2, 3, 4, 5
BAG_VIRTUAL = 5
BAG_WORN, BAG_BACKPACK, BAG_BANK, BAG_GUILDBANK, BAG_SUBSCRIBER_BANK = 0, 1, 2, 3, 6
BAG_HOUSE_BANK_ONE, BAG_HOUSE_BANK_TEN = 7, 16
CURT_MONEY, CURT_TELVAR_STONES, CURT_ALLIANCE_POINTS, CURT_WRIT_VOUCHERS = 1, 2, 3, 4
CURT_ITERATION_BEGIN, CURT_ITERATION_END = 1, 4
ITEM_DISPLAY_QUALITY_TRASH, ITEM_DISPLAY_QUALITY_NORMAL, ITEM_DISPLAY_QUALITY_MAGIC = 0, 1, 2
ITEM_DISPLAY_QUALITY_ARCANE, ITEM_DISPLAY_QUALITY_ARTIFACT, ITEM_DISPLAY_QUALITY_LEGENDARY = 3, 4, 5

-- strings ---------------------------------------------------------------------------------------------------------------
T.strings = {}
local nextStringId = 1
function ZO_CreateStringId(name, text)
    assert(rawget(_G, name) == nil, "string defined twice: " .. name)
    _G[name] = nextStringId; T.strings[nextStringId] = text; nextStringId = nextStringId + 1
end
function SafeAddVersion() end
function GetString(id, index)
    if type(id) == "string" then return id .. "_" .. tostring(index) end
    assert(T.strings[id], "unknown string id " .. tostring(id))
    return T.strings[id]
end
function zo_strformat(text, ...)
    local args = { ... }
    return (text:gsub("<<(%d+)>>", function(n) return tostring(args[tonumber(n)]) end))
end
function zo_strlower(s) return s:lower() end
function zo_strtrim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
zo_min, zo_max, zo_floor = math.min, math.max, math.floor
function zo_round(x) return math.floor(x + 0.5) end
function ZO_ClearTable(t) for k in pairs(t) do t[k] = nil end end
function ZO_Currency_Format(amount) return amount .. "g" end
function GetItemQualityColor() return { Colorize = function(_, text) return text end } end

CHAT_ROUTER = { AddSystemMessage = function(_, text) T.chat[#T.chat + 1] = text end }
function T.ChatContains(pattern)
    for _, line in ipairs(T.chat) do if line:find(pattern, 1, true) then return true end end
    return false
end

-- events ---------------------------------------------------------------------------------------------------------------
T.handlers, T.updates = {}, {}
EVENT_MANAGER = {}
function EVENT_MANAGER:RegisterForEvent(namespace, event, callback)
    T.handlers[event] = T.handlers[event] or {}
    assert(T.handlers[event][namespace] == nil, "registered twice: " .. namespace)
    T.handlers[event][namespace] = { callback = callback, filters = {} }
end
function EVENT_MANAGER:UnregisterForEvent(namespace, event)
    if T.handlers[event] then T.handlers[event][namespace] = nil end
end
function EVENT_MANAGER:AddFilterForEvent(namespace, event, ...)
    local handler = assert(T.handlers[event] and T.handlers[event][namespace], "filter before registration")
    local args = { ... }
    assert(#args % 2 == 0, "filters come in pairs")
    for i = 1, #args, 2 do handler.filters[args[i]] = args[i + 1] end
end
function EVENT_MANAGER:RegisterForUpdate(namespace, _, callback) T.updates[namespace] = callback end
function EVENT_MANAGER:UnregisterForUpdate(namespace) T.updates[namespace] = nil end
function T.RunUpdates(rounds)
    for _ = 1, rounds or 50 do
        local pending = {}
        for namespace, callback in pairs(T.updates) do pending[#pending + 1] = callback end
        if #pending == 0 then return end
        for _, callback in ipairs(pending) do callback() end
    end
end
function IsBankOpen() return T.openBank ~= nil end
function GetBankingBag() return T.openBank end
function T.Fire(event, ...)
    if event == EVENT_OPEN_BANK then T.openBank = ... end
    if event == EVENT_CLOSE_BANK then T.openBank = nil end
    local args = { ... }
    for _, handler in pairs(T.handlers[event] or {}) do
        local passes = true
        if event == EVENT_INVENTORY_SINGLE_SLOT_UPDATE then
            local f = handler.filters
            if f[REGISTER_FILTER_BAG_ID] ~= nil and f[REGISTER_FILTER_BAG_ID] ~= args[1] then passes = false end
            if f[REGISTER_FILTER_IS_NEW_ITEM] ~= nil and f[REGISTER_FILTER_IS_NEW_ITEM] ~= args[3] then passes = false end
            if f[REGISTER_FILTER_INVENTORY_UPDATE_REASON] ~= nil and f[REGISTER_FILTER_INVENTORY_UPDATE_REASON] ~= args[5] then passes = false end
        end
        if passes then handler.callback(event, ...) end
    end
end
function T.HandlerCount(event)
    local n = 0
    for _ in pairs(T.handlers[event] or {}) do n = n + 1 end
    return n
end

-- saved variables -------------------------------------------------------------------------------------------------------
local function fill(target, defaults)
    for k, v in pairs(defaults or {}) do
        if type(v) == "table" then
            if type(target[k]) ~= "table" then target[k] = {} end
            fill(target[k], v)
        elseif target[k] == nil then target[k] = v end
    end
    return target
end
local function svTable(name, namespace, profile, key)
    _G[name] = rawget(_G, name) or {}
    local root = _G[name]
    root[profile] = root[profile] or {}
    root[profile]["@account"] = root[profile]["@account"] or {}
    local account = root[profile]["@account"]
    account[key] = account[key] or {}
    account[key][namespace] = account[key][namespace] or {}
    return account[key][namespace]
end
ZO_SavedVars = {}
function ZO_SavedVars:NewAccountWide(name, version, namespace, defaults, profile)
    return fill(svTable(name, namespace, profile, "$AccountWide"), defaults)
end
function ZO_SavedVars:NewCharacterIdSettings(name, version, namespace, defaults, profile)
    return fill(svTable(name, namespace, profile, "8800000001"), defaults)
end
function GetWorldName() return "NA Megaserver" end
function GetDisplayName() return "@tester" end

-- settings menu (LibAddonMenu-2.0) --------------------------------------------------------------------------------------
LibAddonMenu2 = {}
function LibAddonMenu2:RegisterAddonPanel(id, data) T.panel = { id = id, data = data }; return T.panel end
function LibAddonMenu2:RegisterOptionControls(id, controls) T.menuControls = controls end
function LibAddonMenu2:OpenToPanel(panel) T.openedPanel = panel end

-- game state ------------------------------------------------------------------------------------------------------------
T.ResetBags = function()
    T.bags = {}
    for bagId = 0, 17 do T.bags[bagId] = {} end
end
T.ResetBags()
T.gold = 1000
T.interaction = INTERACTION_NONE
T.dead, T.inCombat = false, false
T.gameAutoLoot = true
T.mailOpen = false

function T.Item(item)
    item.itemId = item.itemId or 1
    item.link = item.link or ("|H1:item:" .. item.itemId .. "|h|h")
    item.itemType = item.itemType or ITEMTYPE_TRASH
    item.quality = item.quality or ITEM_DISPLAY_QUALITY_NORMAL
    item.stack = item.stack or 1
    item.sellValue = item.sellValue or 10
    item.trait = item.trait or ITEM_TRAIT_INFORMATION_NONE
    T.links[item.link] = item
    return item
end
T.links = {}
function T.Put(bagId, slotIndex, item) T.bags[bagId][slotIndex] = T.Item(item); return item end
local function slot(bagId, slotIndex) return T.bags[bagId] and T.bags[bagId][slotIndex] end
local function linkItem(link) return T.links[link] or {} end

function ZO_GetNextBagSlotIndex(bagId, slotIndex)
    local nextIndex = slotIndex == nil and 0 or slotIndex + 1
    if nextIndex < 200 then return nextIndex end
end
function GetItemLink(bagId, slotIndex) local s = slot(bagId, slotIndex); return s and s.link or "" end
function GetItemId(bagId, slotIndex) local s = slot(bagId, slotIndex); return s and s.itemId or 0 end
function GetItemType(bagId, slotIndex) local s = slot(bagId, slotIndex); return s and s.itemType or ITEMTYPE_NONE, s and s.specializedType or 0 end
function GetItemUniqueId(bagId, slotIndex) local s = slot(bagId, slotIndex); return s and s.uid or 0 end
function Id64ToString(uid) return tostring(uid) end
function GetSlotStackSize(bagId, slotIndex) local s = slot(bagId, slotIndex); return s and s.stack or 0, s and s.maxStack or 200 end
function IsItemStolen(bagId, slotIndex) local s = slot(bagId, slotIndex); return s and s.stolen or false end
function IsItemJunk(bagId, slotIndex) local s = slot(bagId, slotIndex); return s and s.junk or false end
function CanItemBeMarkedAsJunk(bagId, slotIndex) local s = slot(bagId, slotIndex); return s ~= nil and not s.quest end
function SetItemIsJunk(bagId, slotIndex, isJunk) record("SetItemIsJunk", bagId, slotIndex); slot(bagId, slotIndex).junk = isJunk end
function IsItemPlayerLocked(bagId, slotIndex) local s = slot(bagId, slotIndex); return s and s.locked or false end
function GetItemTraitInformation(bagId, slotIndex) local s = slot(bagId, slotIndex); return s and s.trait or ITEM_TRAIT_INFORMATION_NONE end
function GetItemSellValueWithBonuses(bagId, slotIndex) local s = slot(bagId, slotIndex); return s and s.sellValue or 0 end
function DestroyItem(bagId, slotIndex) record("DestroyItem", bagId, slotIndex); T.bags[bagId][slotIndex] = nil end
function HasAnyJunk() return true end
function SellAllJunk()
    record("SellAllJunk")
    for slotIndex, item in pairs(T.bags[BAG_BACKPACK]) do
        if item.junk and not item.stolen then T.bags[BAG_BACKPACK][slotIndex] = nil; T.gold = T.gold + item.sellValue * item.stack end
    end
end
function SellInventoryItem(bagId, slotIndex, quantity)
    record("SellInventoryItem", bagId, slotIndex, quantity)
    T.bags[bagId][slotIndex] = nil
end
T.fenceSells = { total = 50, used = 0 }
function GetFenceSellTransactionInfo() return T.fenceSells.total, T.fenceSells.used end

function GetItemLinkItemId(link) return linkItem(link).itemId or 0 end
function GetItemLinkItemType(link) return linkItem(link).itemType or ITEMTYPE_NONE, linkItem(link).specializedType or 0 end
function GetItemLinkDisplayQuality(link) return linkItem(link).quality end
function GetItemLinkArmorType(link) return linkItem(link).armorType or ARMORTYPE_NONE end
function GetItemLinkEquipType(link) return linkItem(link).equipType or EQUIP_TYPE_CHEST end
function GetItemLinkSetInfo(link) return linkItem(link).set or false end
function IsItemLinkCrafted(link) return linkItem(link).crafted or false end
function GetItemLinkActorCategory(link) return linkItem(link).companion and GAMEPLAY_ACTOR_CATEGORY_COMPANION or GAMEPLAY_ACTOR_CATEGORY_PLAYER end
function IsItemLinkSetCollectionPiece(link) return linkItem(link).setPiece or false end
function IsItemSetCollectionPieceUnlocked() return false end
function IsItemLinkRecipeKnown(link) return linkItem(link).known or false end
function IsItemLinkBookKnown(link) return linkItem(link).known or false end
function GetItemLinkItemUseReferenceId(link) return linkItem(link).itemId end
T.knownScribing = {}
function IsCraftedAbilityScriptUnlocked(id) return T.knownScribing[id] or false end
function IsCraftedAbilityUnlocked(id) return T.knownScribing[id] or false end
function CanItemLinkBeTraitResearched(link) return linkItem(link).trait == ITEM_TRAIT_INFORMATION_CAN_BE_RESEARCHED end
function GetItemLinkTraitInfo(link) return linkItem(link).traitType or ITEM_TRAIT_TYPE_NONE end

-- repair
function DoesItemHaveDurability(bagId, slotIndex) local s = slot(bagId, slotIndex); return s and s.condition ~= nil end
function GetItemCondition(bagId, slotIndex) return slot(bagId, slotIndex).condition end
function GetItemRepairCost(bagId, slotIndex) return slot(bagId, slotIndex).repairCost or 0 end
function RepairItem(bagId, slotIndex)
    local s = slot(bagId, slotIndex); record("RepairItem", bagId, slotIndex)
    T.gold = T.gold - s.repairCost; s.condition = 100; s.repairCost = 0
end
function CanStoreRepair() return T.storeCanRepair ~= false end
T.currencies = { [CURRENCY_LOCATION_BANK] = {} }
function GetCurrencyAmount(currencyType, location)
    if location == CURRENCY_LOCATION_BANK then return T.currencies[CURRENCY_LOCATION_BANK][currencyType] or 0 end
    if currencyType == CURT_MONEY then return T.gold end
    return T.currencies[currencyType] or 0
end
function DepositCurrencyIntoBank(currencyType, amount) record("DepositCurrencyIntoBank", currencyType, amount) end
function WithdrawCurrencyFromBank(currencyType, amount) record("WithdrawCurrencyFromBank", currencyType, amount) end
function IsItemRepairKit(bagId, slotIndex) local s = slot(bagId, slotIndex); return s and s.kit ~= nil end
function IsItemNonGroupRepairKit(bagId, slotIndex) return slot(bagId, slotIndex).kit ~= "group" end
function IsItemNonCrownRepairKit(bagId, slotIndex) return slot(bagId, slotIndex).kit ~= "crown" end
function RepairItemWithRepairKit(bagId, slotIndex, kitBag, kitSlot)
    record("RepairItemWithRepairKit", bagId, slotIndex, kitBag, kitSlot)
    slot(bagId, slotIndex).condition = 100
    local kit = slot(kitBag, kitSlot); kit.stack = kit.stack - 1
    if kit.stack == 0 then T.bags[kitBag][kitSlot] = nil end
end
function IsItemSoulGem(_, bagId, slotIndex) local s = slot(bagId, slotIndex); return s and s.gem ~= nil end
function IsItemFromCrownStore(bagId, slotIndex) local s = slot(bagId, slotIndex); return s and (s.gem == "crown" or s.crownStore == true) or false end
function IsItemChargeable(bagId, slotIndex) return slot(bagId, slotIndex).maxCharges ~= nil end
function GetChargeInfoForItem(bagId, slotIndex) local s = slot(bagId, slotIndex); return s.charges, s.maxCharges end
function ChargeItemWithSoulGem(bagId, slotIndex, gemBag, gemSlot)
    record("ChargeItemWithSoulGem", bagId, slotIndex, gemBag, gemSlot)
    local s = slot(bagId, slotIndex); s.charges = s.maxCharges
end
function IsUnitDead() return T.dead end
function IsUnitReincarnating() return false end
function IsUnitInCombat() return T.inCombat end

-- store
T.store = {}
function GetNumStoreItems() return #T.store end
function GetStoreItemLink(index) return T.store[index].link end
function GetStoreEntryInfo(index)
    local e = T.store[index]
    if e.ap then return "icon", "name", 1, 0, 0, true, true, 1, nil, CURT_ALLIANCE_POINTS, e.ap end
    return "icon", "name", 1, e.price, 0, true, true, 1, nil, CURT_NONE, 0
end
function GetStoreEntryMaxBuyable() return 100 end
function BuyStoreItem(index, quantity)
    record("BuyStoreItem", index, quantity)
    local e = T.store[index]
    if e.ap then T.currencies[CURT_ALLIANCE_POINTS] = T.currencies[CURT_ALLIANCE_POINTS] - e.ap * quantity
    else T.gold = T.gold - e.price * quantity end
    local item = T.links[e.link]
    T.Put(BAG_BACKPACK, 150 + index, { itemId = item.itemId, link = item.link, itemType = item.itemType, stack = quantity, kit = item.kit })
end

-- loot
T.loot = { items = {}, currency = {} }
function GetNumLootItems() return #T.loot.items end
function GetLootItemInfo(index)
    local e = T.loot.items[index]
    return e.lootId, "name", "icon", 1, 1, 0, e.quest or false, e.stolen or false, e.lootType or LOOT_TYPE_ITEM
end
function GetLootItemLink(lootId)
    for _, e in ipairs(T.loot.items) do if e.lootId == lootId then return e.link end end
end
function GetLootCurrency(currencyType) local c = T.loot.currency[currencyType] or {}; return c[1] or 0, c[2] or 0 end
function LootCurrency(currencyType) record("LootCurrency", currencyType) end
function LootItemById(lootId) record("LootItemById", lootId) end
function EndLooting() record("EndLooting") end
function GetUnitStealthState(unit) assert(unit == "player"); return T.stealth or STEALTH_STATE_NONE end
function GetSetting_Bool(_, key)
    if key == LOOT_SETTING_AUTO_LOOT_STOLEN then return T.gameAutoSteal end
    return T.gameAutoLoot
end
function SetSetting(_, key, value)
    record("SetSetting", value)
    if key == LOOT_SETTING_AUTO_LOOT_STOLEN then T.gameAutoSteal = value == "1" else T.gameAutoLoot = value == "true" end
end

-- TTC (optional add-on)
T.prices = {}
TamrielTradeCentrePrice = {}
function TamrielTradeCentrePrice:GetPriceInfo(link)
    local price = T.prices[link]
    if price then return { SuggestedPrice = price, Avg = price * 2 } end
end

-- misc
function GetInteractionType() return T.interaction end
T.now = 0
function GetFrameTimeMilliseconds() return T.now end
SCENE_MANAGER = {
    IsShowing = function(_, name) return (T.mailOpen and name == "mailInbox") or (T.hud and name == "hud") end,
    ShowBaseScene = function() record("ShowBaseScene") end,
}
function moc() return T.mouseControl end
function ZO_Inventory_GetBagAndIndex(control) return control.bagId, control.slotIndex end
function ReloadUI() record("ReloadUI") end
SLASH_COMMANDS = {}

-- moves between bags (the game confirms them with slot update events)
function FindFirstEmptySlotInBag(bagId)
    local size = T.bagSizes and T.bagSizes[bagId] or 200
    for slotIndex = 0, size - 1 do if T.bags[bagId][slotIndex] == nil then return slotIndex end end
end
function IsProtectedFunction(name) return name == "RequestMoveItem" or name == "TransferToGuildBank" end
function CallSecureProtected(name, ...) _G["T_" .. name](...); return true end -- the game returns true when the call was allowed
local function copyItem(item, stack)
    local copy = {}
    for k, v in pairs(item) do copy[k] = v end
    copy.stack = stack
    return copy
end
function T_RequestMoveItem(sourceBag, sourceSlot, targetBag, targetSlot, quantity)
    record("RequestMoveItem", sourceBag, sourceSlot, targetBag, targetSlot, quantity)
    local source = T.bags[sourceBag][sourceSlot]
    quantity = quantity or source.stack
    local target = T.bags[targetBag][targetSlot]
    if target then target.stack = target.stack + quantity else T.bags[targetBag][targetSlot] = copyItem(source, quantity) end
    source.stack = source.stack - quantity
    if source.stack == 0 then T.bags[sourceBag][sourceSlot] = nil end
    if T.fireMoveEvents then
        T.Fire(EVENT_INVENTORY_SINGLE_SLOT_UPDATE, targetBag, targetSlot, false, 0, INVENTORY_UPDATE_REASON_DEFAULT, quantity)
        T.Fire(EVENT_INVENTORY_SINGLE_SLOT_UPDATE, sourceBag, sourceSlot, false, 0, INVENTORY_UPDATE_REASON_DEFAULT, -quantity)
    end
end
function RequestMoveItem() error("RequestMoveItem is protected") end
function TransferToGuildBank() error("TransferToGuildBank is protected") end
function T_TransferToGuildBank(sourceBag, sourceSlot)
    record("TransferToGuildBank", sourceBag, sourceSlot)
    local source = T.bags[sourceBag][sourceSlot]
    T.bags[BAG_GUILDBANK][FindFirstEmptySlotInBag(BAG_GUILDBANK)] = copyItem(source, source.stack)
    T.bags[sourceBag][sourceSlot] = nil
    if T.fireMoveEvents then
        T.Fire(EVENT_INVENTORY_SINGLE_SLOT_UPDATE, sourceBag, sourceSlot, false, 0, INVENTORY_UPDATE_REASON_DEFAULT, -source.stack)
    end
end
BAG_FURNITURE_VAULT = 17
-- like the game: the furnishing vault also counts as house storage here
function IsHouseBankBag(bagId) return (bagId >= BAG_HOUSE_BANK_ONE and bagId <= BAG_HOUSE_BANK_TEN) or bagId == BAG_FURNITURE_VAULT end
function IsFurnitureVault(bagId) return bagId == BAG_FURNITURE_VAULT end
T.chests = {} -- [bagId] = nickname of an owned chest
function GetCollectibleForBag(bagId) return T.chests[bagId] and (5000 + bagId) or 0 end
function GetCollectibleNickname(id) return T.chests[id - 5000] end
function GetCollectibleName(id) return "Chest" end
T.esoPlus = true
function IsESOPlusSubscriber() return T.esoPlus end
function IsItemFromCrownCrate(bagId, slotIndex) local s = T.bags[bagId][slotIndex]; return s and s.crownCrate or false end
function ZO_ShallowTableCopy(t) local c = {} for k, v in pairs(t) do c[k] = v end return c end
function ZO_IterateBagSlots(bagId)
    local index = nil
    return function()
        index = ZO_GetNextBagSlotIndex(bagId, index)
        return index
    end
end
T.guilds = { { id = 501, name = "Traders" } }
T.selectedGuild, T.guildPermission = 501, true
function GetNumGuilds() return #T.guilds end
function GetGuildId(index) return T.guilds[index].id end
function GetGuildName(guildId) for _, g in ipairs(T.guilds) do if g.id == guildId then return g.name end end return "" end
function GetSelectedGuildBankId() return T.selectedGuild end
function DoesPlayerHaveGuildPermission() return T.guildPermission end

-- dialogs, check buttons, combo boxes
function GetItemLinkIcon() return "icon.dds" end
function zo_iconFormat(path) return "|t" .. path .. "|t" end
function ZO_CheckButton_SetLabelText(button, text) button.label = text end
function ZO_CheckButton_SetCheckState(button, checked) button.checked = checked and true or false end
function ZO_CheckButton_IsChecked(button) return button.checked end
function ZO_ComboBox_ObjectFromContainer(control)
    control.comboBox = control.comboBox or {
        items = {},
        ClearItems = function(self) self.items = {} end,
        CreateItemEntry = function(_, name, callback) return { name = name, callback = callback } end,
        AddItem = function(self, entry) self.items[#self.items + 1] = entry end,
        SelectItem = function(self, entry) self.selected = entry; entry.callback() end,
    }
    return control.comboBox
end
function T.NewControl(name)
    local control = { name = name, children = {}, text = "" }
    function control:GetNamedChild(childName)
        self.children[childName] = self.children[childName] or T.NewControl(childName)
        return self.children[childName]
    end
    function control:SetText(text) self.text = text end
    function control:GetText() return self.text end
    return control
end
T.dialogs = {}
function ZO_Dialogs_RegisterCustomDialog(name, info) T.dialogs[name] = info end
function ZO_Dialogs_ShowDialog(name, data, textParams)
    local info = T.dialogs[name]
    local dialog = info.customControl
    if dialog then
        dialog.data = data
        info.setup(dialog, data)
    end
    T.openDialog = { name = name, dialog = dialog, info = info, data = data, textParams = textParams }
end

-- LibCustomMenu (required library)
LibCustomMenu = { CATEGORY_LATE = 6 }
function LibCustomMenu:RegisterContextMenu(callback, category) T.contextMenuCallback = callback; T.contextMenuCategory = category end
function AddCustomSubMenuItem(text, entries) T.contextMenu = { text = text, entries = entries } end

-- hooks and inventory lists -----------------------------------------------------------------------------------------------
function SecurePostHook(target, name, hook)
    local original = target[name]
    target[name] = function(...) local r = { original(...) }; hook(...); return unpack(r) end
end
function ZO_PreHook(target, name, hook)
    local original = target[name]
    target[name] = function(...) if hook(...) then return end return original(...) end
end
T.inventoryDataTypes = {}
PLAYER_INVENTORY = { inventories = {} }
for inventoryType = 1, 5 do
    T.inventoryDataTypes[inventoryType] = { setupCallback = function() end }
    PLAYER_INVENTORY.inventories[inventoryType] = { listView = { inventoryType = inventoryType }, listDataType = 1 }
end
function ZO_ScrollList_GetDataTypeTable(listView) return T.inventoryDataTypes[listView.inventoryType] end
function ZO_ScrollList_RefreshVisible(listView) record("RefreshVisible", listView.inventoryType) end
function T.NewTexture()
    local t = { hidden = false }
    local function noop() end
    for _, m in ipairs({ "SetDrawLayer", "ClearAnchors", "SetAnchor", "SetDimensions", "SetTexture", "SetColor" }) do
        t[m] = function(self, ...) self[m .. "Args"] = { ... } end
    end
    function t:SetHidden(hidden) self.hidden = hidden end
    return t
end
ZO_ReticleContainer = {}
WINDOW_MANAGER = { CreateControl = function(_, _, parent, kind)
    if kind ~= CT_LABEL then return T.NewTexture() end
    assert(parent == ZO_ReticleContainer)
    T.warning = T.Control()
    function T.warning:SetFont() end
    function T.warning:SetAnchor() end
    return T.warning
end }

-- more item information --------------------------------------------------------------------------------------------------
function GetItemFunctionalQuality(bagId, slotIndex) local s = slot(bagId, slotIndex); return s and s.quality or 0 end
function GetItemTrait(bagId, slotIndex) local s = slot(bagId, slotIndex); return s and s.traitType or ITEM_TRAIT_TYPE_NONE end
function IsItemBound(bagId, slotIndex) local s = slot(bagId, slotIndex); return s and s.bound or false end
function IsItemUsable(bagId, slotIndex) local s = slot(bagId, slotIndex); return s ~= nil and s.usable ~= false end
function GetItemLinkSellInformation(link) return linkItem(link).sellInformation or 0 end
function GetItemLinkNumItemTags(link) return #(linkItem(link).tags or {}) end
function GetItemLinkItemTagInfo(link, index) local tag = linkItem(link).tags[index]; return tag[1], tag[2] end
function GetItemLinkItemUseType(link) return linkItem(link).useType or 0 end
function GetItemLinkContainerCollectibleId(link) return linkItem(link).collectibleId or 0 end
function IsCollectibleUnlocked(id) return T.collectibles[id] or false end
function IsCollectibleOwnedByDefId(id) return T.collectibles[id] or false end
function GetCollectibleReferenceId(id) return id end
function CanCombinationFragmentBeUnlocked() return true end
function CheckPlayerCanPerformCombinationAndWarn() return true end
T.collectibles = {}
function GetNumBagFreeSlots(bagId)
    local used = 0
    for _ in pairs(T.bags[bagId]) do used = used + 1 end
    return (T.bagSize or 200) - used
end
function StackBag(bagId) record("StackBag", bagId) end
function HasCraftBagAccess() return T.craftBag or false end
function IsItemProtected() return false end

-- player state -------------------------------------------------------------------------------------------------------------
function IsMounted() return T.mounted or false end
function IsUnitSwimming() return false end
function IsPlayerMoving() return false end
function IsPlayerInAvAWorld() return false end
function IsActiveWorldBattleground() return false end
function GetFrameTimeSeconds() return T.now / 1000 end
function IsValidQuestIndex(index) return T.quests[index] ~= nil end
function GetJournalQuestId(index) return T.quests[index] end
T.quests = {}
function GetUnitName() return T.interactName or "" end
function GetHousingPrimaryHouse() return T.primaryHouse or 0 end
function RequestJumpToHouse(houseId, outside) record("RequestJumpToHouse", houseId, outside) end

-- protected item actions (only through CallSecureProtected) ----------------------------------------------------------------
local function protected(name, fn)
    _G[name] = function() error(name .. " is protected") end
    _G["T_" .. name] = fn
end
protected("UseItem", function(bagId, slotIndex) record("UseItem", bagId, slotIndex); local s = slot(bagId, slotIndex)
    if s then s.stack = s.stack - 1; if s.stack <= 0 then T.bags[bagId][slotIndex] = nil end end end)
protected("RequestEquipItem", function(bagId, slotIndex, wornBag, equipSlot) record("RequestEquipItem", bagId, slotIndex, equipSlot)
    T.bags[BAG_WORN][equipSlot] = T.bags[bagId][slotIndex]; T.bags[bagId][slotIndex] = nil end)
protected("SelectSlotItem", function(bagId, slotIndex, actionSlot) record("SelectSlotItem", bagId, slotIndex, actionSlot)
    T.quickslots[actionSlot] = T.bags[bagId][slotIndex] end)
protected("BindItem", function(bagId, slotIndex) record("BindItem", bagId, slotIndex); slot(bagId, slotIndex).bound = true end)
-- the game's crafting results: with the Research tab closed it expects items, and alerts when there are none
local function craftingResults()
    return { StartCraftProcess = function(self) self.craftingProcessProducesItems = true end }
end
CRAFTING_RESULTS, GAMEPAD_CRAFTING_RESULTS = craftingResults(), craftingResults()
protected("ResearchSmithingTrait", function(bagId, slotIndex)
    record("ResearchSmithingTrait", bagId, slotIndex)
    if T.refuseResearch then return end
    T.bags[bagId][slotIndex] = nil
    CRAFTING_RESULTS:StartCraftProcess()
    T.Fire(EVENT_SMITHING_TRAIT_RESEARCH_STARTED)
end)
local originalIsProtected = IsProtectedFunction
function IsProtectedFunction(name) return originalIsProtected(name) or rawget(_G, "T_" .. name) ~= nil end

-- quickslots and buffs ------------------------------------------------------------------------------------------------------
T.quickslots = {}
function GetSlotType(actionSlot) return T.quickslots[actionSlot] and ACTION_TYPE_ITEM or ACTION_NONE end
function GetSlotItemLink(actionSlot) local s = T.quickslots[actionSlot]; return s and s.link or "" end
function GetSlotItemCount(actionSlot)
    local s = T.quickslots[actionSlot]
    if not s then return 0 end
    local total = 0
    for _, item in pairs(T.bags[BAG_BACKPACK]) do if item.itemId == s.itemId then total = total + item.stack end end
    return total
end
T.buffs = {}
function GetNumBuffs() return #T.buffs end
function GetUnitBuffInfo(_, index)
    local b = T.buffs[index]
    return b.name or "buff", b.started, b.ending, 0, 0, "", 0, 0, 0, 0, b.abilityId
end

-- fence ---------------------------------------------------------------------------------------------------------------------
T.fenceLaunders = { total = 50, used = 0 }
function GetFenceLaunderTransactionInfo() return T.fenceLaunders.total, T.fenceLaunders.used end
function GetItemLaunderPrice(bagId, slotIndex) return slot(bagId, slotIndex).launderPrice or 5 end
function LaunderItem(bagId, slotIndex, quantity)
    record("LaunderItem", bagId, slotIndex, quantity)
    T.fenceLaunders.used = T.fenceLaunders.used + 1
    slot(bagId, slotIndex).stolen = false
end

-- crafting stations ---------------------------------------------------------------------------------------------------------
T.research = {}      -- [craftingType] = { maxSlots, lines = { { name, traits = { [traitIndex] = { traitType, known, busy } } } } }
function GetMaxSimultaneousSmithingResearch(craftingType) return T.research[craftingType] and T.research[craftingType].maxSlots or 0 end
function GetNumSmithingResearchLines(craftingType) return T.research[craftingType] and #T.research[craftingType].lines or 0 end
function GetSmithingResearchLineInfo(craftingType, lineIndex)
    local line = T.research[craftingType] and T.research[craftingType].lines[lineIndex]
    if not line then return "", "", 0, 0 end
    return line.name, "icon", #line.traits, 0
end
function GetSmithingResearchLineTraitInfo(craftingType, lineIndex, traitIndex)
    local trait = T.research[craftingType].lines[lineIndex].traits[traitIndex]
    return trait.traitType, "", trait.known
end
function GetSmithingResearchLineTraitTimes(craftingType, lineIndex, traitIndex)
    local trait = T.research[craftingType].lines[lineIndex].traits[traitIndex]
    if trait.busy then return 1000, 500 end
end
function GetRearchLineInfoFromRetraitItem(bagId, slotIndex)
    local s = slot(bagId, slotIndex)
    return s.craftingType, s.researchLine
end
function CanItemBeDeconstructed(bagId, slotIndex, craftingType) local s = slot(bagId, slotIndex); return s ~= nil and s.craftingType == craftingType end
function CanItemBeSmithingExtractedOrRefined(bagId, slotIndex, craftingType) local s = slot(bagId, slotIndex); return s ~= nil and s.craftingType == craftingType end
function GetRequiredSmithingRefinementStackSize() return 10 end
function PrepareDeconstructMessage() T.deconstruct = {} end
function AddItemToDeconstructMessage(bagId, slotIndex, quantity) T.deconstruct[#T.deconstruct + 1] = { bagId, slotIndex, quantity }; return true end
function SendDeconstructMessage() record("SendDeconstructMessage", T.deconstruct) end

-- dialogs -------------------------------------------------------------------------------------------------------------------
function ZO_Dialogs_GetEditBoxText() return T.editBoxText end

function GetCurrentCharacterId() return "8800000001" end

-- callbacks, tooltips, scroll lists (rules window) ------------------------------------------------------------------------
CALLBACK_MANAGER = { callbacks = {} }
function CALLBACK_MANAGER:RegisterCallback(name, callback)
    self.callbacks[name] = self.callbacks[name] or {}
    table.insert(self.callbacks[name], callback)
end
function CALLBACK_MANAGER:FireCallbacks(name, ...)
    for _, callback in ipairs(self.callbacks[name] or {}) do callback(...) end
end
function GetItemLinkName(link) return linkItem(link).name or link end
function SCENE_MANAGER:SetInUIMode(inUIMode) T.uiMode = inUIMode end
ItemTooltip = { SetLink = function(self, link) self.link = link end }
function InitializeTooltip(tooltip) tooltip.link = nil end
function ClearTooltip(tooltip) tooltip.link = nil end
function ZO_ScrollList_AddDataType(list, typeId, template, height, setup) list.setup = setup end
function ZO_ScrollList_EnableHighlight() end
function ZO_ScrollList_Clear(list) list.data = {} end
function ZO_ScrollList_GetDataList(list) return list.data end
function ZO_ScrollList_CreateDataEntry(typeId, data) return { typeId = typeId, data = data } end
function ZO_ScrollList_Commit(list) list.committed = true end
-- a simple control: remembers texts, handlers, hidden state; GetNamedChild creates children on demand
function T.Control()
    local c = { children = {}, handlers = {}, hidden = false, enabled = true }
    function c:GetNamedChild(name) self.children[name] = self.children[name] or T.Control(); return self.children[name] end
    function c:SetText(text) self.text = text end
    function c:SetTexture(texture) self.texture = texture end
    function c:SetHidden(hidden) self.hidden = hidden end
    function c:IsHidden() return self.hidden end
    function c:SetEnabled(enabled) self.enabled = enabled end
    function c:SetHandler(name, handler) self.handlers[name] = handler end
    return c
end
const("RIGHT")
const("LEFT")
function GetGameTimeMilliseconds() return T.now end
function zo_iconTextFormat(icon, width, height, text) return text end
const("CRAFTING_TYPE_ALCHEMY")
function GetBagSize(bagId) return T.bagSize or 200 end
T.questTypes = {}
function GetJournalQuestType(index) return T.questTypes[index] or 0 end
const("QUEST_TYPE_CRAFTING")
T.craftingMode = 0
function GetCraftingInteractionMode() return T.craftingMode end
const("CRAFTING_INTERACTION_MODE_UNIVERSAL_DECONSTRUCTION")

-- trait research, companion junk, marks on store rows -----------------------------------------------------------------------
for _, name in ipairs({
    "ARMORTYPE_MEDIUM", "EQUIP_TYPE_OFF_HAND",
    "EVENT_SMITHING_TRAIT_RESEARCH_STARTED", "EVENT_SMITHING_TRAIT_RESEARCH_COMPLETED", "EVENT_SMITHING_TRAIT_RESEARCH_CANCELED",
    "WEAPONTYPE_NONE", "WEAPONTYPE_AXE", "WEAPONTYPE_HAMMER", "WEAPONTYPE_SWORD", "WEAPONTYPE_TWO_HANDED_AXE",
    "WEAPONTYPE_TWO_HANDED_HAMMER", "WEAPONTYPE_TWO_HANDED_SWORD", "WEAPONTYPE_DAGGER", "WEAPONTYPE_BOW", "WEAPONTYPE_FIRE_STAFF",
    "WEAPONTYPE_FROST_STAFF", "WEAPONTYPE_LIGHTNING_STAFF", "WEAPONTYPE_HEALING_STAFF", "WEAPONTYPE_SHIELD",
    "ITEM_TRAIT_TYPE_WEAPON_POWERED", "ITEM_TRAIT_TYPE_WEAPON_CHARGED", "ITEM_TRAIT_TYPE_WEAPON_PRECISE", "ITEM_TRAIT_TYPE_WEAPON_INFUSED",
    "ITEM_TRAIT_TYPE_WEAPON_DEFENDING", "ITEM_TRAIT_TYPE_WEAPON_TRAINING", "ITEM_TRAIT_TYPE_WEAPON_SHARPENED",
    "ITEM_TRAIT_TYPE_WEAPON_DECISIVE", "ITEM_TRAIT_TYPE_WEAPON_NIRNHONED",
    "ITEM_TRAIT_TYPE_ARMOR_STURDY", "ITEM_TRAIT_TYPE_ARMOR_IMPENETRABLE", "ITEM_TRAIT_TYPE_ARMOR_REINFORCED", "ITEM_TRAIT_TYPE_ARMOR_WELL_FITTED",
    "ITEM_TRAIT_TYPE_ARMOR_TRAINING", "ITEM_TRAIT_TYPE_ARMOR_INFUSED", "ITEM_TRAIT_TYPE_ARMOR_PROSPEROUS", "ITEM_TRAIT_TYPE_ARMOR_DIVINES",
    "ITEM_TRAIT_TYPE_ARMOR_NIRNHONED",
    "ITEM_TRAIT_TYPE_JEWELRY_ARCANE", "ITEM_TRAIT_TYPE_JEWELRY_HEALTHY", "ITEM_TRAIT_TYPE_JEWELRY_ROBUST", "ITEM_TRAIT_TYPE_JEWELRY_TRIUNE",
    "ITEM_TRAIT_TYPE_JEWELRY_INFUSED", "ITEM_TRAIT_TYPE_JEWELRY_PROTECTIVE", "ITEM_TRAIT_TYPE_JEWELRY_SWIFT", "ITEM_TRAIT_TYPE_JEWELRY_HARMONY",
    "ITEM_TRAIT_TYPE_JEWELRY_BLOODTHIRSTY",
}) do if rawget(_G, name) == nil then const(name) end end
for _, name in ipairs({ "TOPLEFT", "BOTTOMLEFT" }) do if rawget(_G, name) == nil then const(name) end end
ZO_CreateStringId("SI_CHECK_BUTTON_ON", "On")
ZO_CreateStringId("SI_CHECK_BUTTON_OFF", "Off")
function GetItemActorCategory(bagId, slotIndex) return GetItemLinkActorCategory(GetItemLink(bagId, slotIndex)) end
function GetItemInstanceId(bagId, slotIndex) local s = slot(bagId, slotIndex); return s and (s.instanceId or s.uid or s.itemId) end
function GetItemLinkWeaponType(link) return linkItem(link).weaponType or WEAPONTYPE_NONE end
function IsItemInArmory() return false end
function IsAwaitingCraftingProcessResponse() return T.crafting or false end
function GetTradingHouseSearchResultItemLink(index) return T.searchResults[index] end
SHARED_INVENTORY = { cache = {} }
function SHARED_INVENTORY:HandleSlotCreationOrUpdate(bagCache, bagId, slotIndex)
    bagCache[slotIndex] = slot(bagId, slotIndex) and { bagId = bagId, slotIndex = slotIndex, isJunk = IsItemJunk(bagId, slotIndex) } or nil
end
function SHARED_INVENTORY:GenerateSingleSlotData(bagId, slotIndex)
    self.cache[bagId] = self.cache[bagId] or {}
    if not self.cache[bagId][slotIndex] then self:HandleSlotCreationOrUpdate(self.cache[bagId], bagId, slotIndex) end
    return self.cache[bagId][slotIndex]
end
function PLAYER_INVENTORY:UpdateList(inventoryType) record("UpdateList", inventoryType) end
T.inventoryDataTypes.store, T.inventoryDataTypes.search = { setupCallback = function() end }, { setupCallback = function() end }
STORE_WINDOW = { list = { inventoryType = "store" } }
TRADING_HOUSE = { RunInitialSetup = function(self) self.searchResultsList = { inventoryType = "search" } end }
