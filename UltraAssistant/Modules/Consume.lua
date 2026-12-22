local UA = UltraAssistant
local Utils, Events = UA.Utils, UA.Events

-- Consume
--   buffs: keeps a food/drink buff and one other long buff (e.g. an experience scroll) up, using the item you chose
--          with a right-click (each character has its own choice)
--   potions: after combat, puts a potion back into a quickslot whose potions ran out
--   poisons: after combat, puts a poison back onto a weapon whose poison ran out
-- Note: the game does not allow add-ons to use items, slot potions or equip poisons during combat.
local Consume = UA:RegisterModule({
    name = "Consume",
    defaults = {
        food = { enabled = true, secondsBefore = 60 },
        effect = { enabled = true, secondsBefore = 0 },
        potions = { enabled = false, sameItemOnly = false, smallStacksFirst = true },
        poisons = { enabled = false, sameItemOnly = false, smallStacksFirst = true },
        chat = { show = true },
    },
})

Consume.BUFF_FOOD = "food"
Consume.BUFF_EFFECT = "effect" -- e.g. experience scrolls

local CHECK_INTERVAL_MS = 5000
local USE_COOLDOWN_SECONDS = 10
local MISSING_WARNING_SECONDS = 600
local LONG_BUFF_SECONDS = 600 -- food, drinks and scrolls last much longer than this; combat buffs much shorter
local POISON_SLOTS = { EQUIP_SLOT_POISON, EQUIP_SLOT_BACKUP_POISON }

local function GetSettings()
    return UA.settings.Consume
end

local function GetChosenBuffs()
    return UA.characterData.consume.buffs -- [buffKey] = { itemId, link, abilityId }
end

local function CanActNow()
    return not IsUnitInCombat("player") and not IsUnitDead("player") and not IsUnitReincarnating("player")
end

-- Stack of the item in the backpack: the smallest or the biggest one
local function FindStack(matches, smallFirst)
    local bestSlot, bestStack
    Utils.ForEachSlot(BAG_BACKPACK, function(slotIndex)
        if matches(slotIndex) then
            local stack = GetSlotStackSize(BAG_BACKPACK, slotIndex)
            if bestSlot == nil or (smallFirst and stack < bestStack) or (not smallFirst and stack > bestStack) then
                bestSlot, bestStack = slotIndex, stack
            end
        end
    end)
    return bestSlot
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Buffs (food / drink and one other long buff)

local lastUse, lastMissingWarning = {}, {}

-- Seconds left of the buff with this ability id (nil = not active)
local function GetBuffSecondsLeft(abilityId)
    local now = GetFrameTimeSeconds()
    for buffIndex = 1, GetNumBuffs("player") do
        local _, _, timeEnding, _, _, _, _, _, _, _, buffAbilityId = GetUnitBuffInfo("player", buffIndex)
        if buffAbilityId == abilityId then return timeEnding - now end
    end
end

-- After using the item: the long buff that just started is the one this item gives
local function LearnBuff(buffKey, usedAt)
    local chosen = GetChosenBuffs()[buffKey]
    if not chosen then return end
    if chosen.abilityId and GetBuffSecondsLeft(chosen.abilityId) then return end -- known already and active
    local other = GetChosenBuffs()[buffKey == Consume.BUFF_FOOD and Consume.BUFF_EFFECT or Consume.BUFF_FOOD]
    for buffIndex = 1, GetNumBuffs("player") do
        local _, timeStarted, timeEnding, _, _, _, _, _, _, _, abilityId = GetUnitBuffInfo("player", buffIndex)
        if timeStarted >= usedAt - 1 and timeEnding - timeStarted >= LONG_BUFF_SECONDS
                and not (other and other.abilityId == abilityId) then
            chosen.abilityId = abilityId
            chosen.isLearning = nil
            return
        end
    end
    if chosen.abilityId == nil then
        Utils.PrintAlways(SI_ULTRAASSISTANT_CONSUME_CHAT_NOT_LEARNED, chosen.link)
    end
end

