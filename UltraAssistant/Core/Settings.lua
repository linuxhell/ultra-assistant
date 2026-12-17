local UA = UltraAssistant
local Utils = UA.Utils

-- Saved variables
--   Account (per server): the settings shared by all characters of the account
--   Character (per server, by character id so a rename keeps them): only the switch
--   "use own settings for this character" and, when it is on, that character's own settings
local Settings = {}
UA.Settings = Settings

local GENERAL_DEFAULTS = {
    silentMode = false,
    welcomeMessage = true,
    jumpOutside = false,
}

local function BuildDefaults()
    local defaults = { General = GENERAL_DEFAULTS }
    for _, name in ipairs(UA.moduleOrder) do
        defaults[name] = UA.modules[name].defaults or {}
    end
    return defaults
end

function Settings.Load()
    local defaults = BuildDefaults()
    Settings.defaults = defaults

    local worldName = GetWorldName()
    local account = ZO_SavedVars:NewAccountWide(UA.savedVariablesName, UA.savedVariablesVersion, "Account", defaults, worldName)
    local character = ZO_SavedVars:NewCharacterIdSettings(UA.savedVariablesName, UA.savedVariablesVersion, "Character",
            { useCharacterSettings = false, settings = {} }, worldName)

    UA.accountSettings = account
    UA.characterSettings = character
    -- things the add-on remembers (not settings, so not part of import / export)
    UA.data = ZO_SavedVars:NewAccountWide(UA.savedVariablesName, UA.savedVariablesVersion, "Data",
            { storedCounts = { house = {}, houseBags = {}, vault = {}, guild = {} } }, worldName)
    -- things remembered per character (by character id), e.g. the chosen food
    UA.characterData = ZO_SavedVars:NewCharacterIdSettings(UA.savedVariablesName, UA.savedVariablesVersion, "CharacterData",
            { consume = { buffs = {} }, banking = { kept = {}, withdrawn = {} } }, worldName)

    -- Older character saves may have only the original protection counts.
    local banking = UA.characterData.banking
    banking.withdrawn = banking.withdrawn or {}

    if character.useCharacterSettings then
        -- first time: start with a copy of the account settings
        if next(character.settings) == nil then
            for name in pairs(defaults) do
                character.settings[name] = Utils.DeepCopy(account[name])
            end
        end
        UA.settings = Utils.FillDefaults(character.settings, defaults)
    else
        UA.settings = account
    end
end

function Settings.IsUsingCharacterSettings()
    return UA.characterSettings.useCharacterSettings
end

-- Takes effect after a UI reload (the menu asks for it).
function Settings.SetUseCharacterSettings(isEnabled)
    UA.characterSettings.useCharacterSettings = isEnabled
    if not isEnabled then
        UA.characterSettings.settings = {}
    end
end

-- Replaces the settings of the given modules (only known modules and only the active settings).
function Settings.Replace(newSettingsByModule)
    for name, defaults in pairs(Settings.defaults) do
        local newSettings = newSettingsByModule[name]
        if type(newSettings) == "table" then
            local target = UA.settings[name]
            ZO_ClearTable(target)
            for key, value in pairs(newSettings) do target[key] = Utils.DeepCopy(value) end
            Utils.FillDefaults(target, defaults)
        end
    end
end

-- Only the module settings (no internal keys of the saved variables).
function Settings.GetExportableSettings()
    local exportable = {}
    for name in pairs(Settings.defaults) do
        exportable[name] = UA.settings[name]
    end
    return exportable
end
