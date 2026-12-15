--!strict
-- What it costs in materials to build a ship from a design.
-- Starter parts are always free, so the free starter ship can always be rebuilt.
-- Material tier follows the part tier: T1-2 basic, T3-4 refined, T5-6 advanced.
-- When you already have a ship out, you only pay for parts it doesn't have yet.
local Config = script.Parent:WaitForChild("Config")
local Parts = require(Config:WaitForChild("Parts"))
local Items = require(Config:WaitForChild("Items"))

local ShipCost = {}

export type Cost = { [string]: number } -- item id -> count

-- Materials per part type (amount for a 1-cell part; bigger parts cost more).
local RECIPES: { [string]: { [string]: number } } = {
	cockpit = { glass = 2, wires = 2, metal = 1 },
	hull = { metal = 1 },
	cargo = { metal = 1, rubber = 1 },
	reactor = { fuel = 2, wires = 1, cogs = 1 },
	engine = { fuel = 1, hoses = 1, cogs = 1 },
	armor = { metal = 2 },
	utility = { wires = 2, glass = 1 },
	weapon = { wires = 1, cogs = 1, metal = 1 },
	structure = { metal = 1 },
}

function ShipCost.materialTier(partTier: number): number
	return math.clamp(math.ceil(partTier / 2), 1, 3)
end

-- Hulls are filler for cool shapes, so they cost 40% less (Ryan, Dec 15). Fractions add up
-- over the whole ship and round up once.
local DISCOUNT: { [string]: number } = { hull = 0.6 }

local function rawCost(def: Parts.PartDef): Cost
	local out: Cost = {}
	if def.starter then
		return out
	end
	local recipe = RECIPES[def.type] or RECIPES.hull
	local cells = def.size[1] * def.size[2] * def.size[3]
	local scale = math.max(1, math.floor(1 + math.log(cells, 4) + 0.5))
	if def.type == "structure" then
		scale = 1
	end
	local mt = ShipCost.materialTier(def.tier)
	for key, n in recipe do
		local id = key .. "_" .. mt
		if Items.byId[id] then
			out[id] = (out[id] or 0) + n * scale * (DISCOUNT[def.type] or 1)
		end
	end
	return out
end

-- Cost of one part (empty for starter parts).
function ShipCost.partCost(def: Parts.PartDef): Cost
	if DISCOUNT[def.type] then
		local out = rawCost(def)
		for id, n in out do
			out[id] = math.max(1, math.ceil(n - 1e-6))
		end
		return out
	end
	local out: Cost = {}
	if def.starter then
		return out
	end
	local recipe = RECIPES[def.type] or RECIPES.hull
	local cells = def.size[1] * def.size[2] * def.size[3]
	-- grows slowly with size: 1 cell = x1, 8 cells = x2, 32 cells = x3
	local scale = math.max(1, math.floor(1 + math.log(cells, 4) + 0.5))
	if def.type == "structure" then
		scale = 1
	end
	local mt = ShipCost.materialTier(def.tier)
	for key, n in recipe do
		local id = key .. "_" .. mt
		if Items.byId[id] then
			out[id] = (out[id] or 0) + n * scale
		end
	end
	return out
end

local function countIds(parts: { any }): { [string]: number }
	local c: { [string]: number } = {}
	for _, p in parts do
		c[p.id] = (c[p.id] or 0) + 1
	end
	return c
end

-- Cost of building `design`. With `have` (the parts of the ship you already own), only
-- the extra parts are paid for.
function ShipCost.designCost(design: any, have: { any }?): Cost
	local out: Cost = {}
	local owned = if have then countIds(have) else {}
	for _, p in design.parts do
		local def = Parts.byId[p.id]
		if def then
			if (owned[p.id] or 0) > 0 then
				owned[p.id] -= 1
			else
				for id, n in rawCost(def) do
					out[id] = (out[id] or 0) + n
				end
			end
		end
	end
	for id, n in out do
		out[id] = math.ceil(n - 1e-6)
	end
	return out
end

function ShipCost.isFree(cost: Cost): boolean
	return next(cost) == nil
end

-- Plain words, e.g. "4 Metal Parts, 2 Cogs". Sorted so it reads the same every time.
function ShipCost.describe(cost: Cost): string
	local ids = {}
	for id in cost do
		table.insert(ids, id)
	end
	table.sort(ids)
	local bits = {}
	for _, id in ids do
		local def = Items.byId[id]
		table.insert(bits, cost[id] .. " " .. (if def then def.name else id))
	end
	return if #bits == 0 then "Free" else table.concat(bits, ", ")
end

-- How many of each item the holds contain.
function ShipCost.count(holds: { any }): { [string]: number }
	local c: { [string]: number } = {}
	for _, h in holds do
		for _, e in h.items do
			c[e.id] = (c[e.id] or 0) + e.n
		end
	end
	return c
end

-- What's missing to pay `cost` from `holds` (empty when you can afford it).
function ShipCost.missing(cost: Cost, holds: { any }): Cost
	local have = ShipCost.count(holds)
	local out: Cost = {}
	for id, n in cost do
		if (have[id] or 0) < n then
			out[id] = n - (have[id] or 0)
		end
	end
	return out
end

-- Takes `cost` out of the holds, in order (call `missing` first).
function ShipCost.pay(cost: Cost, holds: { any })
	for id, n in cost do
		local left = n
		for _, h in holds do
			local i = #h.items
			while i >= 1 and left > 0 do
				local e = h.items[i]
				if e.id == id then
					local take = math.min(e.n, left)
					e.n -= take
					left -= take
					if e.n <= 0 then
						table.remove(h.items, i)
					end
				end
				i -= 1
			end
		end
	end
end

return ShipCost
