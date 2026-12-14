local UA = UltraAssistant
local Utils, Events = UA.Utils, UA.Events

-- Banking
--   item rules (set with a right-click on an item): where to keep the item (bank, house storage, a guild bank),
--   how many, and whether looted items above that amount are destroyed right away
--   deposits by these rules when the bank, a house storage chest or a guild bank is opened
--   currencies: keeps the carried amount between a minimum and a maximum
local Banking = UA:RegisterModule({
    name = "Banking",
    defaults = {
        items = { enabled = true, bank = true, house = true, guild = false, rules = {} },
        destroyExcess = { enabled = true },
        currencies = {
            enabled = false,
            gold = { enabled = false, keepMin = 0, keepMax = 100000 },
            alliancePoints = { enabled = false, keepMin = 0, keepMax = 0 },
            telVar = { enabled = false, keepMin = 0, keepMax = 0 },
            writVouchers = { enabled = false, keepMin = 0, keepMax = 0 },
        },
        chat = { showMoves = true },
    },
})

Banking.LOCATION_BANK = "bank"
Banking.LOCATION_HOUSE = "house"
Banking.LOCATION_GUILD = "guild"

local MOVE_WAIT_TIMEOUT_MS = 2000
local MAX_MOVES_PER_VISIT = 200

local CURRENCIES = {
    { key = "gold", currencyType = CURT_MONEY, nameId = SI_ULTRAASSISTANT_BANKING_CURRENCY_GOLD, max = 10000000, step = 1000 },
    { key = "alliancePoints", currencyType = CURT_ALLIANCE_POINTS, nameId = SI_ULTRAASSISTANT_BANKING_CURRENCY_AP, max = 10000000, step = 1000 },
    { key = "telVar", currencyType = CURT_TELVAR_STONES, nameId = SI_ULTRAASSISTANT_BANKING_CURRENCY_TELVAR, max = 1000000, step = 100 },
    { key = "writVouchers", currencyType = CURT_WRIT_VOUCHERS, nameId = SI_ULTRAASSISTANT_BANKING_CURRENCY_VOUCHERS, max = 100000, step = 10 },
}

local function GetSettings()
    return UA.settings.Banking
end

local function GetRules()
    return GetSettings().items.rules
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Rules

-- rule: { link, location, guildId (only for guild banks), amount, destroyExcess }
function Banking.GetRule(itemId)
    return GetRules()[itemId]
end

function Banking.SetRule(itemId, rule)
    GetRules()[itemId] = rule
    Utils.PrintAlways(SI_ULTRAASSISTANT_BANKING_CHAT_RULE_SAVED, rule.link, rule.amount, Banking.GetLocationName(rule))
end

function Banking.RemoveRule(itemId)
    local rule = GetRules()[itemId]
    if not rule then return end
    GetRules()[itemId] = nil
    Utils.PrintAlways(SI_ULTRAASSISTANT_BANKING_CHAT_RULE_REMOVED, rule.link)
end

function Banking.ClearRules()
    ZO_ClearTable(GetRules())
    Utils.PrintAlways(SI_ULTRAASSISTANT_BANKING_CHAT_RULES_CLEARED)
end

function Banking.GetLocationName(rule)
    if rule.location == Banking.LOCATION_HOUSE then return GetString(SI_ULTRAASSISTANT_BANKING_LOCATION_HOUSE) end
    if rule.location == Banking.LOCATION_GUILD then
        return zo_strformat(GetString(SI_ULTRAASSISTANT_BANKING_LOCATION_GUILD), GetGuildName(rule.guildId))
    end
    return GetString(SI_ULTRAASSISTANT_BANKING_LOCATION_BANK)
end