local function UseChosenItem(buffKey)
    local chosen = GetChosenBuffs()[buffKey]
    local now = GetFrameTimeSeconds()
    if lastUse[buffKey] and now - lastUse[buffKey] < USE_COOLDOWN_SECONDS then return false end
    local slotIndex = FindStack(function(slot) return GetItemId(BAG_BACKPACK, slot) == chosen.itemId end, true)
    if not slotIndex then
        if not lastMissingWarning[buffKey] or now - lastMissingWarning[buffKey] > MISSING_WARNING_SECONDS then
            lastMissingWarning[buffKey] = now
            Utils.Print(SI_ULTRAASSISTANT_CONSUME_CHAT_MISSING, chosen.link)
        end
        return false
    end
    lastUse[buffKey] = now
    if not Utils.UseItem(BAG_BACKPACK, slotIndex) then return false end
    if GetSettings().chat.show then Utils.Print(SI_ULTRAASSISTANT_CONSUME_CHAT_USED, chosen.link) end
    Events.CallLater("ConsumeLearn_" .. buffKey, 2000, function() LearnBuff(buffKey, now) end)
    return true
end

-- Returns true when an item was used
local function CheckBuff(buffKey)
    local settings = GetSettings()[buffKey]
    local chosen = GetChosenBuffs()[buffKey]
    if not settings.enabled or not chosen then return end
    if chosen.abilityId == nil then
        -- not learned yet: use the item once to see which buff it gives; never again until that worked
        if not chosen.isLearning and UseChosenItem(buffKey) then
            chosen.isLearning = true
            return true
        end
        return
    end
    local secondsLeft = GetBuffSecondsLeft(chosen.abilityId)
    if secondsLeft == nil or secondsLeft <= settings.secondsBefore then
        return UseChosenItem(buffKey)
    end
end

-- Right-click choice ("keep this buff up"); uses one item now when the buff is not active, to learn its buff
function Consume.ChooseBuffItem(buffKey, bagId, slotIndex)
    local link = GetItemLink(bagId, slotIndex, LINK_STYLE_BRACKETS)
    GetChosenBuffs()[buffKey] = { itemId = GetItemId(bagId, slotIndex), link = link }
    Utils.PrintAlways(buffKey == Consume.BUFF_FOOD and SI_ULTRAASSISTANT_CONSUME_CHAT_FOOD_CHOSEN or SI_ULTRAASSISTANT_CONSUME_CHAT_EFFECT_CHOSEN, link)
    if CanActNow() then CheckBuff(buffKey) end
end

function Consume.StopBuff(buffKey)
    local chosen = GetChosenBuffs()[buffKey]
    if not chosen then return end
    GetChosenBuffs()[buffKey] = nil
    Utils.PrintAlways(SI_ULTRAASSISTANT_CONSUME_CHAT_STOPPED, chosen.link)
end

function Consume.GetChosenItemId(buffKey)
    local chosen = GetChosenBuffs()[buffKey]
    return chosen and chosen.itemId
end

function Consume.IsFood(bagId, slotIndex)
    local itemType = GetItemType(bagId, slotIndex)
    return itemType == ITEMTYPE_FOOD or itemType == ITEMTYPE_DRINK
end

-- Other items with a long buff: experience scrolls and similar (crown items / consumable abilities that can be used)
function Consume.IsEffectItem(bagId, slotIndex)
    local itemType = GetItemType(bagId, slotIndex)
    return (itemType == ITEMTYPE_CROWN_ITEM or itemType == ITEMTYPE_CONSUMABLE_ABILITY) and IsItemUsable(bagId, slotIndex)
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Potions and poisons, refilled after combat


local quickslotsAtCombatStart, poisonsAtCombatStart = {}, {}

local function IsPotionSlot(slotIndex)
    return GetItemType(BAG_BACKPACK, slotIndex) == ITEMTYPE_POTION
end

local function IsPoisonSlot(slotIndex)
    return GetItemType(BAG_BACKPACK, slotIndex) == ITEMTYPE_POISON
end

