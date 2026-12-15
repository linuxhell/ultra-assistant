local UA = UltraAssistant

-- Dialog for the banking rule of one item (where to keep it, how many, destroy what is looted above that).
-- The control is defined in ItemRuleDialog.xml and registered as a game dialog, so it looks and behaves like one.
local Dialog = {}
UA.ItemRuleDialog = Dialog

local DIALOG_NAME = "ULTRAASSISTANT_ITEM_RULE"
local ICON_SIZE = 32

local selectedChoice

local function FillLocations(currentRule, itemType)
    local comboBox = Dialog.locationComboBox
    comboBox:ClearItems()
    local entryToSelect
    for _, choice in ipairs(UA.Banking.GetLocationChoices(itemType)) do
        local entry = comboBox:CreateItemEntry(choice.name, function() selectedChoice = choice end)
        comboBox:AddItem(entry, ZO_COMBOBOX_SUPPRESS_UPDATE)
        local isCurrent = currentRule and choice.location == currentRule.location and choice.guildId == currentRule.guildId
                and choice.houseBag == currentRule.houseBag
        if entryToSelect == nil or isCurrent then
            entryToSelect = entry
            selectedChoice = choice
        end
    end
    comboBox:SelectItem(entryToSelect)
end

local function Setup(dialog, data)
    local rule = UA.Banking.GetRule(data.itemId)
    local maxStack = data.maxStack
    local icon = zo_iconFormat(GetItemLinkIcon(data.itemLink), ICON_SIZE, ICON_SIZE)
    Dialog.itemLabel:SetText(icon .. " " .. data.itemLink)
    FillLocations(rule, GetItemLinkItemType(data.itemLink))
    -- new rules: one full stack, and for stackable items the excess is destroyed (can be changed here)
    Dialog.amountEdit:SetText(tostring(rule and rule.amount or maxStack))
    ZO_CheckButton_SetCheckState(Dialog.destroyCheckButton, (rule and rule.destroyExcess) or (rule == nil and maxStack > 1))
end

local EXCESS_DIALOG_NAME = "ULTRAASSISTANT_DESTROY_EXCESS"

local function Save(dialog)
    local data = dialog.data
    local amount = tonumber(Dialog.amountEdit:GetText()) or 0
    local destroyExcess = ZO_CheckButton_IsChecked(Dialog.destroyCheckButton)
    UA.Banking.SetRule(data.itemId, {
        link = data.itemLink,
        location = selectedChoice.location,
        guildId = selectedChoice.guildId,
        houseBag = selectedChoice.houseBag,
        amount = amount,
        destroyExcess = destroyExcess,
    })
    -- already above the amount (e.g. the bank holds it all): offer to destroy what is in the backpack now
    local excess = destroyExcess and UA.Banking.GetBackpackExcess(data.itemId) or 0
    if excess > 0 then
        ZO_Dialogs_ShowDialog(EXCESS_DIALOG_NAME, { itemId = data.itemId }, { mainTextParams = { excess, data.itemLink, amount } })
    end
end

local function RegisterExcessDialog()
    ZO_Dialogs_RegisterCustomDialog(EXCESS_DIALOG_NAME, {
        title = { text = SI_ULTRAASSISTANT_DIALOG_EXCESS_TITLE },
        mainText = { text = SI_ULTRAASSISTANT_DIALOG_EXCESS_TEXT },
        buttons = {
            { text = SI_ULTRAASSISTANT_DIALOG_EXCESS_DESTROY, callback = function(dialog) UA.Banking.DestroyBackpackExcess(dialog.data.itemId) end },
            { text = SI_ULTRAASSISTANT_DIALOG_EXCESS_KEEP },
        },
    })
end

function Dialog.OnInitialized(control)
    Dialog.control = control
    Dialog.itemLabel = control:GetNamedChild("Item")
    Dialog.amountEdit = control:GetNamedChild("AmountEdit")
    Dialog.destroyCheckButton = control:GetNamedChild("Destroy")
    Dialog.locationComboBox = ZO_ComboBox_ObjectFromContainer(control:GetNamedChild("Location"))

    control:GetNamedChild("LocationLabel"):SetText(GetString(SI_ULTRAASSISTANT_DIALOG_LOCATION))
    control:GetNamedChild("AmountLabel"):SetText(GetString(SI_ULTRAASSISTANT_DIALOG_AMOUNT))
    control:GetNamedChild("Hint"):SetText(GetString(SI_ULTRAASSISTANT_DIALOG_HINT))
    ZO_CheckButton_SetLabelText(Dialog.destroyCheckButton, GetString(SI_ULTRAASSISTANT_DIALOG_DESTROY))

    RegisterExcessDialog()
    ZO_Dialogs_RegisterCustomDialog(DIALOG_NAME, {
        customControl = control,
        title = { text = SI_ULTRAASSISTANT_DIALOG_TITLE },
        setup = Setup,
        buttons = {
            {
                control = control:GetNamedChild("Confirm"),
                keybind = "DIALOG_PRIMARY",
                text = SI_ULTRAASSISTANT_DIALOG_SAVE,
                callback = Save,
            },
            {
                control = control:GetNamedChild("Cancel"),
                keybind = "DIALOG_NEGATIVE",
                text = SI_DIALOG_CANCEL,
            },
        },
    })
end

function Dialog.Show(bagId, slotIndex)
    local itemId = GetItemId(bagId, slotIndex)
    if itemId == 0 then return end
    local _, maxStack = GetSlotStackSize(bagId, slotIndex)
    ZO_Dialogs_ShowDialog(DIALOG_NAME, { itemId = itemId, itemLink = GetItemLink(bagId, slotIndex, LINK_STYLE_BRACKETS), maxStack = maxStack })
end

-- Edit an existing rule (from the rules window, where the item may not be in a bag)
function Dialog.ShowForRule(itemId)
    local rule = UA.Banking.GetRule(itemId)
    ZO_Dialogs_ShowDialog(DIALOG_NAME, { itemId = itemId, itemLink = rule.link, maxStack = rule.amount })
end
