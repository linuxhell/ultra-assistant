local UA = UltraAssistant
local Utils, Events, ItemKinds = UA.Utils, UA.Events, UA.ItemKinds

-- Junk
--   marks new items that are not stolen as junk by rules (stolen items: see Stolen.lua), keeps the permanent junk
--   list, handles companion items, protects quest items, sells junk at merchants, and can destroy junk instead of
--   marking it. The rule engine (Junk.Evaluate) covers stolen items too, with the Stolen module's settings.
local QUALITY_OFF = -1

local Junk = UA:RegisterModule({
    name = "Junk",
    defaults = {
        rules = {
            enabled = true,
            trash = true,
            treasures = false,
            lures = false,
            sellToMerchant = true,
            gear = { weapons = ItemKinds.NewGrid(), armor = ItemKinds.NewGrid(), jewelry = ItemKinds.NewGrid() },
            ornate = false,
            intricate = false,
            glyphs = QUALITY_OFF,
            keepSets = true,
            keepResearchable = true,
            keepUncollectedSetPieces = true,
        },
        questProtection = {
            nibblesAndBits = false, morselsAndPecks = false, matterOfLeisure = false, matterOfRespect = false,
            matterOfTributes = false, covetousCountess = false, rareFish = true,
        },
        companion = { action = "none", quality = ITEM_DISPLAY_QUALITY_MAGIC },
        permanent = { enabled = true, items = {} }, -- items: [itemId] = item link
        sell = { merchant = true },
        destroy = { enabled = false, maxValue = 0, maxQuality = ITEM_DISPLAY_QUALITY_NORMAL },
        keys = { destroyMaxQuality = ITEM_DISPLAY_QUALITY_NORMAL },
        chat = { showMarked = true },
    },
})

Junk.ACTION_NONE = "none"
Junk.ACTION_JUNK = "junk"
Junk.ACTION_DESTROY = "destroy"

local SELL_DELAY_MS = 150
local GEAR_KIND = { weapon = "weapons", armor = "armor", jewelry = "jewelry" }
local IS_GLYPH = {}
for _, itemType in ipairs({ ITEMTYPE_GLYPH_ARMOR, ITEMTYPE_GLYPH_JEWELRY, ITEMTYPE_GLYPH_WEAPON }) do IS_GLYPH[itemType] = true end

local function GetSettings()
    return UA.settings.Junk
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Rules (no game calls in here; the facts about the item are collected by Junk.GetItemFacts)

local function IsUpToQuality(quality, threshold)
    return threshold ~= QUALITY_OFF and quality <= threshold
end

-- Exceptions that keep weapons, armor and jewelry from being marked, sold or destroyed (stolen or not)
function Junk.IsGearKept(item, rules)
    return (item.isUncollectedSetPiece and rules.keepUncollectedSetPieces)
            or (item.isSet and rules.keepSets)
            or (item.traitInformation == ITEM_TRAIT_INFORMATION_CAN_BE_RESEARCHED and rules.keepResearchable)
end

-- Gear rules of one group of settings (not stolen: Junk.rules; stolen: Stolen settings): grid, ornate, intricate
function Junk.MatchesGearRules(item, group, rules)
    if Junk.IsGearKept(item, rules) then return false end
    if item.traitInformation == ITEM_TRAIT_INFORMATION_ORNATE and group.ornate then return true end
    if item.traitInformation == ITEM_TRAIT_INFORMATION_INTRICATE and group.intricate then return true end
    return ItemKinds.MatchesGrid(item, group.gear[GEAR_KIND[item.gearType]])
end

local function IsJunkByRules(item, rules)
    if item.itemType == ITEMTYPE_TRASH then return rules.trash end
    if item.itemType == ITEMTYPE_TREASURE then return rules.treasures end
    if item.itemType == ITEMTYPE_LURE then return rules.lures end
    if item.gearType then return Junk.MatchesGearRules(item, rules, rules) end
    if IS_GLYPH[item.itemType] then return IsUpToQuality(item.quality, rules.glyphs) end
    return rules.sellToMerchant and item.isSellToMerchant
end

-- The player chose "Destroy" for this kind of stolen item (Stolen items section)
local function IsStolenDestroyChosen(item, settings, stolenSettings)
    return item.isStolen and settings.rules.enabled
            and UA.Stolen.GetAction(item, stolenSettings, settings.rules) == UA.Stolen.ACTION_DESTROY
end

-- "Destroy cheap junk": should this item, marked as junk (by a rule, the permanent list, by hand or by another
-- add-on), be destroyed? Value = merchant price of the whole stack, as the inventory shows it.
function Junk.ShouldDestroyJunk(item, settings, stolenSettings)
    if item.kind == nil or item.isCrown or ItemKinds.LAUNDER_ONLY[item.kind] or item.isLocked or item.isProtected then return false end
    if item.isCompanion then return false end -- "Mark as junk" keeps them for selling; "Destroy" is a choice of its own
    if ItemKinds.IsQuestProtected(item, settings.questProtection) then return false end
    if item.isStolen and not stolenSettings.enabled then return false end
    -- the choice for this kind of stolen item counts for junk too, whatever marked it, without the price limits
    if IsStolenDestroyChosen(item, settings, stolenSettings) then return true end
    local destroy = item.isStolen and stolenSettings.destroy or settings.destroy
    return destroy.enabled and item.sellValue <= destroy.maxValue and item.quality <= destroy.maxQuality
end

-- Check regular gear rules only for plain clothing or gear headed
-- for laundering. A separate stolen limit, when enabled, takes precedence.
local function ShouldDestroyStolenGear(item, settings, stolen, action)
    if not stolen.enabled or not item.gearType or item.isSet or item.hasTrait
            or item.isUncollectedSetPiece or Junk.IsGearKept(item, settings.rules) then return false end
    if item.isCivilianClothing then
        if not stolen.useClothingRules then return false end
    elseif not stolen.useNormalGearRules or action ~= UA.Stolen.ACTION_LAUNDER
            or not item.canMarkGear then
        return false
    end
    local limits = stolen.destroy.enabled and stolen.destroy or settings.destroy
    if not limits.enabled or item.sellValue > limits.maxValue or item.quality > limits.maxQuality then return false end
    local grid = settings.rules.gear[GEAR_KIND[item.gearType]]
    -- The grid starts at white. Gray gear still uses its actual quality for the limit.
    return ItemKinds.MatchesGrid(item, grid,
            item.quality == ITEM_DISPLAY_QUALITY_TRASH and ITEM_DISPLAY_QUALITY_NORMAL or item.quality)
