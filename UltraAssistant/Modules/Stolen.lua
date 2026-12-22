local UA = UltraAssistant
local Utils, Events, ItemKinds = UA.Utils, UA.Events, UA.ItemKinds

-- Stolen items & fence
--   for every kind of stolen item: keep, launder, sell at the fence, or destroy
--   weapons / armor / jewelry: the same quality x trait grid as for items that are not stolen (selected ones are sold)
--   at the fence: sells stolen junk and launders, within the fence's daily limits and your gold
local QUALITY_OFF = -1

local function ActionDefaults()
    local actions = {}
    for _, entry in ipairs(ItemKinds.ORDER) do actions[entry[1]] = "keep" end
    actions.trash = "sell"
    actions.nowhereKeys = "launder"
    return actions
end

local Stolen = UA:RegisterModule({
    name = "Stolen",
    defaults = {
        enabled = true,
        actions = ActionDefaults(),
        useClothingRules = true,
        useNormalGearRules = true,
        gear = { weapons = ItemKinds.NewGrid(), armor = ItemKinds.NewGrid(), jewelry = ItemKinds.NewGrid() },
        ornate = false,
        intricate = false,
        glyphs = QUALITY_OFF,
        fence = { sell = true, launder = true, atPirharri = false, showLimits = true },
        destroy = { enabled = false, maxValue = 0, maxQuality = ITEM_DISPLAY_QUALITY_NORMAL },
    },
})

Stolen.ACTION_KEEP = "keep"
Stolen.ACTION_LAUNDER = "launder"
Stolen.ACTION_SELL = "sell"
Stolen.ACTION_DESTROY = "destroy"

local SELL_DELAY_MS = 150
local LAUNDER_DELAY_MS = 250

local function GetSettings()
    return UA.settings.Stolen
end

-- ---------------------------------------------------------------------------------------------------------------------
-- What to do with a stolen item (no game calls in here)

-- item: facts from Junk.GetItemFacts; settings: Stolen settings; rules: Junk rules (exceptions for gear)
function Stolen.GetAction(item, settings, rules)
    if not settings.enabled or item.kind == nil then return Stolen.ACTION_KEEP end
    local action = settings.actions[item.kind] or Stolen.ACTION_KEEP
    if ItemKinds.LAUNDER_ONLY[item.kind] then
        return action == Stolen.ACTION_LAUNDER and Stolen.ACTION_LAUNDER or Stolen.ACTION_KEEP
    end
    if ItemKinds.GEAR[item.kind] then
        local isKept = UA.Junk.IsGearKept(item, rules)
        if not isKept and UA.Junk.MatchesGearRules(item, settings, rules) then return Stolen.ACTION_SELL end
        -- the exceptions (sets, researchable, uncollected) never let gear be sold or destroyed
        if isKept and (action == Stolen.ACTION_SELL or action == Stolen.ACTION_DESTROY) then return Stolen.ACTION_KEEP end
        return action
    end
    if item.kind == "glyphs" and settings.glyphs ~= QUALITY_OFF and item.quality <= settings.glyphs then
        return Stolen.ACTION_SELL
    end
    return action
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Fence

local function IsPirharri()
    return zo_strlower(GetUnitName("interact")):find("pirharri", 1, true) ~= nil
end

local launderedCount, launderedGold = 0, 0

local function PrintLaunderSummary()
    if launderedCount > 0 then
        Utils.Print(SI_ULTRAASSISTANT_STOLEN_CHAT_LAUNDERED, launderedCount, Utils.FormatGold(launderedGold))
    end
    launderedCount, launderedGold = 0, 0
end

