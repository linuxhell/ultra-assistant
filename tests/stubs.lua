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
    assert(_G[name] == nil, "string defined twice: " .. name)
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
function T.Fire(event, ...)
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
    _G[name] = _G[name] or {}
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

-- settings menu (LibAddonMenu-2.0) --------------------------------------------------------------------------------------
LibAddonMenu2 = {}
function LibAddonMenu2:RegisterAddonPanel(id, data) T.panel = { id = id, data = data }; return T.panel end
function LibAddonMenu2:RegisterOptionControls(id, controls) T.menuControls = controls end
function LibAddonMenu2:OpenToPanel(panel) T.openedPanel = panel end

-- game state ------------------------------------------------------------------------------------------------------------
T.ResetBags = function()
    T.bags = {}
    for bagId = 0, 16 do T.bags[bagId] = {} end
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
function GetItemType(bagId, slotIndex) local s = slot(bagId, slotIndex); return s and s.itemType or ITEMTYPE_NONE end
function GetSlotStackSize(bagId, slotIndex) local s = slot(bagId, slotIndex); return s and s.stack or 0, s and s.maxStack or 200 end
function IsItemStolen(bagId, slotIndex) local s = slot(bagId, slotIndex); return s and s.stolen or false end
function IsItemJunk(bagId, slotIndex) local s = slot(bagId, slotIndex); return s and s.junk or false end
function CanItemBeMarkedAsJunk(bagId, slotIndex) local s = slot(bagId, slotIndex); return s ~= nil and not s.quest end
function SetItemIsJunk(bagId, slotIndex, isJunk) record("SetItemIsJunk", bagId, slotIndex); slot(bagId, slotIndex).junk = isJunk end
function IsItemPlayerLocked(bagId, slotIndex) local s = slot(bagId, slotIndex); return s and s.locked or false end
function GetItemTraitInformation(bagId, slotIndex) return slot(bagId, slotIndex).trait end
function GetItemSellValueWithBonuses(bagId, slotIndex) return slot(bagId, slotIndex).sellValue end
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
function GetItemLinkItemType(link) return linkItem(link).itemType or ITEMTYPE_NONE end
function GetItemLinkDisplayQuality(link) return linkItem(link).quality end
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
function IsItemFromCrownStore(bagId, slotIndex) local s = slot(bagId, slotIndex); return s and s.gem == "crown" or false end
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
    return "icon", "name", 1, e.price, 0, true, true, 1, nil, e.currency or CURT_MONEY, e.price
end
function GetStoreEntryMaxBuyable() return 100 end
function BuyStoreItem(index, quantity)
    record("BuyStoreItem", index, quantity)
    local e = T.store[index]
    T.gold = T.gold - e.price * quantity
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
function GetSetting_Bool() return T.gameAutoLoot end
function SetSetting(_, _, value) record("SetSetting", value); T.gameAutoLoot = value == "true" end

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
SCENE_MANAGER = { IsShowing = function(_, name) return T.mailOpen and (name == "mailInbox") end }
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
function CallSecureProtected(name, ...) return _G["T_" .. name](...) end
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
function IsHouseBankBag(bagId) return bagId >= BAG_HOUSE_BANK_ONE and bagId <= BAG_HOUSE_BANK_TEN end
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
function ZO_Dialogs_ShowDialog(name, data)
    local info = T.dialogs[name]
    local dialog = info.customControl
    dialog.data = data
    info.setup(dialog, data)
    T.openDialog = { name = name, dialog = dialog, info = info }
end

-- LibCustomMenu (required library)
LibCustomMenu = { CATEGORY_LATE = 6 }
function LibCustomMenu:RegisterContextMenu(callback, category) T.contextMenuCallback = callback; T.contextMenuCategory = category end
function AddCustomSubMenuItem(text, entries) T.contextMenu = { text = text, entries = entries } end