end

-- item: facts from Junk.GetItemFacts. settings: Junk settings. stolenSettings: Stolen settings.
-- Returns Junk.ACTION_JUNK, Junk.ACTION_DESTROY or nil.
function Junk.Evaluate(item, settings, stolenSettings)
    local isListed = item.isPermanentJunk and settings.permanent.enabled
    if item.kind == nil or item.isCrown then return nil end -- items that are never touched (Wabbajack, Crown Store items)
    if ItemKinds.LAUNDER_ONLY[item.kind] then return nil end -- e.g. Wondrous Nowhere Keys: at most laundered
    if item.isCrafted or item.isLocked or item.isProtected then return nil end
    -- items taken from the bank, mail or guild store, or bought: only the player's own permanent junk list applies
    if item.isFromExcludedSource and not isListed then return nil end

    if item.isCompanion then
        local companion = settings.companion
        if companion.action ~= Junk.ACTION_NONE and item.quality <= companion.quality then
            return companion.action
        end
        return isListed and Junk.ACTION_JUNK or nil
    end
    if isListed then
        return Junk.ShouldDestroyJunk(item, settings, stolenSettings) and Junk.ACTION_DESTROY or Junk.ACTION_JUNK
    end
    if item.isResearchReserved then return nil end -- waits for its research (Trait research section)
    if not settings.rules.enabled then return nil end
    if ItemKinds.IsQuestProtected(item, settings.questProtection) then return nil end

    local destroy
    if item.isStolen then
        local action = UA.Stolen.GetAction(item, stolenSettings, settings.rules)
        if ShouldDestroyStolenGear(item, settings, stolenSettings, action) then return Junk.ACTION_DESTROY, true end
        if action == UA.Stolen.ACTION_DESTROY then return Junk.ACTION_DESTROY end
        if action ~= UA.Stolen.ACTION_SELL then return nil end
        destroy = stolenSettings.destroy
    else
        if not IsJunkByRules(item, settings.rules) then return nil end
        destroy = settings.destroy
    end

    if destroy.enabled and item.sellValue <= destroy.maxValue and item.quality <= destroy.maxQuality then
        return Junk.ACTION_DESTROY
    end
    return Junk.ACTION_JUNK
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Facts about an item in a bag

local function GetGearType(itemType, itemLink)
    if itemType == ITEMTYPE_WEAPON then return "weapon" end
    if itemType == ITEMTYPE_ARMOR then
        local equipType = GetItemLinkEquipType(itemLink)
        if equipType == EQUIP_TYPE_NECK or equipType == EQUIP_TYPE_RING then return "jewelry" end
        return "armor"
    end
end

-- Items the player moves in from the bank, mail, guild store or a crafting station, or buys, are not "found" items.
function Junk.IsItemFromExcludedSource()
    local interaction = GetInteractionType()
    return interaction == INTERACTION_BANK or interaction == INTERACTION_GUILDBANK or interaction == INTERACTION_TRADINGHOUSE
            or interaction == INTERACTION_VENDOR or interaction == INTERACTION_CRAFT
            or SCENE_MANAGER:IsShowing("mailInbox") or SCENE_MANAGER:IsShowing("mailGamepad")
end

function Junk.GetItemFacts(bagId, slotIndex)
    local itemLink = Utils.GetItemLink(bagId, slotIndex)
    local itemType, specializedItemType = GetItemType(bagId, slotIndex)
    local itemId = GetItemId(bagId, slotIndex)
    local hasSet = GetItemLinkSetInfo(itemLink)
    local item = {
        itemId = itemId,
        itemType = itemType,
        specializedItemType = specializedItemType,
        gearType = GetGearType(itemType, itemLink),
        hasTrait = GetItemLinkTraitInfo(itemLink) ~= ITEM_TRAIT_TYPE_NONE,
        traitInformation = GetItemTraitInformation(bagId, slotIndex),
        quality = GetItemLinkDisplayQuality(itemLink),
        isStolen = IsItemStolen(bagId, slotIndex),
        isSet = hasSet,
        isCrafted = IsItemLinkCrafted(itemLink),
        isLocked = IsItemPlayerLocked(bagId, slotIndex),
        isCrown = Junk.IsCrownItem(bagId, slotIndex),
        isProtected = UA.FCOIS.IsSellLocked(bagId, slotIndex),
        isCompanion = GetItemLinkActorCategory(itemLink) == GAMEPLAY_ACTOR_CATEGORY_COMPANION,
        isUncollectedSetPiece = IsItemLinkSetCollectionPiece(itemLink) and not IsItemSetCollectionPieceUnlocked(GetItemLinkItemId(itemLink)),
        isPermanentJunk = GetSettings().permanent.items[itemId] ~= nil,
        isSellToMerchant = GetItemLinkSellInformation(itemLink) == ITEM_SELL_INFORMATION_PRIORITY_SELL,
        sellValue = GetItemSellValueWithBonuses(bagId, slotIndex) * GetSlotStackSize(bagId, slotIndex),
        isFromExcludedSource = Junk.IsItemFromExcludedSource(),
        treasureTypes = itemType == ITEMTYPE_TREASURE and ItemKinds.GetTreasureTypes(itemLink) or nil,
    }
    if item.isStolen and item.gearType then
        item.canMarkGear = CanItemBeMarkedAsJunk(bagId, slotIndex)
    end
    if item.isStolen and item.gearType == "armor" then
        item.isCivilianClothing = ItemKinds.IsCivilianClothing(itemType, GetItemLinkArmorType(itemLink),
                GetItemLinkEquipType(itemLink)) and item.canMarkGear
    end
    item.kind = ItemKinds.GetKind(item)
    item.isResearchReserved = item.gearType ~= nil and UA.Research.IsReserved(bagId, slotIndex)
    return item, itemLink
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Inspect the actual backpack copy without changing its state.
function Junk.PrintStatus(itemId)
    local found = false
    Utils.ForEachSlot(BAG_BACKPACK, function(slot)
        if GetItemId(BAG_BACKPACK, slot) ~= itemId then return end
        found = true
        local item, link = Junk.GetItemFacts(BAG_BACKPACK, slot)
        local action = Junk.Evaluate(item, GetSettings(), UA.settings.Stolen)
        if not action and item.isStolen and UA.Stolen.GetAction(item, UA.settings.Stolen, GetSettings().rules) == "launder" then
            action = "launder"
        end
        if action == Junk.ACTION_DESTROY and UA.FCOIS.IsDestroyLocked(BAG_BACKPACK, slot) then action = "protected" end
        Utils.PrintAlways(SI_ULTRAASSISTANT_JUNK_STATUS, link, item.kind or "unknown", item.quality, item.sellValue,
                tostring(item.isStolen), tostring(item.hasTrait), tostring(item.isSet), action or "keep")
    end)
    if not found then Utils.PrintAlways(SI_ULTRAASSISTANT_JUNK_NOT_FOUND, itemId) end
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Companion junk
-- The game has no junk flag for companion items (its own "Mark as junk" entry is missing for them too), so Ultra
-- Assistant remembers the copies itself, per character. The inventory shows them on the Junk tab, and they are sold
-- together with the other junk.

