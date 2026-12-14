-- Tests for Ultra Assistant, run by tests/run.py after the add-on was loaded into the simulated game (stubs.lua).
local UA = UltraAssistant
local results = { pass = 0, fail = 0 }

local function check(condition, message)
    if condition then
        results.pass = results.pass + 1
    else
        results.fail = results.fail + 1
        print("FAIL " .. message)
    end
end

local function reset()
    T.chat, T.calls = {}, {}
    T.ResetBags()
    T.currencies = { [CURRENCY_LOCATION_BANK] = {} }
    T.fireMoveEvents, T.bagSizes = true, nil
    T.updates, T.gold, T.interaction, T.dead, T.inCombat, T.mailOpen = {}, 1000, INTERACTION_NONE, false, false, false
    T.store, T.prices, T.loot = {}, {}, { items = {}, currency = {} }
    FCOIS = nil
    UA.Settings.Replace(UA.Settings.defaults)
end

local function newItem(slotIndex, item, isNew, bagId)
    T.Put(bagId or BAG_BACKPACK, slotIndex, item)
    T.Fire(EVENT_INVENTORY_SINGLE_SLOT_UPDATE, bagId or BAG_BACKPACK, slotIndex, isNew ~= false, 0, INVENTORY_UPDATE_REASON_DEFAULT, item.stack or 1)
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Settings menu: every control works and sits in its category

