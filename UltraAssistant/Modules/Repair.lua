local UA = UltraAssistant
local Utils, Events = UA.Utils, UA.Events

-- Repair & shopping
--   at a merchant: repairs damaged items with gold, and buys what is on the shopping list (repair kits, soul gems,
--                  lockpicks, siege items, any item added with a right-click) up to the wanted amount
--   anywhere:      repairs equipped items with repair kits and recharges weapons with soul gems
local Repair = UA:RegisterModule({
    name = "Repair",
    defaults = {
        merchant = { enabled = true, conditionBelow = 100, includeBackpack = false },
        shopping = {
            enabled = true,
            allowAlliancePoints = false,
            presets = {
                repairKits = { enabled = false, amount = 10 },
                bridgeKits = { enabled = false, amount = 5 },
                filledSoulGems = { enabled = false, amount = 10 },
                emptySoulGems = { enabled = false, amount = 0 },
                lockpicks = { enabled = false, amount = 20 },
            },
            items = {}, -- [itemId] = { link, amount }: added with a right-click
        },
        repairKits = { enabled = false, conditionBelow = 10, useCrownKits = false, lowWarning = 3 },
        soulGems = { enabled = false, chargeBelow = 5, useCrownGems = false, lowWarning = 5 },
    },
})

Repair.PRESETS = {
    { key = "repairKits", itemId = 44879, nameId = SI_ULTRAASSISTANT_SHOPPING_REPAIR_KITS }, -- Repair Kit
    { key = "bridgeKits", itemId = 142133, nameId = SI_ULTRAASSISTANT_SHOPPING_BRIDGE_KITS }, -- Bridge and Milegate Repair Kit (Cyrodiil)
    { key = "filledSoulGems", itemId = 33271, nameId = SI_ULTRAASSISTANT_SHOPPING_FILLED_GEMS }, -- Soul Gem (filled)
    { key = "emptySoulGems", itemId = 33265, nameId = SI_ULTRAASSISTANT_SHOPPING_EMPTY_GEMS }, -- Soul Gem (empty)
    { key = "lockpicks", itemId = 30357, nameId = SI_ULTRAASSISTANT_SHOPPING_LOCKPICKS }, -- Lockpick
}

local function GetSettings()
    return UA.settings.Repair
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Merchant: repair with gold

local function RepairWithGold(merchantSettings)
    local gold = Utils.GetGold()
    local repairedCount, totalCost, isMissingGold = 0, 0, false

    local function RepairBag(bagId)
        Utils.ForEachSlot(bagId, function(slotIndex)
            if DoesItemHaveDurability(bagId, slotIndex) and GetItemCondition(bagId, slotIndex) < merchantSettings.conditionBelow then
                local cost = GetItemRepairCost(bagId, slotIndex)
                if cost > gold then
                    isMissingGold = true
                elseif cost > 0 then
                    RepairItem(bagId, slotIndex)
                    gold = gold - cost
                    totalCost = totalCost + cost
                    repairedCount = repairedCount + 1
                end
            end
        end)
    end

    RepairBag(BAG_WORN) -- equipped items first, they matter most
    if merchantSettings.includeBackpack then RepairBag(BAG_BACKPACK) end

    if repairedCount > 0 then
        Utils.Print(SI_ULTRAASSISTANT_REPAIR_CHAT_REPAIRED, repairedCount, Utils.FormatGold(totalCost))
    end
    if isMissingGold then
        Utils.Print(SI_ULTRAASSISTANT_REPAIR_CHAT_NOT_ENOUGH_GOLD)
    end
    return totalCost
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Merchant: buy kits

local function FindStoreEntry(itemId)
    for entryIndex = 1, GetNumStoreItems() do
        if GetItemLinkItemId(GetStoreItemLink(entryIndex)) == itemId then
            return entryIndex
        end
    end
end

-- What the store entry costs: amount and currency (gold, or Alliance Points at siege merchants), or nil
local function GetEntryPrice(entryIndex, allowAlliancePoints)
    local _, _, _, price, _, meetsRequirementsToBuy, _, _, _, currencyType1, currencyQuantity1 = GetStoreEntryInfo(entryIndex)
    if not meetsRequirementsToBuy then return nil end
    if price > 0 and (currencyType1 == CURT_NONE or currencyType1 == CURT_MONEY or currencyQuantity1 == 0) then
        return price, CURT_MONEY
    end
    if allowAlliancePoints and currencyType1 == CURT_ALLIANCE_POINTS and currencyQuantity1 > 0 then
        return currencyQuantity1, CURT_ALLIANCE_POINTS
    end
