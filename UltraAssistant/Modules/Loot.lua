local UA = UltraAssistant
local Utils, Events = UA.Utils, UA.Events

-- Loot
--   notifications: tells you about new unknown recipes, motifs, scribing items, researchable traits
--                  and set pieces you have not collected yet
--   auto loot:     loots the loot window for you and leaves recipes, scribing items and furnishings
--                  behind when they are worth less than a price you choose (Tamriel Trade Centre)
local Loot = UA:RegisterModule({
    name = "Loot",
    defaults = {
        notify = { recipes = true, motifs = true, scribing = true, researchable = true, setCollection = true },
        autoLoot = { enabled = false, stolen = false, closeWindow = true, showLeftBehind = true, gameAutoLootTurnedOff = false },
        priceFilter = { recipes = 0, scribing = 0, furnishings = 0, keepUnknown = true, keepWithoutPrice = true },
    },
})

Loot.CATEGORY_RECIPES = "recipes"
Loot.CATEGORY_SCRIBING = "scribing"
Loot.CATEGORY_FURNISHINGS = "furnishings"

local CATEGORY_BY_ITEM_TYPE = {
    [ITEMTYPE_RECIPE] = Loot.CATEGORY_RECIPES, -- recipes and furnishing plans
    [ITEMTYPE_CRAFTED_ABILITY_SCRIPT] = Loot.CATEGORY_SCRIBING, -- scripts
    [ITEMTYPE_CRAFTED_ABILITY] = Loot.CATEGORY_SCRIBING, -- grimoires
    [ITEMTYPE_FURNISHING] = Loot.CATEGORY_FURNISHINGS,
}

local function GetSettings()
    return UA.settings.Loot
end

-- Is the recipe / motif / scribing item known? nil when "known" does not apply to the item.
local function IsKnown(itemLink, itemType)
    if itemType == ITEMTYPE_RECIPE then
        return IsItemLinkRecipeKnown(itemLink)
    elseif itemType == ITEMTYPE_RACIAL_STYLE_MOTIF then
        return IsItemLinkBookKnown(itemLink)
    elseif itemType == ITEMTYPE_CRAFTED_ABILITY_SCRIPT then
        return IsCraftedAbilityScriptUnlocked(GetItemLinkItemUseReferenceId(itemLink))
    elseif itemType == ITEMTYPE_CRAFTED_ABILITY then
        return IsCraftedAbilityUnlocked(GetItemLinkItemUseReferenceId(itemLink))
    end
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Auto loot rule (no game calls in here)

-- entry: itemType, isQuest, isStolen, isKnown (true/false/nil), price (nil = no price data)
function Loot.ShouldTake(entry, settings)
    if entry.isQuest then return true end
    if entry.isStolen and not settings.autoLoot.stolen then return false end

    local category = CATEGORY_BY_ITEM_TYPE[entry.itemType]
    local minimumPrice = category and settings.priceFilter[category] or 0
    if minimumPrice <= 0 then return true end

    local filter = settings.priceFilter
    if entry.isKnown == false and filter.keepUnknown then return true end
    if entry.price == nil then return filter.keepWithoutPrice end
    return entry.price >= minimumPrice
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Auto loot

local isLootWindowHandled = false

local function LootCurrencies(takeStolen)
    for currencyType = CURT_ITERATION_BEGIN, CURT_ITERATION_END do
        local amount, stolenAmount = GetLootCurrency(currencyType)
        if amount > 0 or (stolenAmount > 0 and takeStolen) then
            LootCurrency(currencyType)
        end
    end
end

