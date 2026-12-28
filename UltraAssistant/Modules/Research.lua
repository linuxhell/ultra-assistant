local UA = UltraAssistant
local Utils, Events = UA.Utils, UA.Events

-- Trait research
--   finds weapons, armor and jewelry with a trait this character still has to research, keeps the best item per trait
--   (not junked, not deconstructed), marks it with FCO ItemSaver's research icon, and tells the Worker module what to
--   research at a station once deconstructing is done
--   also answers "is this trait known already?" for any item link (see ResearchIcons.lua)
local Research = UA:RegisterModule({
    name = "Research",
    defaults = {
        enabled = false,
        markWithFCOIS = true,
        autoResearch = true,
        includeBank = true,
        skipSets = false,
        useUncollected = true, -- set pieces that are not in the collection yet
        -- byType: [key of TYPES] = { [trait type] = true/false }; slots: [key of SLOTS] = true/false; all filled below
        weapons = { minQuality = ITEM_DISPLAY_QUALITY_NORMAL, byType = {} },
        armor = { minQuality = ITEM_DISPLAY_QUALITY_NORMAL, byType = {}, slots = {} },
        jewelry = { minQuality = ITEM_DISPLAY_QUALITY_NORMAL, byType = {} },
        icons = { bags = true, stores = true, size = 20 },
    },
})

Research.STATE_KNOWN = "known"
Research.STATE_RESEARCHING = "researching"
Research.STATE_UNKNOWN = "unknown"

-- Traits that can be researched, in the order of the menu. Shields have armor traits.
local TRAITS = {
    weapons = { ITEM_TRAIT_TYPE_WEAPON_POWERED, ITEM_TRAIT_TYPE_WEAPON_CHARGED, ITEM_TRAIT_TYPE_WEAPON_PRECISE,
                ITEM_TRAIT_TYPE_WEAPON_INFUSED, ITEM_TRAIT_TYPE_WEAPON_DEFENDING, ITEM_TRAIT_TYPE_WEAPON_TRAINING,
                ITEM_TRAIT_TYPE_WEAPON_SHARPENED, ITEM_TRAIT_TYPE_WEAPON_DECISIVE, ITEM_TRAIT_TYPE_WEAPON_NIRNHONED },
    armor = { ITEM_TRAIT_TYPE_ARMOR_STURDY, ITEM_TRAIT_TYPE_ARMOR_IMPENETRABLE, ITEM_TRAIT_TYPE_ARMOR_REINFORCED,
              ITEM_TRAIT_TYPE_ARMOR_WELL_FITTED, ITEM_TRAIT_TYPE_ARMOR_TRAINING, ITEM_TRAIT_TYPE_ARMOR_INFUSED,
              ITEM_TRAIT_TYPE_ARMOR_PROSPEROUS, ITEM_TRAIT_TYPE_ARMOR_DIVINES, ITEM_TRAIT_TYPE_ARMOR_NIRNHONED },
    jewelry = { ITEM_TRAIT_TYPE_JEWELRY_ARCANE, ITEM_TRAIT_TYPE_JEWELRY_HEALTHY, ITEM_TRAIT_TYPE_JEWELRY_ROBUST,
                ITEM_TRAIT_TYPE_JEWELRY_TRIUNE, ITEM_TRAIT_TYPE_JEWELRY_INFUSED, ITEM_TRAIT_TYPE_JEWELRY_PROTECTIVE,
                ITEM_TRAIT_TYPE_JEWELRY_SWIFT, ITEM_TRAIT_TYPE_JEWELRY_HARMONY, ITEM_TRAIT_TYPE_JEWELRY_BLOODTHIRSTY },
}
local KIND_BY_TRAIT = {}
for kind, traits in pairs(TRAITS) do
    for _, trait in ipairs(traits) do
        KIND_BY_TRAIT[trait] = kind
    end
end

-- Item types, in the order of the menu: { key in the settings, name, weapon / armor / equip type of the game }
local TYPES = {
    weapons = {
        { "axe", SI_ULTRAASSISTANT_RESEARCH_TYPE_AXE, WEAPONTYPE_AXE },
        { "mace", SI_ULTRAASSISTANT_RESEARCH_TYPE_MACE, WEAPONTYPE_HAMMER },
        { "sword", SI_ULTRAASSISTANT_RESEARCH_TYPE_SWORD, WEAPONTYPE_SWORD },
        { "battleAxe", SI_ULTRAASSISTANT_RESEARCH_TYPE_BATTLE_AXE, WEAPONTYPE_TWO_HANDED_AXE },
        { "maul", SI_ULTRAASSISTANT_RESEARCH_TYPE_MAUL, WEAPONTYPE_TWO_HANDED_HAMMER },
        { "greatsword", SI_ULTRAASSISTANT_RESEARCH_TYPE_GREATSWORD, WEAPONTYPE_TWO_HANDED_SWORD },
        { "dagger", SI_ULTRAASSISTANT_RESEARCH_TYPE_DAGGER, WEAPONTYPE_DAGGER },
        { "bow", SI_ULTRAASSISTANT_RESEARCH_TYPE_BOW, WEAPONTYPE_BOW },
        { "infernoStaff", SI_ULTRAASSISTANT_RESEARCH_TYPE_INFERNO, WEAPONTYPE_FIRE_STAFF },
        { "iceStaff", SI_ULTRAASSISTANT_RESEARCH_TYPE_ICE, WEAPONTYPE_FROST_STAFF },
        { "lightningStaff", SI_ULTRAASSISTANT_RESEARCH_TYPE_LIGHTNING, WEAPONTYPE_LIGHTNING_STAFF },
        { "restorationStaff", SI_ULTRAASSISTANT_RESEARCH_TYPE_RESTORATION, WEAPONTYPE_HEALING_STAFF },
    },
    armor = {
        { "light", SI_ULTRAASSISTANT_RESEARCH_TYPE_LIGHT, ARMORTYPE_LIGHT },
        { "medium", SI_ULTRAASSISTANT_RESEARCH_TYPE_MEDIUM, ARMORTYPE_MEDIUM },
        { "heavy", SI_ULTRAASSISTANT_RESEARCH_TYPE_HEAVY, ARMORTYPE_HEAVY },
        { "shield", SI_ULTRAASSISTANT_RESEARCH_TYPE_SHIELD }, -- a weapon type of the game, see GetTypeKeys
    },
    jewelry = {
        { "ring", SI_ULTRAASSISTANT_RESEARCH_TYPE_RING, EQUIP_TYPE_RING },
        { "necklace", SI_ULTRAASSISTANT_RESEARCH_TYPE_NECKLACE, EQUIP_TYPE_NECK },
    },
}
local SLOTS = { -- armor pieces (not for shields)
    { "head", SI_ULTRAASSISTANT_RESEARCH_SLOT_HEAD, EQUIP_TYPE_HEAD },
    { "shoulders", SI_ULTRAASSISTANT_RESEARCH_SLOT_SHOULDERS, EQUIP_TYPE_SHOULDERS },
    { "chest", SI_ULTRAASSISTANT_RESEARCH_SLOT_CHEST, EQUIP_TYPE_CHEST },
    { "hands", SI_ULTRAASSISTANT_RESEARCH_SLOT_HANDS, EQUIP_TYPE_HAND },
    { "waist", SI_ULTRAASSISTANT_RESEARCH_SLOT_WAIST, EQUIP_TYPE_WAIST },
    { "legs", SI_ULTRAASSISTANT_RESEARCH_SLOT_LEGS, EQUIP_TYPE_LEGS },
    { "feet", SI_ULTRAASSISTANT_RESEARCH_SLOT_FEET, EQUIP_TYPE_FEET },
}
-- [game type] = key; every kind has its own table, because the numbers of the game's enumerations overlap
local KEY_BY_TYPE, KEY_BY_SLOT = {}, {}
for kind, types in pairs(TYPES) do
    KEY_BY_TYPE[kind] = {}
    for _, entry in ipairs(types) do
        if entry[3] then KEY_BY_TYPE[kind][entry[3]] = entry[1] end
        local traits = {}
        for _, trait in ipairs(TRAITS[kind]) do traits[trait] = true end
        Research.defaults[kind].byType[entry[1]] = traits
    end
