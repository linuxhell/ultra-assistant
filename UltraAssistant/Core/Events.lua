local UA = UltraAssistant
local EVENT_MANAGER = EVENT_MANAGER

-- Small helper around EVENT_MANAGER: every registration gets a unique namespace
-- ("UltraAssistant_<id>"), and the event filters are given in the same call, e.g.
--   Events.Register("JunkNewItem", EVENT_INVENTORY_SINGLE_SLOT_UPDATE, OnSlotUpdate,
--       REGISTER_FILTER_BAG_ID, BAG_BACKPACK, REGISTER_FILTER_IS_NEW_ITEM, true)
local Events = {}
UA.Events = Events

local function GetNamespace(id)
    return UA.name .. "_" .. id
end

-- Registering an id again replaces the old registration (and its filters).
function Events.Register(id, eventCode, callback, ...)
    local namespace = GetNamespace(id)
    EVENT_MANAGER:UnregisterForEvent(namespace, eventCode)
    EVENT_MANAGER:RegisterForEvent(namespace, eventCode, callback)
    if select("#", ...) > 0 then
        EVENT_MANAGER:AddFilterForEvent(namespace, eventCode, ...)
    end
end

function Events.Unregister(id, eventCode)
    EVENT_MANAGER:UnregisterForEvent(GetNamespace(id), eventCode)
end

-- Registers or unregisters, depending on isEnabled; used when a setting is switched on or off.
function Events.SetRegistered(isEnabled, id, eventCode, callback, ...)
    if isEnabled then
        Events.Register(id, eventCode, callback, ...)
    else
        Events.Unregister(id, eventCode)
    end
end

-- Runs callback once after delayMs; a new call with the same id replaces the pending one.
function Events.CallLater(id, delayMs, callback)
    local namespace = GetNamespace("CallLater_" .. id)
    EVENT_MANAGER:UnregisterForUpdate(namespace)
    EVENT_MANAGER:RegisterForUpdate(namespace, delayMs, function()
        EVENT_MANAGER:UnregisterForUpdate(namespace)
        callback()
    end)
end

-- Runs callback every intervalMs until Events.Cancel(id) (or a new Every / CallLater with the same id)
function Events.Every(id, intervalMs, callback)
    local namespace = GetNamespace("CallLater_" .. id)
    EVENT_MANAGER:UnregisterForUpdate(namespace)
    EVENT_MANAGER:RegisterForUpdate(namespace, intervalMs, callback)
end

function Events.Cancel(id)
    EVENT_MANAGER:UnregisterForUpdate(GetNamespace("CallLater_" .. id))
end
