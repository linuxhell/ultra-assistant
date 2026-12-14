local UA = UltraAssistant

-- "Ultra Assistant" entry in the right-click menu of inventory items (through LibCustomMenu, so it works together
-- with every other add-on that adds entries there).
local ContextMenu = {}
UA.ContextMenu = ContextMenu

local function IsSupportedBag(bagId)
    return bagId == BAG_BACKPACK or bagId == BAG_BANK or bagId == BAG_SUBSCRIBER_BANK or IsHouseBankBag(bagId)
end

-- Entries for one item (also used by the tests)
function ContextMenu.GetEntries(bagId, slotIndex)
    if not bagId or not slotIndex or not IsSupportedBag(bagId) then return nil end
    local itemId = GetItemId(bagId, slotIndex)
    if itemId == 0 then return nil end

    local rule = UA.Banking.GetRule(itemId)
    local entries = {
        {
            label = GetString(rule and SI_ULTRAASSISTANT_CONTEXT_EDIT_RULE or SI_ULTRAASSISTANT_CONTEXT_ADD_RULE),
            callback = function() UA.ItemRuleDialog.Show(bagId, slotIndex) end,
        },
    }
    if rule then
        entries[#entries + 1] = {
            label = GetString(SI_ULTRAASSISTANT_CONTEXT_REMOVE_RULE),
            callback = function() UA.Banking.RemoveRule(itemId) end,
        }
    end
    entries[#entries + 1] = { label = "-", callback = function() end }
    entries[#entries + 1] = {
        label = GetString(UA.Junk.IsPermanentJunk(bagId, slotIndex) and SI_ULTRAASSISTANT_CONTEXT_REMOVE_PERMANENT_JUNK
                or SI_ULTRAASSISTANT_CONTEXT_ADD_PERMANENT_JUNK),
        callback = function() UA.Junk.TogglePermanentJunk(bagId, slotIndex) end,
    }
    return entries
end

function ContextMenu.Register()
    LibCustomMenu:RegisterContextMenu(function(inventorySlot)
        local entries = ContextMenu.GetEntries(ZO_Inventory_GetBagAndIndex(inventorySlot))
        if entries then
            AddCustomSubMenuItem(UA.displayName, entries)
        end
    end, LibCustomMenu.CATEGORY_LATE)
end