local function GetCompanionJunk()
    local data = UA.characterData
    data.companionJunk = data.companionJunk or {}
    return data.companionJunk
end

function Junk.IsCompanionItem(bagId, slotIndex)
    return GetItemActorCategory(bagId, slotIndex) == GAMEPLAY_ACTOR_CATEGORY_COMPANION
end

function Junk.IsCompanionJunk(bagId, slotIndex)
    if bagId ~= BAG_BACKPACK or next(GetCompanionJunk()) == nil then return false end
    if GetItemId(bagId, slotIndex) == 0 or not Junk.IsCompanionItem(bagId, slotIndex) then return false end
    local key = Utils.GetUniqueKey(bagId, slotIndex)
    return key ~= nil and GetCompanionJunk()[key] == true
end

-- Junk of any kind: the game's own flag or companion junk
function Junk.IsJunk(bagId, slotIndex)
    return IsItemJunk(bagId, slotIndex) or Junk.IsCompanionJunk(bagId, slotIndex)
end

local function RefreshBackpackList()
    if PLAYER_INVENTORY then PLAYER_INVENTORY:UpdateList(INVENTORY_BACKPACK) end
end

function Junk.SetCompanionJunk(slotIndex, isJunk)
    local key = Utils.GetUniqueKey(BAG_BACKPACK, slotIndex)
    if not key or not Junk.IsCompanionItem(BAG_BACKPACK, slotIndex) then return false end
    GetCompanionJunk()[key] = isJunk and true or nil
    local slotData = SHARED_INVENTORY:GenerateSingleSlotData(BAG_BACKPACK, slotIndex)
    if slotData then slotData.isJunk = isJunk end
    RefreshBackpackList()
    return true
end

-- A copy that left the backpack (equipped by a companion, banked, sold) is no junk any more when it comes back.
local function ForgetMissingCompanionJunk()
    local companionJunk, present = GetCompanionJunk(), {}
    Utils.ForEachSlot(BAG_BACKPACK, function(slotIndex)
        local key = GetItemId(BAG_BACKPACK, slotIndex) ~= 0 and Utils.GetUniqueKey(BAG_BACKPACK, slotIndex)
        if key then present[key] = true end
    end)
    for key in pairs(companionJunk) do
        if not present[key] then companionJunk[key] = nil end
    end
end

-- The game rebuilds the data of a slot after every change; its Junk tab only looks at slotData.isJunk.
local function HookCompanionJunkTab()
    SecurePostHook(SHARED_INVENTORY, "HandleSlotCreationOrUpdate", function(_, bagCache, bagId, slotIndex)
        local slotData = bagId == BAG_BACKPACK and bagCache[slotIndex]
        if slotData and Junk.IsCompanionJunk(bagId, slotIndex) then slotData.isJunk = true end
    end)
end

-- Actions

local function MarkAsJunk(bagId, slotIndex, itemLink)
    if Junk.IsCompanionItem(bagId, slotIndex) then
        if bagId ~= BAG_BACKPACK or Junk.IsCompanionJunk(bagId, slotIndex) or UA.FCOIS.IsSellLocked(bagId, slotIndex)
                or IsItemPlayerLocked(bagId, slotIndex) then return end
        if Junk.SetCompanionJunk(slotIndex, true) and GetSettings().chat.showMarked then
            Utils.Print(SI_ULTRAASSISTANT_JUNK_CHAT_MARKED, itemLink)
        end
        return
    end
    if IsItemJunk(bagId, slotIndex) or not CanItemBeMarkedAsJunk(bagId, slotIndex) then return end
    SetItemIsJunk(bagId, slotIndex, true)
    if GetSettings().chat.showMarked then
        Utils.Print(SI_ULTRAASSISTANT_JUNK_CHAT_MARKED, itemLink)
    end
end

-- Button in the settings: the companion rule for what is in the backpack already ("New companion items" skips it)
function Junk.MarkCompanionItemsInBackpack()
    if GetSettings().companion.action ~= Junk.ACTION_JUNK then return end
    Utils.ForEachSlot(BAG_BACKPACK, function(slotIndex)
        if GetItemId(BAG_BACKPACK, slotIndex) == 0 or not Junk.IsCompanionItem(BAG_BACKPACK, slotIndex) then return end
        local item, link = Junk.GetItemFacts(BAG_BACKPACK, slotIndex)
        if Junk.Evaluate(item, GetSettings(), UA.settings.Stolen) == Junk.ACTION_JUNK then MarkAsJunk(BAG_BACKPACK, slotIndex, link) end
    end)