end

-- Buys the item until the backpack holds the wanted amount.
-- spent: [currency] = what this visit has cost so far (the game subtracts it only a moment later)
local function BuyUpTo(itemId, wantedAmount, allowAlliancePoints, spent)
    local missing = wantedAmount - Utils.CountItemId(BAG_BACKPACK, itemId)
    if missing <= 0 then return end

    local entryIndex = FindStoreEntry(itemId)
    if not entryIndex then return end
    local price, currencyType = GetEntryPrice(entryIndex, allowAlliancePoints)
    if not price then return end

    local available = GetCurrencyAmount(currencyType, CURRENCY_LOCATION_CHARACTER) - (spent[currencyType] or 0)
    local quantity = zo_min(missing, GetStoreEntryMaxBuyable(entryIndex), zo_floor(available / price))
    local itemLink = GetStoreItemLink(entryIndex, LINK_STYLE_BRACKETS)
    if quantity > 0 then
        BuyStoreItem(entryIndex, quantity)
        spent[currencyType] = (spent[currencyType] or 0) + quantity * price
        Utils.Print(SI_ULTRAASSISTANT_REPAIR_CHAT_BOUGHT, quantity, itemLink,
                ZO_Currency_Format(quantity * price, currencyType, ZO_CURRENCY_FORMAT_AMOUNT_ICON, false))
    elseif available < price then
        Utils.Print(SI_ULTRAASSISTANT_REPAIR_CHAT_NOT_ENOUGH_GOLD_TO_BUY, itemLink)
    end
end

function Repair.OnStoreOpened()
    local settings = GetSettings()
    local spent = {}
    if settings.merchant.enabled and CanStoreRepair() then
        spent[CURT_MONEY] = RepairWithGold(settings.merchant)
    end
    local shopping = settings.shopping
    if not shopping.enabled then return end
    -- an item can be a preset and on the list: bought once, up to the bigger amount
    local wanted = {}
    for itemId, entry in pairs(shopping.items) do wanted[itemId] = entry.amount end
    for _, preset in ipairs(Repair.PRESETS) do
        local presetSettings = shopping.presets[preset.key]
        if presetSettings.enabled and presetSettings.amount > 0 then
            BuyUpTo(preset.itemId, zo_max(presetSettings.amount, wanted[preset.itemId] or 0), shopping.allowAlliancePoints, spent)
            wanted[preset.itemId] = nil
        end
    end
    for itemId, amount in pairs(wanted) do
        BuyUpTo(itemId, amount, shopping.allowAlliancePoints, spent)
    end
end

-- Shopping list (right-click menu)

function Repair.GetStockAmount(itemId)
    local entry = GetSettings().shopping.items[itemId]
    return entry and entry.amount
end

-- amount nil: stop buying the item
function Repair.SetStockForItem(itemId, link, amount)
    if amount then
        GetSettings().shopping.items[itemId] = { link = link, amount = amount }
        Utils.PrintAlways(SI_ULTRAASSISTANT_SHOPPING_CHAT_ADDED, amount, link)
    else
        GetSettings().shopping.items[itemId] = nil
        Utils.PrintAlways(SI_ULTRAASSISTANT_SHOPPING_CHAT_REMOVED, link)
    end
    UA.FireRulesChanged()
end

function Repair.SetStock(bagId, slotIndex, amount)
    Repair.SetStockForItem(GetItemId(bagId, slotIndex), GetItemLink(bagId, slotIndex, LINK_STYLE_BRACKETS), amount)
end

-- 2.0 / 2.1 had two "buy" settings of their own
local function MigrateSettings(settings)
    for oldKey, presetKey in pairs({ buyRepairKits = "repairKits", buyBridgeKits = "bridgeKits" }) do
        if type(settings[oldKey]) == "table" then
            settings.shopping.presets[presetKey].enabled = settings[oldKey].enabled
            settings.shopping.presets[presetKey].amount = settings[oldKey].amount
            settings[oldKey] = nil
        end
    end
end
Repair.MigrateSettings = MigrateSettings

-- ---------------------------------------------------------------------------------------------------------------------
-- Repair kits on equipped items