end
for _, entry in ipairs(SLOTS) do
    KEY_BY_SLOT[entry[3]] = entry[1]
    Research.defaults.armor.slots[entry[1]] = true
end

local function GetSettings()
    return UA.settings.Research
end

-- Settings keys of an item link: type, and for armor the slot (nil for shields, which have only one)
local function GetTypeKeys(itemLink, kind)
    if kind == "weapons" then return KEY_BY_TYPE.weapons[GetItemLinkWeaponType(itemLink)] end
    if kind == "jewelry" then return KEY_BY_TYPE.jewelry[GetItemLinkEquipType(itemLink)] end
    if GetItemLinkWeaponType(itemLink) == WEAPONTYPE_SHIELD then return "shield" end
    return KEY_BY_TYPE.armor[GetItemLinkArmorType(itemLink)], KEY_BY_SLOT[GetItemLinkEquipType(itemLink)]
end

-- The trait has to be switched on below the item's type, and for armor the piece too
local function IsChosen(itemLink, kind)
    local settings = GetSettings()[kind]
    local typeKey, slotKey = GetTypeKeys(itemLink, kind)
    local traits = typeKey and settings.byType[typeKey]
    return traits ~= nil and traits[(GetItemLinkTraitInfo(itemLink))] == true
            and (slotKey == nil or settings.slots[slotKey] ~= false)
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Research lines

local BLACKSMITHING, CLOTHIER = CRAFTING_TYPE_BLACKSMITHING, CRAFTING_TYPE_CLOTHIER
local WOODWORKING, JEWELRY = CRAFTING_TYPE_WOODWORKING, CRAFTING_TYPE_JEWELRYCRAFTING

local WEAPON_LINES = { -- [weapon type] = { crafting type, research line }
    [WEAPONTYPE_AXE] = { BLACKSMITHING, 1 }, [WEAPONTYPE_HAMMER] = { BLACKSMITHING, 2 }, [WEAPONTYPE_SWORD] = { BLACKSMITHING, 3 },
    [WEAPONTYPE_TWO_HANDED_AXE] = { BLACKSMITHING, 4 }, [WEAPONTYPE_TWO_HANDED_HAMMER] = { BLACKSMITHING, 5 },
    [WEAPONTYPE_TWO_HANDED_SWORD] = { BLACKSMITHING, 6 }, [WEAPONTYPE_DAGGER] = { BLACKSMITHING, 7 },
    [WEAPONTYPE_BOW] = { WOODWORKING, 1 }, [WEAPONTYPE_FIRE_STAFF] = { WOODWORKING, 2 }, [WEAPONTYPE_FROST_STAFF] = { WOODWORKING, 3 },
    [WEAPONTYPE_LIGHTNING_STAFF] = { WOODWORKING, 4 }, [WEAPONTYPE_HEALING_STAFF] = { WOODWORKING, 5 },
    [WEAPONTYPE_SHIELD] = { WOODWORKING, 6 },
}
local ARMOR_SLOT = { -- place within the seven lines of an armor weight
    [EQUIP_TYPE_CHEST] = 1, [EQUIP_TYPE_FEET] = 2, [EQUIP_TYPE_HAND] = 3, [EQUIP_TYPE_HEAD] = 4,
    [EQUIP_TYPE_LEGS] = 5, [EQUIP_TYPE_SHOULDERS] = 6, [EQUIP_TYPE_WAIST] = 7,
}
local ARMOR_LINES = { -- [armor type] = { crafting type, lines before the first one }
    [ARMORTYPE_HEAVY] = { BLACKSMITHING, 7 }, [ARMORTYPE_LIGHT] = { CLOTHIER, 0 }, [ARMORTYPE_MEDIUM] = { CLOTHIER, 7 },
}

-- Rings are line 1 and necklaces line 2. The game has swapped them once (2024), so the line icons are asked first.
local necklaceLine
local function GetNecklaceLine()
    if not necklaceLine then
        necklaceLine = 2
        for lineIndex = 1, GetNumSmithingResearchLines(JEWELRY) do
            local _, icon = GetSmithingResearchLineInfo(JEWELRY, lineIndex)
            if icon and zo_strlower(icon):find("neck", 1, true) then necklaceLine = lineIndex end
        end
    end
    return necklaceLine
end

-- Crafting type and research line of an item link, or nil
function Research.GetLine(itemLink)
    local equipType = GetItemLinkEquipType(itemLink)
    if equipType == EQUIP_TYPE_NECK then return JEWELRY, GetNecklaceLine() end
    if equipType == EQUIP_TYPE_RING then return JEWELRY, 3 - GetNecklaceLine() end
    local line = WEAPON_LINES[GetItemLinkWeaponType(itemLink)]
    if line then return line[1], line[2] end
    local armorLine, armorSlot = ARMOR_LINES[GetItemLinkArmorType(itemLink)], ARMOR_SLOT[equipType]
    if armorLine and armorSlot then return armorLine[1], armorLine[2] + armorSlot end
end

-- State of the item's trait for this character: Research.STATE_*, or nil when it has no trait that can be researched.
-- Also returns crafting type, line index, trait index, and the kind ("weapons", "armor", "jewelry").
function Research.GetTraitState(itemLink)
    local itemType = GetItemLinkItemType(itemLink)
    if itemType ~= ITEMTYPE_WEAPON and itemType ~= ITEMTYPE_ARMOR then return nil end
    local traitType = GetItemLinkTraitInfo(itemLink)
    local kind = KIND_BY_TRAIT[traitType]
    if not kind or GetItemLinkActorCategory(itemLink) == GAMEPLAY_ACTOR_CATEGORY_COMPANION then return nil end
    local craftingType, lineIndex = Research.GetLine(itemLink)
    if not craftingType then return nil end

    local _, _, numTraits = GetSmithingResearchLineInfo(craftingType, lineIndex)
    for traitIndex = 1, numTraits or 0 do
        local lineTrait, _, isKnown = GetSmithingResearchLineTraitInfo(craftingType, lineIndex, traitIndex)
        if lineTrait == traitType then
            local state = Research.STATE_UNKNOWN
            if isKnown then
                state = Research.STATE_KNOWN
            elseif GetSmithingResearchLineTraitTimes(craftingType, lineIndex, traitIndex) then
                state = Research.STATE_RESEARCHING
            end
            return state, craftingType, lineIndex, traitIndex, kind
        end
    end
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Which items are kept for research

local function GetBags()
    if GetSettings().includeBank then return { BAG_BACKPACK, BAG_BANK, BAG_SUBSCRIBER_BANK } end
    return { BAG_BACKPACK }
end