end

-- Destroys a whole slot unless the item is locked or protected by FCO ItemSaver. Returns true when destroyed.
-- Crown Store and crown crate items (bought with crowns) are never marked as junk or destroyed by Ultra Assistant
function Junk.IsCrownItem(bagId, slotIndex)
    return IsItemFromCrownStore(bagId, slotIndex) or IsItemFromCrownCrate(bagId, slotIndex)
end

local lastDestroySlot, lastDestroyTime -- DestroyItem is asynchronous: two rules must not destroy one slot twice

function Junk.DestroySlot(bagId, slotIndex)
    if IsItemPlayerLocked(bagId, slotIndex) or UA.FCOIS.IsDestroyLocked(bagId, slotIndex) or Junk.IsCrownItem(bagId, slotIndex) then
        return false
    end
    local itemLink = Utils.GetItemLink(bagId, slotIndex)
    local quantity = GetSlotStackSize(bagId, slotIndex)
    if bagId == BAG_BACKPACK then lastDestroySlot, lastDestroyTime = slotIndex, GetFrameTimeMilliseconds() end
    DestroyItem(bagId, slotIndex)
    if bagId == BAG_BACKPACK then
        Utils.Print(SI_ULTRAASSISTANT_JUNK_CHAT_DESTROYED, quantity, itemLink)
    else
        Utils.Print(SI_ULTRAASSISTANT_JUNK_CHAT_STORAGE_REQUEST, quantity, itemLink)
    end
    return true
end

-- Starter clothes may already be in the backpack or arrive as a gear swap
-- without the new-item flag. Only revisit explicitly listed armor here.
local function MarkListedArmor(slotIndex)
    local permanent = GetSettings().permanent
    if not permanent.enabled or not permanent.items[GetItemId(BAG_BACKPACK, slotIndex)] then return end
    if GetItemType(BAG_BACKPACK, slotIndex) ~= ITEMTYPE_ARMOR or IsItemJunk(BAG_BACKPACK, slotIndex) then return end
    local item, link = Junk.GetItemFacts(BAG_BACKPACK, slotIndex)
    if not item.isCompanion and Junk.Evaluate(item, GetSettings(), UA.settings.Stolen) then
        MarkAsJunk(BAG_BACKPACK, slotIndex, link)
    end
end

-- Only the gear-grid path marks before destruction. Do not mark a protected
-- piece for sale or destroy a replacement if a slot changes during marking.
local function MarkAndDestroyGear(slot, link)
    if UA.FCOIS.IsDestroyLocked(BAG_BACKPACK, slot) then return end
    MarkAsJunk(BAG_BACKPACK, slot, link)
    if GetItemId(BAG_BACKPACK, slot) == 0 or Utils.GetItemLink(BAG_BACKPACK, slot) ~= link
            or not IsItemStolen(BAG_BACKPACK, slot) or UA.FCOIS.IsSellLocked(BAG_BACKPACK, slot) then return end
    Junk.DestroySlot(BAG_BACKPACK, slot)
end

-- Recheck a single existing item, both when opening the menu and on click.
function Junk.StolenGearCandidate(slot)
    if not IsItemStolen(BAG_BACKPACK, slot) or UA.FCOIS.IsDestroyLocked(BAG_BACKPACK, slot) then return end
    local item, link = Junk.GetItemFacts(BAG_BACKPACK, slot)
    local _, matched = Junk.Evaluate(item, GetSettings(), UA.settings.Stolen)
    if matched then return link end
end

function Junk.ApplyStolenGearRule(slot, link)
    if link and Junk.StolenGearCandidate(slot) == link then MarkAndDestroyGear(slot, link) end
end

local function OnInventoryUpdate(_, bagId, slotIndex, isNew, _, _, stackChange)
    UA.Research.Invalidate()
    if next(GetCompanionJunk()) then Events.CallLater("JunkCompanionForget", 1000, ForgetMissingCompanionJunk) end
    -- the slot can already be empty again, e.g. when Banking destroyed the item above a rule's amount first
    if GetItemId(bagId, slotIndex) == 0 then return end
    -- Manual theft and auto-loot can both merge into a stolen stack.
    -- Never treat a junk toggle, a loss or a legal stack increase as theft.
    if not isNew and not (stackChange and stackChange > 0 and IsItemStolen(bagId, slotIndex)) then
        return MarkListedArmor(slotIndex)
    end
    local item, itemLink = Junk.GetItemFacts(bagId, slotIndex)
    local action, matchedGear = Junk.Evaluate(item, GetSettings(), UA.settings.Stolen)
    if matchedGear then
        MarkAndDestroyGear(slotIndex, itemLink)
    elseif action == Junk.ACTION_JUNK then
        MarkAsJunk(bagId, slotIndex, itemLink)
    elseif action == Junk.ACTION_DESTROY then
        Junk.DestroySlot(bagId, slotIndex)
    end
end

-- Junk in the backpack that is cheap enough: destroyed, also when it was marked by hand or got more in its stack.
-- Not while a store, bank, mail or guild store is open (selling there must not be disturbed).
local function DestroyIfCheapJunk(bagId, slotIndex)
    if not IsItemJunk(bagId, slotIndex) or Junk.IsItemFromExcludedSource() then return end
    if lastDestroySlot == slotIndex and lastDestroyTime == GetFrameTimeMilliseconds() then return end -- just requested
    local item = Junk.GetItemFacts(bagId, slotIndex)
    if Junk.ShouldDestroyJunk(item, GetSettings(), UA.settings.Stolen) then Junk.DestroySlot(bagId, slotIndex) end
end

local function OnBackpackSlotChanged(_, bagId, slotIndex)
    if GetItemId(bagId, slotIndex) == 0 then return end
    DestroyIfCheapJunk(bagId, slotIndex)
end