-- Best repair kit in the backpack: normal kits before crown kits; group kits are never used.
local function FindRepairKit(useCrownKits)
    local bestSlot, bestIsCrown
    Utils.ForEachSlot(BAG_BACKPACK, function(slotIndex)
        if IsItemRepairKit(BAG_BACKPACK, slotIndex) and IsItemNonGroupRepairKit(BAG_BACKPACK, slotIndex) then
            local isCrown = not IsItemNonCrownRepairKit(BAG_BACKPACK, slotIndex)
            if (useCrownKits or not isCrown) and (bestSlot == nil or (bestIsCrown and not isCrown)) then
                bestSlot, bestIsCrown = slotIndex, isCrown
            end
        end
        return bestSlot ~= nil and not bestIsCrown
    end)
    return bestSlot
end

local function CountRepairKits(useCrownKits)
    local count = 0
    Utils.ForEachSlot(BAG_BACKPACK, function(slotIndex)
        if IsItemRepairKit(BAG_BACKPACK, slotIndex) and IsItemNonGroupRepairKit(BAG_BACKPACK, slotIndex)
                and (useCrownKits or IsItemNonCrownRepairKit(BAG_BACKPACK, slotIndex)) then
            count = count + GetSlotStackSize(BAG_BACKPACK, slotIndex)
        end
    end)
    return count
end

local RepairEquippedWithKits
local MAX_KITS_PER_DAMAGE = 10 -- safety net: stops when kits keep failing (e.g. the server refuses them)
local kitsLeftToTry = 0

local function RetryAfterEvent(id, eventCode, isReady)
    Events.Register(id, eventCode, function(_, ...)
        if isReady(...) then
            Events.Unregister(id, eventCode)
            RepairEquippedWithKits()
        end
    end)
end

-- Uses one kit per call; when another item still needs a kit, it runs again a moment later
-- (the used kit has to leave the backpack first).
RepairEquippedWithKits = function()
    local kitSettings = GetSettings().repairKits
    if not kitSettings.enabled then return end

    if IsUnitDead("player") or IsUnitReincarnating("player") then
        RetryAfterEvent("RepairKitsAlive", EVENT_PLAYER_ALIVE, function() return true end)
        return
    end
    if IsUnitInCombat("player") then
        RetryAfterEvent("RepairKitsCombat", EVENT_PLAYER_COMBAT_STATE, function(inCombat) return not inCombat end)
        return
    end

    local damagedSlot
    Utils.ForEachSlot(BAG_WORN, function(slotIndex)
        if DoesItemHaveDurability(BAG_WORN, slotIndex) and GetItemCondition(BAG_WORN, slotIndex) <= kitSettings.conditionBelow then
            damagedSlot = slotIndex
            return true
        end
    end)
    if not damagedSlot then return end

    if kitsLeftToTry <= 0 then return end
    kitsLeftToTry = kitsLeftToTry - 1

    local kitSlot = FindRepairKit(kitSettings.useCrownKits)
    if not kitSlot then
        Utils.Print(SI_ULTRAASSISTANT_REPAIR_CHAT_NO_KITS)
        return
    end

    local itemLink = Utils.GetItemLink(BAG_WORN, damagedSlot)
    local kitLink = Utils.GetItemLink(BAG_BACKPACK, kitSlot)
    RepairItemWithRepairKit(BAG_WORN, damagedSlot, BAG_BACKPACK, kitSlot)
    Utils.Print(SI_ULTRAASSISTANT_REPAIR_CHAT_KIT_USED, itemLink, kitLink)

    Events.CallLater("RepairKitsNext", 1000, function()
        local remaining = CountRepairKits(kitSettings.useCrownKits)
        if remaining <= kitSettings.lowWarning then
            Utils.Print(SI_ULTRAASSISTANT_REPAIR_CHAT_KITS_LOW, remaining)
        end
        RepairEquippedWithKits()
    end)
end

local function OnWornDurabilityChanged(_, bagId, slotIndex)
    if GetItemCondition(bagId, slotIndex) > GetSettings().repairKits.conditionBelow then return end
    -- items also lose durability when the player dies, a moment before IsUnitDead() is true: wait a little
    kitsLeftToTry = MAX_KITS_PER_DAMAGE
    Events.CallLater("RepairKitsCheck", 1500, RepairEquippedWithKits)
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Soul gems on equipped weapons

