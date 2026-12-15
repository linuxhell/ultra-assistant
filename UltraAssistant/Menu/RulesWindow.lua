local UA = UltraAssistant

-- Window with everything set up item by item: banking rules, permanent junk and the shopping list.
-- Each entry can be edited (banking rule: place, amount, destroy; shopping: amount) or removed.
-- Opened with /ua rules or its key. The controls are defined in RulesWindow.xml.
local RulesWindow = {}
UA.RulesWindow = RulesWindow

RulesWindow.TAB_BANKING = "banking"
RulesWindow.TAB_JUNK = "junk"
RulesWindow.TAB_SHOPPING = "shopping"

local ROW_TYPE = 1
local ROW_HEIGHT = 48
local TABS = {
    { key = RulesWindow.TAB_BANKING, nameId = SI_ULTRAASSISTANT_RULES_TAB_BANKING, buttonName = "TabBanking" },
    { key = RulesWindow.TAB_JUNK, nameId = SI_ULTRAASSISTANT_RULES_TAB_JUNK, buttonName = "TabJunk" },
    { key = RulesWindow.TAB_SHOPPING, nameId = SI_ULTRAASSISTANT_RULES_TAB_SHOPPING, buttonName = "TabShopping" },
}

local currentTab = RulesWindow.TAB_BANKING
local control, list, emptyLabel, tabButtons

-- ---------------------------------------------------------------------------------------------------------------------
-- Entries (no controls in here)

local function GetItemName(itemLink)
    return zo_strformat("<<1>>", GetItemLinkName(itemLink))
end