local function OnLootUpdated()
    if isLootWindowHandled then return end -- the event comes again after every looted item
    isLootWindowHandled = true

    local settings = GetSettings()
    LootCurrencies(settings.autoLoot.stolen)

    local toTake, leftBehind = {}, {}
    local isStolenLeft = false
    for lootIndex = 1, GetNumLootItems() do
        local lootId, _, _, _, _, _, isQuest, isStolen, lootType = GetLootItemInfo(lootIndex)
        local itemLink = GetLootItemLink(lootId, LINK_STYLE_BRACKETS)
        local itemType = lootType == LOOT_TYPE_ITEM and GetItemLinkItemType(itemLink) or ITEMTYPE_NONE
        local entry = {
            itemType = itemType,
            isQuest = isQuest or lootType == LOOT_TYPE_QUEST_ITEM,
            isStolen = isStolen,
            isKnown = IsKnown(itemLink, itemType),
            price = CATEGORY_BY_ITEM_TYPE[itemType] and UA.TTC.GetPrice(itemLink),
        }
        if Loot.ShouldTake(entry, settings) then
            toTake[#toTake + 1] = lootId
        elseif isStolen then
            isStolenLeft = true -- stolen items are the player's own call: no message, window stays open
        else
            leftBehind[#leftBehind + 1] = { link = itemLink, price = entry.price }
        end
    end

    for _, lootId in ipairs(toTake) do
        LootItemById(lootId)
    end

    if #leftBehind > 0 then
        if settings.autoLoot.showLeftBehind then
            for _, item in ipairs(leftBehind) do
                if item.price then
                    Utils.Print(SI_ULTRAASSISTANT_LOOT_CHAT_LEFT_BEHIND_PRICE, item.link, Utils.FormatGold(zo_round(item.price)))
                else
                    Utils.Print(SI_ULTRAASSISTANT_LOOT_CHAT_LEFT_BEHIND, item.link)
                end
            end
        end
    end
    if #leftBehind > 0 and not isStolenLeft and settings.autoLoot.closeWindow then
        EndLooting()
    end
end

local function OnLootClosed()
    isLootWindowHandled = false
end

-- The game's own auto loot takes everything before Ultra Assistant can look at it, so it is turned off
-- while Ultra Assistant's auto loot is on, and turned on again afterwards (only if it was on before).
local function UpdateGameAutoLoot(isOurAutoLootEnabled)
    local autoLoot = GetSettings().autoLoot
    if isOurAutoLootEnabled then
        if GetSetting_Bool(SETTING_TYPE_LOOT, LOOT_SETTING_AUTO_LOOT) then
            SetSetting(SETTING_TYPE_LOOT, LOOT_SETTING_AUTO_LOOT, "false")
            autoLoot.gameAutoLootTurnedOff = true
            Utils.PrintAlways(SI_ULTRAASSISTANT_LOOT_CHAT_GAME_AUTO_LOOT_OFF)
        end
    elseif autoLoot.gameAutoLootTurnedOff then
        SetSetting(SETTING_TYPE_LOOT, LOOT_SETTING_AUTO_LOOT, "true")
        autoLoot.gameAutoLootTurnedOff = false
        Utils.PrintAlways(SI_ULTRAASSISTANT_LOOT_CHAT_GAME_AUTO_LOOT_ON)
    end
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Notifications for new items

local function OnNewItem(_, bagId, slotIndex)
    local notify = GetSettings().notify
    local itemLink = Utils.GetItemLink(bagId, slotIndex)
    local itemType = GetItemLinkItemType(itemLink)

    if itemType == ITEMTYPE_RECIPE then
        if notify.recipes and not IsKnown(itemLink, itemType) then
            Utils.Print(SI_ULTRAASSISTANT_LOOT_CHAT_UNKNOWN_RECIPE, itemLink)
        end
    elseif itemType == ITEMTYPE_RACIAL_STYLE_MOTIF then
        if notify.motifs and not IsKnown(itemLink, itemType) then
            Utils.Print(SI_ULTRAASSISTANT_LOOT_CHAT_UNKNOWN_MOTIF, itemLink)
        end
    elseif itemType == ITEMTYPE_CRAFTED_ABILITY_SCRIPT or itemType == ITEMTYPE_CRAFTED_ABILITY then
        if notify.scribing and not IsKnown(itemLink, itemType) then
            Utils.Print(SI_ULTRAASSISTANT_LOOT_CHAT_UNKNOWN_SCRIBING, itemLink)
        end
    elseif itemType == ITEMTYPE_WEAPON or itemType == ITEMTYPE_ARMOR then
        if notify.setCollection and IsItemLinkSetCollectionPiece(itemLink)
                and not IsItemSetCollectionPieceUnlocked(GetItemLinkItemId(itemLink)) then
            Utils.Print(SI_ULTRAASSISTANT_LOOT_CHAT_SET_COLLECTION, itemLink)
        end
        if notify.researchable and CanItemLinkBeTraitResearched(itemLink) then
            local traitType = GetItemLinkTraitInfo(itemLink)
            Utils.Print(SI_ULTRAASSISTANT_LOOT_CHAT_RESEARCHABLE, itemLink, GetString("SI_ITEMTRAITTYPE", traitType))
        end
    end
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Setup

local function IsAnyNotificationOn()
    for _, isOn in pairs(GetSettings().notify) do
        if isOn then return true end
    end
    return false
end

function Loot.UpdateEventRegistrations()
    local isAutoLootOn = GetSettings().autoLoot.enabled
    Events.SetRegistered(isAutoLootOn, "LootUpdated", EVENT_LOOT_UPDATED, OnLootUpdated)
    Events.SetRegistered(isAutoLootOn, "LootClosed", EVENT_LOOT_CLOSED, OnLootClosed)
    Events.SetRegistered(IsAnyNotificationOn(), "LootNewItem", EVENT_INVENTORY_SINGLE_SLOT_UPDATE, OnNewItem,
            REGISTER_FILTER_BAG_ID, BAG_BACKPACK,
            REGISTER_FILTER_INVENTORY_UPDATE_REASON, INVENTORY_UPDATE_REASON_DEFAULT,
            REGISTER_FILTER_IS_NEW_ITEM, true)
end

function Loot:Initialize()
    Loot.UpdateEventRegistrations()
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Settings menu

function Loot:BuildMenu(controls)
    local Menu = UA.Menu
    local bind = Menu.Binder("Loot")
    local updateEvents = { onChange = Loot.UpdateEventRegistrations }
    local autoLootOff = { disabledBy = "autoLoot" }
    local function PriceSlider(key, nameId)
        return bind.Slider("priceFilter", key, nameId, SI_ULTRAASSISTANT_LOOT_PRICE_TOOLTIP, 0, 100000, 50, autoLootOff)
    end

    Menu.AddSubmenu(controls, SI_ULTRAASSISTANT_LOOT_MENU, {
        Menu.Header(SI_ULTRAASSISTANT_LOOT_HEADER_NOTIFY),
        bind.Checkbox("notify", "recipes", SI_ULTRAASSISTANT_LOOT_NOTIFY_RECIPES, nil, updateEvents),
        bind.Checkbox("notify", "motifs", SI_ULTRAASSISTANT_LOOT_NOTIFY_MOTIFS, nil, updateEvents),
        bind.Checkbox("notify", "scribing", SI_ULTRAASSISTANT_LOOT_NOTIFY_SCRIBING, nil, updateEvents),
        bind.Checkbox("notify", "researchable", SI_ULTRAASSISTANT_LOOT_NOTIFY_RESEARCHABLE, nil, updateEvents),
        bind.Checkbox("notify", "setCollection", SI_ULTRAASSISTANT_LOOT_NOTIFY_SET_COLLECTION, nil, updateEvents),

        Menu.Header(SI_ULTRAASSISTANT_LOOT_HEADER_AUTO_LOOT),
        Menu.Description(SI_ULTRAASSISTANT_LOOT_AUTO_LOOT_DESCRIPTION),
        bind.Checkbox("autoLoot", "enabled", SI_ULTRAASSISTANT_LOOT_AUTO_LOOT_ENABLED, SI_ULTRAASSISTANT_LOOT_AUTO_LOOT_ENABLED_TOOLTIP, {
            onChange = function(isEnabled)
                UpdateGameAutoLoot(isEnabled)
                Loot.UpdateEventRegistrations()
            end,
        }),
        bind.Checkbox("autoLoot", "stolen", SI_ULTRAASSISTANT_LOOT_AUTO_LOOT_STOLEN, nil, autoLootOff),
        bind.Checkbox("autoLoot", "closeWindow", SI_ULTRAASSISTANT_LOOT_AUTO_LOOT_CLOSE, SI_ULTRAASSISTANT_LOOT_AUTO_LOOT_CLOSE_TOOLTIP, autoLootOff),
        bind.Checkbox("autoLoot", "showLeftBehind", SI_ULTRAASSISTANT_LOOT_AUTO_LOOT_SHOW_LEFT, nil, autoLootOff),

        Menu.Header(SI_ULTRAASSISTANT_LOOT_HEADER_PRICE),
        {
            type = "description",
            text = function()
                return UA.TTC.IsAvailable() and GetString(SI_ULTRAASSISTANT_LOOT_PRICE_DESCRIPTION)
                        or GetString(SI_ULTRAASSISTANT_LOOT_PRICE_NO_TTC)
            end,
            width = "full",
        },
        PriceSlider("recipes", SI_ULTRAASSISTANT_LOOT_PRICE_RECIPES),
        PriceSlider("scribing", SI_ULTRAASSISTANT_LOOT_PRICE_SCRIBING),
        PriceSlider("furnishings", SI_ULTRAASSISTANT_LOOT_PRICE_FURNISHINGS),
        bind.Checkbox("priceFilter", "keepUnknown", SI_ULTRAASSISTANT_LOOT_PRICE_KEEP_UNKNOWN, SI_ULTRAASSISTANT_LOOT_PRICE_KEEP_UNKNOWN_TOOLTIP, autoLootOff),
        bind.Checkbox("priceFilter", "keepWithoutPrice", SI_ULTRAASSISTANT_LOOT_PRICE_KEEP_NO_PRICE, SI_ULTRAASSISTANT_LOOT_PRICE_KEEP_NO_PRICE_TOOLTIP, autoLootOff),
    })
end