local function FindSoulGem(useCrownGems)
    local bestSlot, bestIsCrown
    Utils.ForEachSlot(BAG_BACKPACK, function(slotIndex)
        if IsItemSoulGem(SOUL_GEM_TYPE_FILLED, BAG_BACKPACK, slotIndex) then
            local isCrown = IsItemFromCrownStore(BAG_BACKPACK, slotIndex)
            if (useCrownGems or not isCrown) and (bestSlot == nil or (bestIsCrown and not isCrown)) then
                bestSlot, bestIsCrown = slotIndex, isCrown
            end
        end
        return bestSlot ~= nil and not bestIsCrown
    end)
    return bestSlot
end

local function CountSoulGems(useCrownGems)
    local count = 0
    Utils.ForEachSlot(BAG_BACKPACK, function(slotIndex)
        if IsItemSoulGem(SOUL_GEM_TYPE_FILLED, BAG_BACKPACK, slotIndex)
                and (useCrownGems or not IsItemFromCrownStore(BAG_BACKPACK, slotIndex)) then
            count = count + GetSlotStackSize(BAG_BACKPACK, slotIndex)
        end
    end)
    return count
end

local RECHARGE_RETRY_MS = 10000 -- one try per weapon every 10 seconds, so a failing charge does not repeat on every hit
local lastRechargeTry = {}

local function OnWornChargeChanged(_, bagId, slotIndex)
    local gemSettings = GetSettings().soulGems
    if not IsItemChargeable(bagId, slotIndex) then return end
    local charges, maxCharges = GetChargeInfoForItem(bagId, slotIndex)
    if maxCharges == 0 or charges * 100 / maxCharges > gemSettings.chargeBelow then return end

    local now = GetFrameTimeMilliseconds()
    if lastRechargeTry[slotIndex] and now - lastRechargeTry[slotIndex] < RECHARGE_RETRY_MS then return end
    lastRechargeTry[slotIndex] = now

    local gemSlot = FindSoulGem(gemSettings.useCrownGems)
    if not gemSlot then
        Utils.Print(SI_ULTRAASSISTANT_REPAIR_CHAT_NO_SOUL_GEMS)
        return
    end
    local itemLink = Utils.GetItemLink(bagId, slotIndex)
    ChargeItemWithSoulGem(bagId, slotIndex, BAG_BACKPACK, gemSlot)
    Utils.Print(SI_ULTRAASSISTANT_REPAIR_CHAT_RECHARGED, itemLink)

    Events.CallLater("SoulGemsCount", 1000, function()
        local remaining = CountSoulGems(gemSettings.useCrownGems)
        if remaining <= gemSettings.lowWarning then
            Utils.Print(SI_ULTRAASSISTANT_REPAIR_CHAT_SOUL_GEMS_LOW, remaining)
        end
    end)
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Setup

function Repair.UpdateEventRegistrations()
    local settings = GetSettings()
    Events.SetRegistered(settings.repairKits.enabled, "RepairKits", EVENT_INVENTORY_SINGLE_SLOT_UPDATE, OnWornDurabilityChanged,
            REGISTER_FILTER_BAG_ID, BAG_WORN, REGISTER_FILTER_INVENTORY_UPDATE_REASON, INVENTORY_UPDATE_REASON_DURABILITY_CHANGE)
    Events.SetRegistered(settings.soulGems.enabled, "SoulGems", EVENT_INVENTORY_SINGLE_SLOT_UPDATE, OnWornChargeChanged,
            REGISTER_FILTER_BAG_ID, BAG_WORN, REGISTER_FILTER_INVENTORY_UPDATE_REASON, INVENTORY_UPDATE_REASON_ITEM_CHARGE)
end

function Repair:Initialize()
    MigrateSettings(GetSettings())
    Repair.UpdateEventRegistrations()
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Settings menu

