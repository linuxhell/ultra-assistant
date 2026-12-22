local UA = UltraAssistant

-- Item kinds (used by the stolen item actions and laundering) and quest protections.
-- Everything in here works on plain facts (item type, specialized type, item id, ...) so it can be tested.
local ItemKinds = {}
UA.ItemKinds = ItemKinds

-- Items that are never sold, laundered or destroyed by Ultra Assistant
local NEVER_TOUCH_ITEM_IDS = {
    [33235] = true, -- Wabbajack
    [223701] = true, -- Nowhere key
}
local WONDROUS_NOWHERE_KEY_ITEM_ID = 224302

-- kinds that may only be kept or laundered: never marked as junk, sold or destroyed
ItemKinds.LAUNDER_ONLY = { nowhereKeys = true }
local EDICT_ITEM_IDS = { [71779] = true, [73753] = true, [73754] = true }
local LOCKPICK_ITEM_ID = 30357
local UNOPENED_TREASURE_MAP_ITEM_ID = 224681

-- kind keys in menu order, with their names
ItemKinds.ORDER = {
    { "weapons", SI_ULTRAASSISTANT_KIND_WEAPONS }, { "armor", SI_ULTRAASSISTANT_KIND_ARMOR }, { "jewelry", SI_ULTRAASSISTANT_KIND_JEWELRY },
    { "trash", SI_ULTRAASSISTANT_KIND_TRASH }, { "treasures", SI_ULTRAASSISTANT_KIND_TREASURES },
    { "treasureMaps", SI_ULTRAASSISTANT_KIND_TREASURE_MAPS }, { "edicts", SI_ULTRAASSISTANT_KIND_EDICTS },
    { "lockpicks", SI_ULTRAASSISTANT_KIND_LOCKPICKS }, { "nowhereKeys", SI_ULTRAASSISTANT_KIND_NOWHERE_KEYS },
    { "containers", SI_ULTRAASSISTANT_KIND_CONTAINERS },
    { "recipes", SI_ULTRAASSISTANT_KIND_RECIPES }, { "motifs", SI_ULTRAASSISTANT_KIND_MOTIFS },
    { "furnishings", SI_ULTRAASSISTANT_KIND_FURNISHINGS }, { "glyphs", SI_ULTRAASSISTANT_KIND_GLYPHS },
    { "runes", SI_ULTRAASSISTANT_KIND_RUNES }, { "potions", SI_ULTRAASSISTANT_KIND_POTIONS },
    { "solvents", SI_ULTRAASSISTANT_KIND_SOLVENTS }, { "reagents", SI_ULTRAASSISTANT_KIND_REAGENTS },
    { "ingredients", SI_ULTRAASSISTANT_KIND_INGREDIENTS }, { "food", SI_ULTRAASSISTANT_KIND_FOOD },
    { "drinks", SI_ULTRAASSISTANT_KIND_DRINKS }, { "rawMaterials", SI_ULTRAASSISTANT_KIND_RAW_MATERIALS },
    { "materials", SI_ULTRAASSISTANT_KIND_MATERIALS },
    { "styleMaterials", SI_ULTRAASSISTANT_KIND_STYLE_MATERIALS }, { "traitItems", SI_ULTRAASSISTANT_KIND_TRAIT_ITEMS },
    { "boosters", SI_ULTRAASSISTANT_KIND_BOOSTERS }, { "soulGems", SI_ULTRAASSISTANT_KIND_SOUL_GEMS },
    { "tools", SI_ULTRAASSISTANT_KIND_TOOLS }, { "lures", SI_ULTRAASSISTANT_KIND_LURES },
    { "other", SI_ULTRAASSISTANT_KIND_OTHER },
}
ItemKinds.GEAR = { weapons = true, armor = true, jewelry = true }

-- Jewelry also has ARMORTYPE_NONE. Only match wearable clothing slots.
local clothingSlots = {
    [EQUIP_TYPE_HAND] = true, [EQUIP_TYPE_FEET] = true, [EQUIP_TYPE_CHEST] = true,
    [EQUIP_TYPE_HEAD] = true, [EQUIP_TYPE_LEGS] = true, [EQUIP_TYPE_SHOULDERS] = true,
    [EQUIP_TYPE_WAIST] = true, [EQUIP_TYPE_COSTUME] = true,
}

function ItemKinds.IsCivilianClothing(itemType, armorType, equipType)
    return itemType == ITEMTYPE_ARMOR and armorType == ARMORTYPE_NONE and clothingSlots[equipType] == true
end

local KIND_BY_ITEM_TYPE = {}
-- constants that do not exist in this game version are simply skipped
local function Map(kind, ...)
    for index = 1, select("#", ...) do
        local itemType = select(index, ...)
        if itemType ~= nil then KIND_BY_ITEM_TYPE[itemType] = kind end
    end
