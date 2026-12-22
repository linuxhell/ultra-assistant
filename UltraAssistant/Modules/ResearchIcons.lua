local UA = UltraAssistant
local Research = UA.Research

-- Check mark on items whose trait this character knows already (green) or is researching now (orange):
-- backpack, bank, house storage, guild bank, merchants and guild store search results.
-- Added with SecurePostHook to the game's own row setup, like the icons of the Loot module.
local Icons = {}
Research.Icons = Icons

local TEXTURE = "EsoUI/Art/Cadwell/check.dds"
local COLORS = {
    [Research.STATE_KNOWN] = { 0.25, 1, 0.25 },
    [Research.STATE_RESEARCHING] = { 1, 0.65, 0.1 },
}
local ICON_CONTROL_KEY = "ultraAssistantResearchIcon"
local INVENTORIES = { INVENTORY_BACKPACK, INVENTORY_BANK, INVENTORY_HOUSE_BANK, INVENTORY_GUILD_BANK }
local STORE_DATA_TYPE = 1
local SEARCH_RESULTS_DATA_TYPE = 1

local function GetSettings()
    return UA.settings.Research.icons
end

-- Color of the check mark for an item link, or nil for none
function Icons.GetColor(itemLink)
    if not itemLink or itemLink == "" then return nil end
    return COLORS[Research.GetTraitState(itemLink)]
end

local function UpdateRow(rowControl, itemLink)
    local color = itemLink and Icons.GetColor(itemLink)
    local icon = rowControl[ICON_CONTROL_KEY]
    if not color then
        if icon then icon:SetHidden(true) end -- rows are reused for other items
        return
    end
    if not icon then
        icon = WINDOW_MANAGER:CreateControl(nil, rowControl, CT_TEXTURE)
        icon:SetDrawLayer(DL_OVERLAY)
        icon:SetTexture(TEXTURE)
        icon:SetAnchor(BOTTOMLEFT, rowControl:GetNamedChild("Button") or rowControl, BOTTOMLEFT, 0, 0)
        rowControl[ICON_CONTROL_KEY] = icon
    end
    icon:SetDimensions(GetSettings().size, GetSettings().size)
    icon:SetColor(color[1], color[2], color[3], 1)
    icon:SetHidden(false)
end

local function HookList(list, dataType, getLink)
    local dataTypeTable = list and ZO_ScrollList_GetDataTypeTable(list, dataType)
    if not dataTypeTable then return false end
    SecurePostHook(dataTypeTable, "setupCallback", function(rowControl, data) UpdateRow(rowControl, getLink(data)) end)
    return true
end

local function GetBagLink(data)
    return GetSettings().bags and data.bagId and data.slotIndex and GetItemLink(data.bagId, data.slotIndex)
end

local function GetStoreLink(data)
    return GetSettings().stores and data.slotIndex and GetStoreItemLink(data.slotIndex)
end

local function GetSearchResultLink(data)
    return GetSettings().stores and data.slotIndex and GetTradingHouseSearchResultItemLink(data.slotIndex)
end

-- The list of the guild store is only built when the store is opened for the first time.
local isGuildStoreHooked = false
local function HookGuildStore()
    if isGuildStoreHooked or not TRADING_HOUSE.searchResultsList then return end
    isGuildStoreHooked = HookList(TRADING_HOUSE.searchResultsList, SEARCH_RESULTS_DATA_TYPE, GetSearchResultLink)
end

function Icons.Initialize()
    for _, inventoryType in ipairs(INVENTORIES) do
        local inventory = PLAYER_INVENTORY.inventories[inventoryType]
        HookList(inventory.listView, inventory.listDataType, GetBagLink)
    end
    if STORE_WINDOW then HookList(STORE_WINDOW.list, STORE_DATA_TYPE, GetStoreLink) end
    if TRADING_HOUSE then
        HookGuildStore()
        if not isGuildStoreHooked then SecurePostHook(TRADING_HOUSE, "RunInitialSetup", HookGuildStore) end
    end
end

function Icons.Refresh()
    for _, inventoryType in ipairs(INVENTORIES) do
        ZO_ScrollList_RefreshVisible(PLAYER_INVENTORY.inventories[inventoryType].listView)
    end
end

function Icons.AddMenuControls(list, bind)
    local Menu = UA.Menu
    local refresh = { onChange = Icons.Refresh }
    list[#list + 1] = Menu.Header(SI_ULTRAASSISTANT_RESEARCH_HEADER_ICONS)
    list[#list + 1] = Menu.Description(SI_ULTRAASSISTANT_RESEARCH_ICONS_DESCRIPTION)
    list[#list + 1] = bind.Checkbox("icons", "bags", SI_ULTRAASSISTANT_RESEARCH_ICONS_BAGS, nil, refresh)
    list[#list + 1] = bind.Checkbox("icons", "stores", SI_ULTRAASSISTANT_RESEARCH_ICONS_STORES, nil, refresh)
    list[#list + 1] = bind.Slider("icons", "size", SI_ULTRAASSISTANT_RESEARCH_ICONS_SIZE, nil, 12, 40, 1, refresh)
end