function Repair:BuildMenu(controls)
    local Menu = UA.Menu
    local bind = Menu.Binder("Repair")
    local updateEvents = { onChange = Repair.UpdateEventRegistrations }
    local shoppingOff = { disabledBy = "shopping" }
    local shopping = {
        Menu.Header(SI_ULTRAASSISTANT_SHOPPING_HEADER),
        Menu.Description(SI_ULTRAASSISTANT_SHOPPING_DESCRIPTION),
        bind.Checkbox("shopping", "enabled", SI_ULTRAASSISTANT_SHOPPING_ENABLED),
        bind.Checkbox("shopping", "allowAlliancePoints", SI_ULTRAASSISTANT_SHOPPING_AP, SI_ULTRAASSISTANT_SHOPPING_AP_TOOLTIP, shoppingOff),
    }
    for _, preset in ipairs(Repair.PRESETS) do
        local group = { "shopping", "presets", preset.key }
        shopping[#shopping + 1] = bind.Checkbox(group, "enabled", preset.nameId, nil, shoppingOff)
        shopping[#shopping + 1] = bind.Slider(group, "amount", SI_ULTRAASSISTANT_REPAIR_BUY_AMOUNT, SI_ULTRAASSISTANT_REPAIR_BUY_AMOUNT_TOOLTIP, 0, 200, 1,
                { disabledBy = function() return not GetSettings().shopping.enabled or not GetSettings().shopping.presets[preset.key].enabled end })
    end
    shopping[#shopping + 1] = { type = "button", name = GetString(SI_ULTRAASSISTANT_RULES_OPEN), func = function() UA.RulesWindow.Show(UA.RulesWindow.TAB_SHOPPING) end, width = "half" }

    Menu.AddSubmenu(controls, SI_ULTRAASSISTANT_REPAIR_MENU, {
        Menu.Header(SI_ULTRAASSISTANT_REPAIR_HEADER_MERCHANT),
        bind.Checkbox("merchant", "enabled", SI_ULTRAASSISTANT_REPAIR_MERCHANT_ENABLED, SI_ULTRAASSISTANT_REPAIR_MERCHANT_ENABLED_TOOLTIP),
        bind.Slider("merchant", "conditionBelow", SI_ULTRAASSISTANT_REPAIR_MERCHANT_CONDITION, SI_ULTRAASSISTANT_REPAIR_MERCHANT_CONDITION_TOOLTIP, 1, 100, 1, { disabledBy = "merchant" }),
        bind.Checkbox("merchant", "includeBackpack", SI_ULTRAASSISTANT_REPAIR_MERCHANT_BACKPACK, nil, { disabledBy = "merchant" }),

        Menu.Header(SI_ULTRAASSISTANT_REPAIR_HEADER_KITS),
        bind.Checkbox("repairKits", "enabled", SI_ULTRAASSISTANT_REPAIR_KITS_ENABLED, SI_ULTRAASSISTANT_REPAIR_KITS_ENABLED_TOOLTIP, updateEvents),
        bind.Slider("repairKits", "conditionBelow", SI_ULTRAASSISTANT_REPAIR_KITS_CONDITION, nil, 1, 99, 1, { disabledBy = "repairKits" }),
        bind.Checkbox("repairKits", "useCrownKits", SI_ULTRAASSISTANT_REPAIR_KITS_CROWN, SI_ULTRAASSISTANT_REPAIR_KITS_CROWN_TOOLTIP, { disabledBy = "repairKits" }),
        bind.Slider("repairKits", "lowWarning", SI_ULTRAASSISTANT_REPAIR_LOW_WARNING, SI_ULTRAASSISTANT_REPAIR_LOW_WARNING_TOOLTIP, 0, 50, 1, { disabledBy = "repairKits" }),

        Menu.Header(SI_ULTRAASSISTANT_REPAIR_HEADER_SOUL_GEMS),
        bind.Checkbox("soulGems", "enabled", SI_ULTRAASSISTANT_REPAIR_GEMS_ENABLED, SI_ULTRAASSISTANT_REPAIR_GEMS_ENABLED_TOOLTIP, updateEvents),
        bind.Slider("soulGems", "chargeBelow", SI_ULTRAASSISTANT_REPAIR_GEMS_CHARGE, nil, 1, 99, 1, { disabledBy = "soulGems" }),
        bind.Checkbox("soulGems", "useCrownGems", SI_ULTRAASSISTANT_REPAIR_GEMS_CROWN, nil, { disabledBy = "soulGems" }),
        bind.Slider("soulGems", "lowWarning", SI_ULTRAASSISTANT_REPAIR_LOW_WARNING, SI_ULTRAASSISTANT_REPAIR_LOW_WARNING_TOOLTIP, 0, 50, 1, { disabledBy = "soulGems" }),
    })
    Menu.AddSubmenu(controls, SI_ULTRAASSISTANT_SHOPPING_MENU, shopping)
end