-- Choices for the rule dialog: list of { name, location, guildId }
function Banking.GetLocationChoices()
    local choices = {
        { name = GetString(SI_ULTRAASSISTANT_BANKING_LOCATION_BANK), location = Banking.LOCATION_BANK },
        { name = GetString(SI_ULTRAASSISTANT_BANKING_LOCATION_HOUSE), location = Banking.LOCATION_HOUSE },
    }
    for guildIndex = 1, GetNumGuilds() do
        local guildId = GetGuildId(guildIndex)
        choices[#choices + 1] = {
            name = zo_strformat(GetString(SI_ULTRAASSISTANT_BANKING_LOCATION_GUILD), GetGuildName(guildId)),
            location = Banking.LOCATION_GUILD,
            guildId = guildId,
        }
    end
    return choices
end

function Banking.PrintRules()
    local count = 0
    for _, rule in pairs(GetRules()) do
        count = count + 1
        local textId = rule.destroyExcess and SI_ULTRAASSISTANT_BANKING_CHAT_RULE_ENTRY_DESTROY or SI_ULTRAASSISTANT_BANKING_CHAT_RULE_ENTRY
        Utils.PrintAlways(textId, rule.link, rule.amount, Banking.GetLocationName(rule))
    end
    if count == 0 then Utils.PrintAlways(SI_ULTRAASSISTANT_BANKING_CHAT_NO_RULES) end
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Counting (house storage and guild banks can only be read while open, so their last known amounts are kept)

local function GetStoredCounts()
    return UA.data.storedCounts
end

local function CountInBags(bags, itemId)
    local count = 0
    for _, bagId in ipairs(bags) do count = count + Utils.CountItemId(bagId, itemId) end
    return count
end

