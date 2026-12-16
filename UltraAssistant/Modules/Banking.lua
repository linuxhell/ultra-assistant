local UA = UltraAssistant
local Utils, Events = UA.Utils, UA.Events

-- Banking
--   item rules (set with a right-click on an item): where to keep the item (bank, house storage, furnishing vault,
--   a guild bank),
--   how many, and whether looted items above that amount are destroyed right away
--   deposits by these rules when the bank, a house storage chest or a guild bank is opened
--   currencies: keeps the carried amount between a minimum and a maximum
local Banking = UA:RegisterModule({
    name = "Banking",
    defaults = {
        items = { enabled = true, bank = true, house = true, vault = true, guild = false, rules = {} },
        destroyExcess = { enabled = true },
        -- moves: [category] = one of the Banking.MOVE_* values; guildId: guild bank for "guild deposit"
        pauseDuringWrits = true, -- no deposits while a crafting writ is in the quest journal (withdrawals still work)
        categories = { enabled = false, stackBags = true, moves = {}, guildId = 0 },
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
Banking.LOCATION_VAULT = "vault" -- furnishing vault (ESO Plus): furnishings only

local BANK_BAGS = { BAG_BANK, BAG_SUBSCRIBER_BANK }
local HOUSE_BAGS = {}
for bagId = BAG_HOUSE_BANK_ONE, BAG_HOUSE_BANK_TEN do HOUSE_BAGS[#HOUSE_BAGS + 1] = bagId end

-- Pace of moving items: after each move the bags are checked every 50 ms, and the next move starts as soon as the
-- item has left its slot (about as fast as the game allows). A move that has not happened after 3 s is given up.
local MOVE_CHECK_INTERVAL_MS = 50
local MOVE_TIMEOUT_MS = 3000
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

-- Categories for "deposit / withdraw everything of this kind" (item rules always come first)
Banking.MOVE_NONE, Banking.MOVE_DEPOSIT, Banking.MOVE_WITHDRAW = "none", "deposit", "withdraw" -- bank
Banking.MOVE_HOUSE_DEPOSIT, Banking.MOVE_HOUSE_WITHDRAW = "houseDeposit", "houseWithdraw"
Banking.MOVE_GUILD_DEPOSIT = "guildDeposit" -- guild banks are shared, so nothing is taken out of them automatically
Banking.MOVE_VAULT_DEPOSIT, Banking.MOVE_VAULT_WITHDRAW = "vaultDeposit", "vaultWithdraw" -- only for furnishings

local CATEGORY_BY_ITEM_TYPE = {}
local function MapCategory(category, ...)
    for index = 1, select("#", ...) do
        local itemType = select(index, ...)
        if itemType ~= nil then CATEGORY_BY_ITEM_TYPE[itemType] = category end
    end
end
MapCategory("blacksmithing", ITEMTYPE_BLACKSMITHING_MATERIAL, ITEMTYPE_BLACKSMITHING_RAW_MATERIAL, ITEMTYPE_BLACKSMITHING_BOOSTER)
MapCategory("clothing", ITEMTYPE_CLOTHIER_MATERIAL, ITEMTYPE_CLOTHIER_RAW_MATERIAL, ITEMTYPE_CLOTHIER_BOOSTER)
MapCategory("woodworking", ITEMTYPE_WOODWORKING_MATERIAL, ITEMTYPE_WOODWORKING_RAW_MATERIAL, ITEMTYPE_WOODWORKING_BOOSTER)
MapCategory("jewelry", ITEMTYPE_JEWELRYCRAFTING_MATERIAL, ITEMTYPE_JEWELRYCRAFTING_RAW_MATERIAL, ITEMTYPE_JEWELRYCRAFTING_BOOSTER,
        ITEMTYPE_JEWELRYCRAFTING_RAW_BOOSTER)
MapCategory("alchemy", ITEMTYPE_REAGENT, ITEMTYPE_POTION_BASE, ITEMTYPE_POISON_BASE)
MapCategory("enchanting", ITEMTYPE_ENCHANTING_RUNE_ASPECT, ITEMTYPE_ENCHANTING_RUNE_ESSENCE, ITEMTYPE_ENCHANTING_RUNE_POTENCY, ITEMTYPE_ENCHANTMENT_BOOSTER)
MapCategory("provisioning", ITEMTYPE_INGREDIENT, ITEMTYPE_SPICE, ITEMTYPE_FLAVORING)
MapCategory("styleMaterials", ITEMTYPE_STYLE_MATERIAL, ITEMTYPE_RAW_MATERIAL)
MapCategory("traitItems", ITEMTYPE_ARMOR_TRAIT, ITEMTYPE_WEAPON_TRAIT, ITEMTYPE_JEWELRY_TRAIT, ITEMTYPE_JEWELRY_RAW_TRAIT)
MapCategory("furnishingMaterials", ITEMTYPE_FURNISHING_MATERIAL)
MapCategory("masterWrits", ITEMTYPE_MASTER_WRIT)
MapCategory("glyphs", ITEMTYPE_GLYPH_ARMOR, ITEMTYPE_GLYPH_JEWELRY, ITEMTYPE_GLYPH_WEAPON)
MapCategory("potions", ITEMTYPE_POTION, ITEMTYPE_POISON)
MapCategory("food", ITEMTYPE_FOOD, ITEMTYPE_DRINK)
MapCategory("furnishings", ITEMTYPE_FURNISHING)
MapCategory("siege", ITEMTYPE_SIEGE, ITEMTYPE_AVA_REPAIR)
MapCategory("soulGems", ITEMTYPE_SOUL_GEM)
MapCategory("tools", ITEMTYPE_TOOL, ITEMTYPE_LOCKPICK)
MapCategory("lures", ITEMTYPE_LURE)

Banking.CATEGORIES = {
    { "blacksmithing", SI_ULTRAASSISTANT_BANKING_CAT_BLACKSMITHING }, { "clothing", SI_ULTRAASSISTANT_BANKING_CAT_CLOTHING },
    { "woodworking", SI_ULTRAASSISTANT_BANKING_CAT_WOODWORKING }, { "jewelry", SI_ULTRAASSISTANT_BANKING_CAT_JEWELRY },
    { "alchemy", SI_ULTRAASSISTANT_BANKING_CAT_ALCHEMY }, { "enchanting", SI_ULTRAASSISTANT_BANKING_CAT_ENCHANTING },
    { "provisioning", SI_ULTRAASSISTANT_BANKING_CAT_PROVISIONING }, { "styleMaterials", SI_ULTRAASSISTANT_BANKING_CAT_STYLE },
    { "traitItems", SI_ULTRAASSISTANT_BANKING_CAT_TRAITS }, { "furnishingMaterials", SI_ULTRAASSISTANT_BANKING_CAT_FURNISHING_MATERIALS },
    { "recipesKnown", SI_ULTRAASSISTANT_BANKING_CAT_RECIPES_KNOWN }, { "recipesUnknown", SI_ULTRAASSISTANT_BANKING_CAT_RECIPES_UNKNOWN },
    { "motifsKnown", SI_ULTRAASSISTANT_BANKING_CAT_MOTIFS_KNOWN }, { "motifsUnknown", SI_ULTRAASSISTANT_BANKING_CAT_MOTIFS_UNKNOWN },
    { "stylePagesKnown", SI_ULTRAASSISTANT_BANKING_CAT_STYLE_PAGES_KNOWN }, { "stylePagesUnknown", SI_ULTRAASSISTANT_BANKING_CAT_STYLE_PAGES_UNKNOWN },
    { "scribingKnown", SI_ULTRAASSISTANT_BANKING_CAT_SCRIBING_KNOWN }, { "scribingUnknown", SI_ULTRAASSISTANT_BANKING_CAT_SCRIBING_UNKNOWN },
    { "masterWrits", SI_ULTRAASSISTANT_BANKING_CAT_WRITS }, { "holidayWrits", SI_ULTRAASSISTANT_BANKING_CAT_HOLIDAY_WRITS }, { "glyphs", SI_ULTRAASSISTANT_BANKING_CAT_GLYPHS },
    { "potions", SI_ULTRAASSISTANT_BANKING_CAT_POTIONS }, { "food", SI_ULTRAASSISTANT_BANKING_CAT_FOOD },
    { "treasureMaps", SI_ULTRAASSISTANT_BANKING_CAT_TREASURE_MAPS }, { "surveyReports", SI_ULTRAASSISTANT_BANKING_CAT_SURVEYS },
    { "fragments", SI_ULTRAASSISTANT_BANKING_CAT_FRAGMENTS }, { "intricate", SI_ULTRAASSISTANT_BANKING_CAT_INTRICATE },
    { "ornate", SI_ULTRAASSISTANT_BANKING_CAT_ORNATE }, { "furnishings", SI_ULTRAASSISTANT_BANKING_CAT_FURNISHINGS },
    { "siege", SI_ULTRAASSISTANT_BANKING_CAT_SIEGE }, { "soulGems", SI_ULTRAASSISTANT_BANKING_CAT_SOUL_GEMS },
    { "tools", SI_ULTRAASSISTANT_BANKING_CAT_TOOLS }, { "lures", SI_ULTRAASSISTANT_BANKING_CAT_LURES },
}
local LEARN_CATEGORY = { recipes = "recipes", furnishingPlans = "recipes", motifs = "motifs", stylePages = "stylePages",
                         scripts = "scribing", grimoires = "scribing" }

-- item: itemType, specializedItemType, traitInformation, gearType, learnKind, isKnown, itemUseType
function Banking.GetCategory(item)
    if item.gearType then
        if item.traitInformation == ITEM_TRAIT_INFORMATION_INTRICATE then return "intricate" end
        if item.traitInformation == ITEM_TRAIT_INFORMATION_ORNATE then return "ornate" end
        return nil
    end
    if item.learnKind then
        return LEARN_CATEGORY[item.learnKind] .. (item.isKnown and "Known" or "Unknown")
    end
    if item.specializedItemType == SPECIALIZED_ITEMTYPE_TROPHY_TREASURE_MAP then return "treasureMaps" end
    if item.specializedItemType == SPECIALIZED_ITEMTYPE_TROPHY_SURVEY_REPORT then return "surveyReports" end
    if item.specializedItemType == SPECIALIZED_ITEMTYPE_HOLIDAY_WRIT then return "holidayWrits" end
    if item.itemUseType == ITEM_USE_TYPE_COMBINATION then return "fragments" end
    return CATEGORY_BY_ITEM_TYPE[item.itemType]
end

local function GetCategoryOfSlot(bagId, slotIndex)
    local itemLink = GetItemLink(bagId, slotIndex)
    local itemType, specializedItemType = GetItemType(bagId, slotIndex)
    local learnKind = UA.Loot.GetLearnKind(itemType, specializedItemType)
    local isGear = itemType == ITEMTYPE_WEAPON or itemType == ITEMTYPE_ARMOR
    return Banking.GetCategory({
        itemType = itemType,
        specializedItemType = specializedItemType,
        gearType = isGear or nil,
        traitInformation = isGear and GetItemTraitInformation(bagId, slotIndex) or nil,
        learnKind = learnKind,
        isKnown = learnKind and UA.Loot.IsKnown(itemLink, learnKind),
        itemUseType = GetItemLinkItemUseType(itemLink),
    })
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
    UA.FireRulesChanged()
    -- already above the amount (e.g. the bank holds it all): the backpack part goes right away, once the dialog is closed
    Events.CallLater("BankingExcessAfterSave", 500, function() Banking.DestroyBackpackExcess(itemId) end)
end

function Banking.RemoveRule(itemId)
    local rule = GetRules()[itemId]
    if not rule then return end
    GetRules()[itemId] = nil
    Utils.PrintAlways(SI_ULTRAASSISTANT_BANKING_CHAT_RULE_REMOVED, rule.link)
    UA.FireRulesChanged()
end

function Banking.ClearRules()
    ZO_ClearTable(GetRules())
    Utils.PrintAlways(SI_ULTRAASSISTANT_BANKING_CHAT_RULES_CLEARED)
    UA.FireRulesChanged()
end

function Banking.GetLocationName(rule)
    if rule.location == Banking.LOCATION_HOUSE and rule.houseBag then
        return zo_strformat(GetString(SI_ULTRAASSISTANT_BANKING_LOCATION_HOUSE_CHEST), Banking.GetHouseChestName(rule.houseBag) or rule.houseBag)
    end
    if rule.location == Banking.LOCATION_HOUSE then return GetString(SI_ULTRAASSISTANT_BANKING_LOCATION_HOUSE) end
    if rule.location == Banking.LOCATION_VAULT then return GetString(SI_ULTRAASSISTANT_BANKING_LOCATION_VAULT) end
    if rule.location == Banking.LOCATION_GUILD then
        return zo_strformat(GetString(SI_ULTRAASSISTANT_BANKING_LOCATION_GUILD), GetGuildName(rule.guildId))
    end
    return GetString(SI_ULTRAASSISTANT_BANKING_LOCATION_BANK)
end

-- Choices for the rule dialog, bank first (the default): list of { name, location, guildId, houseBag }.
-- House storage: any chest, or one chest you own; the furnishing vault only for furnishings; every guild bank.
function Banking.GetLocationChoices(itemType)
    local choices = {
        { name = GetString(SI_ULTRAASSISTANT_BANKING_LOCATION_BANK), location = Banking.LOCATION_BANK },
        { name = GetString(SI_ULTRAASSISTANT_BANKING_LOCATION_HOUSE), location = Banking.LOCATION_HOUSE },
    }
    for _, bagId in ipairs(HOUSE_BAGS) do
        local chestName = Banking.GetHouseChestName(bagId)
        if chestName then
            choices[#choices + 1] = { name = zo_strformat(GetString(SI_ULTRAASSISTANT_BANKING_LOCATION_HOUSE_CHEST), chestName),
                                      location = Banking.LOCATION_HOUSE, houseBag = bagId }
        end
    end
    if itemType == ITEMTYPE_FURNISHING then
        choices[#choices + 1] = { name = GetString(SI_ULTRAASSISTANT_BANKING_LOCATION_VAULT), location = Banking.LOCATION_VAULT }
    end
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


-- Name of a house storage chest (its nickname, else the collectible name); nil if the account does not own it
function Banking.GetHouseChestName(bagId)
    local collectibleId = GetCollectibleForBag(bagId)
    if collectibleId == 0 or not IsCollectibleUnlocked(collectibleId) then return nil end
    local nickname = GetCollectibleNickname(collectibleId)
    return zo_strformat("<<1>>", nickname ~= "" and nickname or GetCollectibleName(collectibleId))
end

-- How many of the item the account has where the rule can see it: backpack, bank, and the rule's storage.
function Banking.CountOwned(itemId, rule)
    local count = Utils.CountItemId(BAG_BACKPACK, itemId) + CountInBags(BANK_BAGS, itemId)
    local stored = GetStoredCounts()
    if rule.location == Banking.LOCATION_HOUSE and rule.houseBag then
        local chestCounts = stored.houseBags[rule.houseBag]
        count = count + (chestCounts and chestCounts[itemId] or 0)
    elseif rule.location == Banking.LOCATION_HOUSE then
        count = count + (stored.house[itemId] or 0)
    elseif rule.location == Banking.LOCATION_VAULT then
        count = count + (stored.vault[itemId] or 0)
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
            elseif location == Banking.LOCATION_VAULT then
                counts[itemId] = Utils.CountItemId(BAG_FURNITURE_VAULT, itemId)
            elseif rule.guildId == guildId then
                counts[itemId] = Utils.CountItemId(BAG_GUILDBANK, itemId)
            end
        end
    end
    if location == Banking.LOCATION_HOUSE then
        stored.house = counts
        for _, bagId in ipairs(HOUSE_BAGS) do
            local chestCounts = {}
            for itemId in pairs(counts) do chestCounts[itemId] = Utils.CountItemId(bagId, itemId) end
            stored.houseBags[bagId] = chestCounts
        end
    elseif location == Banking.LOCATION_VAULT then
        stored.vault = counts
    else
        stored.guild[guildId] = counts
    end
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Moving items

local function IsDepositProtected(bagId, slotIndex, location)
    local apiName = (location == Banking.LOCATION_GUILD and "IsGuildBankDepositLocked")
            or ((location == Banking.LOCATION_HOUSE or location == Banking.LOCATION_VAULT) and "IsHouseBankDepositLocked")
            or "IsPlayerBankDepositLocked"
    return UA.FCOIS.IsLockedAt(apiName, bagId, slotIndex)
end

-- Can the furnishing vault take this item? Only furnishings, not ones from crown crates that can be turned into gems,
-- and only with ESO Plus (without it the vault can only be emptied).
function Banking.CanGoIntoVault(itemType, isFromCrownCrate, isSubscriber)
    return itemType == ITEMTYPE_FURNISHING and not isFromCrownCrate and isSubscriber
end

-- Can this backpack slot be put into storage? Junk stays for selling; stolen items are refused by every storage;
-- bound items are refused by guild banks; the furnishing vault takes furnishings only.
local function CanDeposit(slotIndex, location)
    if location == Banking.LOCATION_VAULT and not Banking.CanGoIntoVault(GetItemType(BAG_BACKPACK, slotIndex),
            IsItemFromCrownCrate(BAG_BACKPACK, slotIndex), IsESOPlusSubscriber()) then
        return false
    end
    return not IsItemJunk(BAG_BACKPACK, slotIndex) and not IsItemStolen(BAG_BACKPACK, slotIndex)
            and not (location == Banking.LOCATION_GUILD and IsItemBound(BAG_BACKPACK, slotIndex))
            and not IsDepositProtected(BAG_BACKPACK, slotIndex, location)
end

-- Backpack stack to take from: the biggest one that fits into "missing", else the smallest bigger one.
-- The open bank, house storage or guild bank:
--   { location, countBags, targetBags, name, guildId, moves, startCounts = { [itemId] = n }, moved = { [itemId] = n } }
-- Amounts are counted once at the start; moves are added up, because the server confirms them a moment later.
local visit

-- Items taken out of a bank by you or another add-on (e.g. Lazy Writ Crafter for writs): [itemId] = quantity.
-- That many stay in the backpack: they are not put back by rules or categories (which would start a loop with the
-- other add-on). The number shrinks as the items are used up; it is forgotten when you log out.
local keptAfterWithdrawal = {}

-- How many of an item may be deposited from the backpack (all of them minus those taken out of a bank)
local function GetDepositableCount(itemId)
    local inBackpack = Utils.CountItemId(BAG_BACKPACK, itemId)
    local kept = zo_min(keptAfterWithdrawal[itemId] or 0, inBackpack)
    keptAfterWithdrawal[itemId] = kept > 0 and kept or nil
    return inBackpack - kept
end
Banking.GetDepositableCount = GetDepositableCount

local function OnBackpackChangedAtBank(_, bagId, slotIndex, _, _, _, stackCountChange)
    local itemId = GetItemId(bagId, slotIndex)
    -- Ultra Assistant's own moves (deposits, withdrawals by category, splits) are not someone else's
    local ownMove = visit and visit.currentMove
    if ownMove and ownMove.itemId == itemId then return end
    if stackCountChange < 0 then
        -- used up (crafted, turned in, ...): fewer to keep
        local kept = keptAfterWithdrawal[itemId]
        if kept then keptAfterWithdrawal[itemId] = kept + stackCountChange > 0 and kept + stackCountChange or nil end
        return
    end
    local interaction = GetInteractionType()
    if interaction ~= INTERACTION_BANK and interaction ~= INTERACTION_GUILDBANK then return end
    keptAfterWithdrawal[itemId] = (keptAfterWithdrawal[itemId] or 0) + stackCountChange
end

local function FindBackpackSource(itemId, missing, location)
    local bestSlot, bestStack
    Utils.ForEachSlot(BAG_BACKPACK, function(slotIndex)
        if GetItemId(BAG_BACKPACK, slotIndex) == itemId and CanDeposit(slotIndex, location) then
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

-- One move per step; the next step waits until the game reports the backpack change (or a timeout).
local RunNextMove

local function FinishVisit()
    if not visit or visit.isFinished then return end
    if GetSettings().chat.showMoves and visit.transferred > 0 then
        if visit.failed > 0 then
            Utils.Print(SI_ULTRAASSISTANT_BANKING_CHAT_SOME_FAILED, visit.failed)
        else
            Utils.Print(SI_ULTRAASSISTANT_BANKING_CHAT_ALL_TRANSFERRED)
        end
    end
    if visit.location == Banking.LOCATION_BANK and visit.moves > 0 and GetSettings().categories.stackBags then
        StackBag(BAG_BANK)
        StackBag(BAG_SUBSCRIBER_BANK)
        StackBag(BAG_BACKPACK)
    end
    Events.Cancel("BankingMoveCheck")
    visit.isFinished = true
end

local function GetIconLink(itemLink)
    return zo_iconTextFormat(GetItemLinkIcon(itemLink), 18, 18, itemLink)
end

-- Waits until the item has left its slot (move done), prints it, and starts the next move right away.
-- move: sourceBag, sourceSlot, originalStack, itemId, quantity, link, messageId (nil: no chat line, e.g. a split), place,
--       isRule (counts towards the item rule's amount)
local function WaitForMove(move)
    local originalStack = move.originalStack -- read before the move was requested
    visit.currentMove = move
    local startedAt = GetGameTimeMilliseconds()
    Events.Every("BankingMoveCheck", MOVE_CHECK_INTERVAL_MS, function()
        if not visit or visit.isFinished then return Events.Cancel("BankingMoveCheck") end
        local isDone = GetItemId(move.sourceBag, move.sourceSlot) ~= move.itemId
                or GetSlotStackSize(move.sourceBag, move.sourceSlot) <= originalStack - move.quantity
        if not isDone and GetGameTimeMilliseconds() - startedAt < MOVE_TIMEOUT_MS then return end
        Events.Cancel("BankingMoveCheck")
        visit.currentMove = nil
        if move.messageId then
            if isDone then
                visit.transferred = visit.transferred + 1
                if move.isRule then visit.moved[move.itemId] = (visit.moved[move.itemId] or 0) + move.quantity end
                if GetSettings().chat.showMoves then Utils.Print(move.messageId, move.quantity, GetIconLink(move.link), move.place) end
            else
                visit.failed = visit.failed + 1
                visit.skipped[move.sourceBag .. ":" .. move.sourceSlot] = true
                Utils.Print(SI_ULTRAASSISTANT_BANKING_CHAT_NOT_MOVED, GetIconLink(move.link), move.place)
            end
        end
        RunNextMove()
    end)
end

-- Next "deposit / withdraw everything of a category" move: { source bag, slot, target bags }
local function FindCategoryMove()
    local categories = GetSettings().categories
    if not categories.enabled then return end
    local depositMove, withdrawMove, storageBags
    if visit.location == Banking.LOCATION_BANK then
        depositMove, withdrawMove, storageBags = Banking.MOVE_DEPOSIT, Banking.MOVE_WITHDRAW, BANK_BAGS
    elseif visit.location == Banking.LOCATION_HOUSE then
        depositMove, withdrawMove, storageBags = Banking.MOVE_HOUSE_DEPOSIT, Banking.MOVE_HOUSE_WITHDRAW, visit.targetBags
    elseif visit.location == Banking.LOCATION_VAULT then
        depositMove, withdrawMove, storageBags = Banking.MOVE_VAULT_DEPOSIT, Banking.MOVE_VAULT_WITHDRAW, visit.targetBags
    elseif visit.location == Banking.LOCATION_GUILD and visit.guildId == categories.guildId then
        depositMove, storageBags = Banking.MOVE_GUILD_DEPOSIT, visit.targetBags
    else
        return
    end

    local rules = GetRules()
    local function Matches(bagId, slotIndex, wantedMove)
        local itemId = GetItemId(bagId, slotIndex)
        if itemId == 0 or rules[itemId] or visit.skipped[bagId .. ":" .. slotIndex] then return false end
        local category = GetCategoryOfSlot(bagId, slotIndex)
        return category ~= nil and categories.moves[category] == wantedMove
    end
    local found
    if visit.depositsPaused then depositMove = nil end -- crafting writs active: only withdrawals
    Utils.ForEachSlot(BAG_BACKPACK, function(slotIndex)
        if depositMove and Matches(BAG_BACKPACK, slotIndex, depositMove) and CanDeposit(slotIndex, visit.location)
                and GetDepositableCount(GetItemId(BAG_BACKPACK, slotIndex)) >= GetSlotStackSize(BAG_BACKPACK, slotIndex) then
            found = { BAG_BACKPACK, slotIndex, storageBags }
            return true
        end
    end)
    if found or not withdrawMove then return found end
    local withdrawProtection = visit.location == Banking.LOCATION_BANK and "IsPlayerBankWithdrawLocked" or "IsHouseBankWithdrawLocked"
    for _, bagId in ipairs(storageBags) do
        Utils.ForEachSlot(bagId, function(slotIndex)
            if Matches(bagId, slotIndex, withdrawMove) and not UA.FCOIS.IsLockedAt(withdrawProtection, bagId, slotIndex) then
                found = { bagId, slotIndex, { BAG_BACKPACK } }
                return true
            end
        end)
        if found then return found end
    end
end

local function AreItemRulesOnHere()
    local items = GetSettings().items
    return items.enabled and items[visit.location]
end

local function FindNextMove()
    if not AreItemRulesOnHere() or visit.depositsPaused then return end
    for itemId, rule in pairs(GetRules()) do
        local isHere = rule.location == visit.location and (visit.location ~= Banking.LOCATION_GUILD or rule.guildId == visit.guildId)
                and (rule.houseBag == nil or rule.houseBag == visit.targetBags[1]) -- a rule for one chest: only at that chest
        if isHere then
            if visit.startCounts[itemId] == nil then
                visit.startCounts[itemId] = CountInBags(rule.houseBag and { rule.houseBag } or visit.countBags, itemId)
            end
            local missing = zo_min(rule.amount - visit.startCounts[itemId] - (visit.moved[itemId] or 0), GetDepositableCount(itemId))
            if missing > 0 then
                local slotIndex, stack = FindBackpackSource(itemId, missing, visit.location)
                if slotIndex then return itemId, slotIndex, stack, zo_min(stack, missing) end
            end
        end
    end
end

RunNextMove = function()
    if not visit or visit.isFinished then return end
    if visit.moves >= MAX_MOVES_PER_VISIT then return FinishVisit() end

    local itemId, slotIndex, stack, quantity = FindNextMove()
    if not itemId then
        local categoryMove = FindCategoryMove()
        if not categoryMove then return FinishVisit() end
        local sourceBag, sourceSlot, targetBags = categoryMove[1], categoryMove[2], categoryMove[3]
        local movedItemId, movedStack = GetItemId(sourceBag, sourceSlot), GetSlotStackSize(sourceBag, sourceSlot)
        local move = { sourceBag = sourceBag, sourceSlot = sourceSlot, originalStack = movedStack, itemId = movedItemId, place = visit.name,
                       link = GetItemLink(sourceBag, sourceSlot, LINK_STYLE_BRACKETS),
                       messageId = sourceBag == BAG_BACKPACK and SI_ULTRAASSISTANT_BANKING_CHAT_DEPOSITED or SI_ULTRAASSISTANT_BANKING_CHAT_WITHDRAWN }
        if visit.location == Banking.LOCATION_GUILD then
            visit.skipped[sourceBag .. ":" .. sourceSlot] = true -- never tried twice (e.g. when the guild bank is full)
            Utils.TransferToGuildBank(sourceBag, sourceSlot)
            visit.moves = visit.moves + 1
            move.quantity = movedStack
            return WaitForMove(move)
        end
        local targetBag, targetSlot, movable = FindTargetSlot(targetBags, movedItemId, movedStack)
        if not targetBag then
            visit.skipped[sourceBag .. ":" .. sourceSlot] = true -- no room for it: try the next one
            return RunNextMove()
        end
        Utils.MoveItem(sourceBag, sourceSlot, targetBag, targetSlot, movable)
        visit.moves = visit.moves + 1
        move.quantity = movable
        return WaitForMove(move)
    end

    local move = { sourceBag = BAG_BACKPACK, sourceSlot = slotIndex, originalStack = stack, itemId = itemId, place = visit.name,
                   link = GetItemLink(BAG_BACKPACK, slotIndex, LINK_STYLE_BRACKETS), messageId = SI_ULTRAASSISTANT_BANKING_CHAT_DEPOSITED,
                   isRule = true }
    if visit.location == Banking.LOCATION_GUILD then
        if quantity < stack then
            -- guild banks only take whole stacks: split the wanted amount off first
            local emptySlot = FindFirstEmptySlotInBag(BAG_BACKPACK)
            if not emptySlot then
                Utils.Print(SI_ULTRAASSISTANT_BANKING_CHAT_NO_SPACE_TO_SPLIT)
                return FinishVisit()
            end
            Utils.MoveItem(BAG_BACKPACK, slotIndex, BAG_BACKPACK, emptySlot, quantity)
            move.messageId, move.isRule = nil, false -- only split off; the deposit itself comes next
        else
            Utils.TransferToGuildBank(BAG_BACKPACK, slotIndex)
        end
        move.quantity = quantity
    else
        local targetBag, targetSlot, movable = FindTargetSlot(visit.targetBags, itemId, quantity)
        if not targetBag then
            Utils.Print(SI_ULTRAASSISTANT_BANKING_CHAT_STORAGE_FULL, visit.name)
            return FinishVisit()
        end
        Utils.MoveItem(BAG_BACKPACK, slotIndex, targetBag, targetSlot, movable)
        move.quantity = movable
    end
    visit.moves = visit.moves + 1
    WaitForMove(move)
end

local function HasCraftingWrit()
    for questIndex = 1, MAX_JOURNAL_QUESTS do
        if IsValidQuestIndex(questIndex) and GetJournalQuestType(questIndex) == QUEST_TYPE_CRAFTING then return true end
    end
    return false
end

local function StartVisit(location, countBags, targetBags, name, guildId)
    visit = { location = location, countBags = countBags, targetBags = targetBags, name = name, guildId = guildId,
              moves = 0, transferred = 0, failed = 0, startCounts = {}, moved = {}, skipped = {},
              depositsPaused = GetSettings().pauseDuringWrits and HasCraftingWrit() }
    if visit.depositsPaused then Utils.Print(SI_ULTRAASSISTANT_BANKING_CHAT_PAUSED_FOR_WRITS) end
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
    -- the furnishing vault counts as house storage for IsHouseBankBag, so it is checked first
    if IsFurnitureVault(bankBag) then
        if (items.enabled and items.vault) or GetSettings().categories.enabled then
            StartVisit(Banking.LOCATION_VAULT, { BAG_FURNITURE_VAULT }, { BAG_FURNITURE_VAULT }, GetString(SI_ULTRAASSISTANT_BANKING_LOCATION_VAULT))
        end
        return
    end
    if IsHouseBankBag(bankBag) then
        if (items.enabled and items.house) or GetSettings().categories.enabled then
            StartVisit(Banking.LOCATION_HOUSE, HOUSE_BAGS, { bankBag }, GetString(SI_ULTRAASSISTANT_BANKING_LOCATION_HOUSE))
        end
        return
    end
    BalanceCurrencies()
    if (items.enabled and items.bank) or GetSettings().categories.enabled then
        StartVisit(Banking.LOCATION_BANK, BANK_BAGS, BANK_BAGS, GetString(SI_ULTRAASSISTANT_BANKING_LOCATION_BANK))
    end
end

local function OnGuildBankReady()
    local items = GetSettings().items
    local guildId = GetSelectedGuildBankId()
    if not guildId then return end
    if visit and visit.location == Banking.LOCATION_GUILD then EndVisit() end -- another guild was selected
    local categories = GetSettings().categories
    local hasCategoryWork = categories.enabled and categories.guildId == guildId
    if ((items.enabled and items.guild) or hasCategoryWork) and DoesPlayerHaveGuildPermission(guildId, GUILD_PERMISSION_BANK_DEPOSIT) then
        StartVisit(Banking.LOCATION_GUILD, { BAG_GUILDBANK }, { BAG_GUILDBANK }, zo_strformat(GetString(SI_ULTRAASSISTANT_BANKING_LOCATION_GUILD), GetGuildName(guildId)), guildId)
    else
        visit = { location = Banking.LOCATION_GUILD, guildId = guildId, moves = 0, transferred = 0, failed = 0,
                  startCounts = {}, moved = {}, skipped = {}, isFinished = true }
    end
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Destroy looted items above the rule's amount

local pendingSplits = {} -- [backpack slot] = { itemId, quantity }: excess split off a stack, to be destroyed when it arrives

-- An empty backpack slot that no other split is already going to (several splits can be on their way at once,
-- e.g. after deconstructing many items)
local function FindFreeSlotForSplit()
    for slotIndex = 0, GetBagSize(BAG_BACKPACK) - 1 do
        if GetItemId(BAG_BACKPACK, slotIndex) == 0 and not pendingSplits[slotIndex] then return slotIndex end
    end
end

-- Items in the backpack above a rule's amount that may be destroyed (not locked, not protected by FCO ItemSaver)
function Banking.GetBackpackExcess(itemId)
    local rule = GetRules()[itemId]
    if not rule or not rule.destroyExcess or not GetSettings().destroyExcess.enabled then return 0 end
    local excess = Banking.CountOwned(itemId, rule) - rule.amount
    if excess <= 0 then return 0 end
    local destroyable = 0
    Utils.ForEachSlot(BAG_BACKPACK, function(slotIndex)
        if GetItemId(BAG_BACKPACK, slotIndex) == itemId and not IsItemPlayerLocked(BAG_BACKPACK, slotIndex)
                and not UA.FCOIS.IsDestroyLocked(BAG_BACKPACK, slotIndex) then
            destroyable = destroyable + GetSlotStackSize(BAG_BACKPACK, slotIndex)
        end
    end)
    return zo_min(excess, destroyable)
end

-- Destroys what is in the backpack above the rule's amount, at most maxQuantity (nil: all of it): whole stacks,
-- smallest first; of the last stack only the part needed is split off and destroyed. Locked and FCO ItemSaver
-- protected items are kept.
function Banking.DestroyBackpackExcess(itemId, maxQuantity)
    local remaining = zo_min(Banking.GetBackpackExcess(itemId), maxQuantity or math.huge)
    if remaining <= 0 then return end
    local stacks = {}
    Utils.ForEachSlot(BAG_BACKPACK, function(slotIndex)
        if GetItemId(BAG_BACKPACK, slotIndex) == itemId and not IsItemPlayerLocked(BAG_BACKPACK, slotIndex)
                and not UA.FCOIS.IsDestroyLocked(BAG_BACKPACK, slotIndex) then
            stacks[#stacks + 1] = { slotIndex = slotIndex, size = GetSlotStackSize(BAG_BACKPACK, slotIndex) }
        end
    end)
    table.sort(stacks, function(a, b) return a.size < b.size end)
    for _, stack in ipairs(stacks) do
        if remaining <= 0 then return end
        if stack.size <= remaining then
            UA.Junk.DestroySlot(BAG_BACKPACK, stack.slotIndex)
            remaining = remaining - stack.size
        else
            local emptySlot = FindFreeSlotForSplit()
            if not emptySlot then
                Utils.Print(SI_ULTRAASSISTANT_BANKING_CHAT_NO_SPACE_TO_SPLIT)
                return
            end
            pendingSplits[emptySlot] = { itemId = itemId, quantity = remaining }
            Events.CallLater("BankingSplitTimeout_" .. emptySlot, 3000, function() pendingSplits[emptySlot] = nil end)
            Utils.MoveItem(BAG_BACKPACK, stack.slotIndex, BAG_BACKPACK, emptySlot, remaining)
            return
        end
    end
end

-- What deconstructing and refining at a crafting station gives counts like loot for "destroy above the amount"
-- (crafted items, e.g. for writs, are still never destroyed). Items can not be moved or destroyed reliably while a
-- station is in use, so the backpack is counted when the station opens and again when it closes; what was gained
-- in between is handled then. This does not depend on the game's inventory events during crafting.
local DECONSTRUCTION_RESULT_CATEGORIES = {
    blacksmithing = true, clothing = true, woodworking = true, jewelry = true, enchanting = true,
    styleMaterials = true, traitItems = true, furnishingMaterials = true,
}
local countsAtStationStart

local function IsDeconstructionResultRule(rule)
    return DECONSTRUCTION_RESULT_CATEGORIES[CATEGORY_BY_ITEM_TYPE[GetItemLinkItemType(rule.link)]] == true
end

local function OnCraftingStationOpened()
    countsAtStationStart = {}
    for itemId, rule in pairs(GetRules()) do
        if rule.destroyExcess and IsDeconstructionResultRule(rule) then
            countsAtStationStart[itemId] = Utils.CountItemId(BAG_BACKPACK, itemId)
        end
    end
end

local function OnCraftingStationClosed()
    if not countsAtStationStart then return end
    local gains = {}
    for itemId, before in pairs(countsAtStationStart) do
        local gained = Utils.CountItemId(BAG_BACKPACK, itemId) - before
        if gained > 0 then gains[#gains + 1] = { itemId = itemId, quantity = gained } end
    end
    countsAtStationStart = nil
    -- a moment later (the station is really closed), one item after the other (a split has to finish first)
    Events.CallLater("BankingStationGains", 500, function()
        Utils.RunQueue("BankingStationGains", gains, 500, function(gain)
            Banking.DestroyBackpackExcess(gain.itemId, gain.quantity)
        end)
    end)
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
    if stackCountChange <= 0 or visit then return end
    local itemId = GetItemId(bagId, slotIndex)
    if not GetRules()[itemId] then return end
    -- at a crafting station: handled when it closes (see above); bank, mail, stores: never
    if countsAtStationStart or UA.Junk.IsItemFromExcludedSource() then return end
    -- only up to what just came in: items you took out of a bank yourself (or an add-on did, e.g. for crafting
    -- writs) stay, even when the total is above the amount
    Banking.DestroyBackpackExcess(itemId, stackCountChange)
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Setup

function Banking.UpdateEventRegistrations()
    local settings = GetSettings()
    Events.Register("BankingOpenBank", EVENT_OPEN_BANK, OnOpenBank)
    Events.Register("BankingCloseBank", EVENT_CLOSE_BANK, EndVisit)
    Events.SetRegistered((settings.items.enabled and settings.items.guild) or settings.categories.enabled,
            "BankingGuildBankReady", EVENT_GUILD_BANK_ITEMS_READY, OnGuildBankReady)
    Events.Register("BankingCloseGuildBank", EVENT_CLOSE_GUILD_BANK, EndVisit)
    -- no "is new item" filter: looting onto an existing stack can push the item over its amount too
    Events.SetRegistered(settings.destroyExcess.enabled, "BankingDestroyExcess", EVENT_INVENTORY_SINGLE_SLOT_UPDATE, OnBackpackSlotChanged,
            REGISTER_FILTER_BAG_ID, BAG_BACKPACK,
            REGISTER_FILTER_INVENTORY_UPDATE_REASON, INVENTORY_UPDATE_REASON_DEFAULT)
    -- items taken out of a bank by you or another add-on are not put back (see keptAfterWithdrawal)
    Events.Register("BankingWithdrawWatch", EVENT_INVENTORY_SINGLE_SLOT_UPDATE, OnBackpackChangedAtBank,
            REGISTER_FILTER_BAG_ID, BAG_BACKPACK,
            REGISTER_FILTER_INVENTORY_UPDATE_REASON, INVENTORY_UPDATE_REASON_DEFAULT)
    Events.SetRegistered(settings.destroyExcess.enabled, "BankingStationOpened", EVENT_CRAFTING_STATION_INTERACT, OnCraftingStationOpened)
    Events.SetRegistered(settings.destroyExcess.enabled, "BankingStationClosed", EVENT_END_CRAFTING_STATION_INTERACT,
            OnCraftingStationClosed)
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
        Menu.Header(SI_ULTRAASSISTANT_BANKING_HEADER_GENERAL),
        bind.Checkbox(nil, "pauseDuringWrits", SI_ULTRAASSISTANT_BANKING_PAUSE_WRITS, SI_ULTRAASSISTANT_BANKING_PAUSE_WRITS_TOOLTIP),
        Menu.Header(SI_ULTRAASSISTANT_BANKING_HEADER_RULES),
        Menu.Description(SI_ULTRAASSISTANT_BANKING_RULES_DESCRIPTION),
        bind.Checkbox("items", "enabled", SI_ULTRAASSISTANT_BANKING_RULES_ENABLED, nil, updateEvents),
        bind.Checkbox("items", "bank", SI_ULTRAASSISTANT_BANKING_RULES_BANK, nil, itemsOff),
        bind.Checkbox("items", "house", SI_ULTRAASSISTANT_BANKING_RULES_HOUSE, nil, itemsOff),
        bind.Checkbox("items", "vault", SI_ULTRAASSISTANT_BANKING_RULES_VAULT, SI_ULTRAASSISTANT_BANKING_RULES_VAULT_TOOLTIP, itemsOff),
        bind.Checkbox("items", "guild", SI_ULTRAASSISTANT_BANKING_RULES_GUILD, SI_ULTRAASSISTANT_BANKING_RULES_GUILD_TOOLTIP, itemsOff),
        { type = "button", name = GetString(SI_ULTRAASSISTANT_RULES_OPEN), func = function() UA.RulesWindow.Show(UA.RulesWindow.TAB_BANKING) end, width = "half" },
        { type = "button", name = GetString(SI_ULTRAASSISTANT_BANKING_RULES_CLEAR), func = Banking.ClearRules, isDangerous = true,
          warning = GetString(SI_ULTRAASSISTANT_BANKING_RULES_CLEAR_WARNING), width = "half" },

        Menu.Header(SI_ULTRAASSISTANT_BANKING_HEADER_DESTROY),
        Menu.Description(SI_ULTRAASSISTANT_BANKING_DESTROY_DESCRIPTION),
        bind.Checkbox("destroyExcess", "enabled", SI_ULTRAASSISTANT_BANKING_DESTROY_ENABLED, nil,
                { onChange = Banking.UpdateEventRegistrations, warningId = SI_ULTRAASSISTANT_JUNK_DESTROY_WARNING }),

        Menu.Header(SI_ULTRAASSISTANT_BANKING_HEADER_CATEGORIES),
        Menu.Description(SI_ULTRAASSISTANT_BANKING_CATEGORIES_DESCRIPTION),
        bind.Checkbox("categories", "enabled", SI_ULTRAASSISTANT_BANKING_CATEGORIES_ENABLED, nil, updateEvents),
        bind.Checkbox("categories", "stackBags", SI_ULTRAASSISTANT_BANKING_CATEGORIES_STACK, nil, { disabledBy = "categories" }),
        "CATEGORY_DROPDOWNS",

        Menu.Header(SI_ULTRAASSISTANT_BANKING_HEADER_CURRENCIES),
        Menu.Description(SI_ULTRAASSISTANT_BANKING_CURRENCIES_DESCRIPTION),
        bind.Checkbox("currencies", "enabled", SI_ULTRAASSISTANT_BANKING_CURRENCIES_ENABLED),
    }
    -- the category dropdowns go where the placeholder is
    for index, control in ipairs(list) do
        if control == "CATEGORY_DROPDOWNS" then
            table.remove(list, index)
            local names = { GetString(SI_ULTRAASSISTANT_BANKING_MOVE_NONE), GetString(SI_ULTRAASSISTANT_BANKING_MOVE_DEPOSIT),
                            GetString(SI_ULTRAASSISTANT_BANKING_MOVE_WITHDRAW), GetString(SI_ULTRAASSISTANT_BANKING_MOVE_HOUSE_DEPOSIT),
                            GetString(SI_ULTRAASSISTANT_BANKING_MOVE_HOUSE_WITHDRAW), GetString(SI_ULTRAASSISTANT_BANKING_MOVE_GUILD_DEPOSIT) }
            local values = { Banking.MOVE_NONE, Banking.MOVE_DEPOSIT, Banking.MOVE_WITHDRAW, Banking.MOVE_HOUSE_DEPOSIT,
                             Banking.MOVE_HOUSE_WITHDRAW, Banking.MOVE_GUILD_DEPOSIT }
            local guildNames, guildIds = { GetString(SI_ULTRAASSISTANT_BANKING_NO_GUILD) }, { 0 }
            for guildIndex = 1, GetNumGuilds() do
                guildNames[#guildNames + 1] = GetGuildName(GetGuildId(guildIndex))
                guildIds[#guildIds + 1] = GetGuildId(guildIndex)
            end
            table.insert(list, index, bind.Dropdown("categories", "guildId", SI_ULTRAASSISTANT_BANKING_CATEGORIES_GUILD,
                    SI_ULTRAASSISTANT_BANKING_CATEGORIES_GUILD_TOOLTIP, guildNames, guildIds,
                    { disabledBy = "categories", onChange = Banking.UpdateEventRegistrations }))
            index = index + 1
            -- furnishings can also go into / come out of the furnishing vault
            local furnishingNames, furnishingValues = ZO_ShallowTableCopy(names), ZO_ShallowTableCopy(values)
            furnishingNames[#furnishingNames + 1] = GetString(SI_ULTRAASSISTANT_BANKING_MOVE_VAULT_DEPOSIT)
            furnishingNames[#furnishingNames + 1] = GetString(SI_ULTRAASSISTANT_BANKING_MOVE_VAULT_WITHDRAW)
            furnishingValues[#furnishingValues + 1] = Banking.MOVE_VAULT_DEPOSIT
            furnishingValues[#furnishingValues + 1] = Banking.MOVE_VAULT_WITHDRAW
            for offset, category in ipairs(Banking.CATEGORIES) do
                local isFurnishings = category[1] == "furnishings"
                local control = {
                    type = "dropdown", name = GetString(category[2]),
                    choices = isFurnishings and furnishingNames or names,
                    choicesValues = isFurnishings and furnishingValues or values,
                    getFunc = function() return GetSettings().categories.moves[category[1]] or Banking.MOVE_NONE end,
                    setFunc = function(value) GetSettings().categories.moves[category[1]] = value ~= Banking.MOVE_NONE and value or nil end,
                    default = Banking.MOVE_NONE,
                    disabled = function() return not GetSettings().categories.enabled end,
                    width = "full",
                }
                table.insert(list, index + offset - 1, control)
            end
            break
        end
    end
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
