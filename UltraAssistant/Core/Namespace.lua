-- Ultra Assistant: the only global table of the add-on. Every file adds its part to it.

UltraAssistant = {
    name = "UltraAssistant",
    displayName = "Ultra Assistant",
    version = "2.9.2",
    savedVariablesName = "UltraAssistantSavedVariables",
    savedVariablesVersion = 1,

    -- filled by the modules, in the order they are registered (= order in the settings menu)
    modules = {},
    moduleOrder = {},
}

local UA = UltraAssistant

-- Registers a module. A module is a table with these optional fields:
--   name       unique key; also the key of its settings ("UA.settings[name]")
--   defaults   default settings of the module
--   Initialize function(module, settings), called once after the saved variables are loaded
--   BuildMenu  function(module, controls), adds the module's controls to the settings panel
function UA:RegisterModule(module)
    assert(type(module) == "table" and type(module.name) == "string", "module needs a name")
    assert(self.modules[module.name] == nil, "module registered twice: " .. module.name)
    self.modules[module.name] = module
    self[module.name] = module -- short access, e.g. UltraAssistant.Junk (used by the key bindings)
    table.insert(self.moduleOrder, module.name)
    return module
end

function UA:GetModule(name)
    return self.modules[name]
end

-- Banking rules, permanent junk or the shopping list changed (the rules window listens)
UltraAssistant.RULES_CHANGED_CALLBACK = "UltraAssistant_RulesChanged"
function UltraAssistant.FireRulesChanged()
    CALLBACK_MANAGER:FireCallbacks(UltraAssistant.RULES_CHANGED_CALLBACK)
end
