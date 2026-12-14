local UA = UltraAssistant
local Utils, Events = UA.Utils, UA.Events

-- Repair
--   at a merchant: repairs damaged items with gold and buys repair kits up to a wanted amount
--   anywhere:      repairs equipped items with repair kits and recharges weapons with soul gems
local Repair = UA:RegisterModule({
    name = "Repair",
    defaults = {
        merchant = { enabled = true, conditionBelow = 100, includeBackpack = false },
        buyRepairKits = { enabled = false, amount = 10 },
        buyBridgeKits = { enabled = false, amount = 5 },
        repairKits = { enabled = false, conditionBelow = 10, useCrownKits = false, lowWarning = 3 },
        soulGems = { enabled = false, chargeBelow = 5, useCrownGems = false, lowWarning = 5 },
    },
})

local REPAIR_KIT_ITEM_ID = 44879 -- "Repair Kit", sold by merchants
local BRIDGE_REPAIR_KIT_ITEM_ID = 142133 -- "Bridge and Milegate Repair Kit", sold by siege merchants in Cyrodiil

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

-- Buys the item until the backpack holds the wanted amount (only for gold).
local function BuyUpTo(itemId, wantedAmount)
    local missing = wantedAmount - Utils.CountItemId(BAG_BACKPACK, itemId)
    if missing <= 0 then return end

    local entryIndex = FindStoreEntry(itemId)
    if not entryIndex then return end

    local _, _, _, price, _, meetsRequirementsToBuy, _, _, _, currencyType1, currencyQuantity1 = GetStoreEntryInfo(entryIndex)
    local isGoldPrice = price > 0 and (currencyType1 == CURT_NONE or currencyType1 == CURT_MONEY or currencyQuantity1 == 0)
    if not meetsRequirementsToBuy or not isGoldPrice then return end

    local quantity = zo_min(missing, GetStoreEntryMaxBuyable(entryIndex), zo_floor(Utils.GetGold() / price))
    if quantity > 0 then
        BuyStoreItem(entryIndex, quantity)
        Utils.Print(SI_ULTRAASSISTANT_REPAIR_CHAT_BOUGHT, quantity, GetStoreItemLink(entryIndex, LINK_STYLE_BRACKETS), Utils.FormatGold(quantity * price))
    else
        Utils.Print(SI_ULTRAASSISTANT_REPAIR_CHAT_NOT_ENOUGH_GOLD_TO_BUY, GetStoreItemLink(entryIndex, LINK_STYLE_BRACKETS))
    end
end

function Repair.OnStoreOpened()
    local settings = GetSettings()
    if settings.merchant.enabled and CanStoreRepair() then
        RepairWithGold(settings.merchant)
    end
    if settings.buyRepairKits.enabled then
        BuyUpTo(REPAIR_KIT_ITEM_ID, settings.buyRepairKits.amount)
    end
    if settings.buyBridgeKits.enabled then
        BuyUpTo(BRIDGE_REPAIR_KIT_ITEM_ID, settings.buyBridgeKits.amount)
    end
end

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
    Repair.UpdateEventRegistrations()
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Settings menu

function Repair:BuildMenu(controls)
    local Menu = UA.Menu
    local bind = Menu.Binder("Repair")
    local updateEvents = { onChange = Repair.UpdateEventRegistrations }

    Menu.AddSubmenu(controls, SI_ULTRAASSISTANT_REPAIR_MENU, {
        Menu.Header(SI_ULTRAASSISTANT_REPAIR_HEADER_MERCHANT),
        bind.Checkbox("merchant", "enabled", SI_ULTRAASSISTANT_REPAIR_MERCHANT_ENABLED, SI_ULTRAASSISTANT_REPAIR_MERCHANT_ENABLED_TOOLTIP),
        bind.Slider("merchant", "conditionBelow", SI_ULTRAASSISTANT_REPAIR_MERCHANT_CONDITION, SI_ULTRAASSISTANT_REPAIR_MERCHANT_CONDITION_TOOLTIP, 1, 100, 1, { disabledBy = "merchant" }),
        bind.Checkbox("merchant", "includeBackpack", SI_ULTRAASSISTANT_REPAIR_MERCHANT_BACKPACK, nil, { disabledBy = "merchant" }),

        Menu.Header(SI_ULTRAASSISTANT_REPAIR_HEADER_BUY),
        bind.Checkbox("buyRepairKits", "enabled", SI_ULTRAASSISTANT_REPAIR_BUY_KITS, SI_ULTRAASSISTANT_REPAIR_BUY_KITS_TOOLTIP),
        bind.Slider("buyRepairKits", "amount", SI_ULTRAASSISTANT_REPAIR_BUY_AMOUNT, SI_ULTRAASSISTANT_REPAIR_BUY_AMOUNT_TOOLTIP, 1, 100, 1, { disabledBy = "buyRepairKits" }),
        bind.Checkbox("buyBridgeKits", "enabled", SI_ULTRAASSISTANT_REPAIR_BUY_BRIDGE_KITS, SI_ULTRAASSISTANT_REPAIR_BUY_BRIDGE_KITS_TOOLTIP),
        bind.Slider("buyBridgeKits", "amount", SI_ULTRAASSISTANT_REPAIR_BUY_AMOUNT, SI_ULTRAASSISTANT_REPAIR_BUY_AMOUNT_TOOLTIP, 1, 100, 1, { disabledBy = "buyBridgeKits" }),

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
end
