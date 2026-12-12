--!strict
-- Checks that a ship design is legal. Used live in the builder and again on the
-- server before saving or launching (never trust the client).
local Config = script.Parent:WaitForChild("Config")
local Parts = require(Config:WaitForChild("Parts"))
local Game = require(Config:WaitForChild("Game"))
local GridMath = require(script.Parent:WaitForChild("GridMath"))

local ShipValidate = {}

ShipValidate.MAX_PARTS = 150

-- Builds a map of cell key -> part index. Returns the map and the first overlap found.
function ShipValidate.occupancy(design: any): ({ [number]: number }, number?)
	local occ: { [number]: number } = {}
	local overlap: number? = nil
	for i, p in design.parts do
		local def = Parts.byId[p.id]
		if def then
			GridMath.eachCell(def.size, p, function(x, y, z)
				local k = GridMath.key(x, y, z)
				if occ[k] and overlap == nil then
					overlap = i
				end
				occ[k] = i
			end)
		end
	end
	return occ, overlap
end

-- Set of cells that are engine exhaust (must stay empty).
function ShipValidate.exhaustMap(design: any): { [number]: number }
	local map: { [number]: number } = {}
	for i, p in design.parts do
		local def = Parts.byId[p.id]
		if def and def.type == "engine" then
			for _, c in GridMath.exhaustCells(def.size, p) do
				map[GridMath.key(c[1], c[2], c[3])] = i
			end
		end
	end
	return map
end

-- Can this part go here, given the current design? (used for the green/red ghost)
function ShipValidate.canPlace(design: any, p: any): (boolean, string?)
	if type(design) ~= "table" or type(design.parts) ~= "table" then
		design = { parts = {} }
	end
	local def = Parts.byId[p.id]
	if not def then
		return false, "Unknown part"
	end
	if not GridMath.inBounds(def.size, p, Game.GRID) then
		return false, "Outside the build area"
	end
	if #design.parts >= ShipValidate.MAX_PARTS then
		return false, "Part limit reached"
	end
	local occ = ShipValidate.occupancy(design)
	local blocked = false
	GridMath.eachCell(def.size, p, function(x, y, z)
		if occ[GridMath.key(x, y, z)] then
			blocked = true
		end
	end)
	if blocked then
		return false, "Space is taken"
	end
	local exhaust = ShipValidate.exhaustMap(design)
	GridMath.eachCell(def.size, p, function(x, y, z)
		if exhaust[GridMath.key(x, y, z)] then
			blocked = true
		end
	end)
	if blocked then
		return false, "Keep engine exhausts clear"
	end
	if def.type == "engine" then
		for _, c in GridMath.exhaustCells(def.size, p) do
			if occ[GridMath.key(c[1], c[2], c[3])] then
				return false, "Engine exhaust is blocked"
			end
		end
	end
	if def.type == "cockpit" then
		for _, other in design.parts do
			local od = Parts.byId[other.id]
			if od and od.type == "cockpit" then
				return false, "Only one cockpit per ship"
			end
		end
	end
	-- The first part can be anything and go anywhere (a cockpit is only needed to launch).
	if #design.parts == 0 then
		return true, nil
	end
	-- Everything after that must touch an existing part, so the ship stays in one piece.
	local touches = false
	local touchesMountable = false
	GridMath.eachCell(def.size, p, function(x, y, z)
		for _, n in GridMath.NEIGHBORS do
			local idx = occ[GridMath.key(x + n[1], y + n[2], z + n[3])]
			if idx then
				touches = true
				local nd = Parts.byId[design.parts[idx].id]
				if nd and nd.type ~= "engine" and nd.type ~= "reactor" and nd.type ~= "weapon" then
					touchesMountable = true
				end
			end
		end
	end)
	if not touches then
		return false, "Must connect to the ship"
	end
	if def.type == "weapon" and not touchesMountable then
		return false, "Weapons can't mount on engines or reactors"
	end
	return true, nil
end

-- Full check of a finished design. Returns ok and a list of problems.
ShipValidate.NEEDS_COCKPIT = "Add a cockpit to launch"

function ShipValidate.check(design: any, unlocked: { [string]: boolean }?): (boolean, { string })
	local problems = {}
	if type(design) ~= "table" or type(design.parts) ~= "table" then
		return false, { "Bad design" }
	end
	if #design.parts > ShipValidate.MAX_PARTS then
		table.insert(problems, "Too many parts")
	end
	local cockpitIndex: number? = nil
	for i, p in design.parts do
		local def = Parts.byId[p.id]
		if type(p) ~= "table" or not def then
			table.insert(problems, "Unknown part")
			return false, problems
		end
		if type(p.x) ~= "number" or type(p.y) ~= "number" or type(p.z) ~= "number" or type(p.r) ~= "number" then
			table.insert(problems, "Bad part position")
			return false, problems
		end
		if p.x % 1 ~= 0 or p.y % 1 ~= 0 or p.z % 1 ~= 0 or p.r % 1 ~= 0 or p.r < 0 or p.r > 3 then
			table.insert(problems, "Bad part position")
			return false, problems
		end
		if not GridMath.inBounds(def.size, p, Game.GRID) then
			table.insert(problems, def.name .. " is outside the build area")
		end
		if unlocked and not unlocked[p.id] then
			table.insert(problems, "You haven't unlocked " .. def.name)
		end
		if def.type == "cockpit" then
			if cockpitIndex then
				table.insert(problems, "Only one cockpit per ship")
			end
			cockpitIndex = i
		end
	end
	if not cockpitIndex then
		table.insert(problems, ShipValidate.NEEDS_COCKPIT)
		return false, problems
	end
	local occ, overlap = ShipValidate.occupancy(design)
	if overlap then
		table.insert(problems, "Parts overlap")
	end

	local exhaust = ShipValidate.exhaustMap(design)
	for k in exhaust do
		if occ[k] then
			table.insert(problems, "An engine exhaust is blocked")
			break
		end
	end

	-- Flood fill from the cockpit across touching faces.
	local reached: { [number]: boolean } = {}
	local stack = { cockpitIndex :: number }
	reached[cockpitIndex :: number] = true
	while #stack > 0 do
		local i = table.remove(stack) :: number
		local p = design.parts[i]
		local def = Parts.byId[p.id] :: Parts.PartDef
		GridMath.eachCell(def.size, p, function(x, y, z)
			for _, n in GridMath.NEIGHBORS do
				local j = occ[GridMath.key(x + n[1], y + n[2], z + n[3])]
				if j and not reached[j] then
					reached[j] = true
					table.insert(stack, j)
				end
			end
		end)
	end
	for i, p in design.parts do
		if not reached[i] then
			local def = Parts.byId[p.id]
			table.insert(problems, (if def then def.name else "A part") .. " isn't connected to the cockpit")
			break
		end
	end

	-- Weapons can't hang off engines/reactors only.
	for _, p in design.parts do
		local def = Parts.byId[p.id] :: Parts.PartDef
		if def.type == "weapon" then
			local ok = false
			GridMath.eachCell(def.size, p, function(x, y, z)
				for _, n in GridMath.NEIGHBORS do
					local j = occ[GridMath.key(x + n[1], y + n[2], z + n[3])]
					if j then
						local nd = Parts.byId[design.parts[j].id]
						if nd and nd.type ~= "engine" and nd.type ~= "reactor" and nd.type ~= "weapon" then
							ok = true
						end
					end
				end
			end)
			if not ok then
				table.insert(problems, "Weapons can't mount on engines or reactors")
				break
			end
		end
	end

	return #problems == 0, problems
end

return ShipValidate