local BANK_BAGS = { BAG_BANK, BAG_SUBSCRIBER_BANK }
local HOUSE_BAGS = {}
for bagId = BAG_HOUSE_BANK_ONE, BAG_HOUSE_BANK_TEN do HOUSE_BAGS[#HOUSE_BAGS + 1] = bagId end

-- How many of the item the account has where the rule can see it: backpack, bank, and the rule's storage.
function Banking.CountOwned(itemId, rule)
    local count = Utils.CountItemId(BAG_BACKPACK, itemId) + CountInBags(BANK_BAGS, itemId)
    local stored = GetStoredCounts()
    if rule.location == Banking.LOCATION_HOUSE then
        count = count + (stored.house[itemId] or 0)
    elseif rule.location == Banking.LOCATION_GUILD then
        local guildCounts = stored.guild[rule.guildId]
        count = count + (guildCounts and guildCounts[itemId] or 0)
    end
    return count
end

local function RememberStoredCounts(location, guildId)
    local stored = GetStoredCounts()
    local counts = {}
    for itemId, rule in pairs(GetRules()) do
        if rule.location == location then
            if location == Banking.LOCATION_HOUSE then
                counts[itemId] = CountInBags(HOUSE_BAGS, itemId)
            elseif rule.guildId == guildId then
                counts[itemId] = Utils.CountItemId(BAG_GUILDBANK, itemId)
            end
        end
    end
    if location == Banking.LOCATION_HOUSE then
        stored.house = counts
    else
        stored.guild[guildId] = counts
    end
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Moving items

local function IsDepositProtected(bagId, slotIndex, location)
    local apiName = (location == Banking.LOCATION_GUILD and "IsGuildBankDepositLocked")
            or (location == Banking.LOCATION_HOUSE and "IsHouseBankDepositLocked") or "IsPlayerBankDepositLocked"
    return UA.FCOIS.IsLockedAt(apiName, bagId, slotIndex)
end

-- Backpack stack to take from: the biggest one that fits into "missing", else the smallest bigger one.
local function FindBackpackSource(itemId, missing, location)
    local bestSlot, bestStack
    Utils.ForEachSlot(BAG_BACKPACK, function(slotIndex)
        if GetItemId(BAG_BACKPACK, slotIndex) == itemId and not IsItemJunk(BAG_BACKPACK, slotIndex)
                and not IsDepositProtected(BAG_BACKPACK, slotIndex, location) then
            local stack = GetSlotStackSize(BAG_BACKPACK, slotIndex)
            local fits, bestFits = stack <= missing, bestStack and bestStack <= missing
            if bestSlot == nil or (fits and (not bestFits or stack > bestStack)) or (not fits and not bestFits and stack < bestStack) then
                bestSlot, bestStack = slotIndex, stack
            end
        end
    end)
    return bestSlot, bestStack
end

-- Target in a bank / house storage: a stack of the same item with room left first, else an empty slot.
local function FindTargetSlot(bags, itemId, quantity)
    for _, bagId in ipairs(bags) do
        local foundSlot, room
        Utils.ForEachSlot(bagId, function(slotIndex)
            if GetItemId(bagId, slotIndex) == itemId then
                local stack, maxStack = GetSlotStackSize(bagId, slotIndex)
                if stack < maxStack then
                    foundSlot, room = slotIndex, maxStack - stack
                    return true
                end
            end
        end)
        if foundSlot then return bagId, foundSlot, zo_min(quantity, room) end
    end
    for _, bagId in ipairs(bags) do
        local emptySlot = FindFirstEmptySlotInBag(bagId)
        if emptySlot then return bagId, emptySlot, quantity end
    end
end

-- The open bank, house storage or guild bank:
--   { location, countBags, targetBags, name, guildId, moves, startCounts = { [itemId] = n }, moved = { [itemId] = n } }
-- Amounts are counted once at the start; moves are added up, because the server confirms them a moment later.
local visit

-- One move per step; the next step waits until the game reports the backpack change (or a timeout).
local RunNextMove

local function FinishVisit()
    if not visit then return end
    if GetSettings().chat.showMoves then
        for itemId, quantity in pairs(visit.moved) do
            local rule = GetRules()[itemId]
            Utils.Print(SI_ULTRAASSISTANT_BANKING_CHAT_DEPOSITED, quantity, rule and rule.link or itemId, visit.name)
        end
    end
    Events.Unregister("BankingMoveDone", EVENT_INVENTORY_SINGLE_SLOT_UPDATE)
    Events.Cancel("BankingMoveTimeout")
    visit.isFinished = true
end

local function WaitForMove()
    Events.Register("BankingMoveDone", EVENT_INVENTORY_SINGLE_SLOT_UPDATE, function()
        Events.Unregister("BankingMoveDone", EVENT_INVENTORY_SINGLE_SLOT_UPDATE)
        Events.CallLater("BankingMoveTimeout", 100, RunNextMove)
    end, REGISTER_FILTER_BAG_ID, BAG_BACKPACK)
    Events.CallLater("BankingMoveTimeout", MOVE_WAIT_TIMEOUT_MS, RunNextMove)
end

local function FindNextMove()
    for itemId, rule in pairs(GetRules()) do
        if rule.location == visit.location and (visit.location ~= Banking.LOCATION_GUILD or rule.guildId == visit.guildId) then
            if visit.startCounts[itemId] == nil then visit.startCounts[itemId] = CountInBags(visit.countBags, itemId) end
            local missing = rule.amount - visit.startCounts[itemId] - (visit.moved[itemId] or 0)
            if missing > 0 then
                local slotIndex, stack = FindBackpackSource(itemId, missing, visit.location)
                if slotIndex then return itemId, slotIndex, stack, zo_min(stack, missing) end
            end
        end
    end
end

RunNextMove = function()
    Events.Unregister("BankingMoveDone", EVENT_INVENTORY_SINGLE_SLOT_UPDATE)
    if not visit or visit.isFinished then return end
    if visit.moves >= MAX_MOVES_PER_VISIT then return FinishVisit() end

    local itemId, slotIndex, stack, quantity = FindNextMove()
    if not itemId then return FinishVisit() end

    if visit.location == Banking.LOCATION_GUILD then
        if quantity < stack then
            -- guild banks only take whole stacks: split the wanted amount off first
            local emptySlot = FindFirstEmptySlotInBag(BAG_BACKPACK)
            if not emptySlot then
                Utils.Print(SI_ULTRAASSISTANT_BANKING_CHAT_NO_SPACE_TO_SPLIT)
                return FinishVisit()
            end
            Utils.MoveItem(BAG_BACKPACK, slotIndex, BAG_BACKPACK, emptySlot, quantity)
        else
            Utils.TransferToGuildBank(BAG_BACKPACK, slotIndex)
            visit.moved[itemId] = (visit.moved[itemId] or 0) + quantity
        end
    else
        local targetBag, targetSlot, movable = FindTargetSlot(visit.targetBags, itemId, quantity)
        if not targetBag then
            Utils.Print(SI_ULTRAASSISTANT_BANKING_CHAT_STORAGE_FULL, visit.name)
            return FinishVisit()
        end
        Utils.MoveItem(BAG_BACKPACK, slotIndex, targetBag, targetSlot, movable)
        visit.moved[itemId] = (visit.moved[itemId] or 0) + movable
    end
    visit.moves = visit.moves + 1
    WaitForMove()
end

local function StartVisit(location, countBags, targetBags, name, guildId)
    visit = { location = location, countBags = countBags, targetBags = targetBags, name = name, guildId = guildId,
              moves = 0, startCounts = {}, moved = {} }
    RunNextMove()
end

local function EndVisit()
    if not visit then return end
    if visit.location ~= Banking.LOCATION_BANK then
        RememberStoredCounts(visit.location, visit.guildId)
    end
    FinishVisit()
    visit = nil
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Currencies

local function BalanceCurrencies()
    local settings = GetSettings().currencies
    if not settings.enabled then return end
    for _, currency in ipairs(CURRENCIES) do
        local currencySettings = settings[currency.key]
        if currencySettings.enabled then
            local carried = GetCurrencyAmount(currency.currencyType, CURRENCY_LOCATION_CHARACTER)
            local banked = GetCurrencyAmount(currency.currencyType, CURRENCY_LOCATION_BANK)
            local keepMax = zo_max(currencySettings.keepMax, currencySettings.keepMin)
            if carried > keepMax then
                local amount = carried - keepMax
                DepositCurrencyIntoBank(currency.currencyType, amount)
                Utils.Print(SI_ULTRAASSISTANT_BANKING_CHAT_CURRENCY_DEPOSITED, ZO_Currency_Format(amount, currency.currencyType, ZO_CURRENCY_FORMAT_AMOUNT_ICON, false))
            elseif carried < currencySettings.keepMin and banked > 0 then
                local amount = zo_min(currencySettings.keepMin - carried, banked)
                WithdrawCurrencyFromBank(currency.currencyType, amount)
                Utils.Print(SI_ULTRAASSISTANT_BANKING_CHAT_CURRENCY_WITHDRAWN, ZO_Currency_Format(amount, currency.currencyType, ZO_CURRENCY_FORMAT_AMOUNT_ICON, false))
            end
        end
    end
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Bank events

local function OnOpenBank(_, bankBag)
    local items = GetSettings().items
    if IsHouseBankBag(bankBag) then
        if items.enabled and items.house then
            StartVisit(Banking.LOCATION_HOUSE, HOUSE_BAGS, { bankBag }, GetString(SI_ULTRAASSISTANT_BANKING_LOCATION_HOUSE))
        end
        return
    end
    BalanceCurrencies()
    if items.enabled and items.bank then
        StartVisit(Banking.LOCATION_BANK, BANK_BAGS, BANK_BAGS, GetString(SI_ULTRAASSISTANT_BANKING_LOCATION_BANK))
    end
end

local function OnGuildBankReady()
    local items = GetSettings().items
    local guildId = GetSelectedGuildBankId()
    if not guildId then return end
    if visit and visit.location == Banking.LOCATION_GUILD then EndVisit() end -- another guild was selected
    if items.enabled and items.guild and DoesPlayerHaveGuildPermission(guildId, GUILD_PERMISSION_BANK_DEPOSIT) then
        StartVisit(Banking.LOCATION_GUILD, { BAG_GUILDBANK }, { BAG_GUILDBANK }, zo_strformat(GetString(SI_ULTRAASSISTANT_BANKING_LOCATION_GUILD), GetGuildName(guildId)), guildId)
    else
        visit = { location = Banking.LOCATION_GUILD, guildId = guildId, moves = 0, startCounts = {}, moved = {}, isFinished = true }
    end
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Destroy looted items above the rule's amount

local pendingSplits = {} -- [backpack slot] = { itemId, quantity }: excess split off a stack, to be destroyed when it arrives

local function DestroyExcessOf(bagId, slotIndex, stackCountChange)
    local itemId = GetItemId(bagId, slotIndex)
    local rule = GetRules()[itemId]
    if not rule or not rule.destroyExcess then return end

    local excess = Banking.CountOwned(itemId, rule) - rule.amount
    if excess <= 0 then return end
    local stack = GetSlotStackSize(bagId, slotIndex)
    local toDestroy = zo_min(excess, stackCountChange, stack) -- never more than what was just looted

    if IsItemPlayerLocked(bagId, slotIndex) or UA.FCOIS.IsDestroyLocked(bagId, slotIndex) then return end
    if toDestroy >= stack then
        UA.Junk.DestroySlot(bagId, slotIndex)
        return
    end
    local emptySlot = FindFirstEmptySlotInBag(BAG_BACKPACK)
    if not emptySlot then
        Utils.Print(SI_ULTRAASSISTANT_BANKING_CHAT_NO_SPACE_TO_SPLIT)
        return
    end
    pendingSplits[emptySlot] = { itemId = itemId, quantity = toDestroy }
    Events.CallLater("BankingSplitTimeout_" .. emptySlot, 3000, function() pendingSplits[emptySlot] = nil end)
    Utils.MoveItem(bagId, slotIndex, BAG_BACKPACK, emptySlot, toDestroy)
end

local function OnBackpackSlotChanged(_, bagId, slotIndex, _, _, _, stackCountChange)
    local pending = pendingSplits[slotIndex]
    if pending then
        pendingSplits[slotIndex] = nil
        Events.Cancel("BankingSplitTimeout_" .. slotIndex)
        if GetItemId(bagId, slotIndex) == pending.itemId and GetSlotStackSize(bagId, slotIndex) == pending.quantity then
            UA.Junk.DestroySlot(bagId, slotIndex)
        end
        return
    end
    if stackCountChange <= 0 or visit or UA.Junk.IsItemFromExcludedSource() then return end
    DestroyExcessOf(bagId, slotIndex, stackCountChange)
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Setup

function Banking.UpdateEventRegistrations()
    local settings = GetSettings()
    Events.Register("BankingOpenBank", EVENT_OPEN_BANK, OnOpenBank)
    Events.Register("BankingCloseBank", EVENT_CLOSE_BANK, EndVisit)
    Events.SetRegistered(settings.items.enabled and settings.items.guild, "BankingGuildBankReady", EVENT_GUILD_BANK_ITEMS_READY, OnGuildBankReady)
    Events.Register("BankingCloseGuildBank", EVENT_CLOSE_GUILD_BANK, EndVisit)
    -- no "is new item" filter: looting onto an existing stack can push the item over its amount too
    Events.SetRegistered(settings.destroyExcess.enabled, "BankingDestroyExcess", EVENT_INVENTORY_SINGLE_SLOT_UPDATE, OnBackpackSlotChanged,
            REGISTER_FILTER_BAG_ID, BAG_BACKPACK,
            REGISTER_FILTER_INVENTORY_UPDATE_REASON, INVENTORY_UPDATE_REASON_DEFAULT)
end

function Banking:Initialize()
    Banking.UpdateEventRegistrations()
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Settings menu

function Banking:BuildMenu(controls)
    local Menu = UA.Menu
    local bind = Menu.Binder("Banking")
    local updateEvents = { onChange = Banking.UpdateEventRegistrations }
    local itemsOff = { disabledBy = "items", onChange = Banking.UpdateEventRegistrations }

    local list = {
        Menu.Header(SI_ULTRAASSISTANT_BANKING_HEADER_RULES),
        Menu.Description(SI_ULTRAASSISTANT_BANKING_RULES_DESCRIPTION),
        bind.Checkbox("items", "enabled", SI_ULTRAASSISTANT_BANKING_RULES_ENABLED, nil, updateEvents),
        bind.Checkbox("items", "bank", SI_ULTRAASSISTANT_BANKING_RULES_BANK, nil, itemsOff),
        bind.Checkbox("items", "house", SI_ULTRAASSISTANT_BANKING_RULES_HOUSE, nil, itemsOff),
        bind.Checkbox("items", "guild", SI_ULTRAASSISTANT_BANKING_RULES_GUILD, SI_ULTRAASSISTANT_BANKING_RULES_GUILD_TOOLTIP, itemsOff),
        { type = "button", name = GetString(SI_ULTRAASSISTANT_BANKING_RULES_SHOW), func = Banking.PrintRules, width = "half" },
        { type = "button", name = GetString(SI_ULTRAASSISTANT_BANKING_RULES_CLEAR), func = Banking.ClearRules, isDangerous = true,
          warning = GetString(SI_ULTRAASSISTANT_BANKING_RULES_CLEAR_WARNING), width = "half" },

        Menu.Header(SI_ULTRAASSISTANT_BANKING_HEADER_DESTROY),
        Menu.Description(SI_ULTRAASSISTANT_BANKING_DESTROY_DESCRIPTION),
        bind.Checkbox("destroyExcess", "enabled", SI_ULTRAASSISTANT_BANKING_DESTROY_ENABLED, nil,
                { onChange = Banking.UpdateEventRegistrations, warningId = SI_ULTRAASSISTANT_JUNK_DESTROY_WARNING }),

        Menu.Header(SI_ULTRAASSISTANT_BANKING_HEADER_CURRENCIES),
        Menu.Description(SI_ULTRAASSISTANT_BANKING_CURRENCIES_DESCRIPTION),
        bind.Checkbox("currencies", "enabled", SI_ULTRAASSISTANT_BANKING_CURRENCIES_ENABLED),
    }
    for _, currency in ipairs(CURRENCIES) do
        local group = { "currencies", currency.key }
        local isOff = { disabledBy = function()
            local settings = GetSettings().currencies
            return not settings.enabled or not settings[currency.key].enabled
        end }
        list[#list + 1] = bind.Checkbox(group, "enabled", currency.nameId, nil,
                { disabledBy = function() return not GetSettings().currencies.enabled end })
        list[#list + 1] = bind.Slider(group, "keepMin", SI_ULTRAASSISTANT_BANKING_CURRENCY_MIN, SI_ULTRAASSISTANT_BANKING_CURRENCY_MIN_TOOLTIP, 0, currency.max, currency.step, isOff)
        list[#list + 1] = bind.Slider(group, "keepMax", SI_ULTRAASSISTANT_BANKING_CURRENCY_MAX, SI_ULTRAASSISTANT_BANKING_CURRENCY_MAX_TOOLTIP, 0, currency.max, currency.step, isOff)
    end
    list[#list + 1] = Menu.Header(SI_ULTRAASSISTANT_BANKING_HEADER_CHAT)
    list[#list + 1] = bind.Checkbox("chat", "showMoves", SI_ULTRAASSISTANT_BANKING_CHAT_SHOW_MOVES)
    Menu.AddSubmenu(controls, SI_ULTRAASSISTANT_BANKING_MENU, list)
end