-- The whole backpack, one item every 100 ms: after logging in and when the destroy settings change
function Junk.DestroyCheapJunk()
    local slots = {}
    Utils.ForEachSlot(BAG_BACKPACK, function(slotIndex)
        if IsItemJunk(BAG_BACKPACK, slotIndex) then slots[#slots + 1] = slotIndex end
    end)
    Utils.RunQueue("JunkDestroyCheap", slots, 100, function(slotIndex)
        if GetItemId(BAG_BACKPACK, slotIndex) ~= 0 then DestroyIfCheapJunk(BAG_BACKPACK, slotIndex) end
    end)
end

-- After a settings change, once the slider has stopped moving
function Junk.DestroyCheapJunkSoon()
    Junk.UpdateEventRegistrations()
    Events.CallLater("JunkDestroyCheapSoon", 1500, Junk.DestroyCheapJunk)
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Permanent junk

local function MarkAllStacksOf(itemId)
    Utils.ForEachSlot(BAG_BACKPACK, function(slotIndex)
        if GetItemId(BAG_BACKPACK, slotIndex) == itemId then
            if GetItemType(BAG_BACKPACK, slotIndex) == ITEMTYPE_ARMOR then
                MarkListedArmor(slotIndex)
            else
                MarkAsJunk(BAG_BACKPACK, slotIndex, Utils.GetItemLink(BAG_BACKPACK, slotIndex))
            end
        end
    end)
end

function Junk.IsPermanentJunk(bagId, slotIndex)
    return GetSettings().permanent.items[GetItemId(bagId, slotIndex)] ~= nil
end

-- Adds the item to the list (and marks it everywhere in the backpack), or removes it again.
function Junk.RemovePermanentJunk(itemId)
    local items = GetSettings().permanent.items
    local itemLink = items[itemId]
    if not itemLink then return end
    items[itemId] = nil
    Utils.PrintAlways(SI_ULTRAASSISTANT_JUNK_CHAT_PERMANENT_REMOVED, itemLink)
    UA.FireRulesChanged()
end

function Junk.TogglePermanentJunk(bagId, slotIndex)
    local itemId = GetItemId(bagId, slotIndex)
    if itemId == 0 then return end
    local items = GetSettings().permanent.items
    if items[itemId] then
        Junk.RemovePermanentJunk(itemId)
    else
        local itemLink = GetItemLink(bagId, slotIndex, LINK_STYLE_DEFAULT)
        items[itemId] = itemLink
        Utils.PrintAlways(SI_ULTRAASSISTANT_JUNK_CHAT_PERMANENT_ADDED, itemLink)
        MarkAllStacksOf(itemId)
        UA.FireRulesChanged()
    end
end

function Junk.ClearPermanentJunkList()
    ZO_ClearTable(GetSettings().permanent.items)
    Utils.PrintAlways(SI_ULTRAASSISTANT_JUNK_CHAT_PERMANENT_CLEARED)
    UA.FireRulesChanged()
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Key bindings (item under the mouse cursor)

local function GetItemUnderMouse()
    local bagId, slotIndex = Utils.GetBagAndSlotUnderMouse()
    if bagId and GetItemId(bagId, slotIndex) ~= 0 then return bagId, slotIndex end
end

function Junk.TogglePermanentJunkUnderMouse()
    local bagId, slotIndex = GetItemUnderMouse()
    if bagId then Junk.TogglePermanentJunk(bagId, slotIndex) end
end

-- Companion items only (right-click menu and key)
function Junk.ToggleCompanionJunk(bagId, slotIndex)
    if bagId ~= BAG_BACKPACK then return end
    Junk.SetCompanionJunk(slotIndex, not Junk.IsCompanionJunk(bagId, slotIndex))
end

function Junk.ToggleJunkUnderMouse()
    local bagId, slotIndex = GetItemUnderMouse()
    if not bagId then return end
    if Junk.IsCompanionItem(bagId, slotIndex) then return Junk.ToggleCompanionJunk(bagId, slotIndex) end
    if not CanItemBeMarkedAsJunk(bagId, slotIndex) then return end
    SetItemIsJunk(bagId, slotIndex, not IsItemJunk(bagId, slotIndex))
end

-- Only the currently open personal storage is actionable. Inventory add-ons
-- can show cached contents from other banks even when they are closed.
local function CanDestroyHere(bagId)
    if bagId == BAG_BACKPACK then return true end
    if not bagId or not IsBankOpen() then return false end
    local open = GetBankingBag()
    if bagId == BAG_BANK or bagId == BAG_SUBSCRIBER_BANK then
        return open == BAG_BANK or open == BAG_SUBSCRIBER_BANK
    end
    return bagId == open and IsHouseBankBag(bagId)
end

function Junk.DestroyUnderMouse()
    local bagId, slotIndex = GetItemUnderMouse()
    if not CanDestroyHere(bagId) then return end
    local quality = GetItemLinkDisplayQuality(Utils.GetItemLink(bagId, slotIndex))
    if quality > GetSettings().keys.destroyMaxQuality then
        Utils.PrintAlways(SI_ULTRAASSISTANT_JUNK_CHAT_DESTROY_KEY_QUALITY)
        return
    end
    Junk.DestroySlot(bagId, slotIndex)
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Selling (merchants here, fences in Stolen.lua)

local soldCount, soldGold = 0, 0

local function OnSellReceipt(_, _, quantity, money)
    soldCount = soldCount + quantity
    soldGold = soldGold + money
    Events.CallLater("JunkSellSummary", 1000, function()
        if soldCount > 0 then
            Utils.Print(SI_ULTRAASSISTANT_JUNK_CHAT_SOLD, soldCount, Utils.FormatGold(soldGold))
        end
        soldCount, soldGold = 0, 0
        Events.Unregister("JunkSellReceipt", EVENT_SELL_RECEIPT)
    end)
end

function Junk.StartSellSummary()
    soldCount, soldGold = 0, 0
    Events.Register("JunkSellReceipt", EVENT_SELL_RECEIPT, OnSellReceipt)
end

-- Sells the given backpack slots one after the other (the server needs a moment between two sales).
function Junk.SellSlots(slots)
    Utils.RunQueue("JunkSell", slots, SELL_DELAY_MS, function(slotIndex)
        if Junk.IsJunk(BAG_BACKPACK, slotIndex) then
            SellInventoryItem(BAG_BACKPACK, slotIndex, GetSlotStackSize(BAG_BACKPACK, slotIndex))
        end
    end)
end

-- Junk slots in the backpack that may be sold (not protected by FCO ItemSaver), stolen or not.
function Junk.GetSellableJunkSlots(stolen)
    local slots, hasProtectedJunk = {}, false
    Utils.ForEachSlot(BAG_BACKPACK, function(slotIndex)
        if IsItemJunk(BAG_BACKPACK, slotIndex) and IsItemStolen(BAG_BACKPACK, slotIndex) == stolen then
            if UA.FCOIS.IsSellLocked(BAG_BACKPACK, slotIndex) then
                hasProtectedJunk = true
            else
                slots[#slots + 1] = slotIndex
            end
        end
    end)
    return slots, hasProtectedJunk
end

-- "Sell all junk" of the game does not know companion junk, so these slots are always sold one by one.
local function GetSellableCompanionSlots()
    local slots = {}
    Utils.ForEachSlot(BAG_BACKPACK, function(slotIndex)
        if Junk.IsCompanionJunk(BAG_BACKPACK, slotIndex) and not UA.FCOIS.IsSellLocked(BAG_BACKPACK, slotIndex)
                and not IsItemPlayerLocked(BAG_BACKPACK, slotIndex) then
            slots[#slots + 1] = slotIndex
        end
    end)
    return slots
end

function Junk.OnStoreOpened()
    if not GetSettings().sell.merchant then return false end
    local slots, hasProtectedJunk = Junk.GetSellableJunkSlots(false)
    local companionSlots = GetSellableCompanionSlots()
    if #slots == 0 and #companionSlots == 0 then return false end

    Junk.StartSellSummary()
    if hasProtectedJunk then
        for _, slotIndex in ipairs(companionSlots) do slots[#slots + 1] = slotIndex end
        Junk.SellSlots(slots)
    else
        if #slots > 0 then SellAllJunk() end
        if #companionSlots > 0 then Junk.SellSlots(companionSlots) end
    end
    return true
end

-- Stops selling and laundering when the store or fence window is closed before everything is done.
function Junk.OnStoreClosed()
    Utils.StopQueue("JunkSell")
    Utils.StopQueue("StolenLaunder")
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Setup and settings of older versions

local function IsAnyStolenKindDestroyed()
    if not UA.settings.Stolen.enabled or not GetSettings().rules.enabled then return false end
    for kind, action in pairs(UA.settings.Stolen.actions) do
        if action == UA.Stolen.ACTION_DESTROY and not ItemKinds.LAUNDER_ONLY[kind] then return true end
    end
    return false
end

function Junk.UpdateEventRegistrations()
    -- Gear swaps and gains in existing stolen stacks may lack the new-item flag.
    Events.Register("JunkNewItem", EVENT_INVENTORY_SINGLE_SLOT_UPDATE, OnInventoryUpdate,
            REGISTER_FILTER_BAG_ID, BAG_BACKPACK,
            REGISTER_FILTER_INVENTORY_UPDATE_REASON, INVENTORY_UPDATE_REASON_DEFAULT)
    -- "destroy cheap junk" on: any change of a backpack slot (marked as junk by hand, stack grew) is checked
    local isDestroying = GetSettings().destroy.enabled or UA.settings.Stolen.destroy.enabled or IsAnyStolenKindDestroyed()
    Events.SetRegistered(isDestroying, "JunkCheapCheck", EVENT_INVENTORY_SINGLE_SLOT_UPDATE, OnBackpackSlotChanged,
            REGISTER_FILTER_BAG_ID, BAG_BACKPACK,
            REGISTER_FILTER_INVENTORY_UPDATE_REASON, INVENTORY_UPDATE_REASON_DEFAULT)
    Events.SetRegistered(isDestroying, "JunkCheapOnLogin", EVENT_PLAYER_ACTIVATED, function()
        Events.Unregister("JunkCheapOnLogin", EVENT_PLAYER_ACTIVATED)
        Junk.DestroyCheapJunk()
    end)
end

-- 2.0: one set of rules with "up to quality"; 2.1: notStolen / stolen groups with limits with / without trait.
-- The stolen part is taken over by the Stolen module (it reads settings.rules.stolen before it is removed here).
function Junk.MigrateSettings(settings)
    local rules = settings.rules
    if rules.weaponsQuality ~= nil then -- 2.0
        for oldKey, kind in pairs({ weaponsQuality = "weapons", armorQuality = "armor", jewelryQuality = "jewelry" }) do
            rules.gear[kind] = ItemKinds.GridFromLimits(rules[oldKey], rules[oldKey])
            rules[oldKey] = nil
        end
        rules.legacyStolen = { trash = rules.stolenTrash, treasures = rules.stolenTreasures }
        rules.stolenTrash, rules.stolenTreasures, rules.includeSets = nil, nil, nil
    end
    if rules.notStolen ~= nil then -- 2.1
        local notStolen = rules.notStolen
        for _, key in ipairs({ "trash", "treasures", "ornate", "intricate", "glyphs" }) do
            if notStolen[key] ~= nil then rules[key] = notStolen[key] end
        end
        for _, kind in ipairs({ "weapons", "armor", "jewelry" }) do
            if notStolen[kind] then rules.gear[kind] = ItemKinds.GridFromLimits(notStolen[kind].noTrait, notStolen[kind].withTrait) end
        end
        rules.legacyStolen = rules.stolen
        rules.notStolen, rules.stolen = nil, nil
    end
    local destroy = settings.destroy
    if destroy.worthlessJunk ~= nil then
        destroy.enabled = destroy.worthlessJunk
        destroy.worthlessJunk = nil
    end
    if type(destroy.junk) == "table" then
        for key, value in pairs(destroy.junk) do destroy[key] = value end
        settings.legacyStolenDestroy = destroy.stolen
        destroy.junk, destroy.stolen = nil, nil
    end
    if settings.sell.fence ~= nil then
        settings.legacyFenceSell = settings.sell.fence
        settings.sell.fence = nil
    end
end

function Junk:Initialize()
    Junk.MigrateSettings(GetSettings())
    Events.Register("JunkListedArmor", EVENT_PLAYER_ACTIVATED, function()
        Events.Unregister("JunkListedArmor", EVENT_PLAYER_ACTIVATED)
        local permanent = GetSettings().permanent
        if permanent.enabled and next(permanent.items) then Utils.ForEachSlot(BAG_BACKPACK, MarkListedArmor) end
    end)
    HookCompanionJunkTab()
    Junk.UpdateEventRegistrations()
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Settings menu

local function GetQualityChoicesWithoutOff()
    local names, values = UA.Menu.GetQualityChoices()
    table.remove(names, 1)
    table.remove(values, 1)
    return names, values
end

-- Grid controls of weapons / armor / jewelry: one dropdown per quality, plus the maximum value.
-- bind: a binder of the settings table that holds "gear"; options: control options (e.g. disabledBy)
function Junk.AddGearGridControls(list, bind, kind, headerId, options)
    local Menu = UA.Menu
    local choices = {
        GetString(SI_ULTRAASSISTANT_GRID_KEEP), GetString(SI_ULTRAASSISTANT_GRID_NO_TRAIT),
        GetString(SI_ULTRAASSISTANT_GRID_WITH_TRAIT), GetString(SI_ULTRAASSISTANT_GRID_ALWAYS),
    }
    local values = { ItemKinds.GRID_KEEP, ItemKinds.GRID_NO_TRAIT, ItemKinds.GRID_WITH_TRAIT, ItemKinds.GRID_ALWAYS }
    list[#list + 1] = Menu.Header(headerId)
    for _, quality in ipairs(ItemKinds.GRID_QUALITIES) do
        local control = bind.Dropdown({ "gear", kind, "byQuality" }, quality, SI_ULTRAASSISTANT_GRID_QUALITY, SI_ULTRAASSISTANT_GRID_TOOLTIP,
                choices, values, options)
        control.name = GetItemQualityColor(quality):Colorize(GetString("SI_ITEMDISPLAYQUALITY", quality))
        list[#list + 1] = control
    end
    list[#list + 1] = bind.Slider({ "gear", kind }, "maxValue", SI_ULTRAASSISTANT_GRID_MAX_VALUE, SI_ULTRAASSISTANT_GRID_MAX_VALUE_TOOLTIP,
            0, 5000, 10, options)
end

function Junk.AddDestroyControls(list, bind, enabledNameId)
    local qualityNames, qualityValues = GetQualityChoicesWithoutOff()
    -- a change applies to the junk already in the backpack too
    local isOff = { disabledBy = "destroy", onChange = Junk.DestroyCheapJunkSoon }
    list[#list + 1] = bind.Checkbox("destroy", "enabled", enabledNameId, SI_ULTRAASSISTANT_JUNK_DESTROY_ENABLED_TOOLTIP,
            { warningId = SI_ULTRAASSISTANT_JUNK_DESTROY_WARNING, onChange = Junk.DestroyCheapJunkSoon })
    list[#list + 1] = bind.Slider("destroy", "maxValue", SI_ULTRAASSISTANT_JUNK_DESTROY_MAX_VALUE, SI_ULTRAASSISTANT_JUNK_DESTROY_MAX_VALUE_TOOLTIP, 0, 1000, 1, isOff)
    list[#list + 1] = bind.Dropdown("destroy", "maxQuality", SI_ULTRAASSISTANT_JUNK_DESTROY_MAX_QUALITY, nil, qualityNames, qualityValues, isOff)
end

function Junk:BuildMenu(controls)
    local Menu = UA.Menu
    local bind = Menu.Binder("Junk")
    local rules = Menu.TableBinder(function() return GetSettings().rules end, function() return UA.Settings.defaults.Junk.rules end)
    local rulesOff = { disabledBy = function() return not GetSettings().rules.enabled end }
    local companionNames = {
        GetString(SI_ULTRAASSISTANT_JUNK_COMPANION_ACTION_NONE),
        GetString(SI_ULTRAASSISTANT_JUNK_COMPANION_ACTION_JUNK),
        GetString(SI_ULTRAASSISTANT_JUNK_COMPANION_ACTION_DESTROY),
    }
    local companionValues = { Junk.ACTION_NONE, Junk.ACTION_JUNK, Junk.ACTION_DESTROY }
    local qualityNames, qualityValues = GetQualityChoicesWithoutOff()

    local list = {}
    local function Add(control) list[#list + 1] = control end

    Add(Menu.Header(SI_ULTRAASSISTANT_JUNK_HEADER_RULES))
    Add(bind.Checkbox("rules", "enabled", SI_ULTRAASSISTANT_JUNK_RULES_ENABLED, SI_ULTRAASSISTANT_JUNK_RULES_ENABLED_TOOLTIP,
            { onChange = Junk.UpdateEventRegistrations }))
    Add(Menu.Description(SI_ULTRAASSISTANT_JUNK_RULES_DESCRIPTION))
    Add(rules.Checkbox(nil, "trash", SI_ULTRAASSISTANT_JUNK_RULES_TRASH, nil, rulesOff))
    Add(rules.Checkbox(nil, "treasures", SI_ULTRAASSISTANT_JUNK_RULES_TREASURES, nil, rulesOff))
    Add(rules.Checkbox(nil, "lures", SI_ULTRAASSISTANT_JUNK_RULES_LURES, SI_ULTRAASSISTANT_JUNK_RULES_LURES_TOOLTIP, rulesOff))
    Add(rules.Checkbox(nil, "sellToMerchant", SI_ULTRAASSISTANT_JUNK_RULES_SELL_TO_MERCHANT, SI_ULTRAASSISTANT_JUNK_RULES_SELL_TO_MERCHANT_TOOLTIP, rulesOff))
    Add(rules.QualityDropdown(nil, "glyphs", SI_ULTRAASSISTANT_JUNK_RULES_GLYPHS, nil, rulesOff))

    Junk.AddGearGridControls(list, rules, "weapons", SI_ULTRAASSISTANT_GRID_HEADER_WEAPONS, rulesOff)
    Junk.AddGearGridControls(list, rules, "armor", SI_ULTRAASSISTANT_GRID_HEADER_ARMOR, rulesOff)
    Junk.AddGearGridControls(list, rules, "jewelry", SI_ULTRAASSISTANT_GRID_HEADER_JEWELRY, rulesOff)
    Add(Menu.Header(SI_ULTRAASSISTANT_GRID_HEADER_TRAITS))
    Add(rules.Checkbox(nil, "ornate", SI_ULTRAASSISTANT_JUNK_RULES_ORNATE, SI_ULTRAASSISTANT_JUNK_RULES_ORNATE_TOOLTIP, rulesOff))
    Add(rules.Checkbox(nil, "intricate", SI_ULTRAASSISTANT_JUNK_RULES_INTRICATE, SI_ULTRAASSISTANT_JUNK_RULES_INTRICATE_TOOLTIP, rulesOff))

    Add(Menu.Header(SI_ULTRAASSISTANT_JUNK_HEADER_KEEP))
    Add(rules.Checkbox(nil, "keepSets", SI_ULTRAASSISTANT_JUNK_KEEP_SETS, SI_ULTRAASSISTANT_JUNK_KEEP_SETS_TOOLTIP, rulesOff))
    Add(rules.Checkbox(nil, "keepResearchable", SI_ULTRAASSISTANT_JUNK_KEEP_RESEARCHABLE, SI_ULTRAASSISTANT_JUNK_KEEP_RESEARCHABLE_TOOLTIP, rulesOff))
    Add(rules.Checkbox(nil, "keepUncollectedSetPieces", SI_ULTRAASSISTANT_JUNK_KEEP_SET_COLLECTION, SI_ULTRAASSISTANT_JUNK_KEEP_SET_COLLECTION_TOOLTIP, rulesOff))
    Add(Menu.Description(SI_ULTRAASSISTANT_JUNK_KEEP_ALWAYS))

    Add(Menu.Header(SI_ULTRAASSISTANT_JUNK_HEADER_QUESTS))
    Add(Menu.Description(SI_ULTRAASSISTANT_JUNK_QUESTS_DESCRIPTION))
    for _, protection in ipairs(ItemKinds.QUEST_PROTECTIONS) do
        Add(bind.Checkbox("questProtection", protection[1], protection[2], nil, rulesOff))
    end

    Add(Menu.Header(SI_ULTRAASSISTANT_JUNK_HEADER_COMPANION))
    Add(bind.Dropdown("companion", "action", SI_ULTRAASSISTANT_JUNK_COMPANION_ACTION, SI_ULTRAASSISTANT_JUNK_COMPANION_ACTION_TOOLTIP, companionNames, companionValues))
    Add(bind.Dropdown("companion", "quality", SI_ULTRAASSISTANT_JUNK_COMPANION_QUALITY, nil, qualityNames, qualityValues,
            { disabledBy = function() return GetSettings().companion.action == Junk.ACTION_NONE end }))
    Add({ type = "button", name = GetString(SI_ULTRAASSISTANT_JUNK_COMPANION_APPLY), tooltip = GetString(SI_ULTRAASSISTANT_JUNK_COMPANION_APPLY_TOOLTIP),
          func = Junk.MarkCompanionItemsInBackpack, disabled = function() return GetSettings().companion.action ~= Junk.ACTION_JUNK end, width = "half" })

    Add(Menu.Header(SI_ULTRAASSISTANT_JUNK_HEADER_PERMANENT))
    Add(Menu.Description(SI_ULTRAASSISTANT_JUNK_PERMANENT_DESCRIPTION))
    Add(bind.Checkbox("permanent", "enabled", SI_ULTRAASSISTANT_JUNK_PERMANENT_ENABLED))
    Add({ type = "button", name = GetString(SI_ULTRAASSISTANT_RULES_OPEN), func = function() UA.RulesWindow.Show(UA.RulesWindow.TAB_JUNK) end, width = "half" })
    Add({ type = "button", name = GetString(SI_ULTRAASSISTANT_JUNK_PERMANENT_CLEAR), func = Junk.ClearPermanentJunkList,
          isDangerous = true, warning = GetString(SI_ULTRAASSISTANT_JUNK_PERMANENT_CLEAR_WARNING), width = "half" })

    Add(Menu.Header(SI_ULTRAASSISTANT_JUNK_HEADER_SELL))
    Add(bind.Checkbox("sell", "merchant", SI_ULTRAASSISTANT_JUNK_SELL_MERCHANT, SI_ULTRAASSISTANT_JUNK_SELL_MERCHANT_TOOLTIP))

    Add(Menu.Header(SI_ULTRAASSISTANT_JUNK_HEADER_DESTROY))
    Junk.AddDestroyControls(list, bind, SI_ULTRAASSISTANT_JUNK_DESTROY_JUNK)

    Add(Menu.Header(SI_ULTRAASSISTANT_JUNK_HEADER_KEYS))
    Add(Menu.Description(SI_ULTRAASSISTANT_JUNK_KEYS_DESCRIPTION))
    Add(bind.Dropdown("keys", "destroyMaxQuality", SI_ULTRAASSISTANT_JUNK_KEYS_DESTROY_QUALITY, SI_ULTRAASSISTANT_JUNK_KEYS_DESTROY_QUALITY_TOOLTIP, qualityNames, qualityValues))

    Add(Menu.Header(SI_ULTRAASSISTANT_JUNK_HEADER_CHAT))
    Add(bind.Checkbox("chat", "showMarked", SI_ULTRAASSISTANT_JUNK_CHAT_SHOW_MARKED))
    Menu.AddSubmenu(controls, SI_ULTRAASSISTANT_JUNK_MENU, list)
end