-- Stolen items (not junk) that should be laundered, as { slotIndex, quantity, price }, within the limit and the gold
local function GetLaunderList(remainingLaunders)
    local settings, rules = GetSettings(), UA.settings.Junk.rules
    local list, gold, isLimited = {}, Utils.GetGold(), false
    Utils.ForEachSlot(BAG_BACKPACK, function(slotIndex)
        if not IsItemStolen(BAG_BACKPACK, slotIndex) or IsItemJunk(BAG_BACKPACK, slotIndex) then return end
        if IsItemPlayerLocked(BAG_BACKPACK, slotIndex) or UA.FCOIS.IsLockedAt("IsLaunderLocked", BAG_BACKPACK, slotIndex) then return end
        local item = UA.Junk.GetItemFacts(BAG_BACKPACK, slotIndex)
        if Stolen.GetAction(item, settings, rules) ~= Stolen.ACTION_LAUNDER then return end
        local stack = GetSlotStackSize(BAG_BACKPACK, slotIndex)
        local pricePerItem = GetItemLaunderPrice(BAG_BACKPACK, slotIndex)
        local quantity = zo_min(stack, remainingLaunders)
        if pricePerItem > 0 then quantity = zo_min(quantity, zo_floor(gold / pricePerItem)) end
        if quantity < stack then isLimited = true end
        if quantity > 0 then
            list[#list + 1] = { slotIndex = slotIndex, quantity = quantity, price = quantity * pricePerItem }
            remainingLaunders = remainingLaunders - quantity
            gold = gold - quantity * pricePerItem
        end
        return remainingLaunders <= 0
    end)
    return list, isLimited
end

local function Launder(canLaunder)
    if not canLaunder or not GetSettings().fence.launder then return end
    local total, used = GetFenceLaunderTransactionInfo()
    local list, isLimited = GetLaunderList(total - used)
    if isLimited then Utils.Print(SI_ULTRAASSISTANT_STOLEN_CHAT_LAUNDER_LIMIT) end
    if #list == 0 then return end
    launderedCount, launderedGold = 0, 0
    Utils.RunQueue("StolenLaunder", list, LAUNDER_DELAY_MS, function(entry)
        if IsItemStolen(BAG_BACKPACK, entry.slotIndex) then
            LaunderItem(BAG_BACKPACK, entry.slotIndex, entry.quantity)
            launderedCount = launderedCount + entry.quantity
            launderedGold = launderedGold + entry.price
        end
    end, PrintLaunderSummary)
end

local function OnFenceOpened(_, canSell, canLaunder)
    local fence = GetSettings().fence
    if not GetSettings().enabled or (IsPirharri() and not fence.atPirharri) then return end

    if fence.showLimits then
        local totalSells, usedSells = GetFenceSellTransactionInfo()
        local totalLaunders, usedLaunders = GetFenceLaunderTransactionInfo()
        Utils.Print(SI_ULTRAASSISTANT_STOLEN_CHAT_LIMITS, totalSells - usedSells, totalSells, totalLaunders - usedLaunders, totalLaunders)
    end

    local slots = (canSell and fence.sell) and UA.Junk.GetSellableJunkSlots(true) or {}
    local totalSells, usedSells = GetFenceSellTransactionInfo()
    -- the limit counts single items, not stacks: of the last stack only the part that still fits is sold
    local remainingSells = totalSells - usedSells
    local sales, isLimited = {}, false
    for _, slotIndex in ipairs(slots) do
        local stack = GetSlotStackSize(BAG_BACKPACK, slotIndex)
        local quantity = zo_min(stack, remainingSells)
        if quantity < stack then isLimited = true end
        if quantity > 0 then
            sales[#sales + 1] = { slotIndex = slotIndex, quantity = quantity }
            remainingSells = remainingSells - quantity
        end
    end
    if isLimited then Utils.Print(SI_ULTRAASSISTANT_STOLEN_CHAT_SELL_LIMIT) end
    if #sales > 0 then
        UA.Junk.StartSellSummary()
        Utils.RunQueue("JunkSell", sales, SELL_DELAY_MS, function(sale)
            if IsItemJunk(BAG_BACKPACK, sale.slotIndex) then
                SellInventoryItem(BAG_BACKPACK, sale.slotIndex, zo_min(sale.quantity, GetSlotStackSize(BAG_BACKPACK, sale.slotIndex)))
            end
        end, function() Launder(canLaunder) end)
    else
        Launder(canLaunder)
    end
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Setup

-- Settings of 2.0 / 2.1 kept the stolen rules in the Junk settings (Junk.MigrateSettings left them there for us).
local function MigrateSettings(settings)
    local junk = UA.settings.Junk
    local legacy = junk.rules.legacyStolen
    if legacy then
        if legacy.trash ~= nil then settings.actions.trash = legacy.trash and Stolen.ACTION_SELL or Stolen.ACTION_KEEP end
        if legacy.treasures ~= nil then settings.actions.treasures = legacy.treasures and Stolen.ACTION_SELL or Stolen.ACTION_KEEP end
        settings.ornate, settings.intricate = legacy.ornate == true, legacy.intricate == true
        if type(legacy.glyphs) == "number" then settings.glyphs = legacy.glyphs end
        for _, kind in ipairs({ "weapons", "armor", "jewelry" }) do
            if type(legacy[kind]) == "table" then settings.gear[kind] = ItemKinds.GridFromLimits(legacy[kind].noTrait, legacy[kind].withTrait) end
        end
        local categoryToKind = { materials = "materials", boosters = "boosters", runes = "runes", glyphs = "glyphs",
                                 furnishings = "furnishings", soulGems = "soulGems", lockpicks = "lockpicks", tools = "tools",
                                 trophies = "treasureMaps", containers = "containers", recipes = "recipes", motifs = "motifs",
                                 potions = "potions", foodAndDrinks = "food", ingredients = "ingredients", lures = "lures" }
        for category, isOn in pairs(legacy.categories or {}) do
            local kind = categoryToKind[category]
            if kind and isOn then settings.actions[kind] = Stolen.ACTION_SELL end
            if category == "foodAndDrinks" and isOn then settings.actions.drinks = Stolen.ACTION_SELL end
        end
        junk.rules.legacyStolen = nil
    end
    if junk.legacyStolenDestroy then
        for key, value in pairs(junk.legacyStolenDestroy) do settings.destroy[key] = value end
        junk.legacyStolenDestroy = nil
    end
    if junk.legacyFenceSell ~= nil then
        settings.fence.sell = junk.legacyFenceSell
        junk.legacyFenceSell = nil
    end
    -- up to 3.4 raw materials followed the line of the refined ones
    if not settings.hasRawMaterials then
        if settings.actions.rawMaterials == Stolen.ACTION_KEEP then settings.actions.rawMaterials = settings.actions.materials end
        settings.hasRawMaterials = true
    end
end
Stolen.MigrateSettings = MigrateSettings

function Stolen.UpdateEventRegistrations()
    Events.SetRegistered(GetSettings().enabled, "StolenFence", EVENT_OPEN_FENCE, OnFenceOpened)
end

function Stolen:Initialize()
    MigrateSettings(GetSettings())
    Stolen.UpdateEventRegistrations()
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Settings menu

function Stolen:BuildMenu(controls)
    local Menu = UA.Menu
    local bind = Menu.Binder("Stolen")
    local isOff = { disabledBy = function() return not GetSettings().enabled end }
    local actionNames = {
        GetString(SI_ULTRAASSISTANT_STOLEN_ACTION_KEEP), GetString(SI_ULTRAASSISTANT_STOLEN_ACTION_LAUNDER),
        GetString(SI_ULTRAASSISTANT_STOLEN_ACTION_SELL), GetString(SI_ULTRAASSISTANT_STOLEN_ACTION_DESTROY),
    }
    local actionValues = { Stolen.ACTION_KEEP, Stolen.ACTION_LAUNDER, Stolen.ACTION_SELL, Stolen.ACTION_DESTROY }

    local list = {
        Menu.Header(SI_ULTRAASSISTANT_STOLEN_HEADER),
        Menu.Description(SI_ULTRAASSISTANT_STOLEN_DESCRIPTION),
        bind.Checkbox(nil, "enabled", SI_ULTRAASSISTANT_STOLEN_ENABLED, nil,
                { onChange = function()
                    Stolen.UpdateEventRegistrations()
                    UA.Junk.UpdateEventRegistrations()
                end }),
        bind.Checkbox(nil, "useClothingRules", SI_ULTRAASSISTANT_STOLEN_CLOTHING, SI_ULTRAASSISTANT_STOLEN_CLOTHING_TOOLTIP, isOff),
        bind.Checkbox(nil, "useNormalGearRules", SI_ULTRAASSISTANT_STOLEN_NORMAL_GEAR, SI_ULTRAASSISTANT_STOLEN_NORMAL_GEAR_TOOLTIP, isOff),
        Menu.Header(SI_ULTRAASSISTANT_STOLEN_HEADER_ACTIONS),
        Menu.Description(SI_ULTRAASSISTANT_STOLEN_ACTIONS_DESCRIPTION),
    }
    -- choosing "Destroy" also applies to stolen junk of that kind already in the backpack
    local actionOptions = { disabledBy = isOff.disabledBy, onChange = UA.Junk.DestroyCheapJunkSoon }
    local launderOnlyNames, launderOnlyValues = { actionNames[1], actionNames[2] }, { actionValues[1], actionValues[2] }
    for _, entry in ipairs(ItemKinds.ORDER) do
        if ItemKinds.LAUNDER_ONLY[entry[1]] then
            list[#list + 1] = bind.Dropdown("actions", entry[1], entry[2], SI_ULTRAASSISTANT_STOLEN_LAUNDER_ONLY_TOOLTIP,
                    launderOnlyNames, launderOnlyValues, isOff)
        else
            list[#list + 1] = bind.Dropdown("actions", entry[1], entry[2], SI_ULTRAASSISTANT_STOLEN_ACTION_TOOLTIP, actionNames, actionValues, actionOptions)
        end
    end
    list[#list + 1] = bind.QualityDropdown(nil, "glyphs", SI_ULTRAASSISTANT_STOLEN_GLYPHS, SI_ULTRAASSISTANT_STOLEN_GLYPHS_TOOLTIP, isOff)

    UA.Junk.AddGearGridControls(list, bind, "weapons", SI_ULTRAASSISTANT_STOLEN_GRID_HEADER_WEAPONS, isOff)
    UA.Junk.AddGearGridControls(list, bind, "armor", SI_ULTRAASSISTANT_STOLEN_GRID_HEADER_ARMOR, isOff)
    UA.Junk.AddGearGridControls(list, bind, "jewelry", SI_ULTRAASSISTANT_STOLEN_GRID_HEADER_JEWELRY, isOff)
    list[#list + 1] = Menu.Header(SI_ULTRAASSISTANT_GRID_HEADER_TRAITS)
    list[#list + 1] = bind.Checkbox(nil, "ornate", SI_ULTRAASSISTANT_STOLEN_ORNATE, nil, isOff)
    list[#list + 1] = bind.Checkbox(nil, "intricate", SI_ULTRAASSISTANT_STOLEN_INTRICATE, nil, isOff)

    list[#list + 1] = Menu.Header(SI_ULTRAASSISTANT_STOLEN_HEADER_FENCE)
    list[#list + 1] = bind.Checkbox("fence", "sell", SI_ULTRAASSISTANT_STOLEN_FENCE_SELL, SI_ULTRAASSISTANT_STOLEN_FENCE_SELL_TOOLTIP, isOff)
    list[#list + 1] = bind.Checkbox("fence", "launder", SI_ULTRAASSISTANT_STOLEN_FENCE_LAUNDER, SI_ULTRAASSISTANT_STOLEN_FENCE_LAUNDER_TOOLTIP, isOff)
    list[#list + 1] = bind.Checkbox("fence", "atPirharri", SI_ULTRAASSISTANT_STOLEN_FENCE_PIRHARRI, SI_ULTRAASSISTANT_STOLEN_FENCE_PIRHARRI_TOOLTIP, isOff)
    list[#list + 1] = bind.Checkbox("fence", "showLimits", SI_ULTRAASSISTANT_STOLEN_FENCE_LIMITS, nil, isOff)

    list[#list + 1] = Menu.Header(SI_ULTRAASSISTANT_JUNK_HEADER_DESTROY)
    UA.Junk.AddDestroyControls(list, bind, SI_ULTRAASSISTANT_STOLEN_DESTROY)
    Menu.AddSubmenu(controls, SI_ULTRAASSISTANT_STOLEN_MENU, list)
end
