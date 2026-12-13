--!strict
-- Interstellar Market: 3 random blueprints, the same on every server, rerolled every
-- 2 hours, paid in crystals. Also the trader's prices for spare blueprint copies.
local Config = script.Parent:WaitForChild("Config")
local Parts = require(Config:WaitForChild("Parts"))
local Items = require(Config:WaitForChild("Items"))

local Market = {}

Market.PERIOD = 2 * 60 * 60
Market.OFFERS = 3
Market.CRYSTAL_PRICE = { 2, 5, 12, 30, 70, 160 } -- by part tier
local TIER_WEIGHT = { 30, 25, 20, 14, 8, 3 }

-- What the trader pays for one Blueprint, by part tier.
Market.COPY_COINS = { 40, 120, 400, 0, 0, 0 }
Market.COPY_CRYSTALS = { 0, 0, 0, 3, 8, 20 }

-- Which 2-hour window `t` (seconds) falls in.
function Market.period(t: number): number
	return t // Market.PERIOD
end

-- Seconds until the next reroll.
function Market.secondsLeft(t: number): number
	return Market.PERIOD - (t % Market.PERIOD)
end

-- The offers for time `t`: a list of part ids (no repeats, no untiered structure pieces).
function Market.offers(t: number): { string }
	-- Small built-in generator (same numbers on every server and in tests).
	local seed = (Market.period(t) * 7919 + 17) % 2147483647
	if seed == 0 then
		seed = 1
	end
	local function nextNumber(): number
		seed = (seed * 48271) % 2147483647
		return seed / 2147483647
	end
	local pool: { { id: string, w: number } } = {}
	local total = 0
	for _, def in Parts.list do
		if def.tier >= 1 then
			local w = TIER_WEIGHT[def.tier] or 1
			table.insert(pool, { id = def.id, w = w })
			total += w
		end
	end
	local out: { string } = {}
	local guard = 0
	while #out < Market.OFFERS and guard < 100 do
		guard += 1
		local pick = nextNumber() * total
		for _, it in pool do
			pick -= it.w
			if pick <= 0 then
				if not table.find(out, it.id) then
					table.insert(out, it.id)
				end
				break
			end
		end
	end
	return out
end

function Market.price(partId: string): number
	local def = Parts.byId[partId]
	return if def then Market.CRYSTAL_PRICE[math.clamp(def.tier, 1, 6)] else 999
end

-- Materials for sale (Ryan, Dec 12): when you're short on materials to build a ship you can
-- buy the missing ones. Costs 2x what they sell for; each server has a limited supply that
-- slowly restocks. Index = material tier (basic, refined, advanced).
Market.MATERIAL_MARKUP = 2
Market.MATERIAL_STOCK = { 40, 20, 8 } -- most the shelf holds
Market.MATERIAL_RESTOCK = { 30, 90, 300 } -- seconds per unit restocked

function Market.materialTier(id: string): number
	return tonumber(string.match(id, "_(%d)$")) or 1
end

-- Coins for one unit of a material (nil if it isn't for sale).
function Market.materialPrice(id: string): number?
	local def = Items.byId[id]
	if not def or def.category ~= "material" or def.value <= 0 then
		return nil
	end
	return Items.sellPrice(def) * Market.MATERIAL_MARKUP
end

-- Trader value of one Blueprint: coins, crystals.
function Market.copyValue(partId: string): (number, number)
	local def = Parts.byId[partId]
	local t = if def then math.clamp(def.tier, 1, 6) else 1
	return Market.COPY_COINS[t], Market.COPY_CRYSTALS[t]
end

return Market
