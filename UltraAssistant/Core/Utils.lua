local UA = UltraAssistant

local Utils = {}
UA.Utils = Utils

local CHAT_PREFIX = "|c4FC3F7Ultra Assistant|r: "
local IS_KEYBOARD = false

-- ---------------------------------------------------------------------------------------------------------------------
-- Chat output

-- Prints a message to the chat, unless the "silent mode" setting is on.
-- Texts use the game's own placeholders (<<1>>, <<2>>, ...), see zo_strformat.
function Utils.Print(stringId, ...)
    if UA.settings and UA.settings.General.silentMode then return end
    CHAT_ROUTER:AddSystemMessage(CHAT_PREFIX .. zo_strformat(GetString(stringId), ...))
end

-- Prints even in silent mode; for answers to slash commands and other things the player asked for.
function Utils.PrintAlways(stringId, ...)
    CHAT_ROUTER:AddSystemMessage(CHAT_PREFIX .. zo_strformat(GetString(stringId), ...))
end

function Utils.Debug(text, ...)
    if not UA.isDebugEnabled then return end
    CHAT_ROUTER:AddSystemMessage(CHAT_PREFIX .. "|c888888" .. string.format(text, ...) .. "|r")
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Formatting

function Utils.FormatGold(amount)
    return ZO_Currency_Format(amount, CURT_MONEY, ZO_CURRENCY_FORMAT_AMOUNT_ICON, IS_KEYBOARD)
end

function Utils.GetGold()
    return GetCurrencyAmount(CURT_MONEY, CURRENCY_LOCATION_CHARACTER)
end

function Utils.GetItemLink(bagId, slotIndex)
    return GetItemLink(bagId, slotIndex, LINK_STYLE_BRACKETS)
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Bags

-- Calls callback(slotIndex) for every slot of the bag; stops early when the callback returns true.
-- Calls callback(slotIndex) for every slot of the bag, until it returns true. The game's iterator also knows the
-- bags whose slot numbers have gaps (guild bank, craft bag, furnishing vault).
function Utils.ForEachSlot(bagId, callback)
    for slotIndex in ZO_IterateBagSlots(bagId) do
        if callback(slotIndex) then return end
    end
end

-- Text key of this very copy of an item (stays the same between sessions), or nil
function Utils.GetUniqueKey(bagId, slotIndex)
    local uniqueId = GetItemUniqueId(bagId, slotIndex)
    local key = uniqueId and Id64ToString(uniqueId)
    if key and key ~= "0" then return key end
end

-- Total amount of an item (by item id) in a bag.
function Utils.CountItemId(bagId, itemId)
    local count = 0
    Utils.ForEachSlot(bagId, function(slotIndex)
        if GetItemId(bagId, slotIndex) == itemId then
            count = count + GetSlotStackSize(bagId, slotIndex)
        end
    end)
    return count
end

-- Moves (part of) a stack. RequestMoveItem is a protected function: it is called through CallSecureProtected,
-- which only works out of combat.
function Utils.MoveItem(sourceBag, sourceSlot, targetBag, targetSlot, quantity)
    if IsProtectedFunction("RequestMoveItem") then
        CallSecureProtected("RequestMoveItem", sourceBag, sourceSlot, targetBag, targetSlot, quantity)
    else
        RequestMoveItem(sourceBag, sourceSlot, targetBag, targetSlot, quantity)
    end
end

function Utils.TransferToGuildBank(sourceBag, sourceSlot)
    if IsProtectedFunction("TransferToGuildBank") then
        CallSecureProtected("TransferToGuildBank", sourceBag, sourceSlot)
    else
        TransferToGuildBank(sourceBag, sourceSlot)
    end
end

-- Bag and slot of the inventory row under the mouse cursor, or nil.
function Utils.GetBagAndSlotUnderMouse()
    local control = moc()
    for _ = 1, 3 do
        if not control then return end
        local data = control.dataEntry and control.dataEntry.data
        if data and data.bagId and data.slotIndex then
            return data.bagId, data.slotIndex
        end
        if control.bagId and control.slotIndex then
            return ZO_Inventory_GetBagAndIndex(control)
        end
        control = control:GetParent()
    end
end

-- Uses an item (UseItem is a protected function: only out of combat). Returns true when the game accepted the call.
function Utils.UseItem(bagId, slotIndex)
    if IsProtectedFunction("UseItem") then
        return CallSecureProtected("UseItem", bagId, slotIndex)
    end
    UseItem(bagId, slotIndex)
    return true
end

function Utils.EquipItem(bagId, slotIndex, equipSlot)
    if IsProtectedFunction("RequestEquipItem") then
        CallSecureProtected("RequestEquipItem", bagId, slotIndex, BAG_WORN, equipSlot)
    else
        RequestEquipItem(bagId, slotIndex, BAG_WORN, equipSlot)
    end
end

function Utils.SelectSlotItem(bagId, slotIndex, actionSlotIndex, hotbarCategory)
    if IsProtectedFunction("SelectSlotItem") then
        CallSecureProtected("SelectSlotItem", bagId, slotIndex, actionSlotIndex, hotbarCategory)
    else
        SelectSlotItem(bagId, slotIndex, actionSlotIndex, hotbarCategory)
    end
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Queues: runs action(entry) for each entry with a pause in between (the server needs time between two actions)

local queues = {}

function Utils.RunQueue(id, entries, delayMs, action, onDone)
    local index = 0
    queues[id] = true
    local function RunNext()
        if not queues[id] then return end
        index = index + 1
        local entry = entries[index]
        if entry == nil then
            queues[id] = nil
            if onDone then onDone() end
            return
        end
        action(entry)
        UA.Events.CallLater("Queue_" .. id, delayMs, RunNext)
    end
    RunNext()
end

function Utils.StopQueue(id)
    queues[id] = nil
    UA.Events.Cancel("Queue_" .. id)
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Tables

-- Fills missing keys of target with deep copies from defaults (existing values are kept).
function Utils.FillDefaults(target, defaults)
    for key, defaultValue in pairs(defaults) do
        if type(defaultValue) == "table" then
            if type(target[key]) ~= "table" then target[key] = {} end
            Utils.FillDefaults(target[key], defaultValue)
        elseif target[key] == nil then
            target[key] = defaultValue
        end
    end
    return target
end

function Utils.DeepCopy(source)
    if type(source) ~= "table" then return source end
    local copy = {}
    for key, value in pairs(source) do copy[key] = Utils.DeepCopy(value) end
    return copy
end

-- Is a crafting writ (daily or master writ) in the quest journal?
function Utils.HasCraftingWrit()
    for questIndex = 1, MAX_JOURNAL_QUESTS do
        if IsValidQuestIndex(questIndex) and GetJournalQuestType(questIndex) == QUEST_TYPE_CRAFTING then return true end
    end
    return false
end