local function RememberSlots()
    ZO_ClearTable(quickslotsAtCombatStart)
    -- the quickslot wheel has its own hotbar: slots 1 to ACTION_BAR_UTILITY_BAR_SIZE
    for actionSlot = 1, ACTION_BAR_UTILITY_BAR_SIZE do
        if GetSlotType(actionSlot, HOTBAR_CATEGORY_QUICKSLOT_WHEEL) == ACTION_TYPE_ITEM then
            local itemLink = GetSlotItemLink(actionSlot, HOTBAR_CATEGORY_QUICKSLOT_WHEEL)
            if GetItemLinkItemType(itemLink) == ITEMTYPE_POTION then
                quickslotsAtCombatStart[actionSlot] = GetItemLinkItemId(itemLink)
            end
        end
    end
    ZO_ClearTable(poisonsAtCombatStart)
    for _, equipSlot in ipairs(POISON_SLOTS) do
        local itemId = GetItemId(BAG_WORN, equipSlot)
        if itemId ~= 0 then poisonsAtCombatStart[equipSlot] = itemId end
    end
end

local function RefillQuickslots()
    local settings = GetSettings().potions
    for actionSlot, itemId in pairs(quickslotsAtCombatStart) do
        if GetSlotItemCount(actionSlot, HOTBAR_CATEGORY_QUICKSLOT_WHEEL) == 0 then
            local slotIndex = FindStack(function(slot) return GetItemId(BAG_BACKPACK, slot) == itemId end, settings.smallStacksFirst)
            if not slotIndex and not settings.sameItemOnly then
                slotIndex = FindStack(IsPotionSlot, settings.smallStacksFirst)
            end
            if slotIndex then
                Utils.SelectSlotItem(BAG_BACKPACK, slotIndex, actionSlot, HOTBAR_CATEGORY_QUICKSLOT_WHEEL)
                if GetSettings().chat.show then
                    Utils.Print(SI_ULTRAASSISTANT_CONSUME_CHAT_POTION_SLOTTED, Utils.GetItemLink(BAG_BACKPACK, slotIndex))
                end
            end
        end
    end
    ZO_ClearTable(quickslotsAtCombatStart)
end

local function RefillPoisons()
    local settings = GetSettings().poisons
    for equipSlot, itemId in pairs(poisonsAtCombatStart) do
        if GetItemId(BAG_WORN, equipSlot) == 0 then
            local slotIndex = FindStack(function(slot) return GetItemId(BAG_BACKPACK, slot) == itemId end, settings.smallStacksFirst)
            if not slotIndex and not settings.sameItemOnly then
                slotIndex = FindStack(IsPoisonSlot, settings.smallStacksFirst)
            end
            if slotIndex then
                local itemLink = Utils.GetItemLink(BAG_BACKPACK, slotIndex)
                Utils.EquipItem(BAG_BACKPACK, slotIndex, equipSlot)
                if GetSettings().chat.show then Utils.Print(SI_ULTRAASSISTANT_CONSUME_CHAT_POISON_APPLIED, itemLink) end
            end
        end
    end
    ZO_ClearTable(poisonsAtCombatStart)
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Timing

local function Check()
    if not CanActNow() then return end
    -- one item per check: with two new buffs at once it would not be clear which item gives which
    if not CheckBuff(Consume.BUFF_FOOD) then CheckBuff(Consume.BUFF_EFFECT) end
end

local function OnCombatState(_, inCombat)
    if inCombat then
        RememberSlots()
        return
    end
    -- right after combat the game may still refuse protected calls for a moment
    Events.CallLater("ConsumeAfterCombat", 1000, function()
        if not CanActNow() then return end
        if GetSettings().potions.enabled then RefillQuickslots() end
        if GetSettings().poisons.enabled then RefillPoisons() end
        Check()
    end)
end

function Consume.UpdateEventRegistrations()
    local settings = GetSettings()
    EVENT_MANAGER:UnregisterForUpdate(UA.name .. "_ConsumeCheck")
    if settings.food.enabled or settings.effect.enabled then
        EVENT_MANAGER:RegisterForUpdate(UA.name .. "_ConsumeCheck", CHECK_INTERVAL_MS, Check)
    end
    Events.SetRegistered(settings.potions.enabled or settings.poisons.enabled or settings.food.enabled or settings.effect.enabled,
            "ConsumeCombat", EVENT_PLAYER_COMBAT_STATE, OnCombatState)
end

function Consume:Initialize()
    Consume.UpdateEventRegistrations()
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Settings menu