-- Items picked one by one, by unique key: bought ones, and the player's own choice from the right-click menu
Research.PICK_BOUGHT = "bought"
Research.PICK_MANUAL = "manual"   -- use it, whatever the limits say
Research.PICK_NEVER = "never"

local function GetPicks()
    local data = UA.characterData
    data.researchPicks = data.researchPicks or {}
    return data.researchPicks
end

-- As text: the game saves numbers as 32 bit integers, and bigger ids came back as -2147483648 after a login.
local function GetInstanceKey(bagId, slotIndex)
    local instanceId = GetItemInstanceId(bagId, slotIndex)
    return instanceId and string.format("%.0f", instanceId)
end

-- Does it carry a research mark of FCO ItemSaver that the player has set? (assigned below, with the marks)
local IsMarkedByPlayer

-- { bagId, slotIndex, link, key (one per trait), craftingType, lineIndex, traitIndex, quality, value, pick, isMarkOnly }
-- or nil and the reason (string id; nil when the item has no trait to research at all)
local function GetCandidate(bagId, slotIndex)
    -- cheap question first: false for everything known, traitless, ornate, retraited or reconstructed
    if GetItemTraitInformation(bagId, slotIndex) ~= ITEM_TRAIT_INFORMATION_CAN_BE_RESEARCHED then
        local state = Research.GetTraitState(Utils.GetItemLink(bagId, slotIndex))
        return nil, state == Research.STATE_KNOWN and SI_ULTRAASSISTANT_RESEARCH_REASON_KNOWN
                or state == Research.STATE_RESEARCHING and SI_ULTRAASSISTANT_RESEARCH_REASON_RESEARCHING
                or state == Research.STATE_UNKNOWN and SI_ULTRAASSISTANT_RESEARCH_REASON_GAME or nil
    end
    if IsItemPlayerLocked(bagId, slotIndex) then return nil, SI_ULTRAASSISTANT_RESEARCH_REASON_LOCKED end
    if IsItemStolen(bagId, slotIndex) then return nil, SI_ULTRAASSISTANT_RESEARCH_REASON_STOLEN end
    if IsItemJunk(bagId, slotIndex) then return nil, SI_ULTRAASSISTANT_RESEARCH_REASON_JUNK end
    if IsItemInArmory(bagId, slotIndex) then return nil, SI_ULTRAASSISTANT_RESEARCH_REASON_ARMORY end

    local settings, link = GetSettings(), Utils.GetItemLink(bagId, slotIndex)
    local state, craftingType, lineIndex, traitIndex, kind = Research.GetTraitState(link)
    if not state then return nil end
    if state == Research.STATE_KNOWN then return nil, SI_ULTRAASSISTANT_RESEARCH_REASON_KNOWN end
    if state == Research.STATE_RESEARCHING then return nil, SI_ULTRAASSISTANT_RESEARCH_REASON_RESEARCHING end

    local picks = GetPicks()
    local pick = next(picks) and picks[Utils.GetUniqueKey(bagId, slotIndex) or ""] or nil
    -- a mark of the player decides alone: no trait list, quality, set option or earlier "never" overrules it
    if pick ~= Research.PICK_MANUAL and IsMarkedByPlayer(bagId, slotIndex) then pick = Research.PICK_MANUAL end
    if pick == Research.PICK_NEVER then return nil, SI_ULTRAASSISTANT_RESEARCH_REASON_NEVER end
    if pick ~= Research.PICK_MANUAL and not IsChosen(link, kind) then return nil, SI_ULTRAASSISTANT_RESEARCH_REASON_TRAIT_OFF end
    local permanent = UA.settings.Junk.permanent
    if pick ~= Research.PICK_MANUAL and permanent.enabled and permanent.items[GetItemId(bagId, slotIndex)] then
        return nil, SI_ULTRAASSISTANT_RESEARCH_REASON_JUNK
    end
    if UA.FCOIS.IsResearchBlocked(bagId, slotIndex) then return nil, SI_ULTRAASSISTANT_RESEARCH_REASON_FCOIS end

    -- "this quality or above"; only a hand-picked item may be below it
    local quality, minQuality = GetItemLinkDisplayQuality(link), settings[kind].minQuality
    if pick ~= Research.PICK_MANUAL and (minQuality == UA.Menu.QUALITY_OFF or quality < minQuality) then
        return nil, SI_ULTRAASSISTANT_RESEARCH_REASON_QUALITY
    end
    -- set items the options leave out: bought ones are marked and kept, but not used up (maybe bought to wear)
    local limit
    if GetItemLinkSetInfo(link) then
        if settings.skipSets then
            limit = SI_ULTRAASSISTANT_RESEARCH_REASON_SET
        elseif not settings.useUncollected and IsItemLinkSetCollectionPiece(link)
                and not IsItemSetCollectionPieceUnlocked(GetItemLinkItemId(link)) then
            limit = SI_ULTRAASSISTANT_RESEARCH_REASON_UNCOLLECTED
        end
    end
    if limit and not pick then return nil, limit end

    return { bagId = bagId, slotIndex = slotIndex, link = link, key = craftingType .. ":" .. lineIndex .. ":" .. traitIndex,
             craftingType = craftingType, lineIndex = lineIndex, traitIndex = traitIndex, quality = quality,
             value = GetItemSellValueWithBonuses(bagId, slotIndex), instanceId = GetInstanceKey(bagId, slotIndex),
             pick = pick, limit = limit,
             isMarkOnly = limit ~= nil and pick == Research.PICK_BOUGHT }
end

local function GetMarkedInstances()
    local data = UA.characterData
    data.researchMarks = data.researchMarks or {} -- [item instance id as text] = true: marks set by Ultra Assistant
    return data.researchMarks
end

-- Up to 3.3.0 the ids were saved as numbers. Marks whose id was lost are taken over again by the next UpdateMarks.
local areMarksLost = false
function Research.MigrateMarks()
    local marks, converted = GetMarkedInstances(), {}
    for id in pairs(marks) do
        if type(id) == "number" then
            if id >= 0 then converted[string.format("%.0f", id)] = true else areMarksLost = true end
            marks[id] = nil
        end
    end
    for key in pairs(converted) do marks[key] = true end
end

-- Hand-picked first, then the lowest quality, then value; between equal ones the marked one, so marks do not jump around.
local function IsBetter(new, old)
    if new.isMarkOnly ~= old.isMarkOnly then return old.isMarkOnly end
    local isNewPicked, isOldPicked = new.pick == Research.PICK_MANUAL, old.pick == Research.PICK_MANUAL
    if isNewPicked ~= isOldPicked then return isNewPicked end
    if new.quality ~= old.quality then return new.quality < old.quality end
    if new.value ~= old.value then return new.value < old.value end
    local marks = GetMarkedInstances()
    return marks[new.instanceId] == true and not marks[old.instanceId]
end

-- One scan serves all questions within a frame.
local reserved, reservedAt
function Research.Invalidate()
    reserved = nil
end

local function GetSlotKey(bagId, slotIndex)
    return bagId .. ":" .. slotIndex
end

