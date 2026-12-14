local UA = UltraAssistant

-- Optional: FCO ItemSaver. Only the API functions that tell whether an item is protected at a
-- certain panel are used (as asked by its author), never FCOIS.IsMarked for protection.
local FCOISIntegration = {}
UA.FCOIS = FCOISIntegration

function FCOISIntegration.IsLockedAt(apiFunctionName, bagId, slotIndex)
    if type(FCOIS) ~= "table" then return false end
    local apiFunction = FCOIS[apiFunctionName]
    if type(apiFunction) ~= "function" then return false end
    return apiFunction(bagId, slotIndex) == true
end

function FCOISIntegration.IsSellLocked(bagId, slotIndex)
    if IsItemStolen(bagId, slotIndex) then
        return FCOISIntegration.IsLockedAt("IsFenceSellLocked", bagId, slotIndex)
    end
    return FCOISIntegration.IsLockedAt("IsVendorSellLocked", bagId, slotIndex)
end

function FCOISIntegration.IsDestroyLocked(bagId, slotIndex)
    return FCOISIntegration.IsLockedAt("IsDestroyLocked", bagId, slotIndex)
end
