local UA = UltraAssistant

-- "Keep in stock" dialog: how many of an item Ultra Assistant should keep in the backpack by buying it at merchants.
-- A plain game dialog with a number field.
local StockDialog = {}
UA.StockDialog = StockDialog

local DIALOG_NAME = "ULTRAASSISTANT_STOCK"

function StockDialog.Register()
    ZO_Dialogs_RegisterCustomDialog(DIALOG_NAME, {
        title = { text = SI_ULTRAASSISTANT_STOCK_DIALOG_TITLE },
        mainText = { text = SI_ULTRAASSISTANT_STOCK_DIALOG_TEXT },
        editBox = { textType = TEXT_TYPE_NUMERIC_UNSIGNED_INT, maxInputCharacters = 4 },
        buttons = {
            {
                text = SI_ULTRAASSISTANT_DIALOG_SAVE,
                requiresTextInput = true,
                callback = function(dialog)
                    local amount = tonumber(ZO_Dialogs_GetEditBoxText(dialog)) or 0
                    UA.Repair.SetStockForItem(dialog.data.itemId, dialog.data.itemLink, amount > 0 and amount or nil)
                end,
            },
            { text = SI_DIALOG_CANCEL },
        },
    })
end

function StockDialog.ShowForItem(itemId, itemLink)
    local current = UA.Repair.GetStockAmount(itemId)
    ZO_Dialogs_ShowDialog(DIALOG_NAME, { itemId = itemId, itemLink = itemLink },
            { mainTextParams = { itemLink }, initialEditText = tostring(current or 10) })
end

function StockDialog.Show(bagId, slotIndex)
    StockDialog.ShowForItem(GetItemId(bagId, slotIndex), GetItemLink(bagId, slotIndex, LINK_STYLE_BRACKETS))
end