end
Map("trash", ITEMTYPE_TRASH)
Map("treasures", ITEMTYPE_TREASURE)
Map("lockpicks", ITEMTYPE_LOCKPICK)
Map("containers", ITEMTYPE_CONTAINER, ITEMTYPE_CONTAINER_CURRENCY, ITEMTYPE_CONTAINER_STACKABLE)
Map("recipes", ITEMTYPE_RECIPE)
Map("motifs", ITEMTYPE_RACIAL_STYLE_MOTIF)
Map("furnishings", ITEMTYPE_FURNISHING, ITEMTYPE_FURNISHING_MATERIAL)
Map("glyphs", ITEMTYPE_GLYPH_ARMOR, ITEMTYPE_GLYPH_JEWELRY, ITEMTYPE_GLYPH_WEAPON)
Map("runes", ITEMTYPE_ENCHANTING_RUNE_ASPECT, ITEMTYPE_ENCHANTING_RUNE_ESSENCE, ITEMTYPE_ENCHANTING_RUNE_POTENCY)
Map("potions", ITEMTYPE_POTION, ITEMTYPE_POISON)
Map("solvents", ITEMTYPE_POTION_BASE, ITEMTYPE_POISON_BASE)
Map("reagents", ITEMTYPE_REAGENT)
Map("ingredients", ITEMTYPE_INGREDIENT, ITEMTYPE_SPICE, ITEMTYPE_FLAVORING)
Map("food", ITEMTYPE_FOOD)
Map("drinks", ITEMTYPE_DRINK)
Map("rawMaterials", ITEMTYPE_RAW_MATERIAL, ITEMTYPE_BLACKSMITHING_RAW_MATERIAL, ITEMTYPE_CLOTHIER_RAW_MATERIAL,
        ITEMTYPE_WOODWORKING_RAW_MATERIAL, ITEMTYPE_JEWELRYCRAFTING_RAW_MATERIAL)
Map("materials", ITEMTYPE_BLACKSMITHING_MATERIAL, ITEMTYPE_CLOTHIER_MATERIAL, ITEMTYPE_WOODWORKING_MATERIAL,
        ITEMTYPE_JEWELRYCRAFTING_MATERIAL)
Map("styleMaterials", ITEMTYPE_STYLE_MATERIAL)
Map("traitItems", ITEMTYPE_ARMOR_TRAIT, ITEMTYPE_WEAPON_TRAIT, ITEMTYPE_JEWELRY_TRAIT, ITEMTYPE_JEWELRY_RAW_TRAIT)
Map("boosters", ITEMTYPE_BLACKSMITHING_BOOSTER, ITEMTYPE_CLOTHIER_BOOSTER, ITEMTYPE_WOODWORKING_BOOSTER,
        ITEMTYPE_JEWELRYCRAFTING_BOOSTER, ITEMTYPE_JEWELRYCRAFTING_RAW_BOOSTER, ITEMTYPE_ENCHANTMENT_BOOSTER)
Map("soulGems", ITEMTYPE_SOUL_GEM)
Map("tools", ITEMTYPE_TOOL)
Map("lures", ITEMTYPE_LURE)

-- item: itemType, specializedItemType, itemId, gearType ("weapon"/"armor"/"jewelry"/nil)
-- Returns the kind key, or nil for items Ultra Assistant never touches.
function ItemKinds.GetKind(item)
    if NEVER_TOUCH_ITEM_IDS[item.itemId] then return nil end
    if item.gearType == "weapon" then return "weapons" end
    if item.gearType == "armor" then return "armor" end
    if item.gearType == "jewelry" then return "jewelry" end
    if EDICT_ITEM_IDS[item.itemId] then return "edicts" end
    if item.itemId == LOCKPICK_ITEM_ID then return "lockpicks" end
    if item.itemId == WONDROUS_NOWHERE_KEY_ITEM_ID then return "nowhereKeys" end
    if item.itemId == UNOPENED_TREASURE_MAP_ITEM_ID or item.specializedItemType == SPECIALIZED_ITEMTYPE_TROPHY_TREASURE_MAP then
        return "treasureMaps"
    end
    return KIND_BY_ITEM_TYPE[item.itemType] or "other"
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Quest protections: items some quests ask for are not marked, sold or destroyed while the protection is on

local QUEST_TRASH_ITEM_IDS = {
    nibblesAndBits = { [54381] = true, [54382] = true, [54383] = true }, -- Clockwork City: Foul Hide, Carapace, Daedra Husk
    morselsAndPecks = { [54384] = true, [54385] = true, [54388] = true }, -- Clockwork City: Ectoplasm, Elemental Essence, Supple Root
}
-- treasure types (item tags of the "treasure type" category; English game client names)
local QUEST_TREASURE_TYPES = {
    matterOfLeisure = { "Children's Toys", "Dolls", "Games" },
    matterOfRespect = { "Utensils", "Drinkware", "Dishes and Cookware" },
    matterOfTributes = { "Cosmetics", "Grooming Items" },
    covetousCountess = { "Cosmetics", "Dry Goods", "Wardrobe Accessories", "Drinkware", "Utensils", "Dishes and Cookware",
                         "Games", "Dolls", "Statues", "Writings", "Scrivener Supplies", "Maps", "Ritual Objects", "Oddities" },
}
local QUEST_TREASURE_SETS = {}
for quest, names in pairs(QUEST_TREASURE_TYPES) do
    QUEST_TREASURE_SETS[quest] = {}
    for _, name in ipairs(names) do QUEST_TREASURE_SETS[quest][zo_strlower(name)] = true end