do
    reset()
    local controls = T.menuControls
    check(T.panel and T.panel.data.name == "Ultra Assistant", "panel registered")
    local topLevel = {}
    for _, control in ipairs(controls) do topLevel[#topLevel + 1] = control.type .. ":" .. tostring(control.name) end
    local expected = "header:General|description:nil|checkbox:Silent mode|checkbox:Own settings for this character|submenu:Repair|submenu:Junk|submenu:Stolen items|submenu:Banking|submenu:Loot|submenu:Import / Export"
    check(table.concat(topLevel, "|") == expected, "top level layout: " .. table.concat(topLevel, "|"))

    local count = 0
    local function walk(list, path)
        for _, control in ipairs(list) do
            count = count + 1
            local where = path .. " > " .. tostring(control.name)
            check(type(control.type) == "string", "type " .. where)
            if control.type ~= "description" then
                check(type(control.name) == "string" and control.name ~= "", "name " .. where)
            end
            if control.type == "checkbox" or control.type == "slider" or control.type == "dropdown" then
                local value = control.getFunc()
                check(value ~= nil, "value " .. where)
                check(type(value) == type(control.default), "default type " .. where)
                control.setFunc(value)
                check(control.getFunc() == value, "set/get " .. where)
                if control.type == "slider" then
                    check(value >= control.min and value <= control.max, "slider range " .. where)
                end
                if control.type == "dropdown" then
                    local found = false
                    for _, choice in ipairs(control.choicesValues) do found = found or choice == value end
                    check(found and #control.choices == #control.choicesValues, "dropdown values " .. where)
                end
            end
            if type(control.disabled) == "function" then control.disabled() end
            if type(control.text) == "function" then check(type(control.text()) == "string", "text " .. where) end
            if control.type == "submenu" then
                check(#control.controls > 0, "submenu not empty " .. where)
                walk(control.controls, where)
            end
        end
    end
    walk(controls, "menu")
    check(count > 60, "menu has all controls: " .. count)

    -- every submenu starts with a header (= its first category), the transfer one with its description
    for _, control in ipairs(controls) do
        if control.type == "submenu" and control.name ~= "Import / Export" then
            check(control.controls[1].type == "header", "submenu starts with a category: " .. control.name)
        end
    end
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Junk rules

do
    reset()
    local settings = UA.Utils.DeepCopy(UA.Settings.defaults.Junk)
    local notStolen, stolen = settings.rules.notStolen, settings.rules.stolen
    local function evaluate(item) return UA.Junk.Evaluate(item, settings) end
    local base = { itemType = ITEMTYPE_TRASH, quality = 1, sellValue = 5, traitInformation = ITEM_TRAIT_INFORMATION_NONE }
    local function with(changes)
        local item = {}
        for k, v in pairs(base) do item[k] = v end
        for k, v in pairs(changes) do item[k] = v end
        return item
    end
    local function gear(gearType, quality, changes)
        local item = with({ itemType = gearType == "weapon" and ITEMTYPE_WEAPON or ITEMTYPE_ARMOR, gearType = gearType, quality = quality })
        for k, v in pairs(changes or {}) do item[k] = v end
        return item
    end

    check(evaluate(base) == "junk", "trash is junk")
    check(evaluate(with({ isCrafted = true })) == nil, "crafted kept")
    check(evaluate(with({ isLocked = true })) == nil, "locked kept")
    check(evaluate(with({ isProtected = true })) == nil, "FCOIS protected kept")
    check(evaluate(with({ isFromExcludedSource = true })) == nil, "bank/mail items left alone")
    check(evaluate(with({ isFromExcludedSource = true, itemType = ITEMTYPE_POTION, isPermanentJunk = true })) == "junk", "permanent junk applies everywhere")
    check(evaluate(with({ itemType = ITEMTYPE_TREASURE })) == nil, "treasure kept by default")
    check(evaluate(with({ isStolen = true })) == "junk", "stolen trash junk")
    notStolen.trash = false
    check(evaluate(base) == nil and evaluate(with({ isStolen = true })) == "junk", "trash rules are separate for stolen and not stolen")

    -- trait / no trait
    check(evaluate(gear("weapon", 2)) == nil, "gear rules off by default")
    notStolen.weapons.noTrait = 2
    check(evaluate(gear("weapon", 2)) == "junk", "green weapon without trait")
    check(evaluate(gear("weapon", 2, { hasTrait = true })) == nil, "green weapon with trait kept")
    notStolen.weapons.withTrait = 1
    check(evaluate(gear("weapon", 1, { hasTrait = true })) == "junk", "white weapon with trait")
    check(evaluate(gear("weapon", 2, { hasTrait = true })) == nil, "green weapon with trait still kept")
    check(evaluate(gear("weapon", 2, { isStolen = true })) == nil, "stolen weapons use the stolen rules")
    stolen.weapons.noTrait = 3
    check(evaluate(gear("weapon", 3, { isStolen = true })) == "junk", "stolen blue weapon without trait")
    check(evaluate(gear("armor", 0)) == nil, "armor uses its own setting")
    notStolen.jewelry.withTrait = 2
    check(evaluate(gear("jewelry", 2, { hasTrait = true, itemType = ITEMTYPE_ARMOR })) == "junk", "jewelry with trait")
    check(evaluate(gear("weapon", 2, { isSet = true })) == nil, "set kept")
    check(evaluate(gear("weapon", 2, { traitInformation = ITEM_TRAIT_INFORMATION_CAN_BE_RESEARCHED })) == nil, "researchable kept")
    check(evaluate(gear("weapon", 2, { isUncollectedSetPiece = true })) == nil, "uncollected kept")
    notStolen.ornate, notStolen.intricate = true, true
    check(evaluate(gear("armor", 5, { hasTrait = true, traitInformation = ITEM_TRAIT_INFORMATION_ORNATE })) == "junk", "ornate any quality")
    check(evaluate(gear("armor", 5, { hasTrait = true, traitInformation = ITEM_TRAIT_INFORMATION_INTRICATE })) == "junk", "intricate any quality")
    check(evaluate(gear("armor", 5, { hasTrait = true, traitInformation = ITEM_TRAIT_INFORMATION_INTRICATE, isStolen = true })) == nil, "stolen intricate off")

    -- glyphs and other stolen items
    notStolen.glyphs = 1
    check(evaluate(with({ itemType = ITEMTYPE_GLYPH_WEAPON, quality = 1 })) == "junk", "glyph up to quality")
    check(evaluate(with({ itemType = ITEMTYPE_GLYPH_WEAPON, quality = 2 })) == nil, "better glyph kept")
    check(evaluate(with({ itemType = ITEMTYPE_POTION, isStolen = true })) == nil, "stolen potions kept by default")
    stolen.categories.potions = true
    check(evaluate(with({ itemType = ITEMTYPE_POTION, isStolen = true })) == "junk", "stolen potions category")
    check(evaluate(with({ itemType = ITEMTYPE_POTION })) == nil, "categories only for stolen items")
    for itemType, category in pairs(UA.Junk.STOLEN_CATEGORY_BY_ITEM_TYPE) do
        check(stolen.categories[category] ~= nil, "category has a setting: " .. category)
    end

    -- companions
    local companion = gear("armor", 2, { isCompanion = true, sellValue = 0 })
    check(evaluate(companion) == nil, "companion kept by default")
    settings.companion.action = "destroy"
    check(evaluate(companion) == "destroy", "companion destroy up to green")
    check(evaluate(gear("armor", 3, { isCompanion = true })) == nil, "blue companion kept")
    check(evaluate(gear("armor", 1, { isCompanion = true, isFromExcludedSource = true })) == nil, "companion item from the bank never destroyed")

    -- destroy instead of marking, by value and quality
    notStolen.trash = true
    settings.destroy.junk.enabled = true
    check(evaluate(with({ sellValue = 0 })) == "destroy", "worthless junk destroyed")
    check(evaluate(with({ sellValue = 1 })) == "junk", "junk with value marked")
    settings.destroy.junk.maxValue = 20
    check(evaluate(with({ sellValue = 20 })) == "destroy", "junk up to the value destroyed")
    check(evaluate(with({ sellValue = 0, quality = 2 })) == "junk", "better quality marked, not destroyed")
    check(evaluate(with({ sellValue = 0, isStolen = true })) == "junk", "stolen junk has its own destroy setting")
    settings.destroy.stolen.enabled = true
    check(evaluate(with({ sellValue = 0, isStolen = true })) == "destroy", "stolen junk destroyed")
    settings.rules.enabled = false
    check(evaluate(base) == nil, "rules off")

    -- settings of 2.0.0 are moved over
    local old = UA.Utils.DeepCopy(UA.Settings.defaults.Junk)
    old.rules.trash, old.rules.treasures, old.rules.ornate, old.rules.stolenTrash = false, true, true, false
    old.rules.weaponsQuality, old.rules.armorQuality, old.rules.jewelryQuality = 2, -1, 1
    old.destroy.worthlessJunk = true
    UA.Junk.MigrateSettings(old)
    check(old.rules.notStolen.trash == false and old.rules.notStolen.treasures == true and old.rules.notStolen.ornate == true, "2.0.0 rules moved")
    check(old.rules.notStolen.weapons.noTrait == 2 and old.rules.notStolen.weapons.withTrait == 2 and old.rules.notStolen.jewelry.noTrait == 1, "2.0.0 qualities moved")
    check(old.rules.stolen.trash == false and old.destroy.junk.enabled == true, "2.0.0 stolen and destroy moved")
    check(old.rules.trash == nil and old.rules.weaponsQuality == nil and old.destroy.worthlessJunk == nil, "old keys removed")
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Junk in the game: events and filters

do
    reset()
    newItem(1, { itemType = ITEMTYPE_TRASH })
    check(T.bags[BAG_BACKPACK][1].junk == true, "new trash marked")
    newItem(2, { itemType = ITEMTYPE_TRASH }, false)
    check(not T.bags[BAG_BACKPACK][2].junk, "stack change is ignored by the IS_NEW_ITEM filter")
    newItem(3, { itemType = ITEMTYPE_TRASH }, true, BAG_BANK)
    check(not T.bags[BAG_BANK][3].junk, "bank bag ignored by the BAG_ID filter")
    T.interaction = INTERACTION_BANK
    newItem(4, { itemType = ITEMTYPE_TRASH })
    check(not T.bags[BAG_BACKPACK][4].junk, "items from the bank window left alone")
    T.interaction = INTERACTION_NONE
    T.mailOpen = true
    newItem(5, { itemType = ITEMTYPE_TRASH })
    check(not T.bags[BAG_BACKPACK][5].junk, "items from the mail left alone")
    T.mailOpen = false
    check(T.ChatContains("as junk"), "chat message for marked item")

    UA.settings.Junk.companion.action = "destroy"
    newItem(6, { itemType = ITEMTYPE_ARMOR, companion = true, quality = 2, itemId = 66 })
    check(T.bags[BAG_BACKPACK][6] == nil and #T.CallsOf("DestroyItem") == 1, "green companion item destroyed")
    FCOIS = { IsDestroyLocked = function() return true end, IsVendorSellLocked = function() return false end }
    newItem(7, { itemType = ITEMTYPE_ARMOR, companion = true, quality = 1, itemId = 67 })
    check(T.bags[BAG_BACKPACK][7] ~= nil, "FCOIS destroy protection respected")
    FCOIS = nil

    -- permanent junk through the key binding
    reset()
    T.Put(BAG_BACKPACK, 10, { itemType = ITEMTYPE_POTION, itemId = 500 })
    T.Put(BAG_BACKPACK, 11, { itemType = ITEMTYPE_POTION, itemId = 500 })
    T.mouseControl = { dataEntry = { data = { bagId = BAG_BACKPACK, slotIndex = 10 } } }
    UltraAssistant.Junk.TogglePermanentJunkUnderMouse()
    check(UA.settings.Junk.permanent.items[500] ~= nil, "added to permanent junk")
    check(T.bags[BAG_BACKPACK][10].junk and T.bags[BAG_BACKPACK][11].junk, "all stacks marked at once")
    newItem(12, { itemType = ITEMTYPE_POTION, itemId = 500 })
    check(T.bags[BAG_BACKPACK][12].junk, "new permanent junk marked")
    UltraAssistant.Junk.TogglePermanentJunkUnderMouse()
    check(UA.settings.Junk.permanent.items[500] == nil, "removed from permanent junk")
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Merchant: sell first, then repair and buy

do
    reset()
    T.Put(BAG_BACKPACK, 1, { junk = true, sellValue = 100 })
    T.Put(BAG_WORN, 1, { condition = 50, repairCost = 300, itemType = ITEMTYPE_ARMOR })
    T.Put(BAG_WORN, 2, { condition = 100, repairCost = 0, itemType = ITEMTYPE_ARMOR })
    T.Fire(EVENT_OPEN_STORE)
    check(#T.CallsOf("SellAllJunk") == 1, "junk sold with SellAllJunk")
    check(#T.CallsOf("RepairItem") == 0, "repair waits for the gold of the sale")
    T.RunUpdates()
    check(#T.CallsOf("RepairItem") == 1, "damaged item repaired after the sale")
    check(T.gold == 1000 + 100 - 300, "gold used for repairs")
    T.Fire(EVENT_SELL_RECEIPT, "x", 1, 100)
    T.RunUpdates()
    check(T.ChatContains("Sold 1 item(s)"), "sale summary")

    reset()
    T.gold = 100
    T.Put(BAG_WORN, 1, { condition = 10, repairCost = 80 })
    T.Put(BAG_WORN, 2, { condition = 10, repairCost = 80 })
    T.Fire(EVENT_OPEN_STORE)
    check(#T.CallsOf("RepairItem") == 1 and T.ChatContains("Not enough gold"), "repairs only what the gold allows")

    -- FCOIS protected junk is not sold
    reset()
    FCOIS = { IsVendorSellLocked = function(_, slotIndex) return slotIndex == 2 end }
    T.Put(BAG_BACKPACK, 1, { junk = true })
    T.Put(BAG_BACKPACK, 2, { junk = true })
    T.Put(BAG_BACKPACK, 3, { junk = true, stolen = true })
    T.Fire(EVENT_OPEN_STORE)
    T.RunUpdates()
    local sold = T.CallsOf("SellInventoryItem")
    check(#sold == 1 and sold[1][2] == 1, "only unprotected, not stolen junk sold one by one")
    check(#T.CallsOf("SellAllJunk") == 0, "no SellAllJunk when protected junk exists")

    -- buy repair kits up to the wanted amount
    reset()
    UA.settings.Repair.buyRepairKits.enabled = true
    UA.settings.Repair.buyRepairKits.amount = 10
    T.Item({ itemId = 44879, link = "kitlink", kit = "normal" })
    T.store = { { link = "otherlink", price = 5 }, { link = "kitlink", price = 20 } }
    T.Item({ itemId = 1, link = "otherlink" })
    T.Put(BAG_BACKPACK, 5, { itemId = 44879, link = "kitlink", kit = "normal", stack = 3 })
    T.Fire(EVENT_OPEN_STORE)
    local bought = T.CallsOf("BuyStoreItem")
    check(#bought == 1 and bought[1][1] == 2 and bought[1][2] == 7, "bought the 7 missing kits")
    T.Fire(EVENT_CLOSE_STORE)
    T.Fire(EVENT_OPEN_STORE)
    check(#T.CallsOf("BuyStoreItem") == 1, "nothing bought when enough kits")

    -- fence
    reset()
    UA.settings.Junk.sell.fence = true
    UA.Junk.UpdateEventRegistrations()
    T.fenceSells = { total = 2, used = 1 }
    T.Put(BAG_BACKPACK, 1, { junk = true, stolen = true })
    T.Put(BAG_BACKPACK, 2, { junk = true, stolen = true })
    T.Fire(EVENT_OPEN_FENCE, true, true)
    T.RunUpdates()
    check(#T.CallsOf("SellInventoryItem") == 1 and T.ChatContains("daily limit"), "fence limit respected")
    UA.settings.Junk.sell.fence = false
    UA.Junk.UpdateEventRegistrations()
    check(T.HandlerCount(EVENT_OPEN_FENCE) == 0, "fence event unregistered when off")
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Repair kits and soul gems

do
    reset()
    check(T.HandlerCount(EVENT_INVENTORY_SINGLE_SLOT_UPDATE) == 3, "only junk, loot and banking listen by default")
    UA.settings.Repair.repairKits.enabled = true
    UA.settings.Repair.soulGems.enabled = true
    UA.Repair.UpdateEventRegistrations()
    local handlers = T.handlers[EVENT_INVENTORY_SINGLE_SLOT_UPDATE]
    local kitHandler = handlers["UltraAssistant_RepairKits"]
    check(kitHandler.filters[REGISTER_FILTER_BAG_ID] == BAG_WORN
            and kitHandler.filters[REGISTER_FILTER_INVENTORY_UPDATE_REASON] == INVENTORY_UPDATE_REASON_DURABILITY_CHANGE, "repair kit filters")

    T.Put(BAG_BACKPACK, 1, { kit = "crown", stack = 5 })
    T.Put(BAG_BACKPACK, 2, { kit = "group", stack = 5 })
    T.Put(BAG_BACKPACK, 3, { kit = "normal", stack = 1 })
    T.Put(BAG_WORN, 4, { condition = 5 })
    T.inCombat = true
    T.Fire(EVENT_INVENTORY_SINGLE_SLOT_UPDATE, BAG_WORN, 4, false, 0, INVENTORY_UPDATE_REASON_DURABILITY_CHANGE, 0)
    T.RunUpdates()
    check(#T.CallsOf("RepairItemWithRepairKit") == 0, "no kit used in combat")
    T.inCombat = false
    T.Fire(EVENT_PLAYER_COMBAT_STATE, false)
    local used = T.CallsOf("RepairItemWithRepairKit")
    check(#used == 1 and used[1][4] == 3, "normal kit used after combat")
    T.Put(BAG_WORN, 5, { condition = 5 })
    T.RunUpdates()
    check(#T.CallsOf("RepairItemWithRepairKit") == 1, "crown kits not used by default")
    check(T.ChatContains("no repair kit"), "tells when no kit is left")

    T.Put(BAG_BACKPACK, 6, { gem = "crown", stack = 3 })
    T.Put(BAG_BACKPACK, 7, { gem = "normal", stack = 3 })
    T.Put(BAG_WORN, 8, { charges = 2, maxCharges = 100 })
    T.Fire(EVENT_INVENTORY_SINGLE_SLOT_UPDATE, BAG_WORN, 8, false, 0, INVENTORY_UPDATE_REASON_ITEM_CHARGE, 0)
    local charged = T.CallsOf("ChargeItemWithSoulGem")
    check(#charged == 1 and charged[1][4] == 7, "normal soul gem used")
    T.Fire(EVENT_INVENTORY_SINGLE_SLOT_UPDATE, BAG_WORN, 8, false, 0, INVENTORY_UPDATE_REASON_ITEM_CHARGE, 0)
    check(#T.CallsOf("ChargeItemWithSoulGem") == 1, "full weapon not charged again")
    T.bags[BAG_WORN][8].charges = 1
    T.Fire(EVENT_INVENTORY_SINGLE_SLOT_UPDATE, BAG_WORN, 8, false, 0, INVENTORY_UPDATE_REASON_ITEM_CHARGE, 0)
    check(#T.CallsOf("ChargeItemWithSoulGem") == 1, "no new try within 10 seconds")
    T.now = 20000
    T.Fire(EVENT_INVENTORY_SINGLE_SLOT_UPDATE, BAG_WORN, 8, false, 0, INVENTORY_UPDATE_REASON_ITEM_CHARGE, 0)
    check(#T.CallsOf("ChargeItemWithSoulGem") == 2, "tries again after 10 seconds")

    -- a kit that keeps failing does not loop forever
    T.calls = {}
    local realRepair = RepairItemWithRepairKit
    RepairItemWithRepairKit = function(...) T.calls[#T.calls + 1] = { name = "RepairItemWithRepairKit", args = { ... } } end
    T.Put(BAG_BACKPACK, 9, { kit = "normal", stack = 50 })
    T.Put(BAG_WORN, 10, { condition = 1 })
    T.Fire(EVENT_INVENTORY_SINGLE_SLOT_UPDATE, BAG_WORN, 10, false, 0, INVENTORY_UPDATE_REASON_DURABILITY_CHANGE, 0)
    T.RunUpdates(100)
    check(#T.CallsOf("RepairItemWithRepairKit") == 10, "stops after 10 failing kits: " .. #T.CallsOf("RepairItemWithRepairKit"))
    RepairItemWithRepairKit = realRepair
    UA.settings.Repair.repairKits.enabled = false
    UA.settings.Repair.soulGems.enabled = false
    UA.Repair.UpdateEventRegistrations()
    check(T.HandlerCount(EVENT_INVENTORY_SINGLE_SLOT_UPDATE) == 3, "unregistered when switched off")
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Loot

do
    reset()
    local settings = UA.Utils.DeepCopy(UA.Settings.defaults.Loot)
    local function take(entry) return UA.Loot.ShouldTake(entry, settings) end
    check(take({ itemType = ITEMTYPE_RECIPE, price = 1 }), "price filter 0 takes all")
    settings.priceFilter.recipes = 500
    check(not take({ itemType = ITEMTYPE_RECIPE, price = 499, isKnown = true }), "cheap known recipe left")
    check(take({ itemType = ITEMTYPE_RECIPE, price = 500, isKnown = true }), "recipe at the price taken")
    check(take({ itemType = ITEMTYPE_RECIPE, price = 10, isKnown = false }), "unknown recipe taken")
    check(take({ itemType = ITEMTYPE_RECIPE, isKnown = true }), "no price taken by default")
    settings.priceFilter.keepWithoutPrice = false
    check(not take({ itemType = ITEMTYPE_RECIPE, isKnown = true }), "no price left when wanted")
    check(take({ itemType = ITEMTYPE_POTION, price = 1 }), "other items always taken")
    check(take({ itemType = ITEMTYPE_RECIPE, isQuest = true, price = 1, isKnown = true }), "quest items always taken")
    check(not take({ itemType = ITEMTYPE_POTION, isStolen = true }), "stolen left by default")
    settings.priceFilter.scribing = 1000
    check(not take({ itemType = ITEMTYPE_CRAFTED_ABILITY_SCRIPT, price = 999, isKnown = true }), "scribing filter")
    settings.priceFilter.furnishings = 1000
    check(take({ itemType = ITEMTYPE_FURNISHING, price = 1000 }), "furnishing filter")

    -- loot window
    T.gameAutoLoot = true
    local autoLootControl
    for _, control in ipairs(T.menuControls) do
        if control.name == "Loot" then
            for _, sub in ipairs(control.controls) do
                if sub.name == "Auto loot" and sub.type == "checkbox" then autoLootControl = sub end
            end
        end
    end
    autoLootControl.setFunc(true)
    check(T.gameAutoLoot == false and T.ChatContains("Auto Loot was turned off"), "game auto loot turned off")
    UA.settings.Loot.priceFilter.recipes = 1000
    T.Item({ itemId = 801, link = "cheapRecipe", itemType = ITEMTYPE_RECIPE, known = true })
    T.Item({ itemId = 802, link = "goodRecipe", itemType = ITEMTYPE_RECIPE, known = true })
    T.Item({ itemId = 803, link = "unknownRecipe", itemType = ITEMTYPE_RECIPE, known = false })
    T.Item({ itemId = 804, link = "potion", itemType = ITEMTYPE_POTION })
    T.prices = { cheapRecipe = 100, goodRecipe = 5000, unknownRecipe = 10 }
    T.loot.items = {
        { lootId = 1, link = "cheapRecipe" }, { lootId = 2, link = "goodRecipe" },
        { lootId = 3, link = "unknownRecipe" }, { lootId = 4, link = "potion" },
    }
    T.loot.currency = { [CURT_MONEY] = { 50, 0 } }
    T.Fire(EVENT_LOOT_UPDATED)
    local looted = {}
    for _, args in ipairs(T.CallsOf("LootItemById")) do looted[#looted + 1] = args[1] end
    check(table.concat(looted, ",") == "2,3,4", "looted: " .. table.concat(looted, ","))
    check(#T.CallsOf("LootCurrency") == 1, "gold looted")
    check(#T.CallsOf("EndLooting") == 1 and T.ChatContains("Left behind: cheapRecipe (100g)"), "window closed, left item listed")
    T.Fire(EVENT_LOOT_CLOSED)
    T.calls = {}
    T.loot.items = { { lootId = 5, link = "cheapRecipe" }, { lootId = 6, link = "potion", stolen = true } }
    T.Fire(EVENT_LOOT_UPDATED)
    check(#T.CallsOf("EndLooting") == 0 and #T.CallsOf("LootItemById") == 0, "window stays open when stolen items are left")
    T.Fire(EVENT_LOOT_UPDATED)
    check(#T.CallsOf("LootItemById") == 0, "loot window handled once")
    T.Fire(EVENT_LOOT_CLOSED)
    autoLootControl.setFunc(false)
    check(T.gameAutoLoot == true, "game auto loot turned on again")
    check(T.HandlerCount(EVENT_LOOT_UPDATED) == 0, "loot events off")

    -- notifications
    reset()
    newItem(1, { itemType = ITEMTYPE_RECIPE, known = false, link = "newRecipe", itemId = 900 })
    check(T.ChatContains("Unknown: newRecipe"), "unknown recipe told")
    newItem(2, { itemType = ITEMTYPE_WEAPON, trait = ITEM_TRAIT_INFORMATION_CAN_BE_RESEARCHED, link = "researchWeapon", itemId = 901 })
    check(T.ChatContains("Researchable: researchWeapon"), "researchable told")
    newItem(3, { itemType = ITEMTYPE_CRAFTED_ABILITY_SCRIPT, link = "script", itemId = 902 })
    check(T.ChatContains("Unknown scribing: script"), "unknown script told")
    T.knownScribing[903] = true
    newItem(4, { itemType = ITEMTYPE_CRAFTED_ABILITY, link = "grimoire", itemId = 903 })
    check(not T.ChatContains("grimoire"), "known grimoire not told")
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Right-click menu and banking rule dialog

do
    reset()
    ZO_ClearTable(UA.settings.Banking.items.rules)
    UA.ItemRuleDialog.OnInitialized(T.NewControl("UltraAssistantItemRuleDialog")) -- done by the XML in the game
    check(T.contextMenuCategory == LibCustomMenu.CATEGORY_LATE, "context menu registered through LibCustomMenu")

    T.Put(BAG_BACKPACK, 3, { itemId = 700, link = "ore", itemType = ITEMTYPE_RAW_MATERIAL, stack = 20, maxStack = 200 })
    T.contextMenu = nil
    T.contextMenuCallback({ bagId = BAG_BACKPACK, slotIndex = 3 })
    check(T.contextMenu and T.contextMenu.text == "Ultra Assistant", "Ultra Assistant entry in the right-click menu")
    check(T.contextMenu.entries[1].label == "Banking rule..." and #T.contextMenu.entries == 3, "entries for an item without a rule")
    T.contextMenu.entries[1].callback()
    local dialog = T.openDialog.dialog
    check(T.openDialog.name == "ULTRAASSISTANT_ITEM_RULE", "rule dialog opened")
    check(dialog:GetNamedChild("AmountEdit").text == "200", "new rule: one full stack")
    check(dialog:GetNamedChild("Destroy").checked == true, "new rule for a stackable item: destroy ticked")
    check(dialog:GetNamedChild("Item").text:find("ore", 1, true) ~= nil, "item shown in the dialog")
    local combo = dialog:GetNamedChild("Location").comboBox
    check(#combo.items == 3 and combo.items[3].name == "Guild bank: Traders", "locations: bank, house, each guild")

    dialog:GetNamedChild("AmountEdit"):SetText("50")
    T.openDialog.info.buttons[1].callback(dialog)
    local rule = UA.Banking.GetRule(700)
    check(rule and rule.amount == 50 and rule.location == "bank" and rule.destroyExcess == true, "rule saved")
    T.contextMenuCallback({ bagId = BAG_BACKPACK, slotIndex = 3 })
    check(T.contextMenu.entries[1].label == "Edit banking rule..." and T.contextMenu.entries[2].label == "Remove banking rule", "entries for an item with a rule")

    -- edit: the dialog shows the saved rule; choose the house storage
    T.contextMenu.entries[1].callback()
    check(dialog:GetNamedChild("AmountEdit").text == "50", "saved amount shown")
    combo.items[2].callback()
    T.openDialog.info.buttons[1].callback(dialog)
    check(UA.Banking.GetRule(700).location == "house", "location changed")
    T.contextMenuCallback({ bagId = BAG_BACKPACK, slotIndex = 3 })
    T.contextMenu.entries[2].callback()
    check(UA.Banking.GetRule(700) == nil, "rule removed from the menu")

    -- permanent junk from the menu
    T.contextMenuCallback({ bagId = BAG_BACKPACK, slotIndex = 3 })
    T.contextMenu.entries[#T.contextMenu.entries].callback()
    check(UA.settings.Junk.permanent.items[700] ~= nil, "permanent junk from the menu")
    T.contextMenu = nil
    T.contextMenuCallback({ bagId = BAG_WORN, slotIndex = 3 })
    check(T.contextMenu == nil, "no entry for equipped items")
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Banking: deposits

do
    reset()
    local rules = UA.settings.Banking.items.rules
    ZO_ClearTable(rules)
    rules[700] = { link = "ore", location = "bank", amount = 100, destroyExcess = false }
    T.Put(BAG_BACKPACK, 1, { itemId = 700, link = "ore", stack = 70, maxStack = 200 })
    T.Put(BAG_BACKPACK, 2, { itemId = 700, link = "ore", stack = 50, maxStack = 200 })
    T.Put(BAG_BANK, 0, { itemId = 999, link = "other" })
    T.Put(BAG_BANK, 5, { itemId = 700, link = "ore", stack = 10, maxStack = 200 })
    T.Fire(EVENT_OPEN_BANK, BAG_BANK)
    T.RunUpdates()
    local bank = UA.Utils.CountItemId(BAG_BANK, 700)
    check(bank == 100, "bank filled up to the amount: " .. bank)
    check(T.bags[BAG_BANK][5].stack == 100, "existing bank stack filled first")
    check(UA.Utils.CountItemId(BAG_BACKPACK, 700) == 30, "the rest stays in the backpack")
    check(T.ChatContains("Deposited 90x ore into Bank."), "deposit message")
    T.Fire(EVENT_CLOSE_BANK)

    -- house storage: only into the chest that is open
    reset()
    rules = UA.settings.Banking.items.rules
    ZO_ClearTable(rules)
    rules[701] = { link = "wood", location = "house", amount = 30, destroyExcess = false }
    T.Put(BAG_BACKPACK, 1, { itemId = 701, link = "wood", stack = 40 })
    T.Put(BAG_HOUSE_BANK_ONE, 0, { itemId = 701, link = "wood", stack = 10 })
    T.Fire(EVENT_OPEN_BANK, BAG_HOUSE_BANK_ONE + 2)
    T.RunUpdates()
    check(UA.Utils.CountItemId(BAG_HOUSE_BANK_ONE + 2, 701) == 20, "20 into the open chest (10 already in another chest)")
    check(UA.Utils.CountItemId(BAG_HOUSE_BANK_ONE, 701) == 10, "other chest untouched")
    check(#T.CallsOf("DepositCurrencyIntoBank") == 0, "no currencies at house storage")
    T.Fire(EVENT_CLOSE_BANK)
    check(UA.data.storedCounts.house[701] == 30, "house amount remembered for later")

    -- guild bank: whole stacks only, so the wanted part is split off first
    reset()
    rules = UA.settings.Banking.items.rules
    ZO_ClearTable(rules)
    UA.settings.Banking.items.guild = true
    UA.Banking.UpdateEventRegistrations()
    rules[702] = { link = "rune", location = "guild", guildId = 501, amount = 15, destroyExcess = false }
    T.Put(BAG_BACKPACK, 1, { itemId = 702, link = "rune", stack = 40 })
    T.Fire(EVENT_GUILD_BANK_ITEMS_READY)
    T.RunUpdates()
    local transfers = T.CallsOf("TransferToGuildBank")
    check(#transfers == 1 and UA.Utils.CountItemId(BAG_GUILDBANK, 702) == 15, "15 split off and sent to the guild bank")
    check(UA.Utils.CountItemId(BAG_BACKPACK, 702) == 25, "rest kept")
    T.Fire(EVENT_CLOSE_GUILD_BANK)
    check(UA.data.storedCounts.guild[501][702] == 15, "guild amount remembered")
    T.guildPermission = false
    T.Put(BAG_BACKPACK, 2, { itemId = 702, link = "rune", stack = 40 })
    rules[702].amount = 100
    T.calls = {}
    T.Fire(EVENT_GUILD_BANK_ITEMS_READY)
    T.RunUpdates()
    check(#T.CallsOf("TransferToGuildBank") == 0, "no deposit without guild bank permission")
    T.Fire(EVENT_CLOSE_GUILD_BANK)
    T.guildPermission = true
    UA.settings.Banking.items.guild = false
    UA.Banking.UpdateEventRegistrations()

    -- FCO ItemSaver deposit protection and junk are respected
    reset()
    rules = UA.settings.Banking.items.rules
    ZO_ClearTable(rules)
    rules[703] = { link = "gem", location = "bank", amount = 10, destroyExcess = false }
    FCOIS = { IsPlayerBankDepositLocked = function(_, slotIndex) return slotIndex == 1 end }
    T.Put(BAG_BACKPACK, 1, { itemId = 703, link = "gem", stack = 5 })
    T.Put(BAG_BACKPACK, 2, { itemId = 703, link = "gem", stack = 5, junk = true })
    T.Fire(EVENT_OPEN_BANK, BAG_BANK)
    T.RunUpdates()
    check(#T.CallsOf("RequestMoveItem") == 0, "protected and junk stacks stay")
    T.Fire(EVENT_CLOSE_BANK)
    FCOIS = nil

    -- currencies
    reset()
    local currencies = UA.settings.Banking.currencies
    currencies.enabled, currencies.gold.enabled, currencies.gold.keepMin, currencies.gold.keepMax = true, true, 500, 2000
    currencies.telVar.enabled, currencies.telVar.keepMin = true, 100
    T.gold = 5000
    T.currencies[CURRENCY_LOCATION_BANK][CURT_TELVAR_STONES] = 30
    T.Fire(EVENT_OPEN_BANK, BAG_BANK)
    local deposit, withdraw = T.CallsOf("DepositCurrencyIntoBank"), T.CallsOf("WithdrawCurrencyFromBank")
    check(#deposit == 1 and deposit[1][1] == CURT_MONEY and deposit[1][2] == 3000, "gold above the maximum deposited")
    check(#withdraw == 1 and withdraw[1][1] == CURT_TELVAR_STONES and withdraw[1][2] == 30, "tel var withdrawn up to what the bank has")
    T.Fire(EVENT_CLOSE_BANK)
    currencies.enabled = false
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Banking: destroy looted items above the amount

do
    reset()
    local rules = UA.settings.Banking.items.rules
    ZO_ClearTable(rules)
    rules[800] = { link = "leather", location = "bank", amount = 100, destroyExcess = true }
    rules[801] = { link = "silk", location = "bank", amount = 100, destroyExcess = false }
    T.Put(BAG_BANK, 0, { itemId = 800, link = "leather", stack = 90 })

    local function loot(slotIndex, itemId, link, stack, change)
        local existing = T.bags[BAG_BACKPACK][slotIndex]
        if existing then existing.stack = existing.stack + change else T.Put(BAG_BACKPACK, slotIndex, { itemId = itemId, link = link, stack = stack }) end
        T.Fire(EVENT_INVENTORY_SINGLE_SLOT_UPDATE, BAG_BACKPACK, slotIndex, existing == nil, 0, INVENTORY_UPDATE_REASON_DEFAULT, change)
    end

    loot(1, 800, "leather", 5, 5)
    check(T.bags[BAG_BACKPACK][1] and T.bags[BAG_BACKPACK][1].stack == 5, "under the amount: kept (95 of 100)")
    loot(1, 800, "leather", nil, 8) -- now 103: 3 above, split off and destroyed
    check(T.bags[BAG_BACKPACK][1].stack == 10, "only the 3 above the amount destroyed: " .. T.bags[BAG_BACKPACK][1].stack)
    check(#T.CallsOf("DestroyItem") == 1 and T.ChatContains("Destroyed 3x leather"), "split stack destroyed")
    loot(2, 800, "leather", 4, 4)
    check(T.bags[BAG_BACKPACK][2] == nil, "new stack fully above the amount destroyed")
    check(UA.Utils.CountItemId(BAG_BACKPACK, 800) + UA.Utils.CountItemId(BAG_BANK, 800) == 100, "exactly the amount left")

    loot(3, 801, "silk", 500, 500)
    check(T.bags[BAG_BACKPACK][3] ~= nil, "rule without the destroy box: nothing destroyed")

    T.interaction = INTERACTION_BANK
    loot(4, 800, "leather", 20, 20)
    check(T.bags[BAG_BACKPACK][4] ~= nil, "never destroys what you take out of a bank")
    T.interaction = INTERACTION_NONE
    T.bags[BAG_BACKPACK][4] = nil

    T.Put(BAG_BACKPACK, 5, { itemId = 800, link = "leather", stack = 1, locked = true })
    T.Fire(EVENT_INVENTORY_SINGLE_SLOT_UPDATE, BAG_BACKPACK, 5, true, 0, INVENTORY_UPDATE_REASON_DEFAULT, 1)
    check(T.bags[BAG_BACKPACK][5] ~= nil, "locked items never destroyed")
    T.bags[BAG_BACKPACK][5] = nil

    -- house and guild amounts count with their last known value
    rules[802] = { link = "cloth", location = "house", amount = 50, destroyExcess = true }
    UA.data.storedCounts.house[802] = 50
    loot(6, 802, "cloth", 2, 2)
    check(T.bags[BAG_BACKPACK][6] == nil, "house storage amount counted")

    UA.settings.Banking.destroyExcess.enabled = false
    UA.Banking.UpdateEventRegistrations()
    loot(7, 800, "leather", 9, 9)
    check(T.bags[BAG_BACKPACK][7] ~= nil, "switched off: nothing destroyed")
    UA.settings.Banking.destroyExcess.enabled = true
    UA.Banking.UpdateEventRegistrations()
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Import / Export and settings

do
    reset()
    UA.settings.Junk.rules.notStolen.weapons.noTrait = 3
    UA.settings.Junk.permanent.items[123] = "|H1:item:123|hName with | and : signs|h"
    UA.settings.Loot.priceFilter.recipes = 750
    local text = UA.Serializer.Encode(UA.Settings.GetExportableSettings())
    check(text:match("^UA2:[%w%+/=]+:%d+$") ~= nil, "export text format")
    local data = UA.Serializer.Decode(text)
    check(data and data.Junk.rules.notStolen.weapons.noTrait == 3 and data.Loot.priceFilter.recipes == 750, "round trip")
    check(data.Junk.permanent.items[123] == "|H1:item:123|hName with | and : signs|h", "item links survive")

    local tampered = text:gsub(":(%d+)$", function(sum) return ":" .. (tonumber(sum) + 1) end)
    local bad, reason = UA.Serializer.Decode(tampered)
    check(bad == nil and reason == "checksum", "changed text refused")
    check(UA.Serializer.Decode("hello") == nil, "random text refused")
    check(UA.Serializer.Decode("UA2:dA==:0") == nil, "broken body refused")
    check(UA.Serializer.Decode("  " .. text:sub(1, 20) .. "\n" .. text:sub(21) .. "  ") ~= nil, "line breaks from copying ignored")

    reset()
    UA.Settings.Replace(data)
    check(UA.settings.Junk.rules.notStolen.weapons.noTrait == 3 and UA.settings.Junk.rules.notStolen.trash == true, "import keeps defaults for missing keys")
    UA.Settings.Replace({ Junk = { rules = { notStolen = { trash = false } } }, Unknown = { x = 1 } })
    check(UA.settings.Junk.rules.notStolen.trash == false and UA.settings.Junk.rules.keepSets == true and UA.settings.Unknown == nil, "partial import")
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Slash command and key bindings

do
    reset()
    SLASH_COMMANDS["/ua"]("")
    check(T.openedPanel == T.panel, "/ua opens the settings")
    SLASH_COMMANDS["/ua"]("junk")
    check(T.ChatContains("permanent junk list is empty"), "/ua junk")
    ZO_ClearTable(UA.settings.Banking.items.rules)
    SLASH_COMMANDS["/ua"]("bank")
    check(T.ChatContains("no banking rules yet"), "/ua bank")
    SLASH_COMMANDS["/ua"]("something")
    check(T.ChatContains("/ua help"), "help for unknown command")
    check(type(UltraAssistant.Junk.TogglePermanentJunkUnderMouse) == "function" and type(UltraAssistant.Menu.Open) == "function"
            and type(UltraAssistant.Junk.ToggleJunkUnderMouse) == "function" and type(UltraAssistant.Junk.DestroyUnderMouse) == "function", "binding functions exist")
    T.Put(BAG_BACKPACK, 9, { itemType = ITEMTYPE_POTION, quality = 3 })
    T.mouseControl = { dataEntry = { data = { bagId = BAG_BACKPACK, slotIndex = 9 } } }
    UltraAssistant.Junk.ToggleJunkUnderMouse()
    check(T.bags[BAG_BACKPACK][9].junk == true, "junk key marks")
    UltraAssistant.Junk.ToggleJunkUnderMouse()
    check(T.bags[BAG_BACKPACK][9].junk == false, "junk key unmarks")
    UltraAssistant.Junk.DestroyUnderMouse()
    check(T.bags[BAG_BACKPACK][9] ~= nil, "destroy key refuses better items")
    T.bags[BAG_BACKPACK][9].quality = 1
    T.links[T.bags[BAG_BACKPACK][9].link].quality = 1
    UltraAssistant.Junk.DestroyUnderMouse()
    check(T.bags[BAG_BACKPACK][9] == nil, "destroy key destroys")
    UA.settings.General.silentMode = true
    T.chat = {}
    newItem(1, { itemType = ITEMTYPE_TRASH })
    check(#T.chat == 0, "silent mode")
end

print(string.format("RESULT %d pass, %d fail", results.pass, results.fail))
