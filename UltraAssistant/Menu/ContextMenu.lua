local UA = UltraAssistant

-- "Ultra Assistant" entry in the right-click menu of inventory items (through LibCustomMenu, so it works together
-- with every other add-on that adds entries there).
local ContextMenu = {}
UA.ContextMenu = ContextMenu

local function IsSupportedBag(bagId)
    return bagId == BAG_BACKPACK or bagId == BAG_BANK or bagId == BAG_SUBSCRIBER_BANK or IsHouseBankBag(bagId)
end

local function PermanentEntry(bagId, slotIndex, itemId)
    return {
        label = GetString(UA.Junk.IsPermanentJunk(bagId, slotIndex) and SI_ULTRAASSISTANT_CONTEXT_REMOVE_PERMANENT_JUNK
                or SI_ULTRAASSISTANT_CONTEXT_ADD_PERMANENT_JUNK),
        callback = function()
            if GetItemId(bagId, slotIndex) == itemId then UA.Junk.TogglePermanentJunk(bagId, slotIndex) end
        end,
    }
end

-- Entries for one item (also used by the tests)
function ContextMenu.GetEntries(bagId, slotIndex)
    if not bagId or not slotIndex or (bagId ~= BAG_WORN and not IsSupportedBag(bagId)) then return nil end
    local itemId = GetItemId(bagId, slotIndex)
    if itemId == 0 then return nil end

    if bagId == BAG_WORN then
        if GetItemType(bagId, slotIndex) ~= ITEMTYPE_ARMOR then return nil end
        return { PermanentEntry(bagId, slotIndex, itemId) }
    end

    local entries = {}
    -- first, so it stays visible when the menu opens near the bottom of the screen
    -- food / drink and other long buffs (only for items in the backpack, which can be used)
    local Consume = UA.Consume
    local buffKey = bagId == BAG_BACKPACK and ((Consume.IsFood(bagId, slotIndex) and Consume.BUFF_FOOD)
            or (Consume.IsEffectItem(bagId, slotIndex) and Consume.BUFF_EFFECT))
    if buffKey then
        if Consume.GetChosenItemId(buffKey) == itemId then
            entries[#entries + 1] = {
                label = GetString(SI_ULTRAASSISTANT_CONTEXT_STOP_BUFF),
                callback = function() Consume.StopBuff(buffKey) end,
            }
        else
            entries[#entries + 1] = {
                label = GetString(buffKey == Consume.BUFF_FOOD and SI_ULTRAASSISTANT_CONTEXT_CHOOSE_FOOD or SI_ULTRAASSISTANT_CONTEXT_CHOOSE_EFFECT),
                callback = function() Consume.ChooseBuffItem(buffKey, bagId, slotIndex) end,
            }
        end
        entries[#entries + 1] = { label = "-", callback = function() end }
    end

    local candidate = bagId == BAG_BACKPACK and UA.Junk.StolenGearCandidate(slotIndex)
    if candidate then
        entries[#entries + 1] = {
            label = GetString(SI_ULTRAASSISTANT_CONTEXT_DESTROY_GEAR),
            callback = function() UA.Junk.ApplyStolenGearRule(slotIndex, candidate) end,
        }
        entries[#entries + 1] = { label = "-", callback = function() end }
    end

    local rule = UA.Banking.GetRule(itemId)
    entries[#entries + 1] = {
        label = GetString(rule and SI_ULTRAASSISTANT_CONTEXT_EDIT_RULE or SI_ULTRAASSISTANT_CONTEXT_ADD_RULE),
        callback = function() UA.ItemRuleDialog.Show(bagId, slotIndex) end,
    }
    if rule then
        entries[#entries + 1] = {
            label = GetString(SI_ULTRAASSISTANT_CONTEXT_REMOVE_RULE),
            callback = function() UA.Banking.RemoveRule(itemId) end,
        }
    end
    entries[#entries + 1] = { label = "-", callback = function() end }
    entries[#entries + 1] = PermanentEntry(bagId, slotIndex, itemId)
    if UA.Research.CanPick(bagId, slotIndex) then
        entries[#entries + 1] = {
            label = GetString(UA.Research.IsReserved(bagId, slotIndex) and SI_ULTRAASSISTANT_CONTEXT_RESEARCH_NEVER
                    or SI_ULTRAASSISTANT_CONTEXT_RESEARCH_USE),
            callback = function()
                if GetItemId(bagId, slotIndex) == itemId then UA.Research.TogglePick(bagId, slotIndex) end
            end,
        }
    end
    if bagId == BAG_BACKPACK and UA.Junk.IsCompanionItem(bagId, slotIndex) then -- the game has no entry for these
        entries[#entries + 1] = {
            label = GetString(UA.Junk.IsCompanionJunk(bagId, slotIndex) and SI_ULTRAASSISTANT_CONTEXT_COMPANION_UNJUNK
                    or SI_ULTRAASSISTANT_CONTEXT_COMPANION_JUNK),
            callback = function()
                if GetItemId(bagId, slotIndex) == itemId then UA.Junk.ToggleCompanionJunk(bagId, slotIndex) end
            end,
        }
    end

    -- shopping list
    entries[#entries + 1] = { label = "-", callback = function() end }
    local stock = UA.Repair.GetStockAmount(itemId)
    entries[#entries + 1] = {
        label = stock and zo_strformat(GetString(SI_ULTRAASSISTANT_CONTEXT_EDIT_STOCK), stock) or GetString(SI_ULTRAASSISTANT_CONTEXT_ADD_STOCK),
        callback = function() UA.StockDialog.Show(bagId, slotIndex) end,
    }
    if stock then
        entries[#entries + 1] = {
            label = GetString(SI_ULTRAASSISTANT_CONTEXT_REMOVE_STOCK),
            callback = function() UA.Repair.SetStock(bagId, slotIndex, nil) end,
        }
    end

    return entries
end

function ContextMenu.Register()
    UA.StockDialog.Register()
    LibCustomMenu:RegisterContextMenu(function(inventorySlot)
        local entries = ContextMenu.GetEntries(ZO_Inventory_GetBagAndIndex(inventorySlot))
        if entries then
            AddCustomSubMenuItem(UA.displayName, entries)
        end
    end, LibCustomMenu.CATEGORY_LATE)
end
