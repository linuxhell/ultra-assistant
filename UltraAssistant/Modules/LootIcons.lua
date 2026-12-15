local UA = UltraAssistant
local Loot = UA.Loot

-- Small icons in the inventory lists (backpack, bank, house storage, guild bank, craft bag):
-- unknown / known recipes, plans, motifs, style pages and scribing items, set pieces you have not collected, and
-- companion items. Added with SecurePostHook to the game's own row setup, so the game's code is not changed.
local Icons = {}
Loot.Icons = Icons

local TEXTURES = {
    unknown = "EsoUI/Art/Crafting/Gamepad/crafting_alchemy_trait_unknown.dds",
    known = "EsoUI/Art/Cadwell/check.dds",
    setCollection = "EsoUI/Art/Collections/collections_tabIcon_itemSets_up.dds",
    companion = "EsoUI/Art/Companion/Keyboard/companion_character_up.dds",
}
local ICON_CONTROL_KEY = "ultraAssistantIcon"
local INVENTORIES = { INVENTORY_BACKPACK, INVENTORY_BANK, INVENTORY_HOUSE_BANK, INVENTORY_GUILD_BANK, INVENTORY_CRAFT_BAG }

local function GetSettings()
    return UA.settings.Loot.icons
end

-- Which icon an item gets (or nil); only plain checks, so it can be tested
function Icons.GetIconKey(itemLink, settings)
    local learnKind = Loot.GetLearnKind(GetItemLinkItemType(itemLink))
    if learnKind then
        local isKnown = Loot.IsKnown(itemLink, learnKind)
        if isKnown == false and settings.unknown then return "unknown" end
        if isKnown == true and settings.known then return "known" end
        return nil
    end
    if settings.setCollection and IsItemLinkSetCollectionPiece(itemLink)
            and not IsItemSetCollectionPieceUnlocked(GetItemLinkItemId(itemLink)) then
        return "setCollection"
    end
    if settings.companion and GetItemLinkActorCategory(itemLink) == GAMEPLAY_ACTOR_CATEGORY_COMPANION then
        return "companion"
    end
end

local function GetIconControl(rowControl)
    local icon = rowControl[ICON_CONTROL_KEY]
    if not icon then
        icon = WINDOW_MANAGER:CreateControl(nil, rowControl, CT_TEXTURE)
        icon:SetDrawLayer(DL_OVERLAY)
        rowControl[ICON_CONTROL_KEY] = icon
    end
    return icon
end

local function OnRowSetup(rowControl, data)
    local settings = GetSettings()
    local iconKey = settings.enabled and Icons.GetIconKey(GetItemLink(data.bagId, data.slotIndex), settings)
    if not iconKey then
        if rowControl[ICON_CONTROL_KEY] then rowControl[ICON_CONTROL_KEY]:SetHidden(true) end
        return
    end
    local icon = GetIconControl(rowControl)
    icon:SetTexture(TEXTURES[iconKey])
    icon:SetDimensions(settings.size, settings.size)
    icon:ClearAnchors()
    -- just left of the item name; offsetX moves it
    icon:SetAnchor(RIGHT, rowControl:GetNamedChild("Name"), LEFT, settings.offsetX - 2, 0)
    icon:SetHidden(false)
end

local function HookList(inventory)
    SecurePostHook(ZO_ScrollList_GetDataTypeTable(inventory.listView, inventory.listDataType), "setupCallback", OnRowSetup)
end

function Icons.Initialize()
    for _, inventoryType in ipairs(INVENTORIES) do
        HookList(PLAYER_INVENTORY.inventories[inventoryType])
    end
end

local function RefreshLists()
    for _, inventoryType in ipairs(INVENTORIES) do
        ZO_ScrollList_RefreshVisible(PLAYER_INVENTORY.inventories[inventoryType].listView)
    end
end

function Icons.AddMenuControls(list, bind)
    local Menu = UA.Menu
    local refresh = { onChange = RefreshLists, disabledBy = "icons" }
    list[#list + 1] = Menu.Header(SI_ULTRAASSISTANT_LOOT_HEADER_ICONS)
    list[#list + 1] = bind.Checkbox("icons", "enabled", SI_ULTRAASSISTANT_LOOT_ICONS_ENABLED, nil, { onChange = RefreshLists })
    list[#list + 1] = bind.Checkbox("icons", "unknown", SI_ULTRAASSISTANT_LOOT_ICONS_UNKNOWN, SI_ULTRAASSISTANT_LOOT_ICONS_UNKNOWN_TOOLTIP, refresh)
    list[#list + 1] = bind.Checkbox("icons", "known", SI_ULTRAASSISTANT_LOOT_ICONS_KNOWN, SI_ULTRAASSISTANT_LOOT_ICONS_KNOWN_TOOLTIP, refresh)
    list[#list + 1] = bind.Checkbox("icons", "setCollection", SI_ULTRAASSISTANT_LOOT_ICONS_SET_COLLECTION, nil, refresh)
    list[#list + 1] = bind.Checkbox("icons", "companion", SI_ULTRAASSISTANT_LOOT_ICONS_COMPANION, nil, refresh)
    list[#list + 1] = bind.Slider("icons", "size", SI_ULTRAASSISTANT_LOOT_ICONS_SIZE, nil, 12, 40, 1, refresh)
    list[#list + 1] = bind.Slider("icons", "offsetX", SI_ULTRAASSISTANT_LOOT_ICONS_OFFSET, nil, -60, 60, 1, refresh)
end