-- { [slot key] = candidate }: the best item for every trait, and all bought or hand-picked ones
function Research.GetReserved()
    local now = GetFrameTimeMilliseconds()
    if reserved and reservedAt == now then return reserved end
    local best, picked = {}, {}
    if GetSettings().enabled then
        for _, bagId in ipairs(GetBags()) do
            Utils.ForEachSlot(bagId, function(slotIndex)
                local candidate = GetCandidate(bagId, slotIndex)
                if candidate and (not best[candidate.key] or IsBetter(candidate, best[candidate.key])) then
                    best[candidate.key] = candidate
                end
                if candidate and candidate.pick then picked[#picked + 1] = candidate end
            end)
        end
    end
    reserved, reservedAt = {}, now
    for _, candidate in pairs(best) do
        candidate.isBest = true
        reserved[GetSlotKey(candidate.bagId, candidate.slotIndex)] = candidate
    end
    for _, candidate in ipairs(picked) do reserved[GetSlotKey(candidate.bagId, candidate.slotIndex)] = candidate end
    return reserved
end

function Research.IsReserved(bagId, slotIndex)
    if not GetSettings().enabled then return false end
    if GetItemTraitInformation(bagId, slotIndex) ~= ITEM_TRAIT_INFORMATION_CAN_BE_RESEARCHED then return false end
    return Research.GetReserved()[GetSlotKey(bagId, slotIndex)] ~= nil
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Bought and hand-picked items

function Research.CanPick(bagId, slotIndex)
    if not GetSettings().enabled or (bagId ~= BAG_BACKPACK and not GetSettings().includeBank) then return false end
    return (bagId == BAG_BACKPACK or bagId == BAG_BANK or bagId == BAG_SUBSCRIBER_BANK)
            and Research.GetTraitState(Utils.GetItemLink(bagId, slotIndex)) == Research.STATE_UNKNOWN
end

-- Kept and also used up at a station (bought set items can be marked only)
function Research.IsToBeUsed(bagId, slotIndex)
    if not Research.IsReserved(bagId, slotIndex) then return false end
    return not Research.GetReserved()[GetSlotKey(bagId, slotIndex)].isMarkOnly
end

-- "Never use it", also for identical items: FCO ItemSaver shows one mark for all of them, so it would come right back
local function ExcludeItem(bagId, slotIndex)
    local instanceId = GetInstanceKey(bagId, slotIndex)
    for _, bag in ipairs({ BAG_BACKPACK, BAG_BANK, BAG_SUBSCRIBER_BANK }) do
        Utils.ForEachSlot(bag, function(slot)
            if GetItemId(bag, slot) == 0 or GetInstanceKey(bag, slot) ~= instanceId then return end
            local key = Utils.GetUniqueKey(bag, slot)
            if key then GetPicks()[key] = Research.PICK_NEVER end
        end)
    end
    Research.Invalidate()
end

-- Marks of the other characters (see LoadOtherCharacters): [instance id as text] = list of their saved tables
local otherMarks, otherPicks

-- A mark that is gone is not Ultra Assistant's any more: when it comes back, the player has set it, and it stays.
local function ForgetMark(instanceId)
    GetMarkedInstances()[instanceId] = nil
    for _, entry in ipairs(otherMarks and otherMarks[instanceId] or {}) do entry.marks[entry.key] = nil end
    if otherMarks then otherMarks[instanceId] = nil end
end

local function StopUsing(bagId, slotIndex)
    ExcludeItem(bagId, slotIndex)
    if UA.FCOIS.IsMarkedForResearch(bagId, slotIndex) then UA.FCOIS.SetResearchMark(bagId, slotIndex, false, true) end
    ForgetMark(GetInstanceKey(bagId, slotIndex))
end

-- Right-click menu and key: use exactly this item, or never use it
function Research.TogglePick(bagId, slotIndex)
    local key = Utils.GetUniqueKey(bagId, slotIndex)
    if not key then return end
    Research.Invalidate()
    local isUsed = Research.IsToBeUsed(bagId, slotIndex)
    if isUsed then
        StopUsing(bagId, slotIndex)
    else
        GetPicks()[key] = Research.PICK_MANUAL
        Research.Invalidate()
    end
    if not isUsed then
        local candidate, reason = GetCandidate(bagId, slotIndex)
        local link = Utils.GetItemLink(bagId, slotIndex)
        if candidate then
            Research.PrintKept(bagId, slotIndex, link)
        elseif reason then
            Utils.Print(SI_ULTRAASSISTANT_RESEARCH_CHAT_REFUSED, link, GetString(reason))
        end
    end
    Research.ScheduleUpdate()
end

-- Key: takes the mark off a marked item, whoever set it; otherwise the same as the right-click menu
function Research.TogglePickUnderMouse()
    local bagId, slotIndex = Utils.GetBagAndSlotUnderMouse()
    if not bagId or GetItemId(bagId, slotIndex) == 0 then return end
    local link = Utils.GetItemLink(bagId, slotIndex)
    if UA.FCOIS.IsMarkedForResearch(bagId, slotIndex) or Research.IsToBeUsed(bagId, slotIndex) then
        StopUsing(bagId, slotIndex)
        Utils.PrintAlways(SI_ULTRAASSISTANT_RESEARCH_CHAT_EXCLUDED, link)
        Research.ScheduleUpdate()
    elseif Research.CanPick(bagId, slotIndex) then
        Research.TogglePick(bagId, slotIndex)
    else
        local _, reason = GetCandidate(bagId, slotIndex)
        Utils.PrintAlways(SI_ULTRAASSISTANT_RESEARCH_CHAT_NO_MARK, link, GetString(reason or SI_ULTRAASSISTANT_RESEARCH_REASON_NO_TRAIT))
    end
end

-- The research key of FCO ItemSaver does nothing, without a word, for items it cannot mark (not gear, retraited or
-- reconstructed), even when they carry the mark. Taking a mark off is done here instead, and always works.
local function OnFCOISKey(iconId, bagId)
    if iconId ~= FCOIS_CON_ICON_RESEARCH or bagId ~= nil or not GetSettings().enabled or not UA.FCOIS.CanMark() then return false end
    local slotIndex
    bagId, slotIndex = Utils.GetBagAndSlotUnderMouse()
    if not bagId or GetItemId(bagId, slotIndex) == 0 then return false end
    local link = Utils.GetItemLink(bagId, slotIndex)
    Research.ScheduleUpdate()
    if UA.FCOIS.IsMarkedForResearch(bagId, slotIndex) then
        StopUsing(bagId, slotIndex)
        Utils.PrintAlways(SI_ULTRAASSISTANT_RESEARCH_CHAT_EXCLUDED, link)
        return true
    end
    -- the player sets the mark (in FCO ItemSaver, right after this): it is not one of Ultra Assistant's old marks
    ForgetMark(GetInstanceKey(bagId, slotIndex))
    local itemType = GetItemLinkItemType(link)
    if itemType ~= ITEMTYPE_WEAPON and itemType ~= ITEMTYPE_ARMOR then
        Utils.PrintAlways(SI_ULTRAASSISTANT_RESEARCH_CHAT_NOT_GEAR, link)
        return false
    end
    -- say at once whether the marked item will be researched
    Events.CallLater("ResearchKeyAnswer", 100, function()
        if Utils.GetItemLink(bagId, slotIndex) ~= link or not UA.FCOIS.IsMarkedForResearch(bagId, slotIndex) then return end
        if IsItemJunk(bagId, slotIndex) and Research.GetTraitState(link) == Research.STATE_UNKNOWN then
            SetItemIsJunk(bagId, slotIndex, false) -- marked for research now, so not to be sold
        end
        local candidate, reason = GetCandidate(bagId, slotIndex)
        if candidate then
            Research.PrintKept(bagId, slotIndex, link)
        else
            Utils.PrintAlways(SI_ULTRAASSISTANT_RESEARCH_CHAT_MARKED_IN_VAIN, link,
                    GetString(reason or SI_ULTRAASSISTANT_RESEARCH_REASON_NO_TRAIT))
        end
    end)
    return false
end

-- Bought at a merchant, or taken out of a mail (guild stores deliver by mail)
local function IsBuying()
    return GetInteractionType() == INTERACTION_VENDOR or SCENE_MANAGER:IsShowing("mailInbox") or SCENE_MANAGER:IsShowing("mailGamepad")
end

local function OnBackpackItem(_, bagId, slotIndex, _, _, _, stackChange)
    if not stackChange or stackChange <= 0 or not IsBuying() then return end
    local link = Utils.GetItemLink(bagId, slotIndex)
    local key = Research.GetTraitState(link) and Utils.GetUniqueKey(bagId, slotIndex)
    if not key then return end
    if not GetPicks()[key] then GetPicks()[key] = Research.PICK_BOUGHT end
    Research.Invalidate()
    -- always say what was decided: a refused item looks like a fault otherwise
    local candidate, reason = GetCandidate(bagId, slotIndex)
    if candidate and candidate.isMarkOnly then
        Utils.Print(SI_ULTRAASSISTANT_RESEARCH_CHAT_MARK_ONLY, link, GetString(candidate.limit))
    elseif candidate then
        Research.PrintKept(bagId, slotIndex, link)
    elseif reason then
        Utils.Print(SI_ULTRAASSISTANT_RESEARCH_CHAT_REFUSED, link, GetString(reason))
    end
end

-- Forgets items that are gone from the backpack and bank (used up, sold, stored elsewhere)
local function ForgetMissingPicks()
    local picks, present = GetPicks(), {}
    if next(picks) == nil then return end
    for _, bagId in ipairs({ BAG_BACKPACK, BAG_BANK, BAG_SUBSCRIBER_BANK }) do
        Utils.ForEachSlot(bagId, function(slotIndex)
            local key = GetItemId(bagId, slotIndex) ~= 0 and Utils.GetUniqueKey(bagId, slotIndex)
            if key then present[key] = true end
        end)
    end
    for key in pairs(picks) do
        if not present[key] then picks[key] = nil end
    end
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Marks of FCO ItemSaver. It marks identical items together (by item instance id) unless told otherwise, so marks are
-- compared by instance id, and one is only removed when no kept item shares it.

-- Marks and hand-picked items of the other characters that share these settings, read once from the saved variables.
-- FCO ItemSaver shows a mark to every character, so a mark nobody wants any more has to go on any of them.
function Research.LoadOtherCharacters()
    otherMarks, otherPicks = {}, {}
    local saved = _G[UA.savedVariablesName]
    saved = saved and saved[GetWorldName()]
    saved = saved and saved[GetDisplayName()]
    if not saved then return end
    local function HasOwnSettings(data) return data.Character ~= nil and data.Character.useCharacterSettings == true end
    local currentId = GetCurrentCharacterId()
    if saved[currentId] and HasOwnSettings(saved[currentId]) then return end
    for id, data in pairs(saved) do
        local character = type(data) == "table" and id ~= currentId and data.CharacterData
        if character and not HasOwnSettings(data) then
            for key in pairs(character.researchMarks or {}) do
                if type(key) == "string" or key >= 0 then
                    local instanceId = type(key) == "string" and key or string.format("%.0f", key)
                    otherMarks[instanceId] = otherMarks[instanceId] or {}
                    table.insert(otherMarks[instanceId], { marks = character.researchMarks, key = key })
                end
            end
            for key, pick in pairs(character.researchPicks or {}) do
                if pick == Research.PICK_MANUAL then otherPicks[key] = true end
            end
        end
    end
end

-- Every mark is the player's, except those Ultra Assistant remembers having set (on any character).
IsMarkedByPlayer = function(bagId, slotIndex)
    if not UA.FCOIS.IsMarkedForResearch(bagId, slotIndex) then return false end
    if not otherMarks then Research.LoadOtherCharacters() end
    local instanceId = GetInstanceKey(bagId, slotIndex)
    return not GetMarkedInstances()[instanceId] and not otherMarks[instanceId]
end

-- A mark of another character that no longer applies: marking or the type and trait is switched off, or the item is in
-- this character's backpack (FCO ItemSaver marks every later copy of an item too, long after the first was used up).
-- In the bank the other character may still need it.
local function IsOtherMarkObsolete(bagId, slotIndex, instanceId, isOn)
    if not otherMarks[instanceId] then return false end
    if not isOn then return true end
    if otherPicks[Utils.GetUniqueKey(bagId, slotIndex) or ""] then return false end
    if bagId == BAG_BACKPACK then return true end
    local link = Utils.GetItemLink(bagId, slotIndex)
    local _, _, _, _, kind = Research.GetTraitState(link)
    return kind ~= nil and not IsChosen(link, kind)
end

-- Items (by unique key) that had their mark at the last update. Mark gone now = the player took it off in FCO ItemSaver
-- (menu, keys): "not this item", so it is not marked again.
local seenMarks = {}
local function ForEachItem(callback)
    for _, bagId in ipairs({ BAG_BACKPACK, BAG_BANK, BAG_SUBSCRIBER_BANK }) do
        Utils.ForEachSlot(bagId, function(slotIndex)
            local key = GetItemId(bagId, slotIndex) ~= 0 and Utils.GetUniqueKey(bagId, slotIndex)
            if key then callback(bagId, slotIndex, key) end
        end)
    end
end

local function RespectPlayerMarks()
    if next(seenMarks) == nil then return end
    ForEachItem(function(bagId, slotIndex, key)
        if seenMarks[key] and not UA.FCOIS.IsMarkedForResearch(bagId, slotIndex) then
            StopUsing(bagId, slotIndex)
            Utils.Print(SI_ULTRAASSISTANT_RESEARCH_CHAT_UNMARKED, Utils.GetItemLink(bagId, slotIndex))
        end
    end)
    Research.Invalidate()
end

function Research.UpdateMarks()
    ForgetMissingPicks()
    if not UA.FCOIS.CanMark() then return end
    if not otherMarks then Research.LoadOtherCharacters() end
    local marks = GetMarkedInstances()
    local isOn = GetSettings().enabled and GetSettings().markWithFCOIS
    if not isOn and next(marks) == nil and next(otherMarks) == nil then return end

    Research.Invalidate()
    local changes, keptInstances = {}, {}
    if isOn then
        RespectPlayerMarks()
        for _, candidate in pairs(Research.GetReserved()) do
            keptInstances[candidate.instanceId] = true
            if not UA.FCOIS.IsMarkedForResearch(candidate.bagId, candidate.slotIndex) then
                changes[#changes + 1] = { candidate.bagId, candidate.slotIndex, true, candidate.instanceId }
            elseif areMarksLost and tonumber(candidate.instanceId) >= 2147483648 then
                marks[candidate.instanceId] = true
            end
        end
    end
    areMarksLost = false
    -- the bank is checked in any case: it may have been switched off since
    for _, bagId in ipairs({ BAG_BACKPACK, BAG_BANK, BAG_SUBSCRIBER_BANK }) do
        Utils.ForEachSlot(bagId, function(slotIndex)
            local instanceId = GetItemId(bagId, slotIndex) ~= 0 and GetInstanceKey(bagId, slotIndex)
            if not instanceId or keptInstances[instanceId] or not (marks[instanceId] or otherMarks[instanceId]) then return end
            if not UA.FCOIS.IsMarkedForResearch(bagId, slotIndex) then
                ForgetMark(instanceId) -- gone: a new mark on it is the player's
            elseif marks[instanceId] or IsOtherMarkObsolete(bagId, slotIndex, instanceId, isOn) then
                changes[#changes + 1] = { bagId, slotIndex, false, instanceId }
            end
        end)
    end
    for index, change in ipairs(changes) do
        local isDone = UA.FCOIS.SetResearchMark(change[1], change[2], change[3], index == #changes)
        if isDone and change[3] then marks[change[4]] = true end
    end
    for _, change in ipairs(changes) do
        if not change[3] and not UA.FCOIS.IsMarkedForResearch(change[1], change[2]) then ForgetMark(change[4]) end
    end
    seenMarks = {}
    if isOn then
        for _, candidate in pairs(Research.GetReserved()) do
            local key = Utils.GetUniqueKey(candidate.bagId, candidate.slotIndex)
            if key and UA.FCOIS.IsMarkedForResearch(candidate.bagId, candidate.slotIndex) then seenMarks[key] = true end
        end
    end
end

function Research.ScheduleUpdate()
    Research.Invalidate()
    Events.CallLater("ResearchMarks", 500, Research.UpdateMarks)
end

-- ---------------------------------------------------------------------------------------------------------------------
-- At the station (called by the Worker module when deconstructing is done)

function Research.IsAutomatic()
    return GetSettings().enabled and GetSettings().autoResearch
end

-- [line] = seconds until its running research is done; how many are running; seconds until the first one is done
local function GetBusyLines(craftingType)
    local busy, count, firstDone = {}, 0, nil
    for lineIndex = 1, GetNumSmithingResearchLines(craftingType) do
        local _, _, numTraits = GetSmithingResearchLineInfo(craftingType, lineIndex)
        for traitIndex = 1, numTraits do
            local _, _, isKnown = GetSmithingResearchLineTraitInfo(craftingType, lineIndex, traitIndex)
            local duration, remaining
            if not isKnown then duration, remaining = GetSmithingResearchLineTraitTimes(craftingType, lineIndex, traitIndex) end
            if duration then
                busy[lineIndex] = remaining or 0
                firstDone = zo_min(firstDone or busy[lineIndex], busy[lineIndex])
                count = count + 1
                break
            end
        end
    end
    return busy, count, firstDone
end

-- Items to research now: one per free research slot and per line (a line researches one trait at a time).
-- Also returns the kept items that have to wait: { busy = list of candidates (waitSeconds: until a slot or their line is
-- free, nil when only the ones before them have to be started first), markOnly = number of bought set items }
function Research.GetPlan(craftingType)
    local plan, waiting = {}, { busy = {}, markOnly = 0 }
    if not Research.IsAutomatic() then return plan, waiting end
    Research.Invalidate()
    local busyLines, busyCount, firstDone = GetBusyLines(craftingType)
    local freeSlots = GetMaxSimultaneousSmithingResearch(craftingType) - busyCount

    local candidates = {}
    for _, candidate in pairs(Research.GetReserved()) do
        if candidate.craftingType == craftingType then
            if candidate.isMarkOnly then
                waiting.markOnly = waiting.markOnly + 1
            elseif candidate.isBest then
                candidates[#candidates + 1] = candidate
            end
        end
    end
    table.sort(candidates, function(a, b)
        -- what the player chose goes first, also when there is only one slot for several item types
        local isManualA, isManualB = a.pick == Research.PICK_MANUAL, b.pick == Research.PICK_MANUAL
        if isManualA ~= isManualB then return isManualA end
        if a.quality ~= b.quality then return a.quality < b.quality end -- the cheap one first, the good one may get a stand-in
        if a.lineIndex ~= b.lineIndex then return a.lineIndex < b.lineIndex end
        return a.traitIndex < b.traitIndex
    end)
    for _, candidate in ipairs(candidates) do
        local lineSeconds = busyLines[candidate.lineIndex]
        if #plan >= freeSlots or lineSeconds then
            -- its line has to be free, and a slot
            local slotSeconds = freeSlots <= 0 and firstDone or nil
            candidate.waitSeconds = type(lineSeconds) == "number" and zo_max(lineSeconds, slotSeconds or 0) or slotSeconds
            waiting.busy[#waiting.busy + 1] = candidate
        else
            busyLines[candidate.lineIndex] = true
            candidate.uniqueKey = Utils.GetUniqueKey(candidate.bagId, candidate.slotIndex)
            plan[#plan + 1] = candidate
        end
    end
    return plan, waiting
end

local function FormatDuration(seconds)
    local minutes = zo_ceil(seconds / 60)
    if minutes >= 1440 then return string.format("%dd %dh", zo_floor(minutes / 1440), zo_floor(minutes % 1440 / 60)) end
    if minutes >= 60 then return string.format("%dh %dm", zo_floor(minutes / 60), minutes % 60) end
    return string.format("%dm", minutes)
end

function Research.GetWaitText(candidate)
    if candidate.waitSeconds then
        return zo_strformat(GetString(SI_ULTRAASSISTANT_RESEARCH_WAIT_TIME), FormatDuration(candidate.waitSeconds))
    end
    return GetString(SI_ULTRAASSISTANT_RESEARCH_WAIT_TURN)
end

-- When will the kept item in this slot be researched? As text, or nil when that is not automatic
function Research.GetWhenText(bagId, slotIndex)
    local candidate = Research.GetReserved()[GetSlotKey(bagId, slotIndex)]
    if not candidate then return nil end
    local plan, waiting = Research.GetPlan(candidate.craftingType)
    for _, entry in ipairs(plan) do
        if entry.bagId == bagId and entry.slotIndex == slotIndex then
            return zo_strformat(GetString(SI_ULTRAASSISTANT_RESEARCH_WHEN_STATION), GetString("SI_TRADESKILLTYPE", candidate.craftingType))
        end
    end
    for _, entry in ipairs(waiting.busy) do
        if entry.bagId == bagId and entry.slotIndex == slotIndex then return Research.GetWaitText(entry) end
    end
end

local function PrintKept(bagId, slotIndex, link)
    local whenText = Research.GetWhenText(bagId, slotIndex)
    if whenText then
        Utils.PrintAlways(SI_ULTRAASSISTANT_RESEARCH_CHAT_KEPT_WHEN, link, whenText)
    else
        Utils.PrintAlways(SI_ULTRAASSISTANT_RESEARCH_CHAT_KEPT, link)
    end
end
Research.PrintKept = PrintKept

-- A slot is free and something waits for it: say so once after logging in, and whenever a research is done.
local isReadyTold = false
function Research.PrintReady(onlyCraftingType)
    if not Research.IsAutomatic() then return end
    for _, craftingType in ipairs({ BLACKSMITHING, CLOTHIER, WOODWORKING, JEWELRY }) do
        if not onlyCraftingType or onlyCraftingType == craftingType then
            local plan = Research.GetPlan(craftingType)
            if #plan > 0 then
                local links = {}
                for index = 1, zo_min(#plan, 3) do links[index] = plan[index].link end
                Utils.Print(SI_ULTRAASSISTANT_RESEARCH_CHAT_READY, table.concat(links, ", "), GetString("SI_TRADESKILLTYPE", craftingType))
            end
        end
    end
end

-- /ua research: what is kept, and why the rest is not
-- Items at hand whose type and trait are on, but that are left out: the station says why, once per item and session
local toldItems = {}
local QUIET_REASONS = { [SI_ULTRAASSISTANT_RESEARCH_REASON_NEVER] = true, [SI_ULTRAASSISTANT_RESEARCH_REASON_JUNK] = true,
                        [SI_ULTRAASSISTANT_RESEARCH_REASON_STOLEN] = true }
function Research.PrintLeftOut(craftingType)
    Research.Invalidate()
    local planned = {}
    for _, candidate in pairs(Research.GetReserved()) do planned[candidate.key] = true end
    for _, bagId in ipairs(GetBags()) do
        Utils.ForEachSlot(bagId, function(slotIndex)
            if GetItemId(bagId, slotIndex) == 0 then return end
            local link = Utils.GetItemLink(bagId, slotIndex)
            local state, itemCraftingType, lineIndex, traitIndex, kind = Research.GetTraitState(link)
            if state ~= Research.STATE_UNKNOWN or itemCraftingType ~= craftingType
                    or not (IsChosen(link, kind) or IsMarkedByPlayer(bagId, slotIndex))
                    or planned[craftingType .. ":" .. lineIndex .. ":" .. traitIndex] then return end
            local key = Utils.GetUniqueKey(bagId, slotIndex)
            local _, reason = GetCandidate(bagId, slotIndex)
            if not key or toldItems[key] or not reason or QUIET_REASONS[reason] then return end
            toldItems[key] = true
            Utils.Print(SI_ULTRAASSISTANT_RESEARCH_CHAT_LEFT_OUT, link, GetString(reason))
        end)
    end
end

function Research.PrintStatus()
    local function Say(id, ...) Utils.PrintAlways(id, ...) end
    local function OnOff(value) return GetString(value and SI_CHECK_BUTTON_ON or SI_CHECK_BUTTON_OFF) end
    Say(SI_ULTRAASSISTANT_RESEARCH_STATUS_SETTINGS, OnOff(GetSettings().enabled), OnOff(GetSettings().autoResearch))
    for _, craftingType in ipairs({ BLACKSMITHING, CLOTHIER, WOODWORKING, JEWELRY }) do
        local _, used = GetBusyLines(craftingType)
        Say(SI_ULTRAASSISTANT_RESEARCH_STATUS_SLOTS, GetString("SI_TRADESKILLTYPE", craftingType), used,
                GetMaxSimultaneousSmithingResearch(craftingType))
    end
    if not GetSettings().enabled then return end
    Research.Invalidate()
    local kept, count = Research.GetReserved(), 0
    for _, bagId in ipairs(GetBags()) do
        Utils.ForEachSlot(bagId, function(slotIndex)
            local link = Utils.GetItemLink(bagId, slotIndex)
            if GetItemId(bagId, slotIndex) == 0 or Research.GetTraitState(link) ~= Research.STATE_UNKNOWN then return end
            count = count + 1
            local entry = kept[GetSlotKey(bagId, slotIndex)]
            local _, reason = GetCandidate(bagId, slotIndex)
            local result
            if entry then
                result = entry.isMarkOnly and SI_ULTRAASSISTANT_RESEARCH_STATUS_MARK_ONLY
                        or entry.isBest and SI_ULTRAASSISTANT_RESEARCH_STATUS_KEPT or SI_ULTRAASSISTANT_RESEARCH_STATUS_OTHER
            else
                result = reason or SI_ULTRAASSISTANT_RESEARCH_STATUS_OTHER
            end
            Say(SI_ULTRAASSISTANT_RESEARCH_STATUS_ITEM, link, GetString(result))
        end)
    end
    if count == 0 then Say(SI_ULTRAASSISTANT_RESEARCH_STATUS_NONE) end
end

-- The slot still holds the planned item, and nothing speaks against using it up
function Research.IsStillPlanned(entry)
    if GetItemId(entry.bagId, entry.slotIndex) == 0
            or Utils.GetUniqueKey(entry.bagId, entry.slotIndex) ~= entry.uniqueKey then return false end
    Research.Invalidate()
    return Research.IsAutomatic() and Research.IsReserved(entry.bagId, entry.slotIndex)
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Setup

local RESEARCH_EVENTS = { EVENT_SMITHING_TRAIT_RESEARCH_STARTED, EVENT_SMITHING_TRAIT_RESEARCH_COMPLETED,
                          EVENT_SMITHING_TRAIT_RESEARCH_CANCELED }

local function OnResearchChanged()
    Research.ScheduleUpdate()
    Research.Icons.Refresh()
end

function Research.UpdateEventRegistrations()
    local isOn = GetSettings().enabled
    for _, bagId in ipairs({ BAG_BACKPACK, BAG_BANK, BAG_SUBSCRIBER_BANK }) do
        Events.SetRegistered(isOn, "ResearchBag" .. bagId, EVENT_INVENTORY_SINGLE_SLOT_UPDATE, Research.ScheduleUpdate,
                REGISTER_FILTER_BAG_ID, bagId, REGISTER_FILTER_INVENTORY_UPDATE_REASON, INVENTORY_UPDATE_REASON_DEFAULT)
    end
    Events.SetRegistered(isOn, "ResearchBought", EVENT_INVENTORY_SINGLE_SLOT_UPDATE, OnBackpackItem,
            REGISTER_FILTER_BAG_ID, BAG_BACKPACK, REGISTER_FILTER_INVENTORY_UPDATE_REASON, INVENTORY_UPDATE_REASON_DEFAULT)
    Events.SetRegistered(isOn, "ResearchLogin", EVENT_PLAYER_ACTIVATED, function()
        Research.ScheduleUpdate()
        if isReadyTold then return end -- the event also comes after every loading screen
        isReadyTold = true
        Events.CallLater("ResearchReady", 5000, Research.PrintReady)
    end)
    Events.SetRegistered(isOn, "ResearchDone", EVENT_SMITHING_TRAIT_RESEARCH_COMPLETED, function(_, craftingType)
        Events.CallLater("ResearchReady", 1000, function() Research.PrintReady(craftingType) end)
    end)
    for _, eventCode in ipairs(RESEARCH_EVENTS) do
        Events.Register("ResearchChanged" .. eventCode, eventCode, OnResearchChanged)
    end
end

local function OnSettingsChanged()
    Research.UpdateEventRegistrations()
    UA.Worker.UpdateEventRegistrations()
    Research.ScheduleUpdate()
end

-- Up to 2.9.9 research was a part of the "Crafting stations" section.
function Research.MigrateSettings(settings, workerSettings)
    settings.bought = nil -- option of 3.3
    -- new in 3.6: starts on for players who use set items and have uncollected pieces deconstructed anyway
    if not settings.hasUncollectedOption then
        local deconstruct = workerSettings.deconstruct
        if settings.enabled then
            settings.useUncollected = not settings.skipSets and deconstruct ~= nil and deconstruct.enabled == true
                    and deconstruct.keepUncollectedSetPieces == false
        end
        settings.hasUncollectedOption = true
    end
    -- 3.0 / 3.1 had one list of traits (and one of types) for all weapons, armor or jewelry
    for kind, types in pairs(TYPES) do
        local kindSettings = settings[kind]
        if kindSettings.traits then
            for _, entry in ipairs(types) do
                local isTypeOn = not kindSettings.types or kindSettings.types[entry[1]] ~= false
                for _, trait in ipairs(TRAITS[kind]) do
                    kindSettings.byType[entry[1]][trait] = isTypeOn and kindSettings.traits[trait] ~= false
                end
            end
            kindSettings.traits, kindSettings.types = nil, nil
        end
        -- up to 3.3 the quality was a maximum; now it is "this quality or above"
        if kindSettings.maxQuality ~= nil then
            if kindSettings.maxQuality == UA.Menu.QUALITY_OFF then kindSettings.minQuality = UA.Menu.QUALITY_OFF end
            kindSettings.maxQuality = nil
        end
    end
    local old = workerSettings.research
    if type(old) ~= "table" then return end
    if old.enabled then
        settings.enabled, settings.autoResearch, settings.markWithFCOIS = true, true, false
        if old.skipSets ~= nil then settings.skipSets = old.skipSets end
    end
    workerSettings.research = nil
end

function Research:Initialize()
    Research.MigrateMarks()
    Research.MigrateSettings(GetSettings(), UA.settings.Worker)
    Research.UpdateEventRegistrations()
    Research.Icons.Initialize()
    if type(FCOIS) == "table" and type(FCOIS.MarkItemByKeybind) == "function" then
        ZO_PreHook(FCOIS, "MarkItemByKeybind", function(...) return OnFCOISKey(...) end)
    end
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Settings menu

local KIND_MENUS = {
    { "weapons", SI_ULTRAASSISTANT_RESEARCH_MENU_WEAPONS },
    { "armor", SI_ULTRAASSISTANT_RESEARCH_MENU_ARMOR },
    { "jewelry", SI_ULTRAASSISTANT_RESEARCH_MENU_JEWELRY },
}

-- Half-width checkboxes for the table choices = getChoices(), under a title with a button that switches all of them.
-- entries: { key, name }
local function AddChoices(list, kind, title, entries, getChoices)
    local function IsKindOff() return not GetSettings().enabled or GetSettings()[kind].minQuality == UA.Menu.QUALITY_OFF end
    list[#list + 1] = { type = "header", name = title, width = "full" }
    list[#list + 1] = {
        type = "button", name = GetString(SI_ULTRAASSISTANT_RESEARCH_ALL_NONE), width = "full", disabled = IsKindOff,
        func = function() Research.ToggleAll({ getChoices() }) end,
    }
    for _, entry in ipairs(entries) do
        local key = entry[1]
        list[#list + 1] = {
            type = "checkbox", name = entry[2], width = "half", default = true, disabled = IsKindOff,
            getFunc = function() return getChoices()[key] ~= false end,
            setFunc = function(value)
                getChoices()[key] = value
                OnSettingsChanged()
            end,
        }
    end
end

-- Everything on, or everything off when it is all on already
function Research.ToggleAll(tables)
    local isAnyOff = false
    for _, choices in ipairs(tables) do
        for _, isOn in pairs(choices) do isAnyOff = isAnyOff or not isOn end
    end
    for _, choices in ipairs(tables) do
        for key in pairs(choices) do choices[key] = isAnyOff end
    end
    OnSettingsChanged()
end

function Research:BuildMenu(controls)
    local Menu = UA.Menu
    local bind = Menu.Binder("Research")
    local function IsOff() return not GetSettings().enabled end
    local options = { disabledBy = IsOff, onChange = OnSettingsChanged }

    local list = {
        Menu.Header(SI_ULTRAASSISTANT_RESEARCH_HEADER_ITEMS),
        Menu.Description(SI_ULTRAASSISTANT_RESEARCH_DESCRIPTION),
        bind.Checkbox(nil, "enabled", SI_ULTRAASSISTANT_RESEARCH_ENABLED, nil, { onChange = OnSettingsChanged }),
        bind.Checkbox(nil, "markWithFCOIS", SI_ULTRAASSISTANT_RESEARCH_MARK, SI_ULTRAASSISTANT_RESEARCH_MARK_TOOLTIP,
                { disabledBy = function() return IsOff() or not UA.FCOIS.CanMark() end, onChange = OnSettingsChanged }),
        bind.Checkbox(nil, "autoResearch", SI_ULTRAASSISTANT_RESEARCH_AUTO, SI_ULTRAASSISTANT_RESEARCH_AUTO_TOOLTIP, options),
        bind.Checkbox(nil, "includeBank", SI_ULTRAASSISTANT_RESEARCH_BANK, nil, options),
        bind.Checkbox(nil, "skipSets", SI_ULTRAASSISTANT_RESEARCH_SKIP_SETS, SI_ULTRAASSISTANT_RESEARCH_SKIP_SETS_TOOLTIP, options),
        bind.Checkbox(nil, "useUncollected", SI_ULTRAASSISTANT_RESEARCH_UNCOLLECTED, SI_ULTRAASSISTANT_RESEARCH_UNCOLLECTED_TOOLTIP,
                { disabledBy = function() return IsOff() or GetSettings().skipSets end, onChange = OnSettingsChanged }),
        Menu.Description(SI_ULTRAASSISTANT_RESEARCH_ALWAYS_KEPT),
    }
    Research.Icons.AddMenuControls(list, bind)
    Menu.AddSubmenu(controls, SI_ULTRAASSISTANT_RESEARCH_MENU, list)

    -- worn (gray) items have no traits, so that quality would never find anything
    local qualityNames, qualityValues = Menu.GetQualityChoices()
    for index = #qualityValues, 1, -1 do
        if qualityValues[index] == ITEM_DISPLAY_QUALITY_TRASH then
            table.remove(qualityNames, index)
            table.remove(qualityValues, index)
        elseif qualityValues[index] ~= Menu.QUALITY_OFF then
            qualityNames[index] = zo_strformat(GetString(SI_ULTRAASSISTANT_RESEARCH_QUALITY_OR_ABOVE), qualityNames[index])
        end
    end
    -- one section for each of weapons, armor and jewelry: every item type with its own traits below it
    for _, kindEntry in ipairs(KIND_MENUS) do
        local kind = kindEntry[1]
        local kindList = {
            Menu.Header(SI_ULTRAASSISTANT_RESEARCH_HEADER_ALL_TYPES),
            Menu.Description(SI_ULTRAASSISTANT_RESEARCH_KIND_DESCRIPTION),
            bind.Dropdown(kind, "minQuality", SI_ULTRAASSISTANT_RESEARCH_QUALITY, SI_ULTRAASSISTANT_RESEARCH_QUALITY_TOOLTIP,
                    qualityNames, qualityValues, options),
            {
                type = "button", name = GetString(SI_ULTRAASSISTANT_RESEARCH_ALL_TYPES), width = "full", disabled = IsOff,
                func = function()
                    local tables = {}
                    for _, choices in pairs(GetSettings()[kind].byType) do tables[#tables + 1] = choices end
                    Research.ToggleAll(tables)
                end,
            },
        }
        if kind == "armor" then
            local slots = {}
            for index, entry in ipairs(SLOTS) do slots[index] = { entry[1], GetString(entry[2]) } end
            AddChoices(kindList, kind, GetString(SI_ULTRAASSISTANT_RESEARCH_TITLE_SLOTS), slots, function() return GetSettings().armor.slots end)
        end
        local traits = {}
        for index, trait in ipairs(TRAITS[kind]) do traits[index] = { trait, GetString("SI_ITEMTRAITTYPE", trait) } end
        for _, typeEntry in ipairs(TYPES[kind]) do
            local typeKey = typeEntry[1]
            AddChoices(kindList, kind, GetString(typeEntry[2]), traits, function() return GetSettings()[kind].byType[typeKey] end)
        end
        Menu.AddSubmenu(controls, kindEntry[2], kindList)
    end
end
