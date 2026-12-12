--!strict
-- Floating loot crates on the asteroids. Grab one (on foot or from your cockpit) to put
-- its contents in your cargo hold. Dropped cargo also becomes a crate anyone can grab.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")
local Game = require(Config:WaitForChild("Game"))
local Items = require(Config:WaitForChild("Items"))
local Parts = require(Config:WaitForChild("Parts"))
local Tiers = require(Config:WaitForChild("Tiers"))
local CargoGrid = require(Shared:WaitForChild("CargoGrid"))
local Util = require(Shared:WaitForChild("Util"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local WorldArt = require(Shared:WaitForChild("WorldArt"))

local LootService = {}

type Content = { id: string, n: number, data: string? }
export type CrateOptions = {
	label: string?, -- prompt text, default "Loot Crate"
	hold: number?, -- seconds to hold the prompt
	legendary: boolean?, -- big gold crate with a beam
	onTaken: ((Player) -> ())?, -- called when the crate is emptied
}
type Crate = { model: Model, contents: { Content }, spot: number?, opts: CrateOptions? }

local crates: { [Model]: Crate } = {}
local spotTaken: { [number]: boolean } = {}
local activeSpawned = 0
local rng = Random.new()
local S: any

local TRIM = Color3.fromRGB(28, 29, 32)

-- Picks a blueprint for a chip: mostly T2-T3, rarely higher. T6 is ~1 in a million.
local function rollBlueprint(): string
	local roll = rng:NextNumber()
	local tier = 2
	if roll < 0.000001 then
		tier = 6
	elseif roll < 0.002 then
		tier = 5
	elseif roll < 0.03 then
		tier = 4
	elseif roll < 0.3 then
		tier = 3
	end
	local pool = {}
	for _, def in Parts.list do
		if def.tier == tier then
			table.insert(pool, def.id)
		end
	end
	return pool[rng:NextInteger(1, #pool)]
end

-- A random real part of a tier in [lo, hi] (structure pieces excluded).
local function rollPart(lo: number, hi: number): string
	local tier = rng:NextInteger(lo, hi)
	local pool = {}
	for _, def in Parts.list do
		if def.tier == tier then
			table.insert(pool, def.id)
		end
	end
	return pool[rng:NextInteger(1, #pool)]
end

local function rollContents(tableName: string?): { Content }
	local lt = (Items.LOOT_TABLES :: any)[tableName or "belt"] or (Items.LOOT_TABLES :: any).belt
	local list = lt.list
	local total = 0
	for _, l in list do
		total += l.weight
	end
	local out: { Content } = {}
	for _ = 1, rng:NextInteger(lt.rolls[1], lt.rolls[2]) do
		local pick = rng:NextNumber() * total
		for _, l in list do
			pick -= l.weight
			if pick <= 0 then
				if l.id == "part" then
					local tiers = l.tiers or { 1, 2 }
					local pid = rollPart(tiers[1], tiers[2])
					local def = Parts.byId[pid]
					table.insert(out, { id = Items.partItemId(if def then def.tier else 1), n = 1, data = pid })
				elseif l.id == "bp_chip" then
					table.insert(out, { id = tostring(l.id), n = 1, data = rollBlueprint() })
				elseif l.id == "paint_can" then
					table.insert(out, { id = "paint_can", n = 1, data = Items.RARE_PAINTS[rng:NextInteger(1, #Items.RARE_PAINTS)] })
				else
					table.insert(out, { id = l.id, n = rng:NextInteger(l.min, l.max) })
				end
				break
			end
		end
	end
	return out
end

local function crateTier(contents: { Content }): number
	local best = 1
	for _, c in contents do
		local def = Items.byId[c.id]
		if def then
			best = math.max(best, def.tier)
		end
		if c.data then
			local p = Parts.byId[c.data]
			if p then
				best = math.max(best, p.tier)
			end
		end
	end
	return best
end

local function weld(a: BasePart, b: BasePart)
	local w = Instance.new("WeldConstraint")
	w.Part0 = a
	w.Part1 = b
	w.Parent = b
end

local function makeCrate(cf: CFrame, contents: { Content }, opts: CrateOptions?): Model
	local o: CrateOptions = opts or {}
	local model = Instance.new("Model")
	model.Name = if o.legendary then "LegendaryCrate" else "LootCrate"
	local glow = if o.legendary then Color3.fromRGB(255, 205, 60) else Util.color(Tiers.get(crateTier(contents)).glow)
	local scale = if o.legendary then 1.8 else 1
	cf = cf * CFrame.new(0, (scale - 1) * 1.2, 0)

	local box = Instance.new("Part")
	box.Name = "Box"
	box.Size = Vector3.new(3, 2.4, 3) * scale
	box.CFrame = cf
	box.Color = Color3.fromRGB(66, 74, 86)
	box.Material = Enum.Material.Metal
	box.Anchored = true
	box.Parent = model
	model.PrimaryPart = box
	local decos: { BasePart } = { box }
	local function deco(size: Vector3, offset: CFrame, color: Color3, material: Enum.Material)
		local p = Instance.new("Part")
		table.insert(decos, p)
		p.Size = size * scale
		p.CFrame = cf * (offset - offset.Position + offset.Position * scale)
		p.Color = color
		p.Material = material
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.Parent = model
		weld(box, p)
	end
	deco(Vector3.new(3.2, 0.4, 3.2), CFrame.new(0, 1.0, 0), TRIM, Enum.Material.DiamondPlate)
	deco(Vector3.new(3.2, 0.4, 3.2), CFrame.new(0, -1.0, 0), TRIM, Enum.Material.DiamondPlate)
	deco(Vector3.new(3.1, 0.2, 0.3), CFrame.new(0, 0.3, -1.45), glow, Enum.Material.Neon)
	deco(Vector3.new(3.1, 0.2, 0.3), CFrame.new(0, 0.3, 1.45), glow, Enum.Material.Neon)
	deco(Vector3.new(0.3, 0.2, 3.1), CFrame.new(1.45, 0.3, 0), glow, Enum.Material.Neon)
	deco(Vector3.new(0.3, 0.2, 3.1), CFrame.new(-1.45, 0.3, 0), glow, Enum.Material.Neon)
	-- imported crate model, if there is one (Crate_S/M/L by tier, Crate_Legendary)
	local tierN = crateTier(contents)
	local artName = if o.legendary then "Crate_Legendary" elseif tierN >= 5 then "Crate_L" elseif tierN >= 3 then "Crate_M" else "Crate_S"
	pcall(WorldArt.skin, model, artName, cf, box.Size * 1.05, decos, glow)
	local light = Instance.new("PointLight")
	light.Color = glow
	light.Range = if o.legendary then 30 else 10
	light.Brightness = if o.legendary then 3 else 1.5
	light.Parent = box
	if o.legendary then
		-- tall light beam so everyone can see where it is
		local beam = Instance.new("Part")
		beam.Name = "Beam"
		beam.Size = Vector3.new(1.2, 300, 1.2)
		beam.CFrame = cf * CFrame.new(0, 150, 0)
		beam.Color = glow
		beam.Material = Enum.Material.Neon
		beam.Transparency = 0.45
		beam.Anchored = true
		beam.CanCollide = false
		beam.CanQuery = false
		beam.CanTouch = false
		beam.CastShadow = false
		beam.Parent = model
	end

	local pp = Instance.new("ProximityPrompt")
	pp.ActionText = "Grab"
	pp.ObjectText = o.label or "Loot Crate"
	pp.HoldDuration = o.hold or 0.5
	pp.MaxActivationDistance = 16
	pp.RequiresLineOfSight = false
	pp.Parent = box

	model.Parent = workspace:WaitForChild("Loot")
	return model
end

local function describe(given: { Content }): string
	local parts = {}
	for _, c in given do
		local def = Items.byId[c.id]
		if def then
			local name = def.name
			if c.data and Parts.byId[c.data] then
				name ..= " (" .. (Parts.byId[c.data] :: Parts.PartDef).name .. ")"
			end
			table.insert(parts, "+" .. c.n .. " " .. name)
		end
	end
	return table.concat(parts, ", ")
end

local function onGrab(crate: Crate, player: Player)
	local data = S.Data.get(player)
	if not data or not crates[crate.model] then
		return
	end
	-- flying: straight into the ship hold. On foot: into your bag.
	local hold, rows, where = data.backpack, S.Data.backpackRows(data), "bag"
	local ship = S.Ship.get(player)
	local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	if ship and ship.seat and humanoid and ship.seat.Occupant == humanoid then
		hold, rows, where = data.cargo, S.Data.cargoRows(data), "ship hold"
	end
	local given: { Content } = {}
	local left: { Content } = {}
	for _, c in crate.contents do
		local added = CargoGrid.add(hold, rows, c.id, c.n, c.data)
		if added > 0 then
			table.insert(given, { id = c.id, n = added, data = c.data })
		end
		if added < c.n then
			table.insert(left, { id = c.id, n = c.n - added, data = c.data })
		end
	end
	if #given == 0 then
		Remotes.event("Notify"):FireClient(player, "Your " .. where .. " is full! Move things to your ship or sell them at your station.", "bad")
		return
	end
	Remotes.event("Notify"):FireClient(player, describe(given), "good")
	S.Data.addXP(player, 5 * #given)
	if #left > 0 then
		crate.contents = left
		Remotes.event("Notify"):FireClient(player, "Some loot didn't fit and was left in the crate.", "info")
	else
		LootService.remove(crate.model)
		if crate.opts and crate.opts.onTaken then
			task.spawn(crate.opts.onTaken, player)
		end
	end
	S.Data.push(player)
	S.Ship.updateStats(player)
end

function LootService.remove(model: Model)
	local crate = crates[model]
	if not crate then
		return
	end
	crates[model] = nil
	if crate.spot then
		spotTaken[crate.spot] = nil
		activeSpawned -= 1
	end
	model:Destroy()
end

function LootService.spawnCrate(cf: CFrame, contents: { Content }, spot: number?, opts: CrateOptions?): Model
	local model = makeCrate(cf, contents, opts)
	local crate: Crate = { model = model, contents = contents, spot = spot, opts = opts }
	crates[model] = crate
	if spot then
		spotTaken[spot] = true
		activeSpawned += 1
	end
	local pp = (model.PrimaryPart :: BasePart):FindFirstChildOfClass("ProximityPrompt") :: ProximityPrompt
	pp.Triggered:Connect(function(player)
		onGrab(crate, player)
	end)
	return model
end

-- Drop cargo into the world as a floating crate (anyone can grab it).
function LootService.drop(position: Vector3, contents: { Content })
	local model = LootService.spawnCrate(CFrame.new(position), contents, nil)
	task.delay(300, function()
		if crates[model] then
			LootService.remove(model)
		end
	end)
end

LootService.roll = rollContents

-- Loot areas (wrecks, outposts, ruins, caves): each spot keeps one crate from its own loot
-- table and refills `respawn` seconds after it's emptied.
function LootService.addArea(spots: { CFrame }, tableName: string, respawn: number, label: string?)
	for _, cf in spots do
		local function refill()
			local model = LootService.spawnCrate(cf * CFrame.Angles(0, rng:NextNumber(0, math.pi * 2), 0), rollContents(tableName), nil, {
				label = label,
				onTaken = function()
					task.delay(respawn, refill)
				end,
			})
			model:SetAttribute("Area", tableName)
		end
		refill()
	end
end

function LootService.init(services: any)
	S = services
	task.spawn(function()
		local spots = S.World.lootSpots
		while true do
			if activeSpawned < math.min(Game.World.maxCrates, #spots) then
				local free = {}
				for i = 1, #spots do
					if not spotTaken[i] then
						table.insert(free, i)
					end
				end
				if #free > 0 then
					local i = free[rng:NextInteger(1, #free)]
					LootService.spawnCrate(spots[i] * CFrame.Angles(0, rng:NextNumber(0, math.pi * 2), 0), rollContents(), i)
				end
				task.wait(if activeSpawned < 8 then 0.2 else Game.World.crateRespawn / 5)
			else
				task.wait(2)
			end
		end
	end)
end

return LootService
