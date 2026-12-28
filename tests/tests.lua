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
    ZO_ClearTable(UA.characterData.banking.kept)
    ZO_ClearTable(UA.characterData.banking.withdrawn)
    UA.characterData.banking.withdrawnCopies = {}
    UA.Banking.UpdateEventRegistrations()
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
    local expected = "header:General|description:nil|checkbox:Silent mode|checkbox:Welcome message after logging in|checkbox:/ua home: arrive outside the house"
            .. "|checkbox:Own settings for this character|submenu:Repair|submenu:Shopping|submenu:Junk|submenu:Stolen items & fence|submenu:Banking"
            .. "|submenu:Food, potions & poisons|submenu:Loot|submenu:Trait research|submenu:Trait research: weapons"
            .. "|submenu:Trait research: armor and shields|submenu:Trait research: jewelry|submenu:Crafting stations|submenu:Import / Export"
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
                -- longer labels are cut off in the settings panel (full width fits about 45 characters)
                check(#control.name <= 45, "label fits: " .. control.name)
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
    check(count > 250, "menu has all controls: " .. count)

    -- every submenu starts with a header (= its first category), the transfer one with its description
    for _, control in ipairs(controls) do
        if control.type == "submenu" and control.name ~= "Import / Export" then
            check(control.controls[1].type == "header", "submenu starts with a category: " .. control.name)
        end
    end
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Junk rules (not stolen) and the quality x trait grid

local function itemWith(base, changes)
    local item = {}
    for k, v in pairs(base) do item[k] = v end
    for k, v in pairs(changes or {}) do item[k] = v end
    return item
end

do
    reset()
    local settings = UA.Utils.DeepCopy(UA.Settings.defaults.Junk)
    local stolenSettings = UA.Utils.DeepCopy(UA.Settings.defaults.Stolen)
    local rules = settings.rules
    local function evaluate(item) return UA.Junk.Evaluate(item, settings, stolenSettings) end
    local base = { itemId = 1, kind = "trash", itemType = ITEMTYPE_TRASH, quality = 1, sellValue = 5, traitInformation = ITEM_TRAIT_INFORMATION_NONE }
    local function with(changes) return itemWith(base, changes) end
    local kinds = { weapon = "weapons", armor = "armor", jewelry = "jewelry" }
    local function gear(gearType, quality, changes)
        local item = with({ itemType = gearType == "weapon" and ITEMTYPE_WEAPON or ITEMTYPE_ARMOR, gearType = gearType, kind = kinds[gearType], quality = quality })
        for k, v in pairs(changes or {}) do item[k] = v end
        return item
    end

    check(evaluate(base) == "junk", "trash is junk")
    local untouchable = with()
    untouchable.kind = nil
    check(evaluate(untouchable) == nil, "never-touch items (Wabbajack, keys) left alone")
    check(evaluate(with({ isCrafted = true })) == nil, "crafted kept")
    check(evaluate(with({ isLocked = true })) == nil, "locked kept")
    check(evaluate(with({ isProtected = true })) == nil, "FCOIS protected kept")
    check(evaluate(with({ isFromExcludedSource = true })) == nil, "bank/mail items left alone")
    check(evaluate(with({ isFromExcludedSource = true, itemType = ITEMTYPE_POTION, kind = "potions", isPermanentJunk = true })) == "junk", "permanent junk applies everywhere")
    check(evaluate(with({ itemType = ITEMTYPE_TREASURE, kind = "treasures" })) == nil, "treasure kept by default")
    check(evaluate(with({ itemType = ITEMTYPE_TROPHY, kind = "other", isSellToMerchant = true })) == "junk", "\"sell to a merchant\" items")
    rules.trash = false
    check(evaluate(base) == nil, "trash switch")
    rules.trash = true

    -- quality x trait grid
    local grid = rules.gear.weapons.byQuality
    check(evaluate(gear("weapon", 2)) == nil, "grid keeps everything by default")
    grid[2] = UA.ItemKinds.GRID_NO_TRAIT
    check(evaluate(gear("weapon", 2)) == "junk", "green weapon without trait")
    check(evaluate(gear("weapon", 2, { hasTrait = true })) == nil, "green weapon with trait kept")
    grid[2] = UA.ItemKinds.GRID_WITH_TRAIT
    check(evaluate(gear("weapon", 2, { hasTrait = true })) == "junk" and evaluate(gear("weapon", 2)) == nil, "only with trait")
    grid[2] = UA.ItemKinds.GRID_ALWAYS
    check(evaluate(gear("weapon", 2, { hasTrait = true })) == "junk" and evaluate(gear("weapon", 2)) == "junk", "with or without trait")
    check(evaluate(gear("weapon", 3)) == nil, "other qualities have their own choice")
    rules.gear.weapons.maxValue = 50
    check(evaluate(gear("weapon", 2, { sellValue = 50 })) == "junk" and evaluate(gear("weapon", 2, { sellValue = 51 })) == nil, "value slider")
    check(evaluate(gear("armor", 2)) == nil, "armor has its own grid")
    rules.gear.jewelry.byQuality[4] = UA.ItemKinds.GRID_WITH_TRAIT
    check(evaluate(gear("jewelry", 4, { hasTrait = true })) == "junk", "purple jewelry with trait")
    check(evaluate(gear("weapon", 2, { isSet = true })) == nil, "set kept")
    check(evaluate(gear("weapon", 2, { traitInformation = ITEM_TRAIT_INFORMATION_CAN_BE_RESEARCHED })) == nil, "researchable kept")
    check(evaluate(gear("weapon", 2, { isUncollectedSetPiece = true })) == nil, "uncollected kept")
    rules.keepSets = false
    check(evaluate(gear("weapon", 2, { isSet = true })) == "junk", "sets can be allowed")
    rules.ornate, rules.intricate = true, true
    check(evaluate(gear("armor", 5, { hasTrait = true, traitInformation = ITEM_TRAIT_INFORMATION_ORNATE })) == "junk", "ornate any quality")
    check(evaluate(gear("armor", 5, { hasTrait = true, traitInformation = ITEM_TRAIT_INFORMATION_INTRICATE })) == "junk", "intricate any quality")

    -- glyphs
    rules.glyphs = 1
    check(evaluate(with({ itemType = ITEMTYPE_GLYPH_WEAPON, kind = "glyphs", quality = 1 })) == "junk", "glyph up to quality")
    check(evaluate(with({ itemType = ITEMTYPE_GLYPH_WEAPON, kind = "glyphs", quality = 2 })) == nil, "better glyph kept")

    -- quest protections
    check(evaluate(with({ itemId = 100394, itemType = ITEMTYPE_TROPHY, kind = "other", isSellToMerchant = true })) == nil, "rare fish protected by default")
    check(evaluate(with({ itemId = 54381 })) == "junk", "Nibbles and Bits items: protection off by default")
    settings.questProtection.nibblesAndBits = true
    check(evaluate(with({ itemId = 54381 })) == nil, "Nibbles and Bits protection")
    settings.questProtection.matterOfLeisure = true
    rules.treasures = true
    check(evaluate(with({ itemType = ITEMTYPE_TREASURE, kind = "treasures", treasureTypes = { "dolls" } })) == nil, "A Matter of Leisure treasure protected")
    check(evaluate(with({ itemType = ITEMTYPE_TREASURE, kind = "treasures", treasureTypes = { "statues" } })) == "junk", "other treasure sold")

    -- companions
    local companion = gear("armor", 2, { isCompanion = true, sellValue = 0 })
    check(evaluate(companion) == nil, "companion kept by default")
    settings.companion.action = "destroy"
    check(evaluate(companion) == "destroy", "companion destroy up to green")
    check(evaluate(gear("armor", 3, { isCompanion = true })) == nil, "blue companion kept")
    check(evaluate(gear("armor", 1, { isCompanion = true, isFromExcludedSource = true })) == nil, "companion item from the bank never destroyed")

    -- destroy instead of marking, by value and quality
    settings.destroy.enabled = true
    check(evaluate(with({ sellValue = 0 })) == "destroy", "worthless junk destroyed")
    check(evaluate(with({ sellValue = 1 })) == "junk", "junk with value marked")
    settings.destroy.maxValue = 20
    check(evaluate(with({ sellValue = 20 })) == "destroy", "junk up to the value destroyed")
    check(evaluate(with({ sellValue = 0, quality = 2 })) == "junk", "better quality marked, not destroyed")
    rules.enabled = false
    check(evaluate(base) == nil, "rules off")
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Stolen items: an action for every kind, the same grid for gear

do
    reset()
    local settings = UA.Utils.DeepCopy(UA.Settings.defaults.Junk)
    local stolen = UA.Utils.DeepCopy(UA.Settings.defaults.Stolen)
    local function evaluate(item) return UA.Junk.Evaluate(item, settings, stolen) end
    local function action(item) return UA.Stolen.GetAction(item, stolen, settings.rules) end
    local base = { itemId = 1, kind = "trash", itemType = ITEMTYPE_TRASH, quality = 1, sellValue = 5, isStolen = true,
                   traitInformation = ITEM_TRAIT_INFORMATION_NONE }
    local function with(changes) return itemWith(base, changes) end

    for _, entry in ipairs(UA.ItemKinds.ORDER) do
        check(stolen.actions[entry[1]] ~= nil and type(entry[2]) == "number", "kind has an action and a name: " .. entry[1])
    end
    check(evaluate(base) == "junk", "stolen trash sold by default")
    check(evaluate(with({ kind = "potions", itemType = ITEMTYPE_POTION })) == nil, "stolen potions kept by default")
    stolen.actions.potions = "sell"
    check(evaluate(with({ kind = "potions", itemType = ITEMTYPE_POTION })) == "junk", "sell = marked as junk for the fence")
    stolen.actions.potions = "launder"
    check(evaluate(with({ kind = "potions", itemType = ITEMTYPE_POTION })) == nil and action(with({ kind = "potions" })) == "launder", "launder: not junk")
    stolen.actions.containers = "destroy"
    check(evaluate(with({ kind = "containers" })) == "destroy", "destroy action")
    settings.rules.trash = false
    check(evaluate(base) == "junk", "the not-stolen trash switch does not touch stolen trash")

    -- gear: grid sells, exceptions protect, rest follows the kind action
    local weapon = with({ kind = "weapons", gearType = "weapon", itemType = ITEMTYPE_WEAPON, quality = 3 })
    check(evaluate(weapon) == nil, "stolen weapon kept by default")
    stolen.gear.weapons.byQuality[3] = UA.ItemKinds.GRID_NO_TRAIT
    check(evaluate(weapon) == "junk", "stolen blue weapon without trait sold")
    check(evaluate(itemWith(weapon, { hasTrait = true })) == nil, "with trait kept")
    stolen.actions.weapons = "launder"
    check(action(itemWith(weapon, { hasTrait = true })) == "launder", "rest of the weapons laundered")
    stolen.actions.weapons = "destroy"
    check(action(itemWith(weapon, { isSet = true })) == "keep", "sets are never sold or destroyed")
    settings.rules.gear.weapons.byQuality[3] = UA.ItemKinds.GRID_ALWAYS
    check(evaluate(itemWith(weapon, { isStolen = false, kind = "weapons" })) == "junk" and stolen.gear.weapons.byQuality[3] == "noTrait", "stolen and not stolen grids are separate")
    stolen.intricate = true
    check(evaluate(itemWith(weapon, { traitInformation = ITEM_TRAIT_INFORMATION_INTRICATE, hasTrait = true })) == "junk", "stolen intricate")
    stolen.glyphs = 2
    check(evaluate(with({ kind = "glyphs", itemType = ITEMTYPE_GLYPH_ARMOR, quality = 2 })) == "junk", "stolen glyphs by quality")

    -- quest protection also for stolen items
    settings.questProtection.covetousCountess = true
    stolen.actions.treasures = "sell"
    check(evaluate(with({ kind = "treasures", itemType = ITEMTYPE_TREASURE, treasureTypes = { "games" } })) == nil, "Covetous Countess treasure protected")
    check(evaluate(with({ kind = "treasures", itemType = ITEMTYPE_TREASURE, treasureTypes = { "fishing supplies" } })) == "junk", "other treasure sold")

    -- destroy settings of their own
    stolen.destroy.enabled, stolen.destroy.maxValue = true, 10
    check(evaluate(with({ sellValue = 10 })) == "destroy" and evaluate(with({ sellValue = 11 })) == "junk", "stolen destroy by value")
    stolen.enabled = false
    check(evaluate(base) == nil, "stolen handling off")

    -- item kinds from item facts
    local K = UA.ItemKinds.GetKind
    for _, raw in ipairs({ ITEMTYPE_RAW_MATERIAL, ITEMTYPE_BLACKSMITHING_RAW_MATERIAL, ITEMTYPE_CLOTHIER_RAW_MATERIAL,
                           ITEMTYPE_WOODWORKING_RAW_MATERIAL, ITEMTYPE_JEWELRYCRAFTING_RAW_MATERIAL }) do
        check(K({ itemId = 1, itemType = raw }) == "rawMaterials", "raw material " .. raw)
    end
    check(K({ itemId = 1, itemType = ITEMTYPE_BLACKSMITHING_MATERIAL }) == "materials", "refined material")
    for _, case in ipairs({ { "sell", "junk" }, { "destroy", "destroy" }, { "keep" }, { "launder" } }) do
        local stolenRaw = UA.Utils.DeepCopy(UA.Settings.defaults.Stolen)
        stolenRaw.actions.rawMaterials = case[1]
        local ore = { itemId = 1, kind = "rawMaterials", itemType = ITEMTYPE_BLACKSMITHING_RAW_MATERIAL, quality = 1, sellValue = 5,
                      isStolen = true, stackValue = 5 }
        check(UA.Junk.Evaluate(ore, UA.Utils.DeepCopy(UA.Settings.defaults.Junk), stolenRaw) == case[2], "stolen ore: " .. case[1])
        check(UA.Stolen.GetAction(ore, stolenRaw, UA.Settings.defaults.Junk.rules) == case[1], "stolen ore action: " .. case[1])
    end
    local before = UA.Utils.DeepCopy(UA.Settings.defaults.Stolen)
    before.actions.materials = "launder"
    UA.Stolen.MigrateSettings(before)
    check(before.actions.rawMaterials == "launder", "raw materials take over the old choice")
    before.actions.rawMaterials = "keep"
    UA.Stolen.MigrateSettings(before)
    check(before.actions.rawMaterials == "keep", "only once")
    check(K({ itemId = 33235, itemType = ITEMTYPE_TOOL }) == nil, "Wabbajack never touched")
    check(K({ itemId = 223701, itemType = ITEMTYPE_TROPHY }) == nil, "Nowhere key never touched")
    check(K({ itemId = 224302, itemType = ITEMTYPE_TROPHY }) == "nowhereKeys", "Wondrous Nowhere Key")
    check(K({ itemId = 71779, itemType = ITEMTYPE_TROPHY }) == "edicts", "edicts")
    check(K({ itemId = 30357, itemType = ITEMTYPE_TOOL }) == "lockpicks", "lockpicks")
    check(K({ itemId = 5, itemType = ITEMTYPE_TROPHY, specializedItemType = SPECIALIZED_ITEMTYPE_TROPHY_TREASURE_MAP }) == "treasureMaps", "treasure maps")
    check(K({ itemId = 5, itemType = ITEMTYPE_POISON }) == "potions" and K({ itemId = 5, itemType = ITEMTYPE_DRINK }) == "drinks", "potions, drinks")
    check(K({ itemId = 5, itemType = ITEMTYPE_SIEGE }) == "other", "everything else")

    -- grids from the 2.1 limits
    local g = UA.ItemKinds.GridFromLimits(2, 1)
    check(g.byQuality[1] == "always" and g.byQuality[2] == "noTrait" and g.byQuality[3] == "keep", "2.1 limits become a grid")
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Settings of 2.0 / 2.1 are moved over

do
    reset()
    local junk = UA.Utils.DeepCopy(UA.Settings.defaults.Junk)
    junk.rules.notStolen = { trash = false, treasures = true, ornate = true, glyphs = 1,
                             weapons = { noTrait = 2, withTrait = 1 }, armor = { noTrait = -1, withTrait = -1 }, jewelry = { noTrait = 3, withTrait = -1 } }
    junk.rules.stolen = { trash = true, treasures = true, intricate = true, weapons = { noTrait = 1, withTrait = -1 },
                          categories = { potions = true, foodAndDrinks = true } }
    junk.destroy = { junk = { enabled = true, maxValue = 5, maxQuality = 1 }, stolen = { enabled = true, maxValue = 7, maxQuality = 1 } }
    junk.sell = { merchant = true, fence = false }
    UA.Junk.MigrateSettings(junk)
    check(junk.rules.trash == false and junk.rules.treasures == true and junk.rules.ornate == true and junk.rules.glyphs == 1, "2.1 junk rules moved")
    check(junk.rules.gear.weapons.byQuality[1] == "always" and junk.rules.gear.weapons.byQuality[2] == "noTrait"
            and junk.rules.gear.jewelry.byQuality[3] == "noTrait", "2.1 qualities became grids")
    check(junk.destroy.enabled == true and junk.destroy.maxValue == 5, "2.1 destroy moved")
    check(junk.rules.notStolen == nil and junk.rules.stolen == nil and junk.sell.fence == nil, "old keys removed")

    UA.settings.Junk = junk
    local stolen = UA.Utils.DeepCopy(UA.Settings.defaults.Stolen)
    UA.Stolen.MigrateSettings(stolen)
    check(stolen.actions.trash == "sell" and stolen.actions.treasures == "sell" and stolen.intricate == true, "2.1 stolen rules moved")
    check(stolen.actions.potions == "sell" and stolen.actions.food == "sell" and stolen.actions.drinks == "sell", "2.1 stolen categories moved")
    check(stolen.gear.weapons.byQuality[1] == "noTrait", "2.1 stolen grid")
    check(stolen.destroy.enabled == true and stolen.destroy.maxValue == 7 and stolen.fence.sell == false, "2.1 stolen destroy and fence moved")
    check(junk.rules.legacyStolen == nil and junk.legacyStolenDestroy == nil and junk.legacyFenceSell == nil, "nothing left behind")
    reset()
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
    UA.settings.Repair.shopping.presets.repairKits.enabled = true
    UA.settings.Repair.shopping.presets.repairKits.amount = 10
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

    -- shopping list: items added with a right-click, Alliance Points only when allowed
    reset()
    T.Item({ itemId = 3001, link = "ballista", itemType = ITEMTYPE_SIEGE })
    T.Item({ itemId = 3002, link = "stew", itemType = ITEMTYPE_FOOD })
    T.store = { { link = "ballista", ap = 100 }, { link = "stew", price = 10 } }
    T.currencies[CURT_ALLIANCE_POINTS] = 450
    T.Put(BAG_BACKPACK, 1, { itemId = 3001, link = "ballista", itemType = ITEMTYPE_SIEGE, stack = 1 })
    T.Put(BAG_BACKPACK, 2, { itemId = 3002, link = "stew", itemType = ITEMTYPE_FOOD, stack = 2 })
    UA.Repair.SetStock(BAG_BACKPACK, 1, 10)
    UA.Repair.SetStock(BAG_BACKPACK, 2, 5)
    check(UA.Repair.GetStockAmount(3001) == 10 and T.ChatContains("Keeping 10x ballista in stock"), "added to the shopping list")
    T.Fire(EVENT_OPEN_STORE)
    local bought = T.CallsOf("BuyStoreItem")
    check(#bought == 1 and bought[1][1] == 2 and bought[1][2] == 3, "food bought with gold up to 5")
    T.Fire(EVENT_CLOSE_STORE)
    UA.settings.Repair.shopping.allowAlliancePoints = true
    T.Fire(EVENT_OPEN_STORE)
    bought = T.CallsOf("BuyStoreItem")
    check(#bought == 2 and bought[2][1] == 1 and bought[2][2] == 4, "siege bought with the Alliance Points there are (4 of 9)")
    T.Fire(EVENT_CLOSE_STORE)
    UA.Repair.SetStock(BAG_BACKPACK, 1, nil)
    check(UA.Repair.GetStockAmount(3001) == nil and T.ChatContains("No longer buying ballista"), "removed from the shopping list")

    -- old "buy repair kits" setting moved
    local old = UA.Utils.DeepCopy(UA.Settings.defaults.Repair)
    old.buyRepairKits = { enabled = true, amount = 25 }
    UA.Repair.MigrateSettings(old)
    check(old.shopping.presets.repairKits.enabled and old.shopping.presets.repairKits.amount == 25 and old.buyRepairKits == nil, "2.1 kit buying moved")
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
    check(T.HandlerCount(EVENT_LOOT_UPDATED) == 1, "hidden theft independent of regular auto loot")
    local auto = UA.settings.Loot.autoLoot
    local function open(state, beforeTick)
        T.Fire(EVENT_LOOT_CLOSED)
        T.stealth, T.calls = state, {}
        T.Fire(EVENT_LOOT_UPDATED)
        T.Fire(EVENT_LOOT_UPDATED)
        if beforeTick then beforeTick() end
        T.RunUpdates(10)
        return #T.CallsOf("LootItemById"), #T.CallsOf("LootCurrency")
    end
    T.loot.items = {
        { lootId = 10, link = "cheapRecipe", stolen = true },
        { lootId = 11, link = "goodRecipe", stolen = true },
        { lootId = 12, link = "unknownRecipe", stolen = true },
        { lootId = 13, link = "potion" },
        { lootId = 14, link = "potion", stolen = true, quest = true },
    }
    T.loot.currency = { [CURT_MONEY] = { 0, 50 } }
    for _, state in ipairs({ STEALTH_STATE_NONE, STEALTH_STATE_HIDING, STEALTH_STATE_DETECTED }) do
        local items, coins = open(state)
        check(items == 0 and coins == 0, "no theft when not hidden: " .. state)
    end
    for _, state in ipairs({ STEALTH_STATE_HIDDEN, STEALTH_STATE_HIDDEN_ALMOST_DETECTED,
                              STEALTH_STATE_STEALTH, STEALTH_STATE_STEALTH_ALMOST_DETECTED }) do
        local items, coins = open(state)
        local calls = T.CallsOf("LootItemById")
        check(items == 3 and calls[1][1] == 11 and calls[2][1] == 12 and calls[3][1] == 14 and coins == 1,
              "hidden theft uses TTC and quest rules, leaves ordinary items, handles each window once")
    end
    UA.settings.Loot.priceFilter.keepUnknown = false
    T.prices.goodRecipe = nil
    UA.settings.Loot.priceFilter.keepWithoutPrice = false
    check(open(STEALTH_STATE_HIDDEN) == 1, "respect both filter overrides for stolen loot")
    T.prices.goodRecipe = 5000
    UA.settings.Loot.priceFilter.keepUnknown = true
    UA.settings.Loot.priceFilter.keepWithoutPrice = true
    local function interrupted(callback)
        local items, coins = open(STEALTH_STATE_HIDDEN_ALMOST_DETECTED, callback)
        check(items == 0 and coins == 0, "cancel before first theft")
    end
    interrupted(function() T.stealth = STEALTH_STATE_NONE end)
    interrupted(function() T.Fire(EVENT_LOOT_CLOSED) end)
    auto.warnDetection = false
    UA.Loot.UpdateEventRegistrations()
    interrupted(function()
        T.Fire(EVENT_STEALTH_STATE_CHANGED, "player", STEALTH_STATE_DETECTED)
        T.Fire(EVENT_STEALTH_STATE_CHANGED, "player", STEALTH_STATE_HIDDEN)
    end)
    auto.warnDetection = true
    UA.Loot.UpdateEventRegistrations()
    check(open(STEALTH_STATE_HIDDEN, function()
        T.RunUpdates(1)
        T.stealth = STEALTH_STATE_DETECTED
    end) == 0, "spotted after currency stops all items")
    auto.includePartialEye = false
    check(open(STEALTH_STATE_HIDDEN_ALMOST_DETECTED) == 0, "strict eye blocks partial detection")
    check(open(STEALTH_STATE_STEALTH_ALMOST_DETECTED) == 0 and open(STEALTH_STATE_STEALTH) == 3, "strict eye while invisible")
    check(open(STEALTH_STATE_STEALTH, function() T.Fire(EVENT_STEALTH_STATE_CHANGED, "player", STEALTH_STATE_NONE) end) == 0,
          "stops when the invisibility ends")
    check(open(STEALTH_STATE_HIDDEN, function() T.Fire(EVENT_STEALTH_STATE_CHANGED, "player", STEALTH_STATE_STEALTH) end) == 3,
          "goes on from hidden to invisible")
    auto.includePartialEye = true
    local original = LootItemById
    LootItemById = function(id) original(id) T.stealth = STEALTH_STATE_DETECTED end
    check(open(STEALTH_STATE_HIDDEN) == 1, "stop if spotted partway through looting")
    LootItemById = original
    local previousLoot = T.loot
    T.loot = { items = {}, currency = {} }
    local function addGear(id, kind, slot, armor, quest)
        local link = "gear" .. id
        T.Item({ link = link, itemType = kind, equipType = slot, armorType = armor })
        table.insert(T.loot.items, { lootId = id, link = link, stolen = true, quest = quest })
    end
    addGear(1, ITEMTYPE_ARMOR, EQUIP_TYPE_HAND, ARMORTYPE_NONE)
    addGear(2, ITEMTYPE_ARMOR, EQUIP_TYPE_CHEST, ARMORTYPE_NONE)
    addGear(3, ITEMTYPE_DISGUISE)
    addGear(4, ITEMTYPE_COSTUME)
    addGear(5, ITEMTYPE_ARMOR, EQUIP_TYPE_HAND, ARMORTYPE_LIGHT)
    addGear(6, ITEMTYPE_ARMOR, EQUIP_TYPE_NECK, ARMORTYPE_NONE)
    addGear(7, ITEMTYPE_ARMOR, EQUIP_TYPE_RING, ARMORTYPE_NONE)
    addGear(8, ITEMTYPE_DISGUISE, nil, nil, true)
    check(open(STEALTH_STATE_HIDDEN_ALMOST_DETECTED) == 4, "skip civilian gloves, clothing and disguises")
    for i, call in ipairs(T.CallsOf("LootItemById")) do
        check(call[1] == i + 4, "keep armor, jewelry and quest disguises")
    end
    auto.skipStolenClothes = false
    check(open(STEALTH_STATE_HIDDEN) == 8, "clothing filter can be disabled")
    auto.skipStolenClothes = true
    T.loot = previousLoot
    auto.enabled = true
    T.loot.currency[CURT_MONEY] = { 10, 10 }
    local items, coins = open(STEALTH_STATE_DETECTED)
    check(items == 1 and T.CallsOf("LootItemById")[1][1] == 13 and coins == 0, "detected: normal loot only, no mixed gold")
    auto.enabled = false
    T.gameAutoSteal = true
    UA.Loot.UpdateEventRegistrations()
    check(not T.gameAutoSteal and T.gameAutoLoot, "native theft disabled independently")
    auto.stealWhenConcealed = false
    UA.Loot.UpdateEventRegistrations()
    check(not T.gameAutoSteal and T.HandlerCount(EVENT_LOOT_UPDATED) == 0, "never re-enable native theft on opt-out")
    check(open(STEALTH_STATE_HIDDEN) == 0, "no theft after opt-out")
    T.gameAutoSteal = false
    T.Fire(EVENT_STEALTH_STATE_CHANGED, "player", STEALTH_STATE_HIDDEN_ALMOST_DETECTED)
    check(not T.warning.hidden and T.warning.text:find("WITNESS"), "partly open eye warns even without an NPC target")
    T.Fire(EVENT_STEALTH_STATE_CHANGED, "player", STEALTH_STATE_DETECTED)
    check(T.warning.text:find("DETECTED"), "detected warning")
    T.Fire(EVENT_STEALTH_STATE_CHANGED, "reticleover", STEALTH_STATE_NONE)
    check(not T.warning.hidden, "another unit's state cannot dismiss the warning")
    T.Fire(EVENT_STEALTH_STATE_CHANGED, "player", STEALTH_STATE_HIDDEN)
    check(T.warning.hidden, "full concealment clears warning")
    T.Fire(EVENT_STEALTH_STATE_CHANGED, "player", STEALTH_STATE_HIDING)
    check(not T.warning.hidden and T.warning.text:find("WAIT"), "warn until fully hidden")
    auto.warnDetection = false
    UA.Loot.UpdateEventRegistrations()
    check(T.warning.hidden and T.HandlerCount(EVENT_STEALTH_STATE_CHANGED) == 0, "warning can be disabled independently")
    T.stealth = STEALTH_STATE_NONE
    reset()
    UA.Loot.UpdateEventRegistrations()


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
    local function labels()
        local list = {}
        for _, entry in ipairs(T.contextMenu.entries) do list[#list + 1] = entry.label end
        return table.concat(list, "|")
    end
    local function entry(label)
        for _, e in ipairs(T.contextMenu.entries) do if e.label == label then return e end end
    end
    check(labels() == "Banking rule...|-|Add to permanent junk|-|Keep in stock...", "entries for an item without a rule: " .. labels())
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
    check(labels():find("^Edit banking rule...|Remove banking rule|") ~= nil, "entries for an item with a rule")

    -- edit: the dialog shows the saved rule; choose the house storage
    T.contextMenu.entries[1].callback()
    check(dialog:GetNamedChild("AmountEdit").text == "50", "saved amount shown")
    dialog:GetNamedChild("AmountEdit"):SetText("")
    T.openDialog.info.buttons[1].callback(dialog)
    check(UA.Banking.GetRule(700).amount == 50, "empty input must not enable destruction down to zero")
    dialog:GetNamedChild("AmountEdit"):SetText("50")
    combo.items[2].callback()
    T.openDialog.info.buttons[1].callback(dialog)
    check(UA.Banking.GetRule(700).location == "house", "location changed")
    T.contextMenuCallback({ bagId = BAG_BACKPACK, slotIndex = 3 })
    T.contextMenu.entries[2].callback()
    check(UA.Banking.GetRule(700) == nil, "rule removed from the menu")

    -- permanent junk from the menu
    T.contextMenuCallback({ bagId = BAG_BACKPACK, slotIndex = 3 })
    entry("Add to permanent junk").callback()
    check(UA.settings.Junk.permanent.items[700] ~= nil, "permanent junk from the menu")

    -- keep in stock: the game's number dialog
    T.contextMenuCallback({ bagId = BAG_BACKPACK, slotIndex = 3 })
    entry("Keep in stock...").callback()
    check(T.openDialog.name == "ULTRAASSISTANT_STOCK" and T.openDialog.textParams.initialEditText == "10", "stock dialog opened with 10")
    check(T.dialogs.ULTRAASSISTANT_STOCK.editBox.textType == TEXT_TYPE_NUMERIC_UNSIGNED_INT, "numbers only")
    T.editBoxText = "40"
    T.dialogs.ULTRAASSISTANT_STOCK.buttons[1].callback({ data = T.openDialog.data })
    check(UA.Repair.GetStockAmount(700) == 40, "stock saved")
    T.contextMenuCallback({ bagId = BAG_BACKPACK, slotIndex = 3 })
    check(entry("Keep in stock: 40...") ~= nil, "stock shown in the menu")
    entry("Stop buying").callback()
    check(UA.Repair.GetStockAmount(700) == nil, "stop buying")

    -- food: keep its buff up
    T.Put(BAG_BACKPACK, 4, { itemId = 710, link = "stew", itemType = ITEMTYPE_FOOD, stack = 5 })
    T.contextMenuCallback({ bagId = BAG_BACKPACK, slotIndex = 4 })
    check(entry("Keep this food's buff up") ~= nil, "food entry")
    T.Put(BAG_BANK, 4, { itemId = 710, link = "stew", itemType = ITEMTYPE_FOOD, stack = 5 })
    T.contextMenuCallback({ bagId = BAG_BANK, slotIndex = 4 })
    check(entry("Keep this food's buff up") == nil, "no food entry in the bank (cannot be eaten there)")
    T.contextMenu = nil
    T.contextMenuCallback({ bagId = BAG_WORN, slotIndex = 3 })
    check(T.contextMenu == nil, "no entry for empty equipment slot")
    local function shirt(id)
        return { itemId = id, itemType = ITEMTYPE_ARMOR, equipType = EQUIP_TYPE_CHEST, armorType = ARMORTYPE_NONE }
    end
    local worn = T.Put(BAG_WORN, 3, shirt(777))
    local locked = T.Put(BAG_BACKPACK, 9, shirt(777))
    locked.locked = true
    T.contextMenuCallback({ bagId = BAG_WORN, slotIndex = 3 })
    check(labels() == "Add to permanent junk", "starter clothing has only the permanent junk action")
    local add = T.contextMenu.entries[1].callback
    T.Put(BAG_WORN, 3, shirt(778))
    add()
    check(not UA.settings.Junk.permanent.items[778], "stale menu cannot add replacement gear")
    T.Put(BAG_WORN, 3, worn)
    add()
    check(UA.Junk.IsPermanentJunk(BAG_WORN, 3) and not worn.junk and not locked.junk, "worn and locked pieces untouched")
    T.bags[BAG_WORN][3] = nil
    newItem(10, worn, false)
    check(worn.junk, "starter shirt marked after unequip without new flag")
    newItem(11, shirt(778), false)
    check(not T.bags[BAG_BACKPACK][11].junk, "other shirt stays untouched")
    UA.settings.Junk.permanent.enabled = false
    newItem(13, shirt(777), false)
    check(not T.bags[BAG_BACKPACK][13].junk, "disabled permanent list skips gear swaps")
    UA.settings.Junk.permanent.enabled = true
    T.Put(BAG_WORN, 3, shirt(777))
    T.contextMenuCallback({ bagId = BAG_WORN, slotIndex = 3 })
    entry("Remove from permanent junk").callback()
    newItem(14, shirt(777), false)
    check(not T.bags[BAG_BACKPACK][14].junk, "removed rule no longer marks gear")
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
    check(T.ChatContains("Deposited 70x ore into Bank.") and T.ChatContains("Deposited 20x ore into Bank."), "one line per item moved")
    check(T.ChatContains("All items have been transferred."), "final message")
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
        T.RunUpdates(10)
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
    UA.settings.Junk.rules.gear.weapons.byQuality[3] = "noTrait"
    UA.settings.Junk.permanent.items[123] = "|H1:item:123|hName with | and : signs|h"
    UA.settings.Loot.priceFilter.recipes = 750
    local text = UA.Serializer.Encode(UA.Settings.GetExportableSettings())
    check(text:match("^UA2:[%w%+/=]+:%d+$") ~= nil, "export text format")
    local data = UA.Serializer.Decode(text)
    check(data and data.Junk.rules.gear.weapons.byQuality[3] == "noTrait" and data.Loot.priceFilter.recipes == 750, "round trip")
    check(data.Junk.permanent.items[123] == "|H1:item:123|hName with | and : signs|h", "item links survive")

    local tampered = text:gsub(":(%d+)$", function(sum) return ":" .. (tonumber(sum) + 1) end)
    local bad, reason = UA.Serializer.Decode(tampered)
    check(bad == nil and reason == "checksum", "changed text refused")
    check(UA.Serializer.Decode("hello") == nil, "random text refused")
    check(UA.Serializer.Decode("UA2:dA==:0") == nil, "broken body refused")
    check(UA.Serializer.Decode("  " .. text:sub(1, 20) .. "\n" .. text:sub(21) .. "  ") ~= nil, "line breaks from copying ignored")

    reset()
    UA.Settings.Replace(data)
    check(UA.settings.Junk.rules.gear.weapons.byQuality[3] == "noTrait" and UA.settings.Junk.rules.trash == true, "import keeps defaults for missing keys")
    UA.Settings.Replace({ Junk = { rules = { trash = false } }, Unknown = { x = 1 } })
    check(UA.settings.Junk.rules.trash == false and UA.settings.Junk.rules.keepSets == true and UA.settings.Unknown == nil, "partial import")
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Slash command and key bindings

do
    reset()
    SLASH_COMMANDS["/ua"]("")
    check(T.openedPanel == T.panel, "/ua opens the settings")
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
    local function tryStorage(bag, opened, item, expected)
        T.openBank = opened
        T.Put(bag, 0, item)
        T.mouseControl = { dataEntry = { data = { bagId = bag, slotIndex = 0 } } }
        local before = #T.CallsOf("DestroyItem")
        UA.Junk.DestroyUnderMouse()
        check((T.bags[bag][0] == nil) == expected and #T.CallsOf("DestroyItem") == before + (expected and 1 or 0),
              "destroy key bag " .. bag .. " open " .. tostring(opened))
    end
    tryStorage(BAG_BANK, BAG_BANK, { quality = 1, stack = 20 }, true)
    tryStorage(BAG_SUBSCRIBER_BANK, BAG_BANK, { quality = 1 }, true)
    tryStorage(BAG_HOUSE_BANK_ONE, BAG_HOUSE_BANK_ONE, { quality = 1 }, true)
    tryStorage(BAG_FURNITURE_VAULT, BAG_FURNITURE_VAULT, { quality = 1 }, true)
    tryStorage(BAG_HOUSE_BANK_ONE, BAG_HOUSE_BANK_TEN, { quality = 1 }, false)
    tryStorage(BAG_BANK, nil, { quality = 1 }, false)
    tryStorage(BAG_BANK, BAG_BANK, { quality = 3 }, false)
    tryStorage(BAG_BANK, BAG_BANK, { quality = 1, locked = true }, false)
    tryStorage(BAG_GUILDBANK, BAG_GUILDBANK, { quality = 1 }, false)
    tryStorage(BAG_WORN, BAG_BANK, { quality = 1 }, false)
    T.openBank, T.mouseControl = nil, nil
    UA.settings.General.silentMode = true
    T.chat = {}
    newItem(1, { itemType = ITEMTYPE_TRASH })
    check(#T.chat == 0, "silent mode")
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Fence: sell stolen junk, then launder, within the daily limits and the gold

do
    reset()
    T.fenceSells, T.fenceLaunders = { total = 50, used = 48 }, { total = 50, used = 47 }
    local stolen = UA.settings.Stolen
    stolen.actions.potions = "launder"
    T.Put(BAG_BACKPACK, 1, { junk = true, stolen = true, itemType = ITEMTYPE_TRASH })
    T.Put(BAG_BACKPACK, 2, { junk = true, stolen = true, itemType = ITEMTYPE_TRASH })
    T.Put(BAG_BACKPACK, 3, { junk = true, stolen = true, itemType = ITEMTYPE_TRASH })
    T.Put(BAG_BACKPACK, 4, { stolen = true, itemType = ITEMTYPE_POTION, itemId = 4001, stack = 5, launderPrice = 10 })
    T.Put(BAG_BACKPACK, 5, { stolen = true, itemType = ITEMTYPE_POTION, itemId = 4001, stack = 1, locked = true })
    T.Put(BAG_BACKPACK, 6, { stolen = true, itemType = ITEMTYPE_FOOD, itemId = 4002 })
    T.Fire(EVENT_OPEN_FENCE, true, true)
    T.RunUpdates()
    check(T.ChatContains("Fence: 2/50 sales and 3/50 launders left today"), "limits shown")
    check(#T.CallsOf("SellInventoryItem") == 2 and T.ChatContains("daily sales limit"), "sold only 2 (the limit)")
    local laundered = T.CallsOf("LaunderItem")
    check(#laundered == 1 and laundered[1][2] == 4 and laundered[1][3] == 3, "laundered 3 of 5 potions (launder limit), not locked, not food")
    check(T.ChatContains("Laundered 3 item(s) for 30g") and T.ChatContains("launder limit"), "launder summary")

    -- gold limits laundering; Pirharri is skipped unless allowed
    reset()
    UA.settings.Stolen.actions.potions = "launder"
    T.fenceLaunders = { total = 50, used = 0 }
    T.gold = 25
    T.Put(BAG_BACKPACK, 4, { stolen = true, itemType = ITEMTYPE_POTION, itemId = 4001, stack = 5, launderPrice = 10 })
    T.interactName = "Pirharri the Smuggler"
    T.Fire(EVENT_OPEN_FENCE, true, true)
    T.RunUpdates()
    check(#T.CallsOf("LaunderItem") == 0, "nothing done at Pirharri by default")
    UA.settings.Stolen.fence.atPirharri = true
    T.Fire(EVENT_OPEN_FENCE, true, true)
    T.RunUpdates()
    local calls = T.CallsOf("LaunderItem")
    check(#calls == 1 and calls[1][3] == 2, "only what the gold pays for (2 x 10g of 25g)")
    T.interactName = nil
    UA.settings.Stolen.enabled = false
    UA.Stolen.UpdateEventRegistrations()
    check(T.HandlerCount(EVENT_OPEN_FENCE) == 0, "fence event off when stolen handling is off")
    UA.settings.Stolen.enabled = true
    UA.Stolen.UpdateEventRegistrations()

    -- stolen items picked up are handled right away
    reset()
    newItem(1, { itemType = ITEMTYPE_TRASH, stolen = true })
    check(T.bags[BAG_BACKPACK][1].junk == true, "stolen trash marked for the fence")
    UA.settings.Stolen.actions.containers = "destroy"
    newItem(2, { itemType = ITEMTYPE_CONTAINER, stolen = true, itemId = 4100 })
    check(T.bags[BAG_BACKPACK][2] == nil, "stolen container destroyed")
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Stolen civilian clothing with the reported Junk and Stolen settings.
do
    reset()
    T.stealth = STEALTH_STATE_NONE
    local junk, stolen = UA.settings.Junk, UA.settings.Stolen
    junk.destroy.enabled, junk.destroy.maxValue, junk.destroy.maxQuality = true, 39, 5
    junk.rules.gear.armor.byQuality[1] = "noTrait"
    stolen.actions.armor = "launder"
    stolen.useNormalGearRules = false -- isolate the civilian clothing switch
    stolen.destroy.enabled = false
    local function take(id, value, extra, isNew)
        local item = extra or {}
        item.itemId, item.sellValue, item.stolen = id, value, true
        item.link = "|H1:item:" .. id .. ":1:1:0:0:0:0:0:0:0:0:0:0:0:16:1:0:0:1:10000:0|h|h"
        item.itemType = item.itemType or ITEMTYPE_ARMOR
        item.armorType = item.armorType or ARMORTYPE_NONE
        item.equipType = item.equipType or EQUIP_TYPE_HAND
        newItem(1, item, isNew)
        return T.bags[BAG_BACKPACK][1] ~= nil
    end
    check(not take(64036, 38), "standing: civilian clothing below normal junk limit")
    check(not take(64010, 39, { equipType = EQUIP_TYPE_CHEST }, false), "standing: civilian clothing at inclusive limit")
    check(not take(64010, 3, { quality = ITEM_DISPLAY_QUALITY_TRASH }), "gray clothing uses white selection")
    junk.rules.gear.armor.byQuality[1] = "keep"
    check(take(64036, 2), "respect regular armor grid")
    junk.rules.gear.armor.byQuality[1] = "noTrait"
    junk.destroy.enabled = false
    check(take(64036, 2), "both destruction switches off")
    junk.destroy.enabled = true
    check(take(64010, 40), "above limit remains available to launder")
    check(take(64036, 2, { armorType = ARMORTYPE_LIGHT }), "protective armor follows stolen actions")
    check(take(64036, 2, { equipType = EQUIP_TYPE_RING }), "jewelry is not clothing")
    check(take(64036, 2, { itemType = ITEMTYPE_DISGUISE }), "no disguise override")
    check(take(64036, 2, { locked = true }) and take(64010, 2, { quest = true }), "protected clothing stays")
    check(take(64010, 2, { set = true }) and take(64010, 2, { traitType = 99 }), "sets and traits excluded")
    stolen.destroy.enabled, stolen.destroy.maxValue = true, 5
    check(take(64010, 6), "stricter stolen limit wins")
    check(not take(64010, 5), "use stolen limit when enabled")
    stolen.useClothingRules = false
    check(take(64010, 5), "clothing override can be disabled")
    reset()
end

-- Manual theft of regular equipment with the shared account settings.
do
    reset()
    T.stealth = STEALTH_STATE_NONE
    local junk, stolen = UA.settings.Junk, UA.settings.Stolen
    junk.destroy.enabled, junk.destroy.maxValue, junk.destroy.maxQuality = true, 39, 5
    junk.rules.keepSets, junk.rules.keepResearchable, junk.rules.keepUncollectedSetPieces = false, false, false
    local function take(value, extra, isNew)
        local item = extra or {}
        item.itemId, item.sellValue, item.stolen = 43542, value, true
        item.link = "|H1:item:43542:2:5:0:0:0:0:0:0:0:0:0:0:0:16:3:0:0:1:10000:0|h|h"
        item.itemType = item.itemType or ITEMTYPE_ARMOR
        item.armorType = item.armorType or ARMORTYPE_LIGHT
        newItem(1, item, isNew)
        return T.bags[BAG_BACKPACK][1] ~= nil
    end
    for _, kind in ipairs({ "armor", "weapons", "jewelry" }) do
        stolen.actions[kind] = "launder"
        junk.rules.gear[kind].byQuality[1] = "noTrait"
    end
    check(not take(38), "standing: normal stolen armor below regular junk limit")
    check(not take(39, { itemType = ITEMTYPE_WEAPON }, false), "normal weapon received without new flag")
    check(not take(3, { equipType = EQUIP_TYPE_RING, armorType = ARMORTYPE_NONE }), "normal ring uses jewelry grid")
    check(take(40) and take(15, { stack = 3 }), "over-limit equipment kept")
    check(take(1, { set = true }) and take(1, { traitType = 99 }), "sets and traits never included")
    check(take(1, { quality = 2 }) and take(1, { locked = true }) and take(1, { quest = true }), "quality and protections")
    check(take(1, { itemType = ITEMTYPE_POTION }), "non-gear unaffected")
    stolen.actions.armor = "keep"
    check(take(1), "explicit keep wins")
    stolen.actions.armor = "launder"
    stolen.destroy.enabled, stolen.destroy.maxValue = true, 5
    check(take(6) and not take(5), "stolen limits take precedence")
    stolen.useNormalGearRules = false
    check(take(1), "opt out of normal gear rules")
    stolen.useNormalGearRules = true
    SLASH_COMMANDS["/ua"]("junkstatus 43542")
    check(T.ChatContains("rule destroy") and T.bags[BAG_BACKPACK][1], "diagnostics preview without destruction")
    SLASH_COMMANDS["/ua"]("junkstatus 987654")
    check(T.ChatContains("not found"), "diagnostics for absent item")
    reset()
end

-- Green Iron Cuirass, manual theft while standing. The 39g limit is inclusive.
do
    reset()
    T.stealth = STEALTH_STATE_NONE
    local junk, stolen = UA.settings.Junk, UA.settings.Stolen
    junk.destroy.enabled, junk.destroy.maxValue, junk.destroy.maxQuality = true, 39, 5
    stolen.actions.armor = "launder"
    local grid = junk.rules.gear.armor.byQuality
    for quality = 1, 5 do grid[quality] = "noTrait" end
    local function cuirass(price, quality)
        return { itemId = 98001, link = "Iron Cuirass", itemType = ITEMTYPE_ARMOR, armorType = ARMORTYPE_HEAVY,
                 equipType = EQUIP_TYPE_CHEST, quality = quality or 2, stolen = true, sellValue = price }
    end
    local piece = cuirass(22)
    newItem(1, piece)
    check(not T.bags[BAG_BACKPACK][1], "green 22g cuirass destroyed while standing")
    check(piece.junk and T.calls[1].name == "SetItemIsJunk" and T.calls[2].name == "DestroyItem", "mark before destruction")
    newItem(1, cuirass(40))
    check(T.bags[BAG_BACKPACK][1] and not T.bags[BAG_BACKPACK][1].junk, "above limit remains for laundering")
    grid[2] = "keep"
    newItem(1, cuirass(22))
    check(T.bags[BAG_BACKPACK][1] ~= nil, "green row disabled")
    grid[2] = "noTrait"
    junk.destroy.maxQuality = 1
    newItem(1, cuirass(22))
    check(T.bags[BAG_BACKPACK][1] ~= nil, "configured white cap respected")
    junk.destroy.maxQuality = 5
    for _, flag in ipairs({ "locked", "set", "crafted", "quest", "crownStore" }) do
        local protected = cuirass(22)
        protected[flag] = true
        newItem(1, protected)
        check(T.bags[BAG_BACKPACK][1] and not protected.junk, "protected green item: " .. flag)
    end
    for quality = 1, 5 do
        newItem(1, cuirass(39, quality))
        check(not T.bags[BAG_BACKPACK][1], "use configured gear quality row " .. quality)
        newItem(1, cuirass(40, quality))
        check(T.bags[BAG_BACKPACK][1] and not T.bags[BAG_BACKPACK][1].junk, "respect price at quality " .. quality)
    end
    local old = T.Put(BAG_BACKPACK, 1, cuirass(22))
    local other = T.Put(BAG_BACKPACK, 2, cuirass(22))
    local command = UA.ContextMenu.GetEntries(BAG_BACKPACK, 1)[1]
    check(command.label == "Mark as junk and destroy", "manual action for eligible gear")
    old.locked = true
    command.callback()
    check(not old.junk and T.bags[BAG_BACKPACK][1], "recheck protection after opening menu")
    old.locked = false
    command.callback()
    check(old.junk and not T.bags[BAG_BACKPACK][1] and not other.junk and T.bags[BAG_BACKPACK][2], "single existing piece only")
    FCOIS = { IsDestroyLocked = function() return true end }
    newItem(1, cuirass(22))
    check(T.bags[BAG_BACKPACK][1] and not T.bags[BAG_BACKPACK][1].junk, "destroy lock prevents marking too")
    reset()
end

-- Manual theft can grow an existing stack without the new-item flag.
do
    reset()
    local stolen = UA.settings.Stolen
    stolen.actions.potions = "destroy"
    local function receive(slot, delta, extra)
        local item = extra or {}
        item.itemId, item.itemType, item.stack = 7400, ITEMTYPE_POTION, 3
        if item.stolen == nil then item.stolen = true end
        T.Put(BAG_BACKPACK, slot, item)
        T.Fire(EVENT_INVENTORY_SINGLE_SLOT_UPDATE, BAG_BACKPACK, slot, false, 0, INVENTORY_UPDATE_REASON_DEFAULT, delta)
        return T.bags[BAG_BACKPACK][slot]
    end
    for _, state in ipairs({ STEALTH_STATE_NONE, STEALTH_STATE_DETECTED, STEALTH_STATE_HIDDEN }) do
        T.stealth = state
        check(not receive(1, 1), "destroy applies to stolen stack gains regardless of stance")
    end
    T.stealth = STEALTH_STATE_NONE
    UA.settings.Loot.autoLoot.stealWhenConcealed = false
    UA.settings.Loot.autoLoot.enabled = false
    UA.Loot.UpdateEventRegistrations()
    check(not receive(1, 3), "manual theft with both loot switches off")
    check(receive(2, 0) and receive(3, -1), "ignore unchanged and shrinking stacks")
    check(receive(4, 1, { stolen = false }), "legal stack excluded")
    check(receive(5, 1, { locked = true }) and receive(6, 1, { crownStore = true }), "protected stolen stacks stay")
    FCOIS = { IsDestroyLocked = function() return true end }
    check(receive(7, 1), "destroy lock respected on manual theft")
    FCOIS = nil
    stolen.enabled = false
    check(receive(8, 1), "disabled stolen handling respected")
    stolen.enabled = true
    for _, action in ipairs({ "keep", "launder" }) do
        stolen.actions.potions = action
        local item = receive(9, 1)
        check(item and not item.junk, "preserve stolen " .. action .. " stacks")
    end
    stolen.actions.potions = "sell"
    stolen.destroy.enabled, stolen.destroy.maxValue, stolen.destroy.maxQuality = true, 30, ITEM_DISPLAY_QUALITY_NORMAL
    check(not receive(10, 1, { sellValue = 10 }), "cheap stolen junk at total stack limit")
    local costly = receive(11, 1, { sellValue = 11 })
    check(costly and costly.junk, "total stack above limit stays for fence")
    check(#T.CallsOf("LootItemById") == 0, "inventory rules never initiate theft")
    reset()
    UA.Loot.UpdateEventRegistrations()
end

-- Food, potions and poisons

do
    reset()
    T.now = 1000000
    T.buffs = {}
    UA.characterData.consume.buffs = {}
    UA.Consume.UpdateEventRegistrations()
    T.Put(BAG_BACKPACK, 1, { itemId = 5001, link = "stew", itemType = ITEMTYPE_FOOD, stack = 3 })
    T.Put(BAG_BACKPACK, 2, { itemId = 5001, link = "stew", itemType = ITEMTYPE_FOOD, stack = 1 })
    UA.Consume.ChooseBuffItem("food", BAG_BACKPACK, 1)
    check(T.ChatContains("Keeping the buff of stew up"), "food chosen")
    local used = T.CallsOf("UseItem")
    check(#used == 1 and used[1][2] == 2, "eaten once to learn its buff (smallest stack first)")
    T.buffs = { { started = 1000, ending = 1000 + 7200, abilityId = 61000 }, { started = 1000, ending = 1010, abilityId = 1 } }
    T.RunUpdates(3)
    check(UA.characterData.consume.buffs.food.abilityId == 61000, "buff learned (the long one that just started)")

    T.calls = {}
    T.now = 1000000 + 7200 * 1000 - 30 * 1000 -- 30 seconds left, renew at 60
    T.RunUpdates(3)
    check(#T.CallsOf("UseItem") == 1, "eaten again before the buff runs out")
    T.RunUpdates(3)
    check(#T.CallsOf("UseItem") == 1, "not twice within the cooldown")
    T.calls = {}
    T.inCombat = true
    T.now = T.now + 60 * 1000
    T.RunUpdates(3)
    check(#T.CallsOf("UseItem") == 0, "never in combat")
    T.inCombat = false
    T.contextMenuCallback({ bagId = BAG_BACKPACK, slotIndex = 1 })
    for _, entry in ipairs(T.contextMenu.entries) do
        if entry.label == "Stop keeping this buff up" then entry.callback() end
    end
    check(UA.characterData.consume.buffs.food == nil, "stopped from the right-click menu")

    -- potions back into the quickslot after combat
    reset()
    UA.settings.Consume.potions.enabled = true
    UA.settings.Consume.poisons.enabled = true
    UA.Consume.UpdateEventRegistrations()
    T.quickslots = {}
    T.Put(BAG_BACKPACK, 1, { itemId = 6001, link = "healthPotion", itemType = ITEMTYPE_POTION, stack = 1 })
    T.quickslots[2] = T.bags[BAG_BACKPACK][1]
    T.Put(BAG_WORN, EQUIP_SLOT_POISON, { itemId = 7001, link = "poison", itemType = ITEMTYPE_POISON, stack = 1 })
    T.Fire(EVENT_PLAYER_COMBAT_STATE, true)
    T.bags[BAG_BACKPACK][1] = nil -- drank the last one
    T.bags[BAG_WORN][EQUIP_SLOT_POISON] = nil -- poison used up
    T.Put(BAG_BACKPACK, 2, { itemId = 6002, link = "staminaPotion", itemType = ITEMTYPE_POTION, stack = 20 })
    T.Put(BAG_BACKPACK, 3, { itemId = 6003, link = "magickaPotion", itemType = ITEMTYPE_POTION, stack = 5 })
    T.Put(BAG_BACKPACK, 4, { itemId = 7001, link = "poison", itemType = ITEMTYPE_POISON, stack = 8 })
    T.inCombat = false
    T.Fire(EVENT_PLAYER_COMBAT_STATE, false)
    T.RunUpdates(3)
    local slotted = T.CallsOf("SelectSlotItem")
    check(#slotted == 1 and slotted[1][2] == 3 and slotted[1][3] == 2, "another potion (smallest stack) slotted into the empty quickslot")
    local equipped = T.CallsOf("RequestEquipItem")
    check(#equipped == 1 and equipped[1][2] == 4 and equipped[1][3] == EQUIP_SLOT_POISON, "same poison put back on")
    check(T.ChatContains("Quickslot refilled with magickaPotion") and T.ChatContains("Poison reapplied: poison"), "chat messages")

    UA.settings.Consume.potions.sameItemOnly = true
    T.calls = {}
    T.Put(BAG_BACKPACK, 1, { itemId = 6001, link = "healthPotion", itemType = ITEMTYPE_POTION, stack = 1 })
    T.quickslots[2] = T.bags[BAG_BACKPACK][1]
    T.Fire(EVENT_PLAYER_COMBAT_STATE, true)
    T.bags[BAG_BACKPACK][1] = nil
    T.Fire(EVENT_PLAYER_COMBAT_STATE, false)
    T.RunUpdates(3)
    check(#T.CallsOf("SelectSlotItem") == 0, "same item only: nothing else slotted")
    UA.settings.Consume.potions.enabled, UA.settings.Consume.poisons.enabled = false, false
    UA.Consume.UpdateEventRegistrations()
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Loot: learn, mark known as junk, bind, fillet, combine, backpack space

do
    reset()
    T.hud = true
    local loot = UA.settings.Loot
    loot.learn.recipes, loot.learn.motifs = true, true
    loot.junkKnown.furnishingPlans = true
    loot.other.bindUncollected, loot.other.filletFish, loot.other.combineFragments = true, true, true

    newItem(1, { itemId = 8001, link = "recipe", itemType = ITEMTYPE_RECIPE, specializedType = SPECIALIZED_ITEMTYPE_RECIPE_PROVISIONING_STANDARD_FOOD })
    newItem(2, { itemId = 8002, link = "plan", itemType = ITEMTYPE_RECIPE, known = true })
    newItem(3, { itemId = 8003, link = "motif", itemType = ITEMTYPE_RACIAL_STYLE_MOTIF })
    newItem(4, { itemId = 8004, link = "boots", itemType = ITEMTYPE_ARMOR, setPiece = true })
    newItem(5, { itemId = 8005, link = "fish", itemType = ITEMTYPE_FISH })
    newItem(6, { itemId = 8006, link = "fragment", itemType = ITEMTYPE_TROPHY, useType = ITEM_USE_TYPE_COMBINATION, collectibleId = 900 })
    check(T.bags[BAG_BACKPACK][2].junk == true and T.ChatContains("Already known, marked as junk: plan"), "known plan marked as junk")
    check(#T.CallsOf("UseItem") == 0, "nothing used right away")
    T.inCombat = true
    T.RunUpdates(5)
    check(#T.CallsOf("UseItem") == 0, "waits while in combat")
    T.inCombat = false
    T.RunUpdates(10)
    local usedSlots = {}
    for _, args in ipairs(T.CallsOf("UseItem")) do usedSlots[#usedSlots + 1] = args[2] end
    check(table.concat(usedSlots, ",") == "1,3,5,6", "learned, filleted, combined in order: " .. table.concat(usedSlots, ","))
    check(#T.CallsOf("BindItem") == 1 and T.ChatContains("Bound boots"), "uncollected set piece bound")
    check(T.HandlerCount(EVENT_SHOW_BOOK) == 1, "motif book will be closed")
    T.Fire(EVENT_SHOW_BOOK)
    check(#T.CallsOf("ShowBaseScene") == 1 and T.HandlerCount(EVENT_SHOW_BOOK) == 0, "motif book closed")

    -- LibCharacterKnowledge: not junk while another character still needs it
    LibCharacterKnowledge = {
        KNOWLEDGE_UNKNOWN = 2,
        GetItemKnowledgeList = function() return { { id = "8800000001" }, { id = "alt" } } end,
        GetItemKnowledgeForCharacter = function(_, _, id) return id == "alt" and 2 or 1 end,
    }
    newItem(8, { itemId = 8008, link = "plan2", itemType = ITEMTYPE_RECIPE, known = true })
    check(not T.bags[BAG_BACKPACK][8].junk, "known plan kept for another character")
    LibCharacterKnowledge = nil

    -- fishing quest keeps the fish
    T.calls = {}
    T.quests = { [3] = 7469 }
    newItem(7, { itemId = 8007, link = "fish2", itemType = ITEMTYPE_FISH })
    T.RunUpdates(5)
    check(#T.CallsOf("UseItem") == 0, "no filleting during the New Life fishing quest")
    T.quests = {}

    -- backpack space
    reset()
    T.bagSize = 12
    UA.settings.Loot.space.threshold = 10
    newItem(1, { itemType = ITEMTYPE_POTION, itemId = 9001 })
    newItem(2, { itemType = ITEMTYPE_POTION, itemId = 9002 })
    check(T.ChatContains("Only 10 free backpack slot(s) left"), "low space warning")
    T.chat = {}
    for slotIndex = 3, 12 do T.Put(BAG_BACKPACK, slotIndex, { itemType = ITEMTYPE_POTION, itemId = 9100 + slotIndex }) end
    T.bags[BAG_BACKPACK][12] = nil
    newItem(12, { itemType = ITEMTYPE_POTION, itemId = 9200 })
    check(T.ChatContains("Your backpack is full"), "full warning")
    T.bagSize = nil

    -- inventory icons
    reset()
    local setup = T.inventoryDataTypes[INVENTORY_BACKPACK].setupCallback
    local function row() return { GetNamedChild = function() return {} end } end
    T.Put(BAG_BACKPACK, 1, { itemId = 8101, link = "unknownRecipe", itemType = ITEMTYPE_RECIPE })
    T.Put(BAG_BACKPACK, 2, { itemId = 8102, link = "knownRecipe", itemType = ITEMTYPE_RECIPE, known = true })
    T.Put(BAG_BACKPACK, 3, { itemId = 8103, link = "companionRing", itemType = ITEMTYPE_ARMOR, companion = true })
    local r1, r2, r3 = row(), row(), row()
    setup(r1, { bagId = BAG_BACKPACK, slotIndex = 1 })
    setup(r2, { bagId = BAG_BACKPACK, slotIndex = 2 })
    setup(r3, { bagId = BAG_BACKPACK, slotIndex = 3 })
    check(r1.ultraAssistantIcon and not r1.ultraAssistantIcon.hidden and r1.ultraAssistantIcon.SetTextureArgs[1]:find("unknown") ~= nil, "unknown recipe icon")
    check(r2.ultraAssistantIcon == nil, "known recipes: no icon by default")
    check(r3.ultraAssistantIcon.SetTextureArgs[1]:find("companion") ~= nil, "companion icon")
    UA.settings.Loot.icons.enabled = false
    setup(r1, { bagId = BAG_BACKPACK, slotIndex = 1 })
    check(r1.ultraAssistantIcon.hidden == true, "icons can be switched off")
    for inventoryType = 1, 5 do
        check(T.inventoryDataTypes[inventoryType].setupCallback ~= nil, "list hooked: " .. inventoryType)
    end
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Crafting stations: research, refine, deconstruct

do
    reset()
    local worker = UA.settings.Worker
    UA.settings.Research.enabled, worker.refine.enabled, worker.deconstruct.enabled, worker.exitStation = true, true, true, true
    worker.deconstruct.gear.weapons.byQuality[2] = "always"
    UA.Worker.UpdateEventRegistrations()
    local BS = CRAFTING_TYPE_BLACKSMITHING
    T.research[BS] = { maxSlots = 2, lines = {
        { name = "Axe", traits = { { traitType = ITEM_TRAIT_TYPE_WEAPON_POWERED, known = false }, { traitType = 12, known = false, busy = true } } },
        { name = "Mace", traits = { { traitType = ITEM_TRAIT_TYPE_WEAPON_POWERED, known = false }, { traitType = 12, known = true } } },
        { name = "Sword", traits = { { traitType = ITEM_TRAIT_TYPE_WEAPON_POWERED, known = false } } },
    } }
    local function weapon(slotIndex, changes)
        local item = { itemType = ITEMTYPE_WEAPON, craftingType = BS, quality = 2, itemId = 9500 + slotIndex }
        for k, v in pairs(changes or {}) do item[k] = v end
        T.Put(BAG_BACKPACK, slotIndex, item)
    end
    weapon(1, { trait = ITEM_TRAIT_INFORMATION_CAN_BE_RESEARCHED, weaponType = WEAPONTYPE_AXE, traitType = ITEM_TRAIT_TYPE_WEAPON_POWERED }) -- Axe is busy
    weapon(2, { trait = ITEM_TRAIT_INFORMATION_CAN_BE_RESEARCHED, weaponType = WEAPONTYPE_HAMMER, traitType = ITEM_TRAIT_TYPE_WEAPON_POWERED })
    weapon(3, { trait = ITEM_TRAIT_INFORMATION_CAN_BE_RESEARCHED, weaponType = WEAPONTYPE_SWORD, traitType = ITEM_TRAIT_TYPE_WEAPON_POWERED }) -- no free slot left
    weapon(4)
    weapon(5, { locked = true })
    weapon(6, { crafted = true })
    weapon(7, { set = true })
    weapon(8, { quality = 3 })
    T.Put(BAG_BACKPACK, 9, { itemType = ITEMTYPE_BLACKSMITHING_RAW_MATERIAL, craftingType = BS, stack = 25, itemId = 9600 })
    T.Put(BAG_BACKPACK, 10, { itemType = ITEMTYPE_BLACKSMITHING_RAW_MATERIAL, craftingType = BS, stack = 5, itemId = 9601 })
    T.Fire(EVENT_CRAFTING_STATION_INTERACT, BS)
    local messages = T.CallsOf("SendDeconstructMessage")
    check(#messages >= 1 and #messages[1][1] == 1 and messages[1][1][1][2] == 9 and messages[1][1][1][3] == 20, "refined 20 of 25 ore")
    T.Fire(EVENT_CRAFT_COMPLETED)
    T.RunUpdates(1)
    messages = T.CallsOf("SendDeconstructMessage")
    local slots = {}
    for _, entry in ipairs(messages[2][1]) do slots[#slots + 1] = entry[2] end
    check(table.concat(slots, ",") == "4", "deconstructed only the plain green weapon: " .. table.concat(slots, ","))
    T.crafting = true
    T.RunUpdates(5)
    check(#T.CallsOf("ResearchSmithingTrait") == 0, "research waits until the deconstruction is done")
    T.crafting = false
    T.Fire(EVENT_CRAFT_COMPLETED)
    T.RunUpdates(10)
    local research = T.CallsOf("ResearchSmithingTrait")
    check(#research == 1 and research[1][2] == 2, "then research started with the mace (axe busy, one free slot)")
    check(#T.CallsOf("ShowBaseScene") == 1 and T.ChatContains("Deconstructing 1 item(s)"), "left the station when done")
    check(CRAFTING_RESULTS.craftingProcessProducesItems == false, "research: no alert about missing items")
    CRAFTING_RESULTS:StartCraftProcess()
    check(CRAFTING_RESULTS.craftingProcessProducesItems == true, "other crafts keep the alert")
    T.Fire(EVENT_END_CRAFTING_STATION_INTERACT)

    -- the rule itself
    local settings = UA.Utils.DeepCopy(UA.Settings.defaults.Worker.deconstruct)
    local should = function(item) return UA.Worker.ShouldDeconstruct(item, settings) end
    local gear = { gearType = "weapon", itemType = ITEMTYPE_WEAPON, quality = 5, traitInformation = ITEM_TRAIT_INFORMATION_INTRICATE, sellValue = 1 }
    check(should(gear), "intricate deconstructed by default")
    check(not should(itemWith(gear, { isDeconstructionProtected = true })), "FCOIS deconstruction protection")
    check(should(itemWith(gear, { isJunk = true })), "junk included by default")
    settings.includeJunk = false
    check(not should(itemWith(gear, { isJunk = true })), "junk can be left for selling")
    settings.glyphs = 2
    check(should({ itemType = ITEMTYPE_GLYPH_ARMOR, quality = 2 }) and not should({ itemType = ITEMTYPE_GLYPH_ARMOR, quality = 3 }), "glyphs by quality")
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Trait research: which items are kept, bought items, marks of FCO ItemSaver, station

do
    local BS, WW, JW = CRAFTING_TYPE_BLACKSMITHING, CRAFTING_TYPE_WOODWORKING, CRAFTING_TYPE_JEWELRYCRAFTING
    local POWERED, CHARGED, REINFORCED = ITEM_TRAIT_TYPE_WEAPON_POWERED, ITEM_TRAIT_TYPE_WEAPON_CHARGED, ITEM_TRAIT_TYPE_ARMOR_REINFORCED
    local ARCANE = ITEM_TRAIT_TYPE_JEWELRY_ARCANE
    local settings, marks
    local function start()
        reset()
        settings = UA.settings.Research
        settings.enabled = true
        settings.skipSets, settings.useUncollected = true, false
        UA.Research.UpdateEventRegistrations()
        UA.Worker.UpdateEventRegistrations()
        T.crafting, T.refuseResearch, T.quests, T.questTypes, T.craftingMode = false, false, {}, {}, 0
        T.updates = {}
        UA.characterData.researchPicks, UA.characterData.researchMarks = {}, {}
        T.research = {}
        for _, craftingType in ipairs({ BS, WW, JW }) do
            local lines = {}
            for index = 1, craftingType == BS and 14 or craftingType == WW and 6 or 2 do
                lines[index] = { name = "line" .. index, traits = { { traitType = POWERED }, { traitType = CHARGED }, { traitType = REINFORCED }, { traitType = ARCANE } } }
            end
            T.research[craftingType] = { maxSlots = 1, lines = lines }
        end
        marks = {}
        FCOIS_CON_ICON_RESEARCH, FCOIS_CON_ICONS_ALL = 3, -1
        FCOIS = {
            MarkItem = function(bagId, slotIndex, _, isMarked) marks[GetItemInstanceId(bagId, slotIndex)] = isMarked or nil; return true end,
            IsMarked = function(bagId, slotIndex, icon) return icon == 3 and marks[GetItemInstanceId(bagId, slotIndex)] == true end,
        }
    end
    local function gear(slotIndex, changes, interaction)
        local item = { itemType = ITEMTYPE_WEAPON, weaponType = WEAPONTYPE_SWORD, traitType = POWERED, quality = 2, craftingType = BS,
                       trait = ITEM_TRAIT_INFORMATION_CAN_BE_RESEARCHED, itemId = 7000 + slotIndex, instanceId = 3000000000 + slotIndex, uid = "u" .. slotIndex }
        for k, v in pairs(changes or {}) do item[k] = v end
        T.interaction = interaction or INTERACTION_NONE
        newItem(slotIndex, item)
        T.interaction = INTERACTION_NONE
        UA.Research.UpdateMarks()
    end
    local function kept(slotIndex) UA.Research.Invalidate(); return UA.Research.IsReserved(BAG_BACKPACK, slotIndex) end
    local function open(craftingType) T.Fire(EVENT_CRAFTING_STATION_INTERACT, craftingType or BS); T.RunUpdates(20) end
    local function researched() return #T.CallsOf("ResearchSmithingTrait") end
    local shield = { weaponType = WEAPONTYPE_SHIELD, traitType = REINFORCED, craftingType = WW }
    local function with(base, changes) return itemWith(base, changes) end

    start()
    gear(1, { quality = 3 })
    gear(2, { quality = 2 })
    settings.weapons.minQuality = 2
    gear(3, { traitType = CHARGED, quality = 1 })
    gear(4, { traitType = CHARGED, locked = true })
    gear(5, { traitType = CHARGED, set = true })
    check(kept(2) and not kept(1), "lowest quality kept per trait")
    check(not kept(3) and not kept(4) and not kept(5), "below the quality, locked and set items not kept")
    check(marks[3000000002] and not marks[3000000001], "kept item marked with FCO ItemSaver, the mark moved from the worse one")
    check(UA.characterData.researchMarks["3000000002"], "big item ids are remembered as text")

    -- every item type has its own traits
    start()
    settings.weapons.byType.mace[POWERED] = false
    gear(1, { weaponType = WEAPONTYPE_HAMMER })
    gear(2, { weaponType = WEAPONTYPE_BOW, craftingType = WW })
    gear(3, shield)
    gear(4, { itemType = ITEMTYPE_ARMOR, weaponType = WEAPONTYPE_NONE, equipType = EQUIP_TYPE_RING, traitType = ARCANE, craftingType = JW })
    check(not kept(1) and kept(2) and kept(3) and kept(4), "trait off for maces only; bow, shield and ring kept")

    -- "this quality or above", also for bought items
    for minQuality = 1, 5 do
        for quality = 1, 5 do
            start()
            settings.armor.minQuality = minQuality
            gear(1, with(shield, { quality = quality }), INTERACTION_VENDOR)
            open(WW)
            check(researched() == (quality >= minQuality and 1 or 0), "quality " .. quality .. " with " .. minQuality .. " or above")
            T.Fire(EVENT_END_CRAFTING_STATION_INTERACT)
        end
    end
    check(T.ChatContains("Kept for trait research"), "bought item: told")
    start()
    settings.armor.minQuality = UA.Menu.QUALITY_OFF
    gear(1, shield)
    check(not kept(1), "quality off")

    -- bought set items: marked, but only researched when chosen
    start()
    gear(1, with(shield, { set = true }), INTERACTION_VENDOR)
    check(kept(1) and T.ChatContains("Marked for trait research"), "bought set shield marked")
    open(WW)
    check(researched() == 0 and T.ChatContains("are only marked"), "not used up, and the station says why")
    T.Fire(EVENT_END_CRAFTING_STATION_INTERACT)
    local offered = false
    for _, entry in ipairs(UA.ContextMenu.GetEntries(1, 1)) do
        if entry.label == GetString(SI_ULTRAASSISTANT_CONTEXT_RESEARCH_USE) then offered = true entry.callback() end
    end
    check(offered, "right-click offers to use it")
    open(WW)
    check(researched() == 1, "used up when chosen")
    T.Fire(EVENT_END_CRAFTING_STATION_INTERACT)

    -- a mark taken off in FCO ItemSaver stays off
    start()
    gear(1, { uid = "taken1" })
    check(kept(1) and UA.FCOIS.IsMarkedForResearch(1, 1), "marked")
    UA.Research.UpdateMarks()
    FCOIS.MarkItem(1, 1, FCOIS_CON_ICON_RESEARCH, false)
    UA.Research.UpdateMarks()
    UA.Research.UpdateMarks()
    check(not kept(1) and not UA.FCOIS.IsMarkedForResearch(1, 1) and T.ChatContains("You took the research mark off"), "mark taken off stays off")
    UA.Research.TogglePick(1, 1)
    UA.Research.UpdateMarks()
    check(kept(1) and UA.FCOIS.IsMarkedForResearch(1, 1), "undone with the right-click menu")

    -- an identical item that takes the place of a marked one is not mistaken for an unmarked one
    start()
    gear(1, { uid = "twin1", instanceId = 3000000009 })
    UA.Research.UpdateMarks()
    T.bags[BAG_BACKPACK][1] = nil
    marks = {}
    gear(2, { uid = "twin2", instanceId = 3000000009 })
    check(kept(2) and UA.FCOIS.IsMarkedForResearch(1, 2), "identical item marked")

    -- the key: takes the mark off, also with an identical item in the bag, and sets it again
    start()
    gear(1, { uid = "keyA", instanceId = 3000000010 })
    gear(2, { uid = "keyB", instanceId = 3000000010 })
    local mouseBefore = UA.Utils.GetBagAndSlotUnderMouse
    UA.Utils.GetBagAndSlotUnderMouse = function() return BAG_BACKPACK, 1 end
    UA.Research.TogglePickUnderMouse()
    UA.Research.UpdateMarks()
    check(not kept(1) and not kept(2) and not UA.FCOIS.IsMarkedForResearch(1, 1), "key takes the mark off")
    UA.Research.TogglePickUnderMouse()
    UA.Research.UpdateMarks()
    check(kept(1) and UA.FCOIS.IsMarkedForResearch(1, 1), "key sets it again")
    start()
    newItem(1, { itemType = ITEMTYPE_STYLE_MATERIAL, itemId = 33194, instanceId = 3000000011, uid = "bone" })
    UA.Research.TogglePickUnderMouse()
    check(T.ChatContains("no trait to research"), "key says why nothing happens")
    FCOIS.MarkItem(1, 1, FCOIS_CON_ICON_RESEARCH, true)
    UA.Research.TogglePickUnderMouse()
    check(not UA.FCOIS.IsMarkedForResearch(1, 1), "key takes off any research mark")
    -- the research key of FCO ItemSaver, which refuses items that are not gear
    local passedOn = 0
    FCOIS.MarkItemByKeybind = function(icon) passedOn = passedOn + 1 end
    UA.Research:Initialize()
    FCOIS.MarkItem(1, 1, FCOIS_CON_ICON_RESEARCH, true)
    FCOIS.MarkItemByKeybind(FCOIS_CON_ICON_RESEARCH)
    check(not UA.FCOIS.IsMarkedForResearch(1, 1) and passedOn == 0, "its key takes the mark off")
    FCOIS.MarkItemByKeybind(FCOIS_CON_ICON_RESEARCH)
    FCOIS.MarkItem(1, 1, FCOIS_CON_ICON_RESEARCH, true)
    FCOIS.MarkItemByKeybind(1)
    check(passedOn == 2 and UA.FCOIS.IsMarkedForResearch(1, 1), "setting marks and other icons are left to FCO ItemSaver")
    FCOIS.MarkItem(1, 1, FCOIS_CON_ICON_RESEARCH, false)
    UA.Utils.GetBagAndSlotUnderMouse = mouseBefore

    -- by default the trait lists apply to set items too, collected or not, looted or bought
    for _, changes in ipairs({ {}, { set = true }, { set = true, setPiece = true } }) do
        for _, interaction in ipairs({ INTERACTION_NONE, INTERACTION_VENDOR }) do
            start()
            settings.skipSets, settings.useUncollected = UA.Settings.defaults.Research.skipSets, UA.Settings.defaults.Research.useUncollected
            changes.uid = "alike"
            gear(1, changes, interaction)
            open()
            check(researched() == 1, "set or not: researched")
            T.Fire(EVENT_END_CRAFTING_STATION_INTERACT)
        end
    end

    -- a mark of the player decides alone
    for _, case in ipairs({ "trait off", "quality", "set", "uncollected", "permanent junk", "never" }) do
        start()
        settings.skipSets = case == "set"
        if case == "trait off" then settings.weapons.byType.sword[POWERED] = false end
        if case == "quality" then settings.weapons.minQuality = 5 end
        if case == "permanent junk" then UA.settings.Junk.permanent.items[7001] = "x" end
        gear(1, { uid = "wish" .. case, set = case == "set" or case == "uncollected", setPiece = case == "uncollected" })
        if case == "never" then UA.Research.TogglePick(1, 1) UA.Research.UpdateMarks() end
        check(not kept(1), "not used by itself: " .. case)
        local mouse = UA.Utils.GetBagAndSlotUnderMouse
        UA.Utils.GetBagAndSlotUnderMouse = function() return BAG_BACKPACK, 1 end
        FCOIS.MarkItemByKeybind = function(icon) FCOIS.MarkItem(1, 1, icon, true) end
        UA.Research:Initialize()
        FCOIS.MarkItemByKeybind(3)
        T.RunUpdates(20)
        check(T.ChatContains("Kept for trait research"), "key says it will be used: " .. case)
        UA.Utils.GetBagAndSlotUnderMouse = mouse
        if case ~= "quality" then gear(2, { quality = 1 }) end -- a cheaper one with the same trait
        UA.Research.UpdateMarks()
        UA.Research.UpdateMarks()
        check(kept(1) and UA.FCOIS.IsMarkedForResearch(1, 1), "marked by the player: " .. case)
        open()
        local calls = T.CallsOf("ResearchSmithingTrait")
        check(#calls == 1 and calls[1][2] == 1, "researched first: " .. case)
        T.Fire(EVENT_END_CRAFTING_STATION_INTERACT)
        UA.settings.Junk.permanent.items[7001] = nil
    end

    -- one slot: what the player marked goes before another item type, and the other one says that it waits
    start()
    gear(1, { weaponType = WEAPONTYPE_AXE, uid = "axeAuto" })
    gear(2, { weaponType = WEAPONTYPE_DAGGER, uid = "daggerWish" })
    UA.characterData.researchMarks = {}
    marks = {}
    marks[3000000002] = true
    open()
    check(T.CallsOf("ResearchSmithingTrait")[1][2] == 2 and researched() == 1, "marked by the player: first of all types")
    check(T.ChatContains("Not researched yet") and T.ChatContains("another item goes first"), "the other one waits for its turn")
    T.Fire(EVENT_END_CRAFTING_STATION_INTERACT)
    start()
    gear(1, { weaponType = WEAPONTYPE_AXE, uid = "axePurple", quality = 4 })
    gear(2, { weaponType = WEAPONTYPE_DAGGER, uid = "daggerGreen", quality = 2 })
    open()
    check(researched() == 1 and T.CallsOf("ResearchSmithingTrait")[1][2] == 2, "one slot: the green item before the purple one")
    T.Fire(EVENT_END_CRAFTING_STATION_INTERACT)
    -- slot in use: says until when; done: says that the item is ready
    start()
    T.research[BS].lines[3].traits[2].busy = true
    gear(1, { weaponType = WEAPONTYPE_AXE, uid = "axeWaits" }, INTERACTION_VENDOR)
    check(T.ChatContains("free in 9m"), "bought: says at once that the slot is in use")
    T.chat = {}
    open()
    check(researched() == 0 and T.ChatContains("Not researched yet") and T.ChatContains("free in 9m"), "station: which item, and how long")
    T.Fire(EVENT_END_CRAFTING_STATION_INTERACT)
    T.research[BS].lines[3].traits[2].busy = nil
    T.chat = {}
    T.Fire(EVENT_SMITHING_TRAIT_RESEARCH_COMPLETED, BS, 3, 2)
    T.RunUpdates(20)
    check(T.ChatContains("Ready for trait research"), "slot free: told")
    open()
    check(researched() == 1, "and researched at the station")
    T.Fire(EVENT_END_CRAFTING_STATION_INTERACT)

    -- marks changed with the keys of FCO ItemSaver
    start()
    settings.weapons.byType.sword[POWERED] = false
    gear(1, { uid = "own" })
    UA.characterData.researchMarks = { ["3000000001"] = true } -- set by Ultra Assistant some time ago
    FCOIS.MarkItem(1, 1, 3, true)
    UA.Research.UpdateMarks()
    check(not UA.FCOIS.IsMarkedForResearch(1, 1) and next(UA.characterData.researchMarks) == nil, "old mark removed and forgotten")
    FCOIS.MarkItem(1, 1, 3, true)
    UA.Research.UpdateMarks()
    UA.Research.UpdateMarks()
    check(UA.FCOIS.IsMarkedForResearch(1, 1), "a mark set by the player stays")
    -- set by Ultra Assistant long ago and gone since; the player marks it with the key of FCO ItemSaver
    start()
    settings.weapons.byType.sword[POWERED] = false
    for _, isOwn in ipairs({ true, false }) do
        local saved = _G[UA.savedVariablesName]
        UA.characterData.researchMarks = isOwn and { ["3000000001"] = true } or {}
        _G[UA.savedVariablesName] = { [GetWorldName()] = { [GetDisplayName()] = { ["8800000002"] = {
            CharacterData = { researchMarks = isOwn and {} or { ["3000000001"] = true } } } } } }
        UA.Research.LoadOtherCharacters()
        gear(1, { uid = "player" .. tostring(isOwn) })
        FCOIS.MarkItem(1, 1, 3, true)
        UA.Research.UpdateMarks()
        UA.Research.UpdateMarks()
        check(UA.FCOIS.IsMarkedForResearch(1, 1), "a new mark of the player is not taken for an old one")
        FCOIS.MarkItem(1, 1, 3, false)
        _G[UA.savedVariablesName] = saved
        UA.Research.LoadOtherCharacters()
    end
    start()
    gear(1, { uid = "swap" })
    UA.Research.UpdateMarks()
    local isBlocked = true
    FCOIS.IsResearchLocked = function() return isBlocked end -- swapped for the lock mark ...
    FCOIS.MarkItem(1, 1, 3, false)
    UA.Research.UpdateMarks()
    isBlocked = false -- ... which is taken off again
    UA.Research.UpdateMarks()
    UA.Research.UpdateMarks()
    check(not UA.FCOIS.IsMarkedForResearch(1, 1), "a replaced mark does not come back")
    FCOIS.MarkItem(1, 1, 3, true)
    UA.Research.UpdateMarks()
    check(kept(1) and UA.FCOIS.IsMarkedForResearch(1, 1), "marked again by the player: used again")

    -- marks of another character: only removed when the trait is switched off
    local savedBefore = _G[UA.savedVariablesName]
    for index, case in ipairs({ { false, false, nil, false }, { true, false, nil, true }, { false, true, nil, true }, { false, false, "manual", true } }) do
        start()
        gear(1, { uid = "other" .. index })
        UA.characterData.researchMarks = {}
        for _, traits in pairs(settings.weapons.byType) do traits[POWERED] = case[1] end
        _G[UA.savedVariablesName] = { [GetWorldName()] = { [GetDisplayName()] = { ["8800000002"] = {
            Character = { useCharacterSettings = case[2] },
            CharacterData = { researchMarks = { ["3000000001"] = true }, researchPicks = { [UA.Utils.GetUniqueKey(1, 1)] = case[3] } } } } } }
        UA.Research.LoadOtherCharacters()
        UA.Research.UpdateMarks()
        check(UA.FCOIS.IsMarkedForResearch(1, 1) == case[4], "mark of another character")
    end
    -- a later copy in the backpack of a character that knows the trait
    start()
    _G[UA.savedVariablesName] = { [GetWorldName()] = { [GetDisplayName()] = { ["8800000002"] = {
        CharacterData = { researchMarks = { ["3000000001"] = true } } } } } }
    UA.Research.LoadOtherCharacters()
    marks[3000000001] = true -- the copy arrives with the mark
    gear(1, { uid = "copy", trait = ITEM_TRAIT_INFORMATION_NONE })
    UA.Research.UpdateMarks()
    check(not UA.FCOIS.IsMarkedForResearch(1, 1), "old mark of another character on a copy removed")
    FCOIS.MarkItem(1, 1, FCOIS_CON_ICON_RESEARCH, true)
    UA.Research.LoadOtherCharacters()
    _G[UA.savedVariablesName] = savedBefore
    UA.Research.LoadOtherCharacters()

    -- set pieces that are not collected
    start()
    settings.skipSets = false
    gear(1, { set = true, setPiece = true, uid = "uncollected" })
    open()
    check(researched() == 0 and T.ChatContains("Not used for trait research") and T.ChatContains("not collected"), "uncollected left out, with the reason")
    T.Fire(EVENT_END_CRAFTING_STATION_INTERACT)
    settings.useUncollected = true
    open()
    check(researched() == 1, "uncollected used when chosen")
    T.Fire(EVENT_END_CRAFTING_STATION_INTERACT)
    for _, case in ipairs({ { false, false, true }, { false, true, false }, { true, false, false } }) do
        local new = UA.Utils.DeepCopy(UA.Settings.defaults.Research)
        new.enabled, new.skipSets = true, case[1]
        UA.Research.MigrateSettings(new, { deconstruct = { enabled = true, keepUncollectedSetPieces = case[2] } })
        check(new.useUncollected == case[3], "start value of the uncollected option")
    end

    -- settings of 3.3
    local old = UA.Utils.DeepCopy(UA.Settings.defaults.Research)
    old.armor.maxQuality, old.jewelry.maxQuality = 1, UA.Menu.QUALITY_OFF
    UA.Research.MigrateSettings(old, {})
    check(old.armor.minQuality == 1 and old.armor.maxQuality == nil and old.jewelry.minQuality == UA.Menu.QUALITY_OFF, "old maximum replaced, off stays off")

    -- picked with the right-click menu
    start()
    settings.weapons.minQuality = 5
    gear(1, { quality = 2 })
    UA.Research.TogglePick(BAG_BACKPACK, 1)
    check(kept(1), "picked by hand, whatever the limits say")
    UA.Research.TogglePick(BAG_BACKPACK, 1)
    check(not kept(1), "excluded by hand")

    -- station: nothing to deconstruct, writs, refusals
    start()
    gear(1)
    open()
    check(researched() == 1, "nothing to deconstruct: research at once")
    T.Fire(EVENT_END_CRAFTING_STATION_INTERACT)
    start()
    UA.settings.Worker.deconstruct.enabled = true
    T.quests, T.questTypes = { [1] = 6000 }, { [1] = QUEST_TYPE_CRAFTING }
    gear(1)
    open()
    check(researched() == 1 and #T.CallsOf("SendDeconstructMessage") == 0, "a writ holds back deconstructing, not the research")
    T.Fire(EVENT_END_CRAFTING_STATION_INTERACT)
    start()
    gear(1)
    T.refuseResearch = true
    open()
    check(researched() == 3 and T.ChatContains("did not start the research"), "tried three times, then told")
    T.Fire(EVENT_END_CRAFTING_STATION_INTERACT)

    -- check marks for known traits, also at merchants and in guild stores
    start()
    T.research[BS].lines[3].traits[1].known = true
    T.research[JW].lines[2].traits[4].busy = true
    T.Put(BAG_BACKPACK, 1, { itemType = ITEMTYPE_WEAPON, weaponType = WEAPONTYPE_SWORD, traitType = POWERED, link = "knownSword" })
    T.Put(BAG_BACKPACK, 2, { itemType = ITEMTYPE_WEAPON, weaponType = WEAPONTYPE_SWORD, traitType = CHARGED, link = "newSword" })
    T.Put(BAG_BACKPACK, 3, { itemType = ITEMTYPE_ARMOR, equipType = EQUIP_TYPE_NECK, traitType = ARCANE, link = "busyNecklace" })
    check(UA.Research.GetTraitState("knownSword") == "known" and UA.Research.GetTraitState("newSword") == "unknown"
            and UA.Research.GetTraitState("busyNecklace") == "researching", "state of a trait from the link")
    TRADING_HOUSE:RunInitialSetup()
    T.searchResults = { "knownSword", "newSword" }
    local row = T.Control()
    T.inventoryDataTypes.search.setupCallback(row, { slotIndex = 1 })
    check(row.ultraAssistantResearchIcon and row.ultraAssistantResearchIcon.hidden == false, "known trait marked in the guild store")
    T.inventoryDataTypes.search.setupCallback(row, { slotIndex = 2 })
    check(row.ultraAssistantResearchIcon.hidden == true, "unmarked when the row is reused")
    settings.enabled = false
    UA.Research.UpdateEventRegistrations()
    UA.Worker.UpdateEventRegistrations()
    reset()
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Companion junk (the game has no junk flag for companion items), stolen items on the permanent list

do
    reset()
    local junk = UA.settings.Junk
    junk.rules.enabled, junk.companion.action, junk.companion.quality = true, "junk", 2
    newItem(1, { itemType = ITEMTYPE_WEAPON, companion = true, quality = 2, itemId = 7101, uid = "c1" })
    newItem(2, { itemType = ITEMTYPE_WEAPON, companion = true, quality = 3, itemId = 7102, uid = "c2" })
    check(UA.Junk.IsJunk(BAG_BACKPACK, 1) and not UA.Junk.IsJunk(BAG_BACKPACK, 2), "companion junk up to the quality")
    check(SHARED_INVENTORY:GenerateSingleSlotData(BAG_BACKPACK, 1).isJunk == true, "shown on the junk tab")
    UA.Junk.ToggleCompanionJunk(BAG_BACKPACK, 1)
    check(not UA.Junk.IsJunk(BAG_BACKPACK, 1), "unmarked by hand")

    junk.permanent.items[74728] = "roguish"
    UA.settings.Stolen.enabled, UA.settings.Stolen.actions.potions = true, "destroy"
    newItem(3, { itemType = ITEMTYPE_POTION, stolen = true, itemId = 74728, quality = 2 })
    check(#T.CallsOf("DestroyItem") == 1, "stolen potion on the permanent list destroyed, not junked")
    reset()
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Banking by category: bank, house storage, guild bank

do
    reset()
    ZO_ClearTable(UA.settings.Banking.items.rules)
    local categories = UA.settings.Banking.categories
    categories.enabled = true
    categories.moves.blacksmithing = "deposit"
    categories.moves.potions = "withdraw"
    categories.moves.recipesUnknown = "houseDeposit"
    categories.moves.food = "houseWithdraw"
    categories.moves.traitItems = "guildDeposit"
    categories.guildId = 501
    UA.Banking.UpdateEventRegistrations()

    T.Put(BAG_BACKPACK, 1, { itemId = 1101, link = "ingot", itemType = ITEMTYPE_BLACKSMITHING_MATERIAL, stack = 50 })
    T.Put(BAG_BACKPACK, 2, { itemId = 1101, link = "ingot", itemType = ITEMTYPE_BLACKSMITHING_MATERIAL, stack = 5, junk = true })
    T.Put(BAG_BACKPACK, 3, { itemId = 1102, link = "stolenIngot", itemType = ITEMTYPE_BLACKSMITHING_MATERIAL, stack = 5, stolen = true })
    T.Put(BAG_BACKPACK, 4, { itemId = 1103, link = "recipe", itemType = ITEMTYPE_RECIPE })
    T.Put(BAG_BANK, 10, { itemId = 1104, link = "potion", itemType = ITEMTYPE_POTION, stack = 12 })
    T.Put(BAG_BANK, 11, { itemId = 1105, link = "stew", itemType = ITEMTYPE_FOOD, stack = 3 })
    T.Fire(EVENT_OPEN_BANK, BAG_BANK)
    T.RunUpdates()
    check(UA.Utils.CountItemId(BAG_BANK, 1101) == 50 and T.bags[BAG_BACKPACK][2] ~= nil, "materials deposited, junk kept")
    check(T.bags[BAG_BACKPACK][3] ~= nil, "stolen items never deposited")
    check(UA.Utils.CountItemId(BAG_BACKPACK, 1104) == 12, "potions withdrawn")
    check(T.bags[BAG_BACKPACK][4] ~= nil and T.bags[BAG_BANK][11] ~= nil, "house moves not done at the bank")
    check(T.ChatContains("Deposited 50x ingot into Bank.") and T.ChatContains("Withdrew 12x potion from Bank.")
            and T.ChatContains("All items have been transferred."), "each item and the final message")
    check(#T.CallsOf("StackBag") == 3, "bank and backpack stacked afterwards")
    T.Fire(EVENT_CLOSE_BANK)

    -- house storage: into / out of the chest that is open
    local chest = BAG_HOUSE_BANK_ONE + 1
    T.Put(chest, 0, { itemId = 1105, link = "stew", itemType = ITEMTYPE_FOOD, stack = 4 })
    T.Fire(EVENT_OPEN_BANK, chest)
    T.RunUpdates()
    check(UA.Utils.CountItemId(chest, 1103) == 1, "unknown recipe into the house chest")
    check(UA.Utils.CountItemId(BAG_BACKPACK, 1105) == 4, "food taken out of the house chest")
    T.Fire(EVENT_CLOSE_BANK)

    -- guild bank: only the chosen guild, bound items stay
    T.Put(BAG_BACKPACK, 20, { itemId = 1106, link = "ruby", itemType = ITEMTYPE_JEWELRY_TRAIT, stack = 7 })
    T.Put(BAG_BACKPACK, 21, { itemId = 1107, link = "boundStone", itemType = ITEMTYPE_ARMOR_TRAIT, stack = 1, bound = true })
    T.calls = {}
    T.Fire(EVENT_GUILD_BANK_ITEMS_READY)
    T.RunUpdates()
    local transfers = T.CallsOf("TransferToGuildBank")
    check(#transfers == 1 and transfers[1][2] == 20, "trait stones into the guild bank, bound one kept")
    T.Fire(EVENT_CLOSE_GUILD_BANK)
    T.selectedGuild = 777
    T.calls = {}
    T.Put(BAG_BACKPACK, 22, { itemId = 1106, link = "ruby", itemType = ITEMTYPE_JEWELRY_TRAIT, stack = 2 })
    T.Fire(EVENT_GUILD_BANK_ITEMS_READY)
    T.RunUpdates()
    check(#T.CallsOf("TransferToGuildBank") == 0, "other guilds untouched")
    T.Fire(EVENT_CLOSE_GUILD_BANK)
    T.selectedGuild = 501

    -- categories of items
    local C = UA.Banking.GetCategory
    check(C({ gearType = "weapon", traitInformation = ITEM_TRAIT_INFORMATION_INTRICATE }) == "intricate", "intricate gear")
    check(C({ gearType = "weapon", traitInformation = ITEM_TRAIT_INFORMATION_NONE }) == nil, "other gear has no category")
    check(C({ learnKind = "motifs", isKnown = true }) == "motifsKnown" and C({ learnKind = "scripts", isKnown = false }) == "scribingUnknown", "known / unknown")
    check(C({ itemType = ITEMTYPE_TROPHY, specializedItemType = SPECIALIZED_ITEMTYPE_TROPHY_SURVEY_REPORT }) == "surveyReports", "surveys")
    check(C({ itemType = ITEMTYPE_SIEGE }) == "siege" and C({ itemType = ITEMTYPE_MASTER_WRIT }) == "masterWrits", "siege, writs")
    check(C({ itemType = ITEMTYPE_MASTER_WRIT, specializedItemType = SPECIALIZED_ITEMTYPE_HOLIDAY_WRIT }) == "holidayWrits", "holiday writs")
    for _, entry in ipairs(UA.Banking.CATEGORIES) do
        check(categories.moves[entry[1]] == nil or type(categories.moves[entry[1]]) == "string", "category key " .. entry[1])
    end
    categories.enabled = false
    ZO_ClearTable(categories.moves)
    UA.Banking.UpdateEventRegistrations()
end

-- ---------------------------------------------------------------------------------------------------------------------
-- General: welcome message, primary house

do
    reset()
    UA.settings.Junk.permanent.items[777] = "starter shirt"
    local existing = T.Put(BAG_BACKPACK, 12, { itemId = 777, itemType = ITEMTYPE_ARMOR })
    local locked = T.Put(BAG_BACKPACK, 13, { itemId = 777, itemType = ITEMTYPE_ARMOR, locked = true })
    T.Fire(EVENT_PLAYER_ACTIVATED)
    check(existing.junk and not locked.junk, "listed starting clothes already in bag on login")
    check(T.ChatContains("version " .. UA.version .. " is ready"), "welcome message")
    T.chat = {}
    T.Fire(EVENT_PLAYER_ACTIVATED)
    check(#T.chat == 0, "welcome only once")
    T.primaryHouse = 0
    SLASH_COMMANDS["/ua"]("home")
    check(T.ChatContains("no primary house"), "no primary house")
    T.primaryHouse = 42
    UA.settings.General.jumpOutside = true
    UltraAssistant.GoHome()
    local jumps = T.CallsOf("RequestJumpToHouse")
    check(#jumps == 1 and jumps[1][1] == 42 and jumps[1][2] == true, "travel to the primary house")
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Rules window: banking rules, permanent junk, shopping list; edit and remove

do
    reset()
    local window = T.Control()
    window.hidden = true
    UA.RulesWindow.OnInitialized(window) -- done by the XML in the game
    local list = window:GetNamedChild("List")
    ZO_ClearTable(UA.settings.Banking.items.rules)
    T.Item({ itemId = 1201, link = "zinc", name = "Zinc" })
    T.Item({ itemId = 1202, link = "apple", name = "Apple" })
    T.Item({ itemId = 1203, link = "rag", name = "Rag" })
    UA.settings.Banking.items.rules[1201] = { link = "zinc", location = "bank", amount = 200, destroyExcess = true }
    UA.settings.Banking.items.rules[1202] = { link = "apple", location = "house", amount = 50, destroyExcess = false }
    UA.settings.Junk.permanent.items[1203] = "rag"
    UA.settings.Repair.shopping.items[1202] = { link = "apple", amount = 30 }

    SLASH_COMMANDS["/ua"]("rules")
    check(window.hidden == false and T.uiMode == true, "/ua rules opens the window with the mouse cursor")
    local function names()
        local result = {}
        for _, entry in ipairs(list.data) do result[#result + 1] = entry.data.name end
        return table.concat(result, ",")
    end
    check(names() == "Apple,Zinc", "banking rules sorted by name: " .. names())
    check(list.data[2].data.info == "Keep 200 in Bank, destroy backpack items above that", "rule shown: " .. list.data[2].data.info)
    check(window:GetNamedChild("TabBanking").enabled == false and window:GetNamedChild("TabJunk").enabled == true, "open tab shown pressed")
    check(window:GetNamedChild("Count").text == "Entries: 2" and window:GetNamedChild("Empty").hidden, "count")

    -- a row: edit opens the rule dialog for the item (even if it is not in a bag), remove deletes it
    local row = T.Control()
    UA.RulesWindow.OnRowInitialized(row)
    list.setup(row, list.data[2].data)
    check(row:GetNamedChild("Name").text == "zinc" and row:GetNamedChild("Edit").hidden == false, "row filled")
    UA.ItemRuleDialog.OnInitialized(T.NewControl("UltraAssistantItemRuleDialog"))
    row:GetNamedChild("Edit").handlers.OnClicked()
    check(T.openDialog.name == "ULTRAASSISTANT_ITEM_RULE" and T.openDialog.dialog:GetNamedChild("AmountEdit").text == "200", "edit: rule dialog with the amount")
    T.openDialog.dialog:GetNamedChild("AmountEdit"):SetText("500")
    T.openDialog.info.buttons[1].callback(T.openDialog.dialog)
    check(UA.Banking.GetRule(1201).amount == 500 and list.data[2].data.info:find("Keep 500", 1, true) ~= nil, "amount changed, list refreshed")
    row:GetNamedChild("Remove").handlers.OnClicked()
    check(UA.Banking.GetRule(1201) == nil and names() == "Apple", "rule removed, list refreshed")

    -- permanent junk: remove only
    SLASH_COMMANDS["/ua"]("junk")
    check(names() == "Rag" and window:GetNamedChild("TabJunk").enabled == false, "/ua junk opens the junk tab")
    list.setup(row, list.data[1].data)
    check(row:GetNamedChild("Edit").hidden == true, "no edit for permanent junk")
    row:GetNamedChild("Remove").handlers.OnClicked()
    check(UA.settings.Junk.permanent.items[1203] == nil and window:GetNamedChild("Empty").hidden == false, "junk removed, empty text shown")

    -- shopping list: edit the amount
    window:GetNamedChild("TabShopping").handlers.OnClicked()
    check(names() == "Apple" and list.data[1].data.info:find("Keep 30", 1, true) ~= nil, "shopping tab")
    list.setup(row, list.data[1].data)
    row:GetNamedChild("Edit").handlers.OnClicked()
    check(T.openDialog.name == "ULTRAASSISTANT_STOCK" and T.openDialog.textParams.initialEditText == "30", "edit: stock dialog with the amount")
    T.editBoxText = "60"
    T.dialogs.ULTRAASSISTANT_STOCK.buttons[1].callback({ data = T.openDialog.data })
    check(UA.Repair.GetStockAmount(1202) == 60 and list.data[1].data.info:find("Keep 60", 1, true) ~= nil, "stock changed, list refreshed")

    -- tooltip and closing
    UA.RulesWindow.OnRowMouseEnter({ dataEntry = { data = { link = "apple" } } })
    check(ItemTooltip.link == "apple", "item tooltip")
    UA.RulesWindow.Toggle()
    check(window.hidden == true and ItemTooltip.link == nil, "closed")
    UA.Banking.RemoveRule(1202)
    check(true, "changes while closed are fine")
end

-- ---------------------------------------------------------------------------------------------------------------------
-- All storage places: bank (default), house storage or one chest, furnishing vault (furnishings), guild banks

do
    reset()
    ZO_ClearTable(UA.settings.Banking.items.rules)
    local chestA, chestB = BAG_HOUSE_BANK_ONE, BAG_HOUSE_BANK_ONE + 1
    T.chests = { [chestA] = "Ore chest", [chestB] = "" }
    T.collectibles[5000 + chestA], T.collectibles[5000 + chestB] = true, true
    local function choiceNames(itemType)
        local names = {}
        for _, choice in ipairs(UA.Banking.GetLocationChoices(itemType)) do names[#names + 1] = choice.name end
        return table.concat(names, "|")
    end
    check(choiceNames(ITEMTYPE_RAW_MATERIAL) == "Bank|House storage (any chest)|House storage: Ore chest|House storage: Chest|Guild bank: Traders",
            "places for a material: " .. choiceNames(ITEMTYPE_RAW_MATERIAL))
    check(choiceNames(ITEMTYPE_FURNISHING):find("|Furnishing vault|", 1, true) ~= nil, "furnishing vault offered for furnishings")

    -- the dialog: bank is the default for a new rule; a chest can be chosen
    UA.ItemRuleDialog.OnInitialized(T.NewControl("UltraAssistantItemRuleDialog"))
    T.Put(BAG_BACKPACK, 1, { itemId = 1301, link = "iron", itemType = ITEMTYPE_RAW_MATERIAL, stack = 80 })
    UA.ItemRuleDialog.Show(BAG_BACKPACK, 1)
    local dialog = T.openDialog.dialog
    local combo = dialog:GetNamedChild("Location").comboBox
    check(combo.selected == combo.items[1] and combo.items[1].name == "Bank", "bank selected by default")
    combo.items[3].callback()
    dialog:GetNamedChild("AmountEdit"):SetText("100")
    T.openDialog.info.buttons[1].callback(dialog)
    local rule = UA.Banking.GetRule(1301)
    check(rule.location == "house" and rule.houseBag == chestA and UA.Banking.GetLocationName(rule) == "House storage: Ore chest", "rule for one chest")
    UA.ItemRuleDialog.ShowForRule(1301)
    check(combo.selected == combo.items[3], "editing shows the chosen chest")

    -- only that chest gets it
    T.Fire(EVENT_OPEN_BANK, chestB)
    T.RunUpdates()
    check(UA.Utils.CountItemId(chestB, 1301) == 0, "other chest: nothing")
    T.Fire(EVENT_CLOSE_BANK)
    T.Fire(EVENT_OPEN_BANK, chestA)
    T.RunUpdates()
    check(UA.Utils.CountItemId(chestA, 1301) == 80, "the chosen chest: deposited")
    T.Fire(EVENT_CLOSE_BANK)
    check(UA.data.storedCounts.houseBags[chestA][1301] == 80, "chest amount remembered")
    check(UA.Banking.CountOwned(1301, rule) == 80, "counted for destroying above the amount")

    -- furnishing vault: furnishings only, ESO Plus to put in, not house storage
    reset()
    ZO_ClearTable(UA.settings.Banking.items.rules)
    UA.settings.Banking.items.rules[1302] = { link = "chair", location = "vault", amount = 10, destroyExcess = false }
    UA.settings.Banking.items.rules[1303] = { link = "wood", location = "house", amount = 10, destroyExcess = false }
    T.Put(BAG_BACKPACK, 1, { itemId = 1302, link = "chair", itemType = ITEMTYPE_FURNISHING, stack = 3 })
    T.Put(BAG_BACKPACK, 2, { itemId = 1302, link = "chair", itemType = ITEMTYPE_FURNISHING, stack = 1, crownCrate = true })
    T.Put(BAG_BACKPACK, 3, { itemId = 1303, link = "wood", itemType = ITEMTYPE_RAW_MATERIAL, stack = 5 })
    T.Fire(EVENT_OPEN_BANK, BAG_FURNITURE_VAULT)
    T.RunUpdates()
    check(UA.Utils.CountItemId(BAG_FURNITURE_VAULT, 1302) == 3, "furnishing into the vault (not the crown crate one)")
    check(UA.Utils.CountItemId(BAG_FURNITURE_VAULT, 1303) == 0, "house storage rules do not use the vault")
    T.Fire(EVENT_CLOSE_BANK)
    check(UA.data.storedCounts.vault[1302] == 3, "vault amount remembered")
    T.esoPlus = false
    T.Put(BAG_BACKPACK, 4, { itemId = 1302, link = "chair", itemType = ITEMTYPE_FURNISHING, stack = 2 })
    T.calls = {}
    T.Fire(EVENT_OPEN_BANK, BAG_FURNITURE_VAULT)
    T.RunUpdates()
    check(#T.CallsOf("RequestMoveItem") == 0, "no deposits without ESO Plus")
    T.Fire(EVENT_CLOSE_BANK)
    T.esoPlus = true

    -- furnishings category: vault deposit
    reset()
    ZO_ClearTable(UA.settings.Banking.items.rules)
    local categories = UA.settings.Banking.categories
    categories.enabled, categories.moves.furnishings = true, "vaultDeposit"
    T.Put(BAG_BACKPACK, 1, { itemId = 1304, link = "lamp", itemType = ITEMTYPE_FURNISHING, stack = 2 })
    T.Fire(EVENT_OPEN_BANK, BAG_FURNITURE_VAULT)
    T.RunUpdates()
    check(UA.Utils.CountItemId(BAG_FURNITURE_VAULT, 1304) == 2, "furnishings category into the vault")
    T.Fire(EVENT_CLOSE_BANK)
    categories.enabled = false
    ZO_ClearTable(categories.moves)
    local furnishingsDropdown
    for _, control in ipairs(T.menuControls) do
        if control.name == "Banking" then
            for _, sub in ipairs(control.controls) do
                if sub.name == "Furnishings" and sub.type == "dropdown" then furnishingsDropdown = sub end
            end
        end
    end
    check(furnishingsDropdown and furnishingsDropdown.choicesValues[#furnishingsDropdown.choicesValues] == "vaultWithdraw", "vault moves offered for furnishings")
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Above a rule's amount: the backpack part is destroyed automatically (when saving, after the bank, after login)

do
    reset()
    ZO_ClearTable(UA.settings.Banking.items.rules)
    UA.ItemRuleDialog.OnInitialized(T.NewControl("UltraAssistantItemRuleDialog"))
    T.Put(BAG_BANK, 0, { itemId = 1401, link = "banana", itemType = ITEMTYPE_INGREDIENT, stack = 200, maxStack = 200 })
    T.Put(BAG_BACKPACK, 1, { itemId = 1401, link = "banana", itemType = ITEMTYPE_INGREDIENT, stack = 30, maxStack = 200 })
    T.Put(BAG_BACKPACK, 2, { itemId = 1401, link = "banana", itemType = ITEMTYPE_INGREDIENT, stack = 12, maxStack = 200 })
    T.Put(BAG_BACKPACK, 3, { itemId = 1401, link = "banana", itemType = ITEMTYPE_INGREDIENT, stack = 5, maxStack = 200, locked = true })
    UA.ItemRuleDialog.Show(BAG_BACKPACK, 1)
    local dialog = T.openDialog.dialog
    dialog:GetNamedChild("AmountEdit"):SetText("200")
    T.openDialog.info.buttons[1].callback(dialog)
    T.RunUpdates()
    check(UA.Utils.CountItemId(BAG_BACKPACK, 1401) == 5 and UA.Utils.CountItemId(BAG_BANK, 1401) == 200,
            "saving the rule: backpack bananas above 200 destroyed, no question; bank and locked kept")

    -- only part of a stack above the amount: split off and destroyed
    reset()
    ZO_ClearTable(UA.settings.Banking.items.rules)
    T.Put(BAG_BANK, 0, { itemId = 1402, link = "apple", stack = 190, maxStack = 200 })
    T.Put(BAG_BACKPACK, 1, { itemId = 1402, link = "apple", stack = 25, maxStack = 200 })
    UA.Banking.SetRule(1402, { link = "apple", location = "bank", amount = 200, destroyExcess = true })
    T.RunUpdates()
    check(UA.Utils.CountItemId(BAG_BACKPACK, 1402) == 10, "only the 15 above the amount destroyed: " .. UA.Utils.CountItemId(BAG_BACKPACK, 1402))

    -- getting more: everything above goes, also when it was already above before
    newItem(5, { itemId = 1402, link = "apple", stack = 4, maxStack = 200 })
    T.RunUpdates()
    check(UA.Utils.CountItemId(BAG_BACKPACK, 1402) == 10, "new apples above the amount destroyed")

    T.quests, T.questTypes = { [1] = 6000 }, { [1] = QUEST_TYPE_CRAFTING }
    -- items taken out of the bank (e.g. by Lazy Writ Crafter) are kept, also when the total is above the amount
    UA.settings.Banking.items.bank = false -- no deposits at this visit
    T.Fire(EVENT_OPEN_BANK, BAG_BANK)
    T.interaction = INTERACTION_BANK
    T.bags[BAG_BANK][0].stack = 230 -- 30 above the amount sit in the bank
    T.Put(BAG_BACKPACK, 6, { itemId = 1402, link = "apple", stack = 20, maxStack = 200 })
    T.Fire(EVENT_INVENTORY_SINGLE_SLOT_UPDATE, BAG_BACKPACK, 6, true, 0, INVENTORY_UPDATE_REASON_DEFAULT, 20)
    T.RunUpdates()
    T.Fire(EVENT_CLOSE_BANK)
    T.interaction = INTERACTION_NONE
    T.RunUpdates()
    UA.Banking.UpdateEventRegistrations()
    T.Fire(EVENT_PLAYER_ACTIVATED)
    T.RunUpdates()
    check(UA.Utils.CountItemId(BAG_BACKPACK, 1402) == 20, "the 20 withdrawn apples kept, the 10 looted ones above the amount destroyed")
    -- looting more: only the looted ones go
    newItem(8, { itemId = 1402, link = "apple", stack = 4, maxStack = 200 })
    T.RunUpdates()
    check(UA.Utils.CountItemId(BAG_BACKPACK, 1402) == 20, "looted ones destroyed, withdrawn ones kept: " .. UA.Utils.CountItemId(BAG_BACKPACK, 1402))

    T.quests, T.questTypes = {}, {}
    -- without the destroy box (or with the setting off) nothing is destroyed
    UA.Banking.SetRule(1402, { link = "apple", location = "bank", amount = 100, destroyExcess = false })
    T.RunUpdates()
    check(UA.Utils.CountItemId(BAG_BACKPACK, 1402) == 20, "rule without destroy: kept")
    UA.settings.Banking.destroyExcess.enabled = false
    UA.Banking.SetRule(1402, { link = "apple", location = "bank", amount = 100, destroyExcess = true })
    T.RunUpdates()
    check(UA.Utils.CountItemId(BAG_BACKPACK, 1402) == 20, "setting off: kept")
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Wondrous Nowhere Keys: laundered by default, never junk, sold or destroyed

do
    reset()
    local junk, stolen = UA.settings.Junk, UA.settings.Stolen
    local key = { itemId = 224302, kind = "nowhereKeys", itemType = ITEMTYPE_TROPHY, quality = 4, sellValue = 0, isStolen = true }
    check(stolen.actions.nowhereKeys == "launder", "launder by default")
    check(UA.Stolen.GetAction(key, stolen, junk.rules) == "launder" and UA.Junk.Evaluate(key, junk, stolen) == nil, "laundered, not junk")
    stolen.actions.nowhereKeys = "sell"
    check(UA.Stolen.GetAction(key, stolen, junk.rules) == "keep", "sell is never used for them")
    stolen.actions.nowhereKeys = "destroy"
    stolen.destroy.enabled = true
    check(UA.Junk.Evaluate(key, junk, stolen) == nil, "never destroyed")
    junk.permanent.items[224302] = "key"
    local notStolen = { itemId = 224302, kind = "nowhereKeys", itemType = ITEMTYPE_TROPHY, quality = 4, sellValue = 0, isPermanentJunk = true }
    check(UA.Junk.Evaluate(notStolen, junk, stolen) == nil, "not even as permanent junk")
    junk.permanent.items[224302] = nil
    stolen.actions.nowhereKeys = "launder"
    stolen.destroy.enabled = false

    -- at the fence
    T.fenceLaunders = { total = 50, used = 0 }
    T.Put(BAG_BACKPACK, 1, { itemId = 224302, link = "wondrousKey", itemType = ITEMTYPE_TROPHY, stolen = true, stack = 2, launderPrice = 50 })
    T.Fire(EVENT_OPEN_FENCE, true, true)
    T.RunUpdates()
    local laundered = T.CallsOf("LaunderItem")
    check(#laundered == 1 and laundered[1][2] == 1 and laundered[1][3] == 2, "both keys laundered at the fence")

    -- menu: only keep / launder
    local dropdown
    for _, control in ipairs(T.menuControls) do
        if control.name == "Stolen items & fence" then
            for _, sub in ipairs(control.controls) do if sub.name == "Wondrous Nowhere Keys" then dropdown = sub end end
        end
    end
    check(dropdown and #dropdown.choicesValues == 2 and dropdown.choicesValues[2] == "launder", "menu offers keep / launder only")
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Fishing bait: junk rule and banking category

do
    reset()
    local settings = UA.Utils.DeepCopy(UA.Settings.defaults.Junk)
    local stolen = UA.Utils.DeepCopy(UA.Settings.defaults.Stolen)
    local bait = { itemId = 42870, kind = "lures", itemType = ITEMTYPE_LURE, quality = 1, sellValue = 1 }
    check(UA.Junk.Evaluate(bait, settings, stolen) == nil, "bait kept by default")
    settings.rules.lures = true
    check(UA.Junk.Evaluate(bait, settings, stolen) == "junk", "bait marked as junk when chosen")
    check(UA.Banking.GetCategory({ itemType = ITEMTYPE_LURE }) == "lures", "bait banking category")
    ZO_ClearTable(UA.settings.Banking.items.rules)
    local categories = UA.settings.Banking.categories
    categories.enabled, categories.moves.lures = true, "deposit"
    T.Put(BAG_BACKPACK, 1, { itemId = 42870, link = "guts", itemType = ITEMTYPE_LURE, stack = 30 })
    T.Fire(EVENT_OPEN_BANK, BAG_BANK)
    T.RunUpdates()
    check(UA.Utils.CountItemId(BAG_BANK, 42870) == 30 and T.ChatContains("Deposited 30x guts into Bank."), "bait deposited by category")
    T.Fire(EVENT_CLOSE_BANK)
    categories.enabled = false
    ZO_ClearTable(categories.moves)
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Destroy cheap junk: every junk item in the backpack, however it became junk

do
    reset()
    local junk = UA.settings.Junk
    junk.destroy.enabled, junk.destroy.maxValue, junk.destroy.maxQuality = true, 39, ITEM_DISPLAY_QUALITY_LEGENDARY
    -- already junk before (by hand / older version): destroyed after login, valuable junk stays
    T.Put(BAG_BACKPACK, 1, { itemId = 1501, link = "flint", itemType = ITEMTYPE_STYLE_MATERIAL, stack = 1, sellValue = 35, junk = true })
    T.Put(BAG_BACKPACK, 2, { itemId = 1502, link = "bone", itemType = ITEMTYPE_STYLE_MATERIAL, stack = 3, sellValue = 38, junk = true })
    T.Put(BAG_BACKPACK, 3, { itemId = 1503, link = "gem", itemType = ITEMTYPE_SOUL_GEM, stack = 1, sellValue = 15, junk = true, locked = true })
    T.Put(BAG_BACKPACK, 4, { itemId = 1504, link = "potion", itemType = ITEMTYPE_POTION, stack = 1, sellValue = 5 })
    UA.Junk.UpdateEventRegistrations()
    T.Fire(EVENT_PLAYER_ACTIVATED)
    T.RunUpdates()
    check(T.bags[BAG_BACKPACK][1] == nil, "junk worth 35 destroyed")
    check(T.bags[BAG_BACKPACK][2] ~= nil, "junk stack worth 114 (3 x 38) kept for selling")
    check(T.bags[BAG_BACKPACK][3] ~= nil and T.bags[BAG_BACKPACK][4] ~= nil, "locked junk and non-junk kept")

    -- marked as junk by hand
    T.bags[BAG_BACKPACK][4].junk = true
    T.Fire(EVENT_INVENTORY_SINGLE_SLOT_UPDATE, BAG_BACKPACK, 4, false, 0, INVENTORY_UPDATE_REASON_DEFAULT, 0)
    check(T.bags[BAG_BACKPACK][4] == nil, "marked by hand: destroyed")

    -- permanent junk follows the destroy limits too
    junk.permanent.items[1505] = "nickel"
    newItem(5, { itemId = 1505, link = "nickel", itemType = ITEMTYPE_STYLE_MATERIAL, stack = 1, sellValue = 23 })
    check(T.bags[BAG_BACKPACK][5] == nil, "cheap permanent junk destroyed")
    newItem(6, { itemId = 1505, link = "nickel", itemType = ITEMTYPE_STYLE_MATERIAL, stack = 2, sellValue = 46 })
    check(T.bags[BAG_BACKPACK][6] and T.bags[BAG_BACKPACK][6].junk == true, "permanent junk worth more: marked for selling")

    -- not while a store is open (selling)
    T.interaction = INTERACTION_VENDOR
    T.Put(BAG_BACKPACK, 7, { itemId = 1506, link = "rag", itemType = ITEMTYPE_TRASH, stack = 1, sellValue = 2, junk = true })
    T.Fire(EVENT_INVENTORY_SINGLE_SLOT_UPDATE, BAG_BACKPACK, 7, false, 0, INVENTORY_UPDATE_REASON_DEFAULT, 0)
    check(T.bags[BAG_BACKPACK][7] ~= nil, "nothing destroyed at a store")
    T.interaction = INTERACTION_NONE

    -- raising the limit in the menu: applied to the backpack
    junk.destroy.maxValue = 200
    UA.Junk.DestroyCheapJunkSoon()
    T.RunUpdates()
    check(T.bags[BAG_BACKPACK][2] == nil and T.bags[BAG_BACKPACK][7] == nil, "new limit applied to junk already there")
    junk.destroy.enabled = false
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Destroy above the amount: what deconstructing gives at a crafting station is handled after leaving it
-- (backpack counted when the station opens and closes, no matter which inventory events came)

do
    reset()
    ZO_ClearTable(UA.settings.Banking.items.rules)
    UA.Banking.UpdateEventRegistrations()
    UA.settings.Worker.deconstruct.enabled = false
    T.Put(BAG_BANK, 0, { itemId = 1601, link = "quartz", itemType = ITEMTYPE_ARMOR_TRAIT, stack = 200, maxStack = 200 })
    T.Put(BAG_BACKPACK, 3, { itemId = 1601, link = "quartz", itemType = ITEMTYPE_ARMOR_TRAIT, stack = 4, maxStack = 200 })
    T.Item({ itemId = 1601, link = "quartz", itemType = ITEMTYPE_ARMOR_TRAIT })
    UA.settings.Banking.items.rules[1601] = { link = "quartz", location = "bank", amount = 200, destroyExcess = true }
    T.interaction = INTERACTION_CRAFT
    T.Fire(EVENT_CRAFTING_STATION_INTERACT, CRAFTING_TYPE_CLOTHIER)
    -- deconstructing: one stone onto the existing stack (no event at all), one new stack (with event)
    T.bags[BAG_BACKPACK][3].stack = 6
    newItem(2, { itemId = 1601, link = "quartz", itemType = ITEMTYPE_ARMOR_TRAIT, stack = 1, maxStack = 200 })
    T.RunUpdates()
    check(UA.Utils.CountItemId(BAG_BACKPACK, 1601) == 7, "nothing touched while the station is open")
    T.interaction = INTERACTION_NONE
    T.Fire(EVENT_END_CRAFTING_STATION_INTERACT)
    T.RunUpdates()
    check(UA.Utils.CountItemId(BAG_BACKPACK, 1601) == 0, "after leaving: everything above the amount destroyed (bank already full): "
            .. UA.Utils.CountItemId(BAG_BACKPACK, 1601))

    -- every kind of deconstruction result
    for _, entry in ipairs({ { 1602, ITEMTYPE_WEAPON_TRAIT }, { 1603, ITEMTYPE_JEWELRY_RAW_TRAIT }, { 1604, ITEMTYPE_STYLE_MATERIAL },
                             { 1605, ITEMTYPE_BLACKSMITHING_MATERIAL }, { 1606, ITEMTYPE_ENCHANTING_RUNE_ASPECT } }) do
        T.Item({ itemId = entry[1], link = "x" .. entry[1], itemType = entry[2] })
        T.Put(BAG_BANK, entry[1] - 1500, { itemId = entry[1], link = "x" .. entry[1], itemType = entry[2], stack = 10, maxStack = 200 })
        UA.settings.Banking.items.rules[entry[1]] = { link = "x" .. entry[1], location = "bank", amount = 10, destroyExcess = true }
        T.Fire(EVENT_CRAFTING_STATION_INTERACT, CRAFTING_TYPE_BLACKSMITHING)
        T.Put(BAG_BACKPACK, entry[1] - 1590, { itemId = entry[1], link = "x" .. entry[1], itemType = entry[2], stack = 2, maxStack = 200 })
        T.Fire(EVENT_END_CRAFTING_STATION_INTERACT)
        T.RunUpdates()
        check(UA.Utils.CountItemId(BAG_BACKPACK, entry[1]) == 0, "deconstruction result destroyed above the amount: item type " .. entry[2])
    end

    -- a crafted item (e.g. a writ potion) is kept
    T.Item({ itemId = 1607, link = "potion", itemType = ITEMTYPE_POTION })
    T.Put(BAG_BANK, 50, { itemId = 1607, link = "potion", itemType = ITEMTYPE_POTION, stack = 10, maxStack = 100 })
    UA.settings.Banking.items.rules[1607] = { link = "potion", location = "bank", amount = 10, destroyExcess = true }
    T.Fire(EVENT_CRAFTING_STATION_INTERACT, CRAFTING_TYPE_ALCHEMY)
    T.interaction = INTERACTION_CRAFT
    newItem(30, { itemId = 1607, link = "potion", itemType = ITEMTYPE_POTION, stack = 4, maxStack = 100 })
    T.interaction = INTERACTION_NONE
    T.Fire(EVENT_END_CRAFTING_STATION_INTERACT)
    T.RunUpdates()
    check(UA.Utils.CountItemId(BAG_BACKPACK, 1607) == 4, "crafted potion kept")
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Many deconstruction results at once: every item handled, splits never go to the same empty slot

do
    reset()
    ZO_ClearTable(UA.settings.Banking.items.rules)
    UA.Banking.UpdateEventRegistrations()
    UA.settings.Junk.destroy.enabled = false
    T.Fire(EVENT_CRAFTING_STATION_INTERACT, CRAFTING_TYPE_BLACKSMITHING)
    for index = 1, 40 do
        local itemId = 1700 + index
        T.Item({ itemId = itemId, link = "trait" .. index, itemType = ITEMTYPE_ARMOR_TRAIT })
        T.Put(BAG_BANK, index, { itemId = itemId, link = "trait" .. index, itemType = ITEMTYPE_ARMOR_TRAIT, stack = 50, maxStack = 200 })
        UA.settings.Banking.items.rules[itemId] = { link = "trait" .. index, location = "bank", amount = 52, destroyExcess = true }
        T.Put(BAG_BACKPACK, index, { itemId = itemId, link = "trait" .. index, itemType = ITEMTYPE_ARMOR_TRAIT, stack = 1, maxStack = 200 })
    end
    UA.Banking.UpdateEventRegistrations()
    T.Fire(EVENT_END_CRAFTING_STATION_INTERACT)
    T.Fire(EVENT_CRAFTING_STATION_INTERACT, CRAFTING_TYPE_BLACKSMITHING)
    for index = 1, 40 do T.bags[BAG_BACKPACK][index].stack = 6 end -- 5 more of each from deconstructing (stacked)
    T.Fire(EVENT_END_CRAFTING_STATION_INTERACT)
    T.RunUpdates(400)
    local wrong = 0
    for index = 1, 40 do
        if UA.Utils.CountItemId(BAG_BACKPACK, 1700 + index) ~= 2 then wrong = wrong + 1 end
    end
    check(wrong == 0, "40 kinds, each split down to the amount (50 + 2): " .. wrong .. " wrong")
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Lazy Writ Crafter takes items out of the bank: Ultra Assistant must not put them back (no loop)

do
    reset()
    ZO_ClearTable(UA.settings.Banking.items.rules)
    local categories = UA.settings.Banking.categories
    categories.enabled, categories.moves.blacksmithing, categories.moves.potions = true, "deposit", "withdraw"
    UA.settings.Banking.items.rules[1801] = { link = "rubedite", location = "bank", amount = 500, destroyExcess = false }
    UA.Banking.UpdateEventRegistrations()
    T.Put(BAG_BANK, 0, { itemId = 1801, link = "rubedite", itemType = ITEMTYPE_BLACKSMITHING_MATERIAL, stack = 200, maxStack = 200 })
    T.Put(BAG_BANK, 1, { itemId = 1802, link = "ingot", itemType = ITEMTYPE_BLACKSMITHING_MATERIAL, stack = 100, maxStack = 200 })
    T.Put(BAG_BANK, 2, { itemId = 1803, link = "potion", itemType = ITEMTYPE_POTION, stack = 5, maxStack = 100 })
    T.interaction = INTERACTION_BANK
    T.quests, T.questTypes = { [1] = 6000 }, { [1] = QUEST_TYPE_CRAFTING }
    UA.settings.Banking.pauseDuringWrits = false
    T.Fire(EVENT_OPEN_BANK, BAG_BANK)
    -- the other add-on takes what the writs need, while Ultra Assistant is working
    T.MoveFromBankLikeAnotherAddon = function(bankSlot, backpackSlot, quantity)
        local source = T.bags[BAG_BANK][bankSlot]
        local copy = {}
        for k, v in pairs(source) do copy[k] = v end
        copy.stack = quantity
        source.stack = source.stack - quantity
        T.bags[BAG_BACKPACK][backpackSlot] = copy
        T.Fire(EVENT_INVENTORY_SINGLE_SLOT_UPDATE, BAG_BACKPACK, backpackSlot, true, 0, INVENTORY_UPDATE_REASON_DEFAULT, quantity)
    end
    T.MoveFromBankLikeAnotherAddon(0, 10, 20)
    T.MoveFromBankLikeAnotherAddon(1, 11, 15)
    T.RunUpdates()
    check(UA.Utils.CountItemId(BAG_BACKPACK, 1801) == 20, "rule item taken by the other add-on stays in the backpack")
    check(UA.Utils.CountItemId(BAG_BACKPACK, 1802) == 15, "category item taken by the other add-on stays in the backpack")
    check(UA.Utils.CountItemId(BAG_BACKPACK, 1803) == 5, "own category withdrawal still works")
    T.Fire(EVENT_CLOSE_BANK)
    -- next visit: still kept (not used yet)
    T.Fire(EVENT_OPEN_BANK, BAG_BANK)
    T.RunUpdates()
    check(UA.Utils.CountItemId(BAG_BACKPACK, 1801) == 20 and UA.Utils.CountItemId(BAG_BACKPACK, 1802) == 15, "still kept at the next visit")
    T.Fire(EVENT_CLOSE_BANK)
    -- used for the writ (5 left over), then more looted: the looted ones are deposited, not the 5
    T.interaction = INTERACTION_NONE
    T.bags[BAG_BACKPACK][11].stack = 5
    T.Fire(EVENT_INVENTORY_SINGLE_SLOT_UPDATE, BAG_BACKPACK, 11, false, 0, INVENTORY_UPDATE_REASON_DEFAULT, -10)
    T.Put(BAG_BACKPACK, 12, { itemId = 1802, link = "ingot", itemType = ITEMTYPE_BLACKSMITHING_MATERIAL, stack = 30, maxStack = 200 })
    check(UA.Banking.GetDepositableCount(1802) == 30, "kept number shrinks when the items are used")
    T.quests, T.questTypes = {}, {}
    categories.enabled = false
    ZO_ClearTable(categories.moves)
    UA.Banking.UpdateEventRegistrations()
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Crafting writs in the journal: only withdrawals at the bank (default on)

do
    reset()
    ZO_ClearTable(UA.settings.Banking.items.rules)
    local categories = UA.settings.Banking.categories
    categories.enabled, categories.moves.blacksmithing, categories.moves.potions = true, "deposit", "withdraw"
    UA.settings.Banking.items.rules[1901] = { link = "ore", location = "bank", amount = 100, destroyExcess = false }
    UA.Banking.UpdateEventRegistrations()
    T.Put(BAG_BACKPACK, 1, { itemId = 1901, link = "ore", itemType = ITEMTYPE_BLACKSMITHING_RAW_MATERIAL, stack = 20 })
    T.Put(BAG_BACKPACK, 2, { itemId = 1902, link = "ingot", itemType = ITEMTYPE_BLACKSMITHING_MATERIAL, stack = 20 })
    T.Put(BAG_BANK, 0, { itemId = 1903, link = "potion", itemType = ITEMTYPE_POTION, stack = 3 })
    T.quests = { [2] = 5000 }
    T.questTypes = { [2] = QUEST_TYPE_CRAFTING }
    T.Fire(EVENT_OPEN_BANK, BAG_BANK)
    T.RunUpdates()
    check(UA.Utils.CountItemId(BAG_BACKPACK, 1901) == 20 and UA.Utils.CountItemId(BAG_BACKPACK, 1902) == 20, "nothing deposited during writs")
    check(UA.Utils.CountItemId(BAG_BACKPACK, 1903) == 3 and T.ChatContains("Crafting writs are active"), "withdrawals still done, note in chat")
    T.Fire(EVENT_CLOSE_BANK)
    T.quests, T.questTypes = {}, {}
    T.Fire(EVENT_OPEN_BANK, BAG_BANK)
    T.RunUpdates()
    check(UA.Utils.CountItemId(BAG_BANK, 1901) == 20 and UA.Utils.CountItemId(BAG_BANK, 1902) == 20, "deposited once the writs are done")
    T.Fire(EVENT_CLOSE_BANK)
    categories.enabled = false
    ZO_ClearTable(categories.moves)
    UA.Banking.UpdateEventRegistrations()
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Crafting stations while writs are active: no refining / deconstructing (writ add-ons craft there), research still

do
    reset()
    local worker = UA.settings.Worker
    worker.refine.enabled, worker.deconstruct.enabled, UA.settings.Research.enabled = true, true, false
    worker.deconstruct.gear.weapons.byQuality[2] = "always"
    UA.Worker.UpdateEventRegistrations()
    T.Put(BAG_BACKPACK, 1, { itemType = ITEMTYPE_WEAPON, craftingType = CRAFTING_TYPE_BLACKSMITHING, quality = 2, itemId = 2001 })
    T.Put(BAG_BACKPACK, 2, { itemType = ITEMTYPE_BLACKSMITHING_RAW_MATERIAL, craftingType = CRAFTING_TYPE_BLACKSMITHING, stack = 30, itemId = 2002 })
    T.quests, T.questTypes = { [1] = 6000 }, { [1] = QUEST_TYPE_CRAFTING }
    T.Fire(EVENT_CRAFTING_STATION_INTERACT, CRAFTING_TYPE_BLACKSMITHING)
    T.RunUpdates()
    check(#T.CallsOf("SendDeconstructMessage") == 0 and T.ChatContains("no refining or deconstructing"), "nothing done during writs")
    T.Fire(EVENT_END_CRAFTING_STATION_INTERACT)
    -- Lazy Writ Crafter (LibLazyCrafting) busy, no writ in the journal
    T.quests, T.questTypes = {}, {}
    LibLazyCrafting = { IsPerformingCraftProcess = function() return true end }
    T.Fire(EVENT_CRAFTING_STATION_INTERACT, CRAFTING_TYPE_BLACKSMITHING)
    T.RunUpdates()
    check(#T.CallsOf("SendDeconstructMessage") == 0, "nothing done while LibLazyCrafting is crafting")
    T.Fire(EVENT_END_CRAFTING_STATION_INTERACT)
    LibLazyCrafting = nil
    -- universal deconstruction always works
    T.quests, T.questTypes = { [1] = 6000 }, { [1] = QUEST_TYPE_CRAFTING }
    T.craftingMode = CRAFTING_INTERACTION_MODE_UNIVERSAL_DECONSTRUCTION
    T.Fire(EVENT_CRAFTING_STATION_INTERACT, CRAFTING_TYPE_BLACKSMITHING)
    T.RunUpdates(10)
    check(#T.CallsOf("SendDeconstructMessage") >= 1, "universal deconstruction still works during writs")
    T.Fire(EVENT_END_CRAFTING_STATION_INTERACT)
    T.craftingMode, T.quests, T.questTypes = 0, {}, {}
    worker.refine.enabled, worker.deconstruct.enabled = false, false
    UA.Worker.UpdateEventRegistrations()
end

-- ---------------------------------------------------------------------------------------------------------------------
-- The backpack is watched all the time: even items that came without any inventory message are caught

do
    reset()
    ZO_ClearTable(UA.settings.Banking.items.rules)
    UA.settings.Banking.items.rules[2101] = { link = "quartz", location = "bank", amount = 50, destroyExcess = true }
    T.Item({ itemId = 2101, link = "quartz", itemType = ITEMTYPE_ARMOR_TRAIT })
    T.Put(BAG_BANK, 0, { itemId = 2101, link = "quartz", itemType = ITEMTYPE_ARMOR_TRAIT, stack = 50, maxStack = 200 })
    T.Put(BAG_BACKPACK, 1, { itemId = 2101, link = "quartz", itemType = ITEMTYPE_ARMOR_TRAIT, stack = 9, maxStack = 200 })
    T.RunUpdates(10) -- the regular check
    check(UA.Utils.CountItemId(BAG_BACKPACK, 2101) == 0, "found by the regular check, no message needed")
    T.quests, T.questTypes = { [1] = 6000 }, { [1] = QUEST_TYPE_CRAFTING }
    -- withdrawn items are remembered per character (saved), so a /reloadui does not forget them
    T.interaction = INTERACTION_BANK
    newItem(2, { itemId = 2101, link = "quartz", itemType = ITEMTYPE_ARMOR_TRAIT, stack = 6, maxStack = 200 })
    T.interaction = INTERACTION_NONE
    T.RunUpdates(10)
    check(UA.Utils.CountItemId(BAG_BACKPACK, 2101) == 6 and UA.characterData.banking.kept[2101] == 6, "withdrawn ones kept and saved")
    T.quests, T.questTypes = {}, {}
end

-- Banking: mixed stacks and delayed inventory notifications
do
    reset()
    local rule = { link = "ore", location = "bank", amount = 100, destroyExcess = true }
    UA.settings.Banking.items.rules[2201] = rule
    T.Put(BAG_BANK, 0, { itemId = 2201, link = "ore", stack = 100 })
    T.quests, T.questTypes = { [1] = 6000 }, { [1] = QUEST_TYPE_CRAFTING }
    T.interaction = INTERACTION_BANK
    newItem(1, { itemId = 2201, link = "ore", stack = 20 })
    T.interaction = INTERACTION_NONE
    T.bags[BAG_BACKPACK][1].stack = 25
    T.RunUpdates(20)
    check(UA.Utils.CountItemId(BAG_BACKPACK, 2201) == 20 and UA.characterData.banking.kept[2201] == 20,
            "splitting off five looted items preserves all twenty withdrawals across scans")

    T.quests, T.questTypes = {}, {}
    reset()
    UA.settings.Banking.items.rules[2201] = rule
    T.Put(BAG_BACKPACK, 1, { itemId = 2201, link = "ore", stack = 110 })
    T.fireMoveEvents = false
    UA.Banking.DestroyBackpackExcess(2201)
    rule.amount = 120
    T.Fire(EVENT_INVENTORY_SINGLE_SLOT_UPDATE, BAG_BACKPACK, 1, false, 0, INVENTORY_UPDATE_REASON_DEFAULT, -10)
    T.Fire(EVENT_INVENTORY_SINGLE_SLOT_UPDATE, BAG_BACKPACK, 0, false, 0, INVENTORY_UPDATE_REASON_DEFAULT, 10)
    T.RunUpdates(10)
    check(UA.Utils.CountItemId(BAG_BACKPACK, 2201) == 110, "raising the limit during a split cancels destruction")

    reset()
    rule.amount = 1
    UA.settings.Banking.items.rules[2201] = rule
    T.Put(BAG_BACKPACK, 1, { itemId = 2201, link = "ore", stack = 200 })
    T.RunUpdates(10)
    check(UA.Utils.CountItemId(BAG_BACKPACK, 2201) == 1 and #T.CallsOf("RequestMoveItem") == 1,
            "a large excess only needs one split")

    reset()
    rule.amount = 120
    UA.settings.Banking.items.rules[2201] = rule
    T.Put(BAG_BANK, 0, { itemId = 2201, link = "ore", stack = 60 })
    T.Put(BAG_BACKPACK, 1, { itemId = 2201, link = "ore", stack = 30 })
    T.Put(BAG_BACKPACK, 2, { itemId = 2201, link = "ore", stack = 50 })
    T.Fire(EVENT_OPEN_BANK, BAG_BANK)
    T.bags[BAG_BANK][0].stack = 115 -- another deposit before the second move
    T.RunUpdates(10)
    check(UA.Utils.CountItemId(BAG_BANK, 2201) == 120, "another deposit during the visit counts towards the limit")
    T.Fire(EVENT_CLOSE_BANK)
    T.RunUpdates(10)
    check(UA.Utils.CountItemId(BAG_BACKPACK, 2201) == 0, "only backpack excess removed after closing the bank")
end

-- Individual bank rules: destruction protection is not a deposit veto.
do
    reset()
    local rules = UA.settings.Banking.items.rules
    local function rune(name, id, count)
        return { link = name, itemId = id, stack = count, maxStack = 200, itemType = ITEMTYPE_ENCHANTING_RUNE_ASPECT }
    end
    local function bank()
        T.interaction = INTERACTION_BANK
        T.Fire(EVENT_OPEN_BANK, BAG_BANK)
        T.RunUpdates()
    end
    local function close()
        T.Fire(EVENT_CLOSE_BANK)
        T.interaction = INTERACTION_NONE
    end
    rules[2301] = { link = "Denata", location = "bank", amount = 400, destroyExcess = true }
    rules[2302] = { link = "Jayde", location = "bank", amount = 400, destroyExcess = true }
    T.Put(BAG_BANK, 0, rune("Denata", 2301, 107))
    T.Put(BAG_BACKPACK, 1, rune("Denata", 2301, 1))
    UA.characterData.banking.kept[2301] = 1 -- saved before the upgrade
    T.mailOpen = true
    newItem(2, rune("Jayde", 2302, 1))
    T.mailOpen = false
    bank()
    check(T.bags[BAG_BANK][0].stack == 108 and not T.bags[BAG_BACKPACK][1], "Denata: 107 + 1 under a 400 rule")
    check(UA.Utils.CountItemId(BAG_BANK, 2302) == 1, "Jayde from mail deposited by explicit rule")
    close()
    check(#T.CallsOf("DestroyItem") == 0, "nothing destroyed under the limit")
    check(not UA.characterData.banking.kept[2301], "deposited rune no longer protects future loot")
    T.bags[BAG_BANK][0].stack = 200
    T.Put(BAG_SUBSCRIBER_BANK, 0, rune("Denata", 2301, 199))
    newItem(1, rune("Denata", 2301, 3))
    bank()
    check(T.bags[BAG_SUBSCRIBER_BANK][0].stack == 200 and UA.Utils.CountItemId(BAG_BACKPACK, 2301) == 2,
            "399 across bank bags: deposit just one")
    close()
    T.RunUpdates()
    check(UA.Utils.CountItemId(BAG_BACKPACK, 2301) == 0 and T.ChatContains("Destroyed 2x Denata"),
            "destroy just the two excess runes after close")

    reset()
    T.Put(BAG_BANK, 0, rune("Denata", 2301, 107))
    T.Put(BAG_BACKPACK, 1, rune("Denata", 2301, 1))
    bank()
    UA.Banking.SetRule(2301, { link = "Denata", location = "bank", amount = 400, destroyExcess = true })
    T.RunUpdates()
    check(T.bags[BAG_BANK][0].stack == 108, "apply rule saved while the bank is already open")
    close()

    reset()
    UA.settings.Banking.items.rules[2303] = { link = "Denata", location = "bank", amount = 400, destroyExcess = true }
    T.Put(BAG_BANK, 0, rune("Denata", 2303, 107))
    bank()
    newItem(3, rune("Denata", 2303, 1))
    close()
    T.bags[BAG_BACKPACK][3] = nil
    T.Fire(EVENT_INVENTORY_SINGLE_SLOT_UPDATE, BAG_BACKPACK, 3, false, 0, INVENTORY_UPDATE_REASON_DEFAULT, -1)
    newItem(4, rune("Denata", 2303, 1))
    bank()
    check(T.bags[BAG_BANK][0].stack == 108, "last withdrawn rune used up does not block later loot")
    close()

    reset()
    UA.settings.Banking.items.rules[2304] = { link = "Jayde", location = "bank", amount = 400, destroyExcess = true }
    T.Put(BAG_BACKPACK, 1, rune("Jayde", 2304, 2))
    T.Put(BAG_BACKPACK, 2, rune("Jayde", 2304, 1))
    local originalMove = UA.Utils.MoveItem
    local rejected = 0
    UA.Utils.MoveItem = function(bag, slot, ...)
        if slot == 1 then rejected = rejected + 1 return end
        originalMove(bag, slot, ...)
    end
    T.Fire(EVENT_OPEN_BANK, BAG_BANK)
    T.now = T.now + 3100
    T.RunUpdates(10)
    UA.Utils.MoveItem = originalMove
    check(rejected == 1 and UA.Utils.CountItemId(BAG_BANK, 2304) == 1, "skip timed out slot and deposit next stack")
    close()
end

-- Personal bankers may report an open bank with INTERACTION_NONE. A
-- withdrawal can also arrive before the previous deposit is acknowledged.
do
    local id = 80701
    T.quests, T.questTypes = { [1] = 6000 }, { [1] = QUEST_TYPE_CRAFTING }
    local function material(n)
        return { itemId = id, link = "manual ingot", itemType = ITEMTYPE_BLACKSMITHING_MATERIAL, stack = n, maxStack = 200 }
    end
    local function open()
        T.Fire(EVENT_OPEN_BANK, BAG_BANK)
        T.RunUpdates(10)
    end
    local function close()
        T.Fire(EVENT_CLOSE_BANK)
        T.RunUpdates(10)
    end
    local function setup()
        reset()
        UA.settings.Banking.pauseDuringWrits = false
        UA.settings.Banking.items.rules[id] = { location = "bank", amount = 100, destroyExcess = true }
        T.Put(BAG_BANK, 0, material(100))
    end
    setup()
    open()
    T_RequestMoveItem(BAG_BANK, 0, BAG_BACKPACK, 4, 20)
    close()
    T.Fire(EVENT_PLAYER_ACTIVATED)
    open()
    check(UA.Utils.CountItemId(BAG_BACKPACK, id) == 20, "manual withdrawal survives reopen during a writ")
    T.quests, T.questTypes = {}, {}
    T.RunUpdates(10)
    check(UA.Utils.CountItemId(BAG_BACKPACK, id) == 0 and T.bags[BAG_BANK][0].stack == 100,
            "last writ ends with bank open: release withdrawal and update inventory totals")
    close()
    setup()
    T.quests, T.questTypes = { [1] = 123 }, { [1] = 0 }
    open()
    T_RequestMoveItem(BAG_BANK, 0, BAG_BACKPACK, 4, 20)
    close()
    open()
    check(T.bags[BAG_BANK][0].stack == 100, "unrelated quests do not protect withdrawals")
    close()
    setup()
    T.quests, T.questTypes = {}, {}
    open()
    T_RequestMoveItem(BAG_BANK, 0, BAG_BACKPACK, 4, 20)
    close()
    UA.settings.Banking.items.rules[id].destroyExcess = false
    T.bags[BAG_BANK][0].stack = 95
    open()
    check(T.bags[BAG_BANK][0].stack == 100 and UA.Utils.CountItemId(BAG_BACKPACK, id) == 15,
            "no writ: deposit only five missing units")
    close()
    open()
    check(T.bags[BAG_BANK][0].stack == 100 and UA.Utils.CountItemId(BAG_BACKPACK, id) == 15,
            "full target: do not put back or destroy withdrawn remainder")
    close()
    setup()
    open()
    T_RequestMoveItem(BAG_BANK, 0, BAG_BACKPACK, 4, 20)
    close()
    T.bags[BAG_BANK][0].stack = 95
    open()
    check(T.bags[BAG_BANK][0].stack == 100 and UA.Utils.CountItemId(BAG_BACKPACK, id) == 15, "refill before cleanup")
    close()
    check(UA.Utils.CountItemId(BAG_BACKPACK, id) == 0 and T.bags[BAG_BANK][0].stack == 100, "destroy only remaining excess after closing")
    setup()
    T.quests, T.questTypes = { [1] = 6000, [2] = 6001 }, { [1] = QUEST_TYPE_CRAFTING, [2] = QUEST_TYPE_CRAFTING }
    UA.settings.Banking.pauseDuringWrits = true
    open()
    T_RequestMoveItem(BAG_BANK, 0, BAG_BACKPACK, 4, 20)
    T.quests[1] = nil
    T.RunUpdates(10)
    check(T.bags[BAG_BANK][0].stack == 80, "second writ still blocks deposits")
    T.quests[2] = nil
    T.RunUpdates(10)
    check(T.bags[BAG_BANK][0].stack == 100, "default pause expires at last writ")
    T.quests, T.questTypes = { [1] = 6000 }, { [1] = QUEST_TYPE_CRAFTING }
    close()

    setup()
    UA.settings.Banking.items.rules[id].destroyExcess = false
    T.Put(BAG_BACKPACK, 4, material(7))
    open()
    T_RequestMoveItem(BAG_BANK, 0, BAG_BACKPACK, 4, 20)
    close()
    open()
    check(UA.Utils.CountItemId(BAG_BACKPACK, id) == 20 and T.bags[BAG_BANK][0].stack == 87,
            "only the seven free units in a mixed stack are deposited")
    close()

    setup()
    T.bags[BAG_BANK][0].stack = 50
    T.Put(BAG_BACKPACK, 3, material(5))
    T.interaction = INTERACTION_BANK
    T.Fire(EVENT_OPEN_BANK, BAG_BANK)
    T_RequestMoveItem(BAG_BANK, 0, BAG_BACKPACK, 3, 12)
    T.RunUpdates(10)
    check(UA.Utils.CountItemId(BAG_BACKPACK, id) == 12, "same slot and ID withdrawal during deposit acknowledgment")
    close()
    T.interaction = INTERACTION_NONE
    open()
    check(UA.Utils.CountItemId(BAG_BACKPACK, id) == 12, "concurrent withdrawal survives next visit")
    close()

    reset()
    UA.settings.Banking.pauseDuringWrits = false
    UA.settings.Banking.items.rules[id] = { location = "bank", amount = 10 }
    T.Put(BAG_BANK, 0, { itemId = id, itemType = ITEMTYPE_ARMOR, uid = 555, maxStack = 1 })
    open()
    T_RequestMoveItem(BAG_BANK, 0, BAG_BACKPACK, 1, 1)
    close()
    T.Fire(EVENT_PLAYER_ACTIVATED)
    T.Put(BAG_BACKPACK, 2, { itemId = id, itemType = ITEMTYPE_ARMOR, uid = 556, maxStack = 1 })
    open()
    check(T.bags[BAG_BACKPACK][1] and T.bags[BAG_BACKPACK][1].uid == 555 and not T.bags[BAG_BACKPACK][2],
            "keep the exact piece withdrawn when another copy has the same item ID")
    close()
    T.quests = {}
    open()
    check(not T.bags[BAG_BACKPACK][1], "withdrawn gear can be deposited after writ")
    close()

    reset()
    T.quests = { [1] = 6000 }
    UA.settings.Banking.pauseDuringWrits = false
    local categories = UA.settings.Banking.categories
    categories.enabled, categories.moves.blacksmithing = true, "deposit"
    T.Put(BAG_SUBSCRIBER_BANK, 0, material(15))
    open()
    T_RequestMoveItem(BAG_SUBSCRIBER_BANK, 0, BAG_BACKPACK, 4, 15)
    close()
    open()
    check(UA.Utils.CountItemId(BAG_BACKPACK, id) == 15, "category respects subscriber withdrawal")
    close()
    T.quests, T.questTypes = {}, {}
    open()
    check(UA.Utils.CountItemId(BAG_BACKPACK, id) == 0, "category resumes after writ")
    close()
    categories.enabled = false
end

-- Personal bankers and assistants use the same bag. Delayed readiness, missed
-- events, duplicate notifications and old saved protection must all be safe.
do
    local function setup()
        reset()
        UA.settings.Banking.items.rules[7101] = { location = "bank", amount = 400, destroyExcess = true }
        T.Put(BAG_BANK, 0, { itemId = 7101, link = "Denata", stack = 107 })
        T.Put(BAG_BACKPACK, 1, { itemId = 7101, link = "Denata", stack = 1 })
        UA.characterData.banking.kept[7101] = 1
    end
    setup()
    T.openBank = BAG_BANK
    T.RunUpdates(10)
    T.Fire(EVENT_OPEN_BANK, BAG_BANK)
    T.RunUpdates(10)
    check(T.bags[BAG_BANK][0].stack == 108 and #T.CallsOf("RequestMoveItem") == 1, "missing open event, then duplicate notification")
    T.Fire(EVENT_CLOSE_BANK)

    setup()
    T.Fire(EVENT_OPEN_BANK, nil)
    T.RunUpdates(5)
    check(#T.CallsOf("RequestMoveItem") == 0, "no transfer before bank readiness")
    T.openBank = BAG_BANK
    T.RunUpdates(10)
    check(T.bags[BAG_BANK][0].stack == 108, "bank ready after opening notification")
    T.Fire(EVENT_CLOSE_BANK)

    setup()
    local move, attempts = UA.Utils.MoveItem, 0
    UA.Utils.MoveItem = function(...)
        attempts = attempts + 1
        if attempts > 1 then move(...) end
    end
    T.Fire(EVENT_OPEN_BANK, BAG_BANK)
    T.now = T.now + 3100
    T.RunUpdates(10)
    UA.Utils.MoveItem = move
    check(attempts == 2 and T.bags[BAG_BANK][0].stack == 108, "retry refused first move once")
    T.Fire(EVENT_CLOSE_BANK)

    setup()
    UA.settings.General.silentMode = true
    UA.characterData.banking.withdrawn[7101] = 1
    T.quests, T.questTypes = { [1] = 6000 }, { [1] = QUEST_TYPE_CRAFTING }
    T.Fire(EVENT_OPEN_BANK, BAG_BANK)
    T.RunUpdates(10)
    SLASH_COMMANDS["/ua"]("bankstatus")
    check(T.ChatContains("v" .. UA.version) and T.ChatContains("Personal bank open=true") and T.ChatContains("bank 107/400")
            and T.ChatContains("reserved withdrawals 1"), "bank status explains blocked item even in silent mode")
    check(#T.CallsOf("RequestMoveItem") == 0, "status does not move a protected withdrawal")
    T.quests, T.questTypes = {}, {}
    T.Fire(EVENT_CLOSE_BANK)
    UA.settings.General.silentMode = false

    setup()
    T.openBank = BAG_HOUSE_BANK_ONE
    T.RunUpdates(10)
    check(#T.CallsOf("RequestMoveItem") == 0, "watcher ignores house storage")
    T.Fire(EVENT_CLOSE_BANK)
end

-- Recheck changes between splitting a stack and destroying it.
do
    for _, mode in ipairs({ "removed", "disabled", "locked", "FCOIS", "combat", "dead", "mail", "craft", "full", "silent" }) do
        reset()
        local id = 3201
        UA.settings.Banking.items.rules[id] = { link = "ore", location = "bank", amount = 7, destroyExcess = true }
        T.Put(BAG_BACKPACK, 0, { itemId = id, link = "ore", stack = 10 })
        if mode == "full" then T.bagSizes = { [BAG_BACKPACK] = 1 } end
        if mode == "silent" then T.fireMoveEvents = false end
        UA.Banking.DestroyBackpackExcess(id)
        if mode == "removed" then UA.Banking.RemoveRule(id)
        elseif mode == "disabled" then UA.settings.Banking.destroyExcess.enabled = false
        elseif mode == "locked" then
            T.bags[BAG_BACKPACK][0].locked, T.bags[BAG_BACKPACK][1].locked = true, true
        elseif mode == "FCOIS" then FCOIS = { IsDestroyLocked = function() return true end }
        elseif mode == "combat" then T.inCombat = true
        elseif mode == "dead" then T.dead = true
        elseif mode == "mail" then T.mailOpen = true
        elseif mode == "craft" then T.interaction = INTERACTION_CRAFT end
        T.RunUpdates(10)
        local expected = mode == "silent" and 7 or 10
        check(UA.Utils.CountItemId(BAG_BACKPACK, id) == expected, "split interrupted: " .. mode)
        if mode ~= "removed" and mode ~= "silent" then
            T.inCombat, T.dead, T.mailOpen, T.interaction = false, false, false, INTERACTION_NONE
            FCOIS, T.bagSizes = nil, nil
            UA.settings.Banking.destroyExcess.enabled = true
            for _, item in pairs(T.bags[BAG_BACKPACK]) do item.locked = false end
            T.RunUpdates(10)
            check(UA.Utils.CountItemId(BAG_BACKPACK, id) == 7, "resume after: " .. mode)
        end
    end
end

-- Deterministic combinations of bank totals, limits, multiple stacks,
-- withdrawn quantities and player locks. Compare against independent arithmetic.
do
    reset()
    local seed = 123
    local function random(bound)
        seed = seed * 48271 % 2147483647
        return seed % bound
    end
    for case = 1, 500 do
        T.ResetBags()
        T.calls, T.chat = {}, {}
        local id, bank, limit = 3400, random(201), random(601)
        UA.settings.Banking.items.rules[id] = { link = "ore", location = "bank", amount = limit, destroyExcess = true }
        if bank > 0 then T.Put(BAG_BANK, 0, { itemId = id, link = "ore", stack = bank }) end
        local total, locked = 0, 0
        for slot = 1, 1 + random(5) do
            local size, protect = 1 + random(200), random(4) == 0
            T.Put(BAG_BACKPACK, slot, { itemId = id, link = "ore", stack = size, locked = protect })
            total = total + size
            if protect then locked = locked + size end
        end
        local kept = random(total + 1)
        UA.characterData.banking.kept[id] = kept
        local expected = math.min(total, math.max(locked, kept, limit - bank))
        UA.Banking.DestroyBackpackExcess(id)
        T.RunUpdates(5)
        check(UA.Utils.CountItemId(BAG_BACKPACK, id) == expected and UA.Utils.CountItemId(BAG_BANK, id) == bank,
                "multi-stack case " .. case .. " expected " .. expected)
    end
end

-- Bank visit with more configured rules than items in the backpack.
do
    reset()
    local rules = UA.settings.Banking.items.rules
    ZO_ClearTable(rules)
    for i = 1, 250 do
        local id = 5000 + i
        rules[id] = { link = "material" .. i, location = "bank", amount = 400, destroyExcess = false }
        if i <= 100 then
            T.Put(BAG_BANK, i, { itemId = id, stack = 107 })
            T.Put(BAG_BACKPACK, i, { itemId = id, stack = 1 })
        end
    end
    local read, register = GetItemId, EVENT_MANAGER.RegisterForUpdate
    local reads, elapsed = 0, 0
    GetItemId = function(...) reads = reads + 1 return read(...) end
    function EVENT_MANAGER:RegisterForUpdate(name, delay, callback)
        if name:find("BankingMoveCheck") then elapsed = elapsed + delay end
        register(self, name, delay, callback)
    end
    T.Fire(EVENT_OPEN_BANK, BAG_BANK)
    T.RunUpdates(120)
    T.Fire(EVENT_CLOSE_BANK)
    GetItemId, EVENT_MANAGER.RegisterForUpdate = read, register
    print("Bank benchmark: " .. reads .. " item ID reads, " .. elapsed .. " ms first-check intervals")
    check(reads < 150000 and elapsed <= 2500, "bounded bank scans and first-check intervals")
    check(#T.CallsOf("RequestMoveItem") == 100, "100 bank merges exactly once each")
    for i = 1, 100 do
        check(T.bags[BAG_BANK][i].stack == 108 and not T.bags[BAG_BACKPACK][i], "bank merge " .. i)
    end
end

do
    reset()
    T.bagSizes = { [BAG_BANK] = 1, [BAG_SUBSCRIBER_BANK] = 0 }
    T.Put(BAG_BANK, 0, { itemId = 5502, stack = 107 })
    for i = 1, 2 do
        UA.settings.Banking.items.rules[5500 + i] = { location = "bank", amount = 400 }
        T.Put(BAG_BACKPACK, i, { itemId = 5500 + i, stack = 1 })
    end
    T.Fire(EVENT_OPEN_BANK, BAG_BANK)
    T.RunUpdates()
    T.Fire(EVENT_CLOSE_BANK)
    check(T.bags[BAG_BACKPACK][1] and T.bags[BAG_BANK][0].stack == 108, "full bank still accepts stack merges")
end

-- Bulk deconstruction with a simulated clock. Unlike RunUpdates, respect timer
-- deadlines and let the server acknowledge inventory operations asynchronously.
do
    reset()
    local register, unregister = EVENT_MANAGER.RegisterForUpdate, EVENT_MANAGER.UnregisterForUpdate
    local destroy, move = DestroyItem, UA.Utils.MoveItem
    local timers = {}
    function EVENT_MANAGER:RegisterForUpdate(name, delay, callback)
        timers[name] = { due = T.now + delay, delay = delay, callback = callback }
    end
    function EVENT_MANAGER:UnregisterForUpdate(name) timers[name] = nil end
    local function advance(ms)
        local finish = T.now + ms
        while true do
            local first
            for _, timer in pairs(timers) do
                if timer.due <= finish and (not first or timer.due < first.due) then first = timer end
            end
            if not first then break end
            T.now = first.due
            first.due = T.now + first.delay
            first.callback()
        end
        T.now = finish
    end
    -- Old saves marked these runes kept even though no withdrawal was recorded.
    -- The bank already covers the Jayde rule, but not the Denata rule.
    local data = UA.characterData.banking
    data.materialProtectionReviewed = nil
    local function rune(id, name, amount, slot)
        local item = { itemId = id, link = name, stack = 1, itemType = ITEMTYPE_ENCHANTING_RUNE_POTENCY }
        T.Put(BAG_BACKPACK, slot, item)
        UA.settings.Banking.items.rules[id] = { location = "bank", amount = amount, link = name, destroyExcess = true }
        data.kept[id] = 1
    end
    rune(45821, "Jayde", 200, 1)
    rune(45852, "Denata", 400, 2)
    rune(7301, "withdrawn", 1, 3)
    data.withdrawn[7301] = 1
    T.Put(BAG_BANK, 0, { itemId = 45821, stack = 200 })
    T.Put(BAG_BANK, 1, { itemId = 45821, stack = 197 })
    T.Put(BAG_BANK, 2, { itemId = 45852, stack = 107 })
    T.Put(BAG_BANK, 3, { itemId = 7301, stack = 1 })
    UA.Banking.UpdateEventRegistrations()
    T.Fire(EVENT_PLAYER_ACTIVATED)
    T.Fire(EVENT_OPEN_BANK, BAG_BANK)
    advance(2000)
    check(UA.Utils.CountItemId(BAG_BACKPACK, 45821) == 1 and T.bags[BAG_BANK][2].stack == 108,
            "bank open: deposit Denata, defer destruction")
    T.Fire(EVENT_CLOSE_BANK)
    advance(150)
    check(UA.Utils.CountItemId(BAG_BACKPACK, 45821) == 0 and UA.Utils.CountItemId(BAG_BANK, 45821) == 397,
            "397/200: remove only the extra backpack rune within 150 ms of closing")
    advance(1000)
    check(UA.Utils.CountItemId(BAG_BACKPACK, 7301) == 0, "expired withdrawal no longer blocks excess rule")
    T.interaction = INTERACTION_VENDOR
    newItem(1, { itemId = 45821, link = "Jayde", stack = 1, itemType = ITEMTYPE_ENCHANTING_RUNE_POTENCY })
    T.interaction = INTERACTION_NONE
    T.Fire(EVENT_PLAYER_ACTIVATED)
    advance(1000)
    check(UA.Utils.CountItemId(BAG_BACKPACK, 45821) == 1, "do not repeat migration on newly bought materials")
    T.interaction = INTERACTION_CRAFT
    T.bags[BAG_BACKPACK][1].stack = 4 -- silent deconstruction
    T.interaction = INTERACTION_NONE
    T.Fire(EVENT_END_CRAFTING_STATION_INTERACT)
    advance(750)
    check(UA.Utils.CountItemId(BAG_BACKPACK, 45821) == 1, "silent deconstruction processed on exit before periodic scan")
    advance(1000)
    T.ResetBags()
    ZO_ClearTable(data.kept)
    ZO_ClearTable(data.withdrawn)
    ZO_ClearTable(UA.settings.Banking.items.rules)
    -- Several sources can send a single refresh or only a closing event.
    UA.Banking.UpdateEventRegistrations()
    local sourceRule = { location = "bank", amount = 200, destroyExcess = true }
    UA.settings.Banking.items.rules[7401] = sourceRule
    T.Put(BAG_BANK, 0, { itemId = 7401, stack = 200 })
    for _, event in ipairs({ EVENT_LOOT_CLOSED, EVENT_INVENTORY_FULL_UPDATE, EVENT_PLAYER_COMBAT_STATE,
                              EVENT_PLAYER_ALIVE, EVENT_MAIL_CLOSE_MAILBOX, EVENT_CLOSE_STORE }) do
        T.Put(BAG_BACKPACK, 5, { itemId = 7401, stack = 3, itemType = ITEMTYPE_ARMOR_TRAIT })
        T.Fire(event, false)
        advance(150)
        check(UA.Utils.CountItemId(BAG_BACKPACK, 7401) == 0, "immediate excess check on event " .. event)
        advance(500)
    end
    for _, source in ipairs({ "mail", "vendor", "trading", "bank" }) do
        T.mailOpen = source == "mail"
        T.interaction = ({ vendor = INTERACTION_VENDOR, trading = INTERACTION_TRADINGHOUSE, bank = INTERACTION_BANK })[source] or INTERACTION_NONE
        newItem(5, { itemId = 7401, stack = 3, itemType = ITEMTYPE_ARMOR_TRAIT })
        T.interaction, T.mailOpen = INTERACTION_NONE, false
        T.Fire(EVENT_INVENTORY_FULL_UPDATE)
        advance(700)
        check(UA.Utils.CountItemId(BAG_BACKPACK, 7401) == (source == "bank" and 0 or 3), "source protection without a writ: " .. source)
        T.bags[BAG_BACKPACK][5] = nil
        T.Fire(EVENT_INVENTORY_SINGLE_SLOT_UPDATE, BAG_BACKPACK, 5, false, 0, INVENTORY_UPDATE_REASON_DEFAULT, -3)
    end
    newItem(5, { itemId = 7401, stack = 1, itemType = ITEMTYPE_ARMOR_TRAIT })
    advance(150)
    check(UA.Utils.CountItemId(BAG_BACKPACK, 7401) == 0, "ordinary loot without any closing event")
    advance(600)
    T.ResetBags()
    UA.settings.Banking.items.rules[7401] = nil
    -- Delayed confirmations spanning multiple polls: no concurrent deposits.
    local inFlight, requests = false, 0
    UA.Utils.MoveItem = function(src, slot, dst, target, quantity)
        assert(not inFlight, "overlapping deposits")
        inFlight, requests = true, requests + 1
        UA.Events.CallLater("DelayedDeposit", 35 + requests % 5 * 30, function()
            move(src, slot, dst, target, quantity)
            inFlight = false
        end)
    end
    for i = 1, 40 do
        UA.settings.Banking.items.rules[6000 + i] = { location = "bank", amount = 400 }
        T.Put(BAG_BACKPACK, i, { itemId = 6000 + i, stack = 1 })
    end
    T.Fire(EVENT_OPEN_BANK, BAG_BANK)
    advance(8000)
    T.Fire(EVENT_CLOSE_BANK)
    check(requests == 40 and not inFlight, "40 deposits with variable confirmation delays")
    for i = 1, 40 do
        check(UA.Utils.CountItemId(BAG_BANK, 6000 + i) == 1, "delayed deposit " .. i)
    end
    T.ResetBags()
    local pending, duplicates, destroyed, splits = {}, 0, 0, 0
    function DestroyItem(bag, slot)
        if pending[slot] then duplicates = duplicates + 1 return end
        local item = T.bags[bag][slot]
        pending[slot] = true
        UA.Events.CallLater("TestDestroy" .. slot, 1400, function()
            assert(T.bags[bag][slot] == item, "slot reused before destruction completed")
            pending[slot] = nil
            destroyed = destroyed + item.stack
            destroy(bag, slot)
            T.Fire(EVENT_INVENTORY_SINGLE_SLOT_UPDATE, bag, slot, false, 0, INVENTORY_UPDATE_REASON_DEFAULT, -item.stack)
        end)
    end
    UA.Utils.MoveItem = function(src, slot, dst, target, quantity)
        splits = splits + 1
        UA.Events.CallLater("TestSplit" .. splits, 550, function()
            assert(not T.bags[dst][target], "two splits sharing a destination")
            move(src, slot, dst, target, quantity)
        end)
    end
    UA.Banking.UpdateEventRegistrations()
    T.bagSizes = { [BAG_BACKPACK] = 61 }
    local kinds = { ITEMTYPE_ARMOR_TRAIT, ITEMTYPE_STYLE_MATERIAL, ITEMTYPE_ENCHANTING_RUNE_ASPECT,
                    ITEMTYPE_BLACKSMITHING_MATERIAL, ITEMTYPE_JEWELRY_RAW_TRAIT }
    local keep = { 0, 2, 7, 10, 10 }
    T.interaction = INTERACTION_CRAFT
    T.Fire(EVENT_CRAFTING_STATION_INTERACT, CRAFTING_TYPE_BLACKSMITHING)
    for wave = 1, 5 do
        for i = 1, 60 do
            local id, group = 3000 + i, (i - 1) % 5 + 1
            if wave == 1 then
                local link = "material" .. i
                UA.settings.Banking.items.rules[id] = { link = link, location = "bank",
                    amount = 100 + (group == 5 and 0 or keep[group]), destroyExcess = true }
                T.Put(BAG_BANK, i, { itemId = id, link = link, stack = 100, itemType = kinds[group] })
                newItem(i, { itemId = id, link = link, stack = 2, itemType = kinds[group], locked = group == 5 })
            else
                T.bags[BAG_BACKPACK][i].stack = wave * 2
                if wave ~= 3 then
                    T.Fire(EVENT_INVENTORY_SINGLE_SLOT_UPDATE, BAG_BACKPACK, i, false, 0, INVENTORY_UPDATE_REASON_DEFAULT, 2)
                end
            end
        end
        advance(300)
    end
    advance(2000)
    check(not next(pending) and destroyed == 0 and splits == 0, "bulk: no operations during crafting")
    T.interaction = INTERACTION_NONE
    T.Fire(EVENT_END_CRAFTING_STATION_INTERACT)
    advance(3000)
    UA.Banking.CheckAllExcess() -- overlapping scan while the server is still responding
    T.interaction = INTERACTION_CRAFT
    advance(3000) -- allow operations already requested to finish
    local before = destroyed
    advance(3000)
    check(destroyed == before, "bulk: queue pauses on returning to a station")
    T.interaction = INTERACTION_NONE
    advance(171000)
    check(duplicates == 0, "bulk: duplicate destruction requests: " .. duplicates)
    check(destroyed == 252 and not next(pending), "bulk: 252 of 600 destroyed, got " .. destroyed)
    check(splits == 24, "bulk: exactly 24 partial splits, got " .. splits)
    for i = 1, 60 do
        check(UA.Utils.CountItemId(BAG_BACKPACK, 3000 + i) == keep[(i - 1) % 5 + 1]
                and UA.Utils.CountItemId(BAG_BANK, 3000 + i) == 100, "bulk: exact remainder and untouched bank for " .. i)
    end
    -- Simulate a refused destruction. Do not flood the server, but do recover.
    local attempts = 0
    local delayedDestroy = DestroyItem
    DestroyItem = function(bag, slot)
        attempts = attempts + 1
        if attempts > 1 then delayedDestroy(bag, slot) end
    end
    newItem(1, { itemId = 3001, link = "material1", stack = 4, itemType = kinds[1] })
    UA.Banking.CheckAllExcess()
    advance(5000)
    UA.Banking.CheckAllExcess()
    check(attempts == 1, "refused request is not repeated on each inventory scan")
    advance(35000)
    check(attempts == 2 and destroyed == 256 and duplicates == 0, "refused request retried after cooldown")
    -- Invalid imported thresholds must never authorize destruction.
    UA.settings.Banking.items.rules[3001].amount = -1
    newItem(1, { itemId = 3001, link = "material1", stack = 2, itemType = kinds[1] })
    advance(20000)
    check(attempts == 2, "invalid destruction threshold ignored")
    EVENT_MANAGER.RegisterForUpdate, EVENT_MANAGER.UnregisterForUpdate = register, unregister
    DestroyItem, UA.Utils.MoveItem = destroy, move
end

-- Upgrade from a 2.8.1 character save with no separate withdrawal counters.
do
    reset()
    UA.characterData.banking.withdrawn = nil
    UA.characterData.banking.kept[7201] = 1
    UA.settings.Banking.items.rules[7201] = { location = "bank", amount = 400, destroyExcess = true }
    UA.Settings.Load()
    check(UA.characterData.banking.kept[7201] == 1 and UA.characterData.banking.withdrawn[7201] == nil,
            "upgrade preserves protection without inventing a withdrawal")
    T.Put(BAG_BANK, 0, { itemId = 7201, link = "Denata", stack = 107 })
    T.Put(BAG_BACKPACK, 1, { itemId = 7201, link = "Denata", stack = 1 })
    T.Fire(EVENT_OPEN_BANK, BAG_BANK)
    T.RunUpdates(10)
    check(T.bags[BAG_BANK][0].stack == 108, "upgraded bank rule still deposits the rune")
    T.Fire(EVENT_CLOSE_BANK)
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Right-click: the buff entry comes first; Crown Store items are never marked as junk or destroyed

do
    reset()
    T.Put(BAG_BACKPACK, 1, { itemId = 2201, link = "brew", itemType = ITEMTYPE_DRINK, stack = 87 })
    local entries = UA.ContextMenu.GetEntries(BAG_BACKPACK, 1)
    check(entries[1].label == "Keep this food's buff up", "buff entry first: " .. entries[1].label)
    T.Put(BAG_BACKPACK, 2, { itemId = 2202, link = "crownDrink", itemType = ITEMTYPE_DRINK, stack = 1, sellValue = 0, junk = true, crownStore = true })
    UA.settings.Junk.destroy.enabled, UA.settings.Junk.destroy.maxValue = true, 39
    UA.Junk.DestroyCheapJunk()
    T.RunUpdates()
    check(T.bags[BAG_BACKPACK][2] ~= nil, "Crown Store item never destroyed, even when marked as junk")
    check(UA.Junk.DestroySlot(BAG_BACKPACK, 2) == false, "DestroySlot refuses Crown Store items")
    UA.settings.Junk.permanent.items[2203] = "crownScroll"
    newItem(3, { itemId = 2203, link = "crownScroll", itemType = ITEMTYPE_CROWN_ITEM, stack = 1, crownStore = true })
    check(T.bags[BAG_BACKPACK][3] and not T.bags[BAG_BACKPACK][3].junk, "Crown Store item not marked as junk, even on the permanent list")
    UA.settings.Junk.destroy.enabled = false
end

print(string.format("RESULT %d pass, %d fail", results.pass, results.fail))