end
local RARE_FISH_FIRST_ID, RARE_FISH_LAST_ID = 100393, 100395 -- New Life Festival: Histmuck Blobfin, Shadowfen Creeping Leech, Black Marsh Cucumber

ItemKinds.QUEST_PROTECTIONS = {
    { "nibblesAndBits", SI_ULTRAASSISTANT_QUEST_NIBBLES }, { "morselsAndPecks", SI_ULTRAASSISTANT_QUEST_MORSELS },
    { "matterOfLeisure", SI_ULTRAASSISTANT_QUEST_LEISURE }, { "matterOfRespect", SI_ULTRAASSISTANT_QUEST_RESPECT },
    { "matterOfTributes", SI_ULTRAASSISTANT_QUEST_TRIBUTES }, { "covetousCountess", SI_ULTRAASSISTANT_QUEST_COUNTESS },
    { "rareFish", SI_ULTRAASSISTANT_QUEST_RARE_FISH },
}

-- item: itemId, treasureTypes (list of lower case names), protections: { [key] = true/false }
function ItemKinds.IsQuestProtected(item, protections)
    for quest, ids in pairs(QUEST_TRASH_ITEM_IDS) do
        if protections[quest] and ids[item.itemId] then return true end
    end
    if protections.rareFish and item.itemId >= RARE_FISH_FIRST_ID and item.itemId <= RARE_FISH_LAST_ID then return true end
    for _, treasureType in ipairs(item.treasureTypes or {}) do
        for quest, set in pairs(QUEST_TREASURE_SETS) do
            if protections[quest] and set[treasureType] then return true end
        end
    end
    return false
end

-- Treasure types of an item link (only treasures have them)
function ItemKinds.GetTreasureTypes(itemLink)
    local types = {}
    for tagIndex = 1, GetItemLinkNumItemTags(itemLink) do
        local description, category = GetItemLinkItemTagInfo(itemLink, tagIndex)
        if category == TAG_CATEGORY_TREASURE_TYPE then
            types[#types + 1] = zo_strlower(zo_strformat("<<1>>", description))
        end
    end
    return types
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Gear grid: for every quality one choice, plus an optional maximum value

ItemKinds.GRID_KEEP = "keep"
ItemKinds.GRID_NO_TRAIT = "noTrait"
ItemKinds.GRID_WITH_TRAIT = "withTrait"
ItemKinds.GRID_ALWAYS = "always"
ItemKinds.GRID_QUALITIES = { ITEM_DISPLAY_QUALITY_NORMAL, ITEM_DISPLAY_QUALITY_MAGIC, ITEM_DISPLAY_QUALITY_ARCANE,
                             ITEM_DISPLAY_QUALITY_ARTIFACT, ITEM_DISPLAY_QUALITY_LEGENDARY }

function ItemKinds.NewGrid()
    local byQuality = {}
    for _, quality in ipairs(ItemKinds.GRID_QUALITIES) do byQuality[quality] = ItemKinds.GRID_KEEP end
    return { byQuality = byQuality, maxValue = 0 }
end

-- item: quality, hasTrait, sellValue; grid: { byQuality, maxValue }
function ItemKinds.MatchesGrid(item, grid, gridQuality)
    local choice = grid.byQuality[gridQuality or item.quality] or ItemKinds.GRID_KEEP
    local matches = choice == ItemKinds.GRID_ALWAYS
            or (choice == ItemKinds.GRID_NO_TRAIT and not item.hasTrait)
            or (choice == ItemKinds.GRID_WITH_TRAIT and item.hasTrait)
    return matches and (grid.maxValue == 0 or item.sellValue <= grid.maxValue)
end

-- Turns the quality limits of version 2.1 ("up to quality X without / with a trait") into a grid
function ItemKinds.GridFromLimits(noTraitLimit, withTraitLimit)
    local grid = ItemKinds.NewGrid()
    for _, quality in ipairs(ItemKinds.GRID_QUALITIES) do
        local noTrait = noTraitLimit and noTraitLimit >= 0 and quality <= noTraitLimit
        local withTrait = withTraitLimit and withTraitLimit >= 0 and quality <= withTraitLimit
        grid.byQuality[quality] = (noTrait and withTrait and ItemKinds.GRID_ALWAYS) or (noTrait and ItemKinds.GRID_NO_TRAIT)
                or (withTrait and ItemKinds.GRID_WITH_TRAIT) or ItemKinds.GRID_KEEP
    end
    return grid
end
