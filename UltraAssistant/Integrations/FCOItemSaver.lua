local UA = UltraAssistant

-- Optional: FCO ItemSaver. Only the API functions that tell whether an item is protected at a
-- certain panel are used (as asked by its author), never FCOIS.IsMarked for protection.
local FCOISIntegration = {}
UA.FCOIS = FCOISIntegration

local function IsLockedAt(apiFunctionName, bagId, slotIndex)
    if type(FCOIS) ~= "table" then return false end
    local apiFunction = FCOIS[apiFunctionName]
    if type(apiFunction) ~= "function" then return false end
    return apiFunction(bagId, slotIndex) == true
end

function FCOISIntegration.IsSellLocked(bagId, slotIndex)
    if IsItemStolen(bagId, slotIndex) then
        return IsLockedAt("IsFenceSellLocked", bagId, slotIndex)
    end
    return IsLockedAt("IsVendorSellLocked", bagId, slotIndex)
end

function FCOISIntegration.IsDestroyLocked(bagId, slotIndex)
    return IsLockedAt("IsDestroyLocked", bagId, slotIndex)
end