-- List of { itemId, link, info } for a tab, sorted by item name
function RulesWindow.GetEntries(tab)
    local entries = {}
    if tab == RulesWindow.TAB_BANKING then
        for itemId, rule in pairs(UA.settings.Banking.items.rules) do
            local info = zo_strformat(GetString(SI_ULTRAASSISTANT_RULES_BANKING_INFO), rule.amount, UA.Banking.GetLocationName(rule))
            if rule.destroyExcess then info = info .. GetString(SI_ULTRAASSISTANT_RULES_BANKING_DESTROY) end
            entries[#entries + 1] = { itemId = itemId, link = rule.link, info = info }
        end
    elseif tab == RulesWindow.TAB_JUNK then
        for itemId, itemLink in pairs(UA.settings.Junk.permanent.items) do
            entries[#entries + 1] = { itemId = itemId, link = itemLink, info = GetString(SI_ULTRAASSISTANT_RULES_JUNK_INFO) }
        end
    else
        for itemId, entry in pairs(UA.settings.Repair.shopping.items) do
            entries[#entries + 1] = { itemId = itemId, link = entry.link,
                                      info = zo_strformat(GetString(SI_ULTRAASSISTANT_RULES_SHOPPING_INFO), entry.amount) }
        end
    end
    for _, entry in ipairs(entries) do entry.name = GetItemName(entry.link) end
    table.sort(entries, function(a, b) return a.name < b.name end)
    return entries
end

function RulesWindow.CanEdit(tab)
    return tab ~= RulesWindow.TAB_JUNK -- permanent junk has nothing to set: it is on the list or not
end

function RulesWindow.Edit(tab, entry)
    if tab == RulesWindow.TAB_BANKING then
        UA.ItemRuleDialog.ShowForRule(entry.itemId)
    elseif tab == RulesWindow.TAB_SHOPPING then
        UA.StockDialog.ShowForItem(entry.itemId, entry.link)
    end
end

function RulesWindow.Remove(tab, entry)
    if tab == RulesWindow.TAB_BANKING then
        UA.Banking.RemoveRule(entry.itemId)
    elseif tab == RulesWindow.TAB_JUNK then
        UA.Junk.RemovePermanentJunk(entry.itemId)
    else
        UA.Repair.SetStockForItem(entry.itemId, entry.link, nil)
    end
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Window

local function SetupRow(row, entry)
    row:GetNamedChild("Icon"):SetTexture(GetItemLinkIcon(entry.link))
    row:GetNamedChild("Name"):SetText(entry.link)
    row:GetNamedChild("Info"):SetText(entry.info)
    local editButton = row:GetNamedChild("Edit")
    editButton:SetHidden(not RulesWindow.CanEdit(currentTab))
    editButton:SetHandler("OnClicked", function() RulesWindow.Edit(currentTab, entry) end)
    row:GetNamedChild("Remove"):SetHandler("OnClicked", function() RulesWindow.Remove(currentTab, entry) end)
end

function RulesWindow.Refresh()
    if not control or control:IsHidden() then return end
    for _, tab in ipairs(TABS) do
        tabButtons[tab.key]:SetEnabled(tab.key ~= currentTab) -- the open tab is shown pressed
    end
    ZO_ScrollList_Clear(list)
    local dataList = ZO_ScrollList_GetDataList(list)
    local entries = RulesWindow.GetEntries(currentTab)
    for _, entry in ipairs(entries) do
        dataList[#dataList + 1] = ZO_ScrollList_CreateDataEntry(ROW_TYPE, entry)
    end
    ZO_ScrollList_Commit(list)
    emptyLabel:SetHidden(#entries > 0)
    control:GetNamedChild("Count"):SetText(zo_strformat(GetString(SI_ULTRAASSISTANT_RULES_COUNT), #entries))
end

function RulesWindow.SelectTab(tab)
    currentTab = tab
    RulesWindow.Refresh()
end

function RulesWindow.Show(tab)
    if tab then currentTab = tab end
    control:SetHidden(false)
    SCENE_MANAGER:SetInUIMode(true) -- mouse cursor on, so the buttons can be clicked
    RulesWindow.Refresh()
end

function RulesWindow.Hide()
    control:SetHidden(true)
    ClearTooltip(ItemTooltip)
end

function RulesWindow.Toggle()
    if control:IsHidden() then RulesWindow.Show() else RulesWindow.Hide() end
end

function RulesWindow.OnRowMouseEnter(row)
    InitializeTooltip(ItemTooltip, row, RIGHT, -8, 0, LEFT)
    ItemTooltip:SetLink(row.dataEntry.data.link)
end

function RulesWindow.OnRowMouseExit()
    ClearTooltip(ItemTooltip)
end

function RulesWindow.OnInitialized(windowControl)
    control = windowControl
    list = control:GetNamedChild("List")
    emptyLabel = control:GetNamedChild("Empty")
    control:GetNamedChild("Title"):SetText(GetString(SI_ULTRAASSISTANT_RULES_TITLE))
    emptyLabel:SetText(GetString(SI_ULTRAASSISTANT_RULES_EMPTY))
    tabButtons = {}
    for _, tab in ipairs(TABS) do
        local button = control:GetNamedChild(tab.buttonName)
        button:SetText(GetString(tab.nameId))
        button:SetHandler("OnClicked", function() RulesWindow.SelectTab(tab.key) end)
        tabButtons[tab.key] = button
    end
    ZO_ScrollList_AddDataType(list, ROW_TYPE, "UltraAssistantRulesRow", ROW_HEIGHT, SetupRow)
    ZO_ScrollList_EnableHighlight(list, "ZO_ThinListHighlight")
    CALLBACK_MANAGER:RegisterCallback(UA.RULES_CHANGED_CALLBACK, RulesWindow.Refresh)
end

-- Rows are built from the template in RulesWindow.xml; its buttons get their texts here
function RulesWindow.OnRowInitialized(row)
    row:GetNamedChild("Edit"):SetText(GetString(SI_ULTRAASSISTANT_RULES_EDIT))
    row:GetNamedChild("Remove"):SetText(GetString(SI_ULTRAASSISTANT_RULES_REMOVE))
end
