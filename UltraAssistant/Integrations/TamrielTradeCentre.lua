local UA = UltraAssistant

-- Optional: Tamriel Trade Centre (price data). Only its public price API is used.
local TTC = {}
UA.TTC = TTC

function TTC.IsAvailable()
    return type(TamrielTradeCentrePrice) == "table" and type(TamrielTradeCentrePrice.GetPriceInfo) == "function"
end

-- Suggested price (or the average when there is no suggestion) for one item, or nil when TTC has no data.
function TTC.GetPrice(itemLink)
    if not TTC.IsAvailable() then return nil end
    local priceInfo = TamrielTradeCentrePrice:GetPriceInfo(itemLink)
    if type(priceInfo) ~= "table" then return nil end
    return priceInfo.SuggestedPrice or priceInfo.Avg
end
