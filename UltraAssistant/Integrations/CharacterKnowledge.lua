local UA = UltraAssistant

-- LibCharacterKnowledge (optional): which recipes, plans, motifs and style pages your other characters still need
local CharacterKnowledge = {}
UA.CharacterKnowledge = CharacterKnowledge

function CharacterKnowledge.IsInstalled()
    return LibCharacterKnowledge ~= nil
end

-- true when another character known to LibCharacterKnowledge has not learned the item yet
function CharacterKnowledge.IsNeededByAnotherCharacter(itemLink)
    local LCK = LibCharacterKnowledge
    if not LCK then return false end
    local currentId = GetCurrentCharacterId()
    for _, character in ipairs(LCK.GetItemKnowledgeList(itemLink)) do
        if character.id ~= currentId
                and LCK.GetItemKnowledgeForCharacter(itemLink, nil, character.id) == LCK.KNOWLEDGE_UNKNOWN then
            return true
        end
    end
    return false
end
