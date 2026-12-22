local UA = UltraAssistant
local Utils, Events = UA.Utils, UA.Events

-- ---------------------------------------------------------------------------------------------------------------------
-- Merchants: first sell the junk, then repair and buy (the gold of the sale arrives a moment later)

local REPAIR_AFTER_SALE_DELAY_MS = 750

local function OnStoreOpened()
    local hasSoldJunk = UA.Junk.OnStoreOpened()
    if hasSoldJunk then
        Events.CallLater("RepairAfterSale", REPAIR_AFTER_SALE_DELAY_MS, UA.Repair.OnStoreOpened)
    else
        UA.Repair.OnStoreOpened()
    end
end

local function OnStoreClosed()
    Events.Cancel("RepairAfterSale")
    UA.Junk.OnStoreClosed()
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Slash command

-- ---------------------------------------------------------------------------------------------------------------------
-- Primary house

function UA.GoHome()
    local houseId = GetHousingPrimaryHouse()
    if houseId == 0 then
        Utils.PrintAlways(SI_ULTRAASSISTANT_CHAT_NO_PRIMARY_HOUSE)
        return
    end
    RequestJumpToHouse(houseId, UA.settings.General.jumpOutside)
end

local function OnPlayerActivated()
    Events.Unregister("Welcome", EVENT_PLAYER_ACTIVATED)
    if UA.settings.General.welcomeMessage then
        Utils.Print(SI_ULTRAASSISTANT_CHAT_WELCOME, UA.version)
    end
end

local function PrintHelp()
    Utils.PrintAlways(SI_ULTRAASSISTANT_SLASH_HELP)
end

local SLASH_ACTIONS = {
    [""] = function() UA.Menu.Open() end,
    help = PrintHelp,
    rules = function() UA.RulesWindow.Show() end,
    bankstatus = UA.Banking.PrintBankStatus,
    research = function() UA.Research.PrintStatus() end,
    bank = function() UA.RulesWindow.Show(UA.RulesWindow.TAB_BANKING) end,
    junk = function() UA.RulesWindow.Show(UA.RulesWindow.TAB_JUNK) end,
    shop = function() UA.RulesWindow.Show(UA.RulesWindow.TAB_SHOPPING) end,
    home = function() UA.GoHome() end,
    debug = function()
        UA.isDebugEnabled = not UA.isDebugEnabled
        Utils.PrintAlways(UA.isDebugEnabled and SI_ULTRAASSISTANT_SLASH_DEBUG_ON or SI_ULTRAASSISTANT_SLASH_DEBUG_OFF)
    end,
}

local function OnSlashCommand(text)
    local command = zo_strlower(zo_strtrim(text))
    local id = tonumber(command:match("^junkstatus%s+(%d+)$"))
    if id and id > 0 then return UA.Junk.PrintStatus(id) end
    local action = SLASH_ACTIONS[command]
    if action then action() else PrintHelp() end
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Start

local function Initialize()
    UA.Settings.Load()
    for _, name in ipairs(UA.moduleOrder) do
        local module = UA.modules[name]
        if module.Initialize then module:Initialize() end
    end

    Events.Register("StoreOpened", EVENT_OPEN_STORE, OnStoreOpened)
    Events.Register("StoreClosed", EVENT_CLOSE_STORE, OnStoreClosed) -- merchants and fences

    UA.Menu.Create()
    UA.ContextMenu.Register()
    Events.Register("Welcome", EVENT_PLAYER_ACTIVATED, OnPlayerActivated)
    SLASH_COMMANDS["/ua"] = OnSlashCommand
    SLASH_COMMANDS["/ultraassistant"] = OnSlashCommand
end

local function OnAddOnLoaded(_, addOnName)
    if addOnName ~= UA.name then return end
    Events.Unregister("AddOnLoaded", EVENT_ADD_ON_LOADED)
    Initialize()
end

Events.Register("AddOnLoaded", EVENT_ADD_ON_LOADED, OnAddOnLoaded)