local function GetChosenText(buffKey)
    local chosen = GetChosenBuffs()[buffKey]
    return chosen and zo_strformat(GetString(SI_ULTRAASSISTANT_CONSUME_CURRENT), chosen.link)
            or GetString(SI_ULTRAASSISTANT_CONSUME_NONE_CHOSEN)
end

function Consume:BuildMenu(controls)
    local Menu = UA.Menu
    local bind = Menu.Binder("Consume")
    local updateEvents = { onChange = Consume.UpdateEventRegistrations }
    local function Section(buffKey, headerId, enabledId, descriptionId)
        return {
            Menu.Header(headerId),
            Menu.Description(descriptionId),
            { type = "description", text = function() return GetChosenText(buffKey) end, width = "full" },
            bind.Checkbox(buffKey, "enabled", enabledId, nil, updateEvents),
            bind.Slider(buffKey, "secondsBefore", SI_ULTRAASSISTANT_CONSUME_SECONDS_BEFORE, SI_ULTRAASSISTANT_CONSUME_SECONDS_BEFORE_TOOLTIP,
                    0, 600, 10, { disabledBy = buffKey }),
            { type = "button", name = GetString(SI_ULTRAASSISTANT_CONSUME_STOP), func = function() Consume.StopBuff(buffKey) end,
              disabled = function() return GetChosenBuffs()[buffKey] == nil end, width = "half" },
        }
    end
    local list = {}
    local function AddAll(items) for _, item in ipairs(items) do list[#list + 1] = item end end
    AddAll(Section(Consume.BUFF_FOOD, SI_ULTRAASSISTANT_CONSUME_HEADER_FOOD, SI_ULTRAASSISTANT_CONSUME_FOOD_ENABLED, SI_ULTRAASSISTANT_CONSUME_FOOD_DESCRIPTION))
    AddAll(Section(Consume.BUFF_EFFECT, SI_ULTRAASSISTANT_CONSUME_HEADER_EFFECT, SI_ULTRAASSISTANT_CONSUME_EFFECT_ENABLED, SI_ULTRAASSISTANT_CONSUME_EFFECT_DESCRIPTION))
    AddAll({
        Menu.Header(SI_ULTRAASSISTANT_CONSUME_HEADER_POTIONS),
        Menu.Description(SI_ULTRAASSISTANT_CONSUME_POTIONS_DESCRIPTION),
        bind.Checkbox("potions", "enabled", SI_ULTRAASSISTANT_CONSUME_POTIONS_ENABLED, nil, updateEvents),
        bind.Checkbox("potions", "sameItemOnly", SI_ULTRAASSISTANT_CONSUME_SAME_ONLY, SI_ULTRAASSISTANT_CONSUME_SAME_ONLY_TOOLTIP, { disabledBy = "potions" }),
        bind.Checkbox("potions", "smallStacksFirst", SI_ULTRAASSISTANT_CONSUME_SMALL_FIRST, SI_ULTRAASSISTANT_CONSUME_SMALL_FIRST_TOOLTIP, { disabledBy = "potions" }),
        Menu.Header(SI_ULTRAASSISTANT_CONSUME_HEADER_POISONS),
        Menu.Description(SI_ULTRAASSISTANT_CONSUME_POISONS_DESCRIPTION),
        bind.Checkbox("poisons", "enabled", SI_ULTRAASSISTANT_CONSUME_POISONS_ENABLED, nil, updateEvents),
        bind.Checkbox("poisons", "sameItemOnly", SI_ULTRAASSISTANT_CONSUME_SAME_ONLY, SI_ULTRAASSISTANT_CONSUME_SAME_ONLY_TOOLTIP, { disabledBy = "poisons" }),
        bind.Checkbox("poisons", "smallStacksFirst", SI_ULTRAASSISTANT_CONSUME_SMALL_FIRST, SI_ULTRAASSISTANT_CONSUME_SMALL_FIRST_TOOLTIP, { disabledBy = "poisons" }),
        Menu.Header(SI_ULTRAASSISTANT_CONSUME_HEADER_CHAT),
        bind.Checkbox("chat", "show", SI_ULTRAASSISTANT_CONSUME_CHAT_SHOW),
    })
    Menu.AddSubmenu(controls, SI_ULTRAASSISTANT_CONSUME_MENU, list)
end
