local UA = UltraAssistant

-- Optional: FCO ItemSaver. Only the API functions that tell whether an item is protected at a
-- certain panel are used (as asked by its author), never FCOIS.IsMarked for protection.
-- The research icon is the one mark Ultra Assistant sets itself (Research module).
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

-- Research icon ------------------------------------------------------------------------------------------------------

function FCOISIntegration.CanMark()
    return type(FCOIS) == "table" and type(FCOIS.MarkItem) == "function" and type(FCOIS.IsMarked) == "function"
            and FCOIS_CON_ICON_RESEARCH ~= nil
end

function FCOISIntegration.IsMarkedForResearch(bagId, slotIndex)
    return FCOISIntegration.CanMark() and FCOIS.IsMarked(bagId, slotIndex, FCOIS_CON_ICON_RESEARCH) == true
end

-- Returns false when FCO ItemSaver refused. isLast: the last change of several, the inventory lists are updated once
function FCOISIntegration.SetResearchMark(bagId, slotIndex, isMarked, isLast)
    return FCOIS.MarkItem(bagId, slotIndex, FCOIS_CON_ICON_RESEARCH, isMarked, isLast) ~= false
end

-- Is research locked by another mark? The research icon alone never blocks it, whatever FCO ItemSaver is set to.
function FCOISIntegration.IsResearchBlocked(bagId, slotIndex)
    if not FCOISIntegration.IsLockedAt("IsResearchLocked", bagId, slotIndex) then return false end
    if not FCOISIntegration.IsMarkedForResearch(bagId, slotIndex) then return true end
    return FCOIS.IsMarked(bagId, slotIndex, FCOIS_CON_ICONS_ALL or -1, FCOIS_CON_ICON_RESEARCH) == true
end
