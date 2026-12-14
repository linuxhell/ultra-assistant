local UA = UltraAssistant
local Utils = UA.Utils

-- Settings panel (LibAddonMenu-2.0). Layout:
--   General | Repair | Junk | Stolen items | Banking | Loot | Import / Export
-- Each module fills its own submenu through Module:BuildMenu(controls), using the helpers below.
local Menu = {}
UA.Menu = Menu

local LAM = LibAddonMenu2
local PANEL_ID = "UltraAssistantPanel"

-- ---------------------------------------------------------------------------------------------------------------------
-- Control helpers

function Menu.Header(nameId)
    return { type = "header", name = GetString(nameId), width = "full" }
end

function Menu.Description(textId, titleId)
    return { type = "description", title = titleId and GetString(titleId), text = GetString(textId), width = "full" }
end

function Menu.AddSubmenu(controls, nameId, submenuControls)
    controls[#controls + 1] = { type = "submenu", name = GetString(nameId), controls = submenuControls }
end

-- Item quality dropdown values: OFF (-1) and the item qualities from Trash to Legendary
Menu.QUALITY_OFF = -1
function Menu.GetQualityChoices()
    local names, values = { GetString(SI_ULTRAASSISTANT_QUALITY_OFF) }, { Menu.QUALITY_OFF }
    for quality = ITEM_DISPLAY_QUALITY_TRASH, ITEM_DISPLAY_QUALITY_LEGENDARY do
        local color = GetItemQualityColor(quality)
        names[#names + 1] = color:Colorize(GetString("SI_ITEMDISPLAYQUALITY", quality))
        values[#values + 1] = quality
    end
    return names, values
end

-- Creates control builders bound to a settings table and its defaults (both given as functions, because the
-- active settings table is only known after loading).
-- A setting is addressed by group and key: table[group][key]. group may be nil (table[key]), a key, or a list
-- of keys for deeper tables ({ "destroy", "junk" } -> table.destroy.junk[key]).
-- options: onChange (function), disabledBy (group whose "enabled" must be on, or a function),
--          warningId, requiresReload
function Menu.TableBinder(getTable, getDefaults)
    local binder = {}

    local function Resolve(root, group)
        if group == nil then return root end
        if type(group) ~= "table" then return root[group] end
        local result = root
        for _, key in ipairs(group) do result = result[key] end
        return result
    end
    local function GetTable(group) return Resolve(getTable(), group) end
    local function GetDefault(group, key) return Resolve(getDefaults(), group)[key] end

    local function Base(controlType, group, key, nameId, tooltipId, options)
        options = options or {}
        local disabled = options.disabledBy
        if type(disabled) == "string" then
            local disabledGroup = disabled
            disabled = function() return not GetTable(disabledGroup).enabled end
        end
        return {
            type = controlType,
            name = GetString(nameId),
            tooltip = tooltipId and GetString(tooltipId),
            getFunc = function() return GetTable(group)[key] end,
            setFunc = function(value)
                GetTable(group)[key] = value
                if options.onChange then options.onChange(value) end
            end,
            default = GetDefault(group, key),
            disabled = disabled,
            warning = options.warningId and GetString(options.warningId),
            requiresReload = options.requiresReload,
            width = "full",
        }
    end

    function binder.Checkbox(group, key, nameId, tooltipId, options)
        return Base("checkbox", group, key, nameId, tooltipId, options)
    end

    function binder.Slider(group, key, nameId, tooltipId, min, max, step, options)
        local control = Base("slider", group, key, nameId, tooltipId, options)
        control.min, control.max, control.step = min, max, step or 1
        return control
    end

    function binder.Dropdown(group, key, nameId, tooltipId, choices, choicesValues, options)
        local control = Base("dropdown", group, key, nameId, tooltipId, options)
        control.choices, control.choicesValues = choices, choicesValues
        return control
    end

    function binder.QualityDropdown(group, key, nameId, tooltipId, options)
        local names, values = Menu.GetQualityChoices()
        return binder.Dropdown(group, key, nameId, tooltipId, names, values, options)
    end

    return binder
end

-- Control builders bound to the settings of one module: UA.settings[moduleName]
function Menu.Binder(moduleName)
    return Menu.TableBinder(function() return UA.settings[moduleName] end,
            function() return UA.Settings.defaults[moduleName] end)
end

-- ---------------------------------------------------------------------------------------------------------------------
-- General and Import / Export

local transferText = ""

local function BuildGeneralControls(controls)
    local general = Menu.Binder("General")
    controls[#controls + 1] = Menu.Header(SI_ULTRAASSISTANT_GENERAL_HEADER)
    controls[#controls + 1] = Menu.Description(SI_ULTRAASSISTANT_GENERAL_DESCRIPTION)
    controls[#controls + 1] = general.Checkbox(nil, "silentMode", SI_ULTRAASSISTANT_GENERAL_SILENT, SI_ULTRAASSISTANT_GENERAL_SILENT_TOOLTIP)
    controls[#controls + 1] = general.Checkbox(nil, "welcomeMessage", SI_ULTRAASSISTANT_GENERAL_WELCOME)
    controls[#controls + 1] = general.Checkbox(nil, "jumpOutside", SI_ULTRAASSISTANT_GENERAL_JUMP_OUTSIDE, SI_ULTRAASSISTANT_GENERAL_JUMP_OUTSIDE_TOOLTIP)
    controls[#controls + 1] = {
        type = "checkbox",
        name = GetString(SI_ULTRAASSISTANT_GENERAL_CHARACTER_SETTINGS),
        tooltip = GetString(SI_ULTRAASSISTANT_GENERAL_CHARACTER_SETTINGS_TOOLTIP),
        getFunc = UA.Settings.IsUsingCharacterSettings,
        setFunc = UA.Settings.SetUseCharacterSettings,
        default = false,
        requiresReload = true,
        width = "full",
    }
end

local function BuildTransferControls(controls)
    Menu.AddSubmenu(controls, SI_ULTRAASSISTANT_TRANSFER_MENU, {
        Menu.Description(SI_ULTRAASSISTANT_TRANSFER_DESCRIPTION),
        {
            type = "button",
            name = GetString(SI_ULTRAASSISTANT_TRANSFER_EXPORT),
            func = function()
                transferText = UA.Serializer.Encode(UA.Settings.GetExportableSettings())
                local editBox = UltraAssistantTransferText and UltraAssistantTransferText.editbox
                if editBox then
                    editBox:SetText(transferText)
                    editBox:TakeFocus()
                    editBox:SelectAll()
                end
            end,
            width = "half",
        },
        {
            type = "button",
            name = GetString(SI_ULTRAASSISTANT_TRANSFER_IMPORT),
            isDangerous = true,
            warning = GetString(SI_ULTRAASSISTANT_TRANSFER_IMPORT_WARNING),
            func = function()
                local data, reason = UA.Serializer.Decode(transferText)
                if not data then
                    Utils.PrintAlways(reason == "checksum" and SI_ULTRAASSISTANT_TRANSFER_ERROR_CHECKSUM or SI_ULTRAASSISTANT_TRANSFER_ERROR_FORMAT)
                    return
                end
                UA.Settings.Replace(data)
                Utils.PrintAlways(SI_ULTRAASSISTANT_TRANSFER_DONE)
                ReloadUI("ingame")
            end,
            width = "half",
        },
        {
            type = "editbox",
            name = GetString(SI_ULTRAASSISTANT_TRANSFER_TEXT),
            getFunc = function() return transferText end,
            setFunc = function(text) transferText = text end,
            isMultiline = true,
            isExtraWide = true,
            maxChars = 100000,
            reference = "UltraAssistantTransferText",
            width = "full",
        },
    })
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Panel

function Menu.Open()
    LAM:OpenToPanel(Menu.panel)
end

function Menu.Create()
    Menu.panel = LAM:RegisterAddonPanel(PANEL_ID, {
        type = "panel",
        name = UA.displayName,
        displayName = UA.displayName,
        author = "linuxhell",
        version = UA.version,
        slashCommand = nil,
        registerForRefresh = true,
        registerForDefaults = true,
    })

    local controls = {}
    BuildGeneralControls(controls)
    for _, name in ipairs(UA.moduleOrder) do
        local module = UA.modules[name]
        if module.BuildMenu then module:BuildMenu(controls) end
    end
    BuildTransferControls(controls)
    LAM:RegisterOptionControls(PANEL_ID, controls)
end
