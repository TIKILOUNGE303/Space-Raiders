--!strict
-- Floating loot crates on the asteroids. Grab one (on foot or from your cockpit) to put
-- its contents in your cargo hold. Dropped cargo also becomes a crate anyone can grab.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")
local Game = require(Config:WaitForChild("Game"))
local Items = require(Config:WaitForChild("Items"))
local Paints = require(Config:WaitForChild("Paints"))
local Patterns = require(Config:WaitForChild("Patterns"))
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
	tractor: boolean?, -- floating crate: ships can pull it in with a Tractor Beam (Ryan, Dec 14)
}
type Crate = { model: Model, contents: { Content }, spot: number?, opts: CrateOptions?, hold: any?, rows: number? }

local crates: { [Model]: Crate } = {}
local openFor: { [Player]: Crate } = {} -- the loot box each player has open
local spotTaken: { [number]: boolean } = {}
local activeSpawned = 0
local rng = Random.new()
local S: any

local TRIM = Color3.fromRGB(28, 29, 32)

-- Picks the part for a Blueprint: mostly T2-T3, rarely higher. T6 is ~1 in a million.
-- `boost` (1 = normal) multiplies the T3-T5 odds far from home; T6 stays 1 in a million.
local function rollBlueprint(boost: number?, t6odds: number?): string
	local b = boost or 1
	local roll = rng:NextNumber()
	local tier = 2
	if roll < 1 / (t6odds or Game.T6_HOME) then
		tier = 6 -- about 1 a week per server on Mars, 1 a day on Jovia (Game.t6Odds)
	elseif roll < 0.0009 * b then
		tier = 5 -- 1 in 1,100 on Mars (Ryan, Dec 14: full T5 set in about 9-12 months per busy server; now ~11)
	elseif roll < 0.02 * b then
		tier = 4 -- 2%
	elseif roll < 0.2 * b then
		tier = 3 -- 18%
	elseif rng:NextNumber() < 0.35 / b then
		tier = 1 -- T1 Blueprints (Ryan, Dec 13): 35% on Mars, rarer farther out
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

-- Materials one tier better (metal_1 -> metal_2), if that item exists.
local function betterMaterial(id: string): string
	local base, t = string.match(id, "^(.-)_(%d)$")
	if base and t and tonumber(t) < 3 then
		local up = base .. "_" .. (tonumber(t) :: number + 1)
		if Items.byId[up] then
			return up
		end
	end
	return id
end

-- What's in a new crate. `pos` = where it sits: farther from home = better loot.
local function rollContents(tableName: string?, pos: Vector3?): { Content }
	local zone = Game.lootZone(pos)
	local L = Game.Loot
	local lt = (Items.LOOT_TABLES :: any)[tableName or "belt"] or (Items.LOOT_TABLES :: any).belt
	local list = lt.list
	local total = 0
	for _, l in list do
		total += l.weight
	end
	local out: { Content } = {}
	-- city chests sometimes hold a Vault Key (Ryan, Dec 15)
	if tableName == "city" and rng:NextNumber() < Game.Vaults.keyChance then
		-- the key only opens vaults on the planet it came from (Ryan, Dec 16)
		table.insert(out, { id = "vault_key", n = 1, data = if pos then Game.planetKeyAt(pos) else "mars" })
	end
	local gotBlueprint = false
	local rolls = rng:NextInteger(lt.rolls[1], lt.rolls[2]) + (if rng:NextNumber() < zone then 1 else 0)
	for _ = 1, rolls do
		local pick = rng:NextNumber() * total
		for _, l in list do
			pick -= l.weight
			if pick <= 0 then
				if l.id == "part" then
					local tiers = l.tiers or { 1, 2 }
					local up = if zone >= L.partUpZone then 1 else 0
					local pid = rollPart(math.min(6, tiers[1] + up), math.min(6, tiers[2] + up))
					local def = Parts.byId[pid]
					table.insert(out, { id = Items.partItemId(if def then def.tier else 1), n = 1, data = pid })
				elseif l.id == "blueprint" then
					-- never more than 1 Blueprint in a crate (Ryan): a second pick gives materials
					if gotBlueprint then
						table.insert(out, { id = "metal_1", n = rng:NextInteger(1, 3) })
					else
						gotBlueprint = true
						table.insert(out, { id = "bp_copy", n = 1, data = rollBlueprint(Game.tierBoost(pos), Game.t6Odds(pos)) })
					end
				elseif l.id == "paint_can" and rng:NextNumber() < Patterns.RARE_CHANCE then
					-- a rare pattern (about 1 in 15,000 cans)
					table.insert(out, { id = "pattern_can", n = 1, data = Patterns.rollRare(rng) })
				elseif l.id == "paint_can" and rng:NextNumber() < Patterns.CAN_CHANCE then
					-- some cans hold a pattern overlay instead of a color (Ryan, Dec 14)
					table.insert(out, { id = "pattern_can", n = 1, data = Patterns.roll(rng) })
				elseif l.id == "paint_can" then
					-- about 1 in 2 million cans holds a special paint (each of gradient, print, rainbow)
					local color = Paints.roll(rng) or Items.RARE_PAINTS[rng:NextInteger(1, #Items.RARE_PAINTS)]
					table.insert(out, { id = "paint_can", n = 1, data = color })
				else
					local id = l.id
					if zone > 0 and rng:NextNumber() < zone * L.materialUp then
						id = betterMaterial(id)
					end
					table.insert(out, { id = id, n = rng:NextInteger(l.min, l.max) })
				end
				break
			end
		end
	end
	local lc = Game.LootCoins
	if lc and rng:NextNumber() < lc.chance then
		table.insert(out, { id = "coins", n = rng:NextInteger(lc.min, lc.max) })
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

local TRACTOR_RANGE = 30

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
	pp:SetAttribute("OnFoot", true) -- hidden while you're in your ship (PromptFilter)
	pp.Parent = box
	if o.tractor then
		-- floating crates: you can't hover long enough on foot in space (Ryan), so a ship
		-- nearby pulls the crate straight into its hold
		local tp = Instance.new("ProximityPrompt")
		tp.Name = "TractorPrompt"
		tp.ActionText = "Tractor Beam"
		tp.ObjectText = o.label or "Loot Crate"
		tp.HoldDuration = 0.4
		tp.MaxActivationDistance = TRACTOR_RANGE
		tp.RequiresLineOfSight = false
		tp.KeyboardKeyCode = Enum.KeyCode.F
		tp:SetAttribute("SeatedOnly", true) -- shown only while you fly (PromptFilter)
		tp.Parent = box
	end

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

-- Turn a crate's contents into a small grid the player can drag from (built on first open).
local function crateHold(crate: Crate): (any, number)
	if crate.hold then
		return crate.hold, crate.rows or 2
	end
	for rows = 2, 10 do
		local hold = CargoGrid.new(0)
		local ok = true
		for _, c in crate.contents do
			if CargoGrid.add(hold, rows, c.id, c.n, c.data) < c.n then
				ok = false
				break
			end
		end
		if ok or rows == 10 then
			-- one spare row so you can drop something in to swap (Ryan, Dec 13)
			rows = math.min(rows + 1, 10)
			crate.hold, crate.rows = hold, rows
			return hold, rows
		end
	end
	return CargoGrid.new(0), 2
end

local function pushViewers(crate: Crate)
	for p, c in openFor do
		if c == crate then
			pcall(S.Data.push, p)
		end
	end
end

-- Opening a loot box shows its items in a grid next to your bag (drag or tap to take).
-- True while the player sits in a seat (flying). Loot is on foot only (Ryan's live test).
local function seated(player: Player): boolean
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	return hum ~= nil and hum.SeatPart ~= nil
end
LootService.seated = seated

local function onGrab(crate: Crate, player: Player)
	if not crates[crate.model] or not S.Data.get(player) then
		return
	end
	if seated(player) then
		Remotes.event("Notify"):FireClient(player, "Get out of your ship to open loot.", "bad")
		return
	end
	-- planets locked by level (Ryan, Dec 13)
	local box = crate.model.PrimaryPart
	local data = S.Data.get(player)
	local locked = box and Game.lockedPlanetAt(box.CFrame.Position, (data and data.level) or 1)
	if locked then
		Remotes.event("Notify"):FireClient(player, "Reach level " .. locked.level .. " to open loot on " .. locked.name .. "!", "bad")
		return
	end
	-- opening loot at a guarded place wakes up the guards
	if S.Drones and S.Drones.alert then
		local box = crate.model.PrimaryPart
		if box then
			pcall(S.Drones.alert, box.Position, player)
		end
	end
	crateHold(crate)
	openFor[player] = crate
	local data = S.Data.get(player)
	if data and type(data.tut) == "table" then
		data.tut.looted = true
	end
	S.Data.push(player)
	pcall(function()
		Remotes.event("OpenUI"):FireClient(player, "loot")
	end)
end

-- Open a loot box model for a player (what its prompt does).
function LootService.open(player: Player, model: Model)
	local crate = crates[model]
	if crate then
		onGrab(crate, player)
	end
end

-- The open loot box's grid for this player, if they're still close to it.
function LootService.openHold(player: Player): (any?, number, string?)
	local crate = openFor[player]
	if not crate or not crates[crate.model] then
		openFor[player] = nil
		return nil, 0, "That loot box is gone."
	end
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	local box = crate.model.PrimaryPart
	if hrp and box and (hrp.Position - box.Position).Magnitude > 30 then
		return nil, 0, "Get closer to the loot box."
	end
	if seated(player) then
		return nil, 0, "Get out of your ship to take loot."
	end
	local hold, rows = crateHold(crate)
	return hold, rows, nil
end

-- What the inventory window shows for the open loot box (sent with your profile).
function LootService.view(player: Player): any?
	local crate = openFor[player]
	if not crate or not crates[crate.model] then
		return nil
	end
	-- only while you're at the box (Ryan, Dec 14: it showed up at the storage bay)
	local box = crate.model.PrimaryPart
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not box or (hrp and (hrp.CFrame.Position - box.CFrame.Position).Magnitude > 30) then
		openFor[player] = nil
		return nil
	end
	local hold, rows = crateHold(crate)
	return { items = hold.items, rows = rows, label = (crate.opts and crate.opts.label) or "Loot Box", pos = (box :: BasePart).CFrame.Position }
end

-- After items move: an emptied box disappears (and refills later if it's an area crate).
function LootService.afterChange(player: Player)
	local crate = openFor[player]
	if not crate or not crates[crate.model] then
		return
	end
	local hold = crateHold(crate)
	if #hold.items == 0 then
		pcall(S.Data.addXP, player, 10)
		LootService.remove(crate.model)
		if crate.opts and crate.opts.onTaken then
			task.spawn(crate.opts.onTaken, player)
		end
	else
		crate.contents = {}
		for _, e in hold.items do
			table.insert(crate.contents, { id = e.id, n = e.n, data = e.data })
		end
	end
	pushViewers(crate)
end

-- Take everything that fits: into the ship hold when flying, otherwise the bag.
function LootService.takeAll(player: Player): (boolean, string)
	local data = S.Data.get(player)
	local hold = LootService.openHold(player)
	if not data or not hold then
		return false, "Get closer to the loot box."
	end
	local to, rows, where = data.backpack, S.Data.backpackRows(data), "bag"
	local ship = S.Ship.get(player)
	local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	if ship and ship.seat and humanoid and ship.seat.Occupant == humanoid then
		to, rows, where = data.cargo, S.Data.cargoRows(data), "ship hold"
	end
	local given: { Content } = {}
	local keep = {}
	for _, e in hold.items do
		local added = CargoGrid.add(to, rows, e.id, e.n, e.data)
		if added > 0 then
			table.insert(given, { id = e.id, n = added, data = e.data })
		end
		if added < e.n then
			e.n -= added
			table.insert(keep, e)
		end
	end
	hold.items = keep
	if #given == 0 then
		return false, "Your " .. where .. " is full!"
	end
	return true, describe(given) .. (if #keep > 0 then "  (some didn't fit)" else "")
end

function LootService.remove(model: Model)
	local crate = crates[model]
	if not crate then
		return
	end
	crates[model] = nil
	for p, c in openFor do
		if c == crate then
			openFor[p] = nil
			pcall(S.Data.push, p)
		end
	end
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
	local tp = (model.PrimaryPart :: BasePart):FindFirstChild("TractorPrompt") :: ProximityPrompt?
	if tp then
		tp.Triggered:Connect(function(player)
			LootService.tractor(player, model)
		end)
	end
	return model
end

-- A short glowing beam from the ship to the crate.
local function beamFx(from: Vector3, to: Vector3)
	local d = (to - from).Magnitude
	local p = Instance.new("Part")
	p.Name = "TractorBeam"
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Material = Enum.Material.Neon
	p.Color = Color3.fromRGB(90, 220, 255)
	p.Transparency = 0.35
	p.Size = Vector3.new(0.6, 0.6, math.max(d, 0.1))
	p.CFrame = CFrame.lookAt((from + to) / 2, to)
	p.Parent = workspace
	task.delay(0.45, function()
		p:Destroy()
	end)
end

-- Tractor Beam (Ryan, Dec 14): sitting in your own ship near a floating crate pulls what fits
-- into the ship hold. Anything that doesn't fit stays in the crate.
function LootService.tractor(player: Player, model: Model): (boolean, string)
	local crate = crates[model]
	local data = S.Data.get(player)
	local box = model.PrimaryPart
	if not crate or not data or not box then
		return false, "That crate is gone."
	end
	local function say(msg: string, kind: string): (boolean, string)
		pcall(function()
			Remotes.event("Notify"):FireClient(player, msg, kind)
		end)
		return kind == "good", msg
	end
	local ship = S.Ship.get(player)
	local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	if not ship or not ship.seat or not hum or ship.seat.Occupant ~= hum then
		return say("Fly your ship close to use the Tractor Beam.", "bad")
	end
	local from = ship.seat.CFrame.Position
	if (from - box.CFrame.Position).Magnitude > TRACTOR_RANGE + 12 then
		return say("Fly closer to the crate.", "bad")
	end
	local locked = Game.lockedPlanetAt(box.CFrame.Position, data.level or 1)
	if locked then
		return say("Reach level " .. locked.level .. " to take loot on " .. locked.name .. "!", "bad")
	end
	local hold = crateHold(crate)
	local given: { Content } = {}
	local keep = {}
	for _, e in hold.items do
		local added = CargoGrid.add(data.cargo, S.Data.cargoRows(data), e.id, e.n, e.data)
		if added > 0 then
			table.insert(given, { id = e.id, n = added, data = e.data })
		end
		if added < e.n then
			e.n -= added
			table.insert(keep, e)
		end
	end
	if #given == 0 then
		return say("Your ship hold is full!", "bad")
	end
	hold.items = keep
	beamFx(from, box.CFrame.Position)
	if S.Drones and S.Drones.alert then
		pcall(S.Drones.alert, box.CFrame.Position, player)
	end
	if S.Cargo and S.Cargo.claimCoins then
		pcall(S.Cargo.claimCoins, player, data)
	end
	if #keep == 0 then
		pcall(S.Data.addXP, player, 10)
		LootService.remove(model)
		if crate.opts and crate.opts.onTaken then
			task.spawn(crate.opts.onTaken, player)
		end
	else
		crate.contents = {}
		for _, e in keep do
			table.insert(crate.contents, { id = e.id, n = e.n, data = e.data })
		end
		pushViewers(crate)
	end
	pcall(S.Data.push, player)
	return say("Tractor Beam: " .. describe(given) .. (if #keep > 0 then "  (hold full, some left)" else ""), "good")
end

-- Drop cargo into the world as a floating crate (anyone can grab it).
-- Floating, so ships can pull it in with the Tractor Beam.
function LootService.drop(position: Vector3, contents: { Content })
	-- space only (Ryan): no ground just below = floating
	local floating = true
	pcall(function()
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		params.FilterDescendantsInstances = { workspace:FindFirstChild("Loot") :: Instance }
		if workspace:Raycast(position, Vector3.new(0, -12, 0), params) then
			floating = false
		end
	end)
	local model = LootService.spawnCrate(CFrame.new(position), contents, nil, { tractor = floating })
	task.delay(300, function()
		if crates[model] then
			LootService.remove(model)
		end
	end)
end

LootService.roll = rollContents
LootService.areas = {} :: { any }

-- Loot areas (wrecks, outposts, ruins, caves): each spot keeps one crate from its own loot
-- table and refills `respawn` seconds after it's emptied.
-- A refilled crate turns up at a random free spot of its area, not where the last one was.
-- `count` { min, max } (cities): only that many spots hold a crate, and every refill rolls a
-- fresh number (Ryan, Dec 13), topping up to it at random free spots.
function LootService.addArea(spots: { CFrame }, tableName: string, respawn: number, label: string?, count: { number }?)
	-- remembered for loot-rate checks (tests)
	if #spots > 0 then
		table.insert(LootService.areas, { pos = spots[1].Position, tableName = tableName, respawn = respawn, n = if count then math.min((count[1] + count[2]) / 2, #spots) else #spots })
	end
	local taken: { [number]: boolean } = {}
	local spawnAt: (number) -> ()
	local function freeSpots(): { number }
		local free = {}
		for k = 1, #spots do
			if not taken[k] then
				table.insert(free, k)
			end
		end
		return free
	end
	local function topUp()
		local cnt = count :: { number }
		local want = math.min(rng:NextInteger(cnt[1], cnt[2]), #spots)
		local active = #spots - #freeSpots()
		for _ = active + 1, want do
			local free = freeSpots()
			if #free == 0 then
				break
			end
			spawnAt(free[rng:NextInteger(1, #free)])
		end
	end
	function spawnAt(i: number)
		local cf = spots[i]
		taken[i] = true
		local model = LootService.spawnCrate(cf * CFrame.Angles(0, rng:NextNumber(0, math.pi * 2), 0), rollContents(tableName, cf.Position), nil, {
			label = label,
			onTaken = function()
				taken[i] = nil
				task.delay(respawn * rng:NextNumber(1, 1.15), function()
					if count then
						topUp()
						return
					end
					local free = {}
					for k = 1, #spots do
						if not taken[k] then
							table.insert(free, k)
						end
					end
					spawnAt(if #free > 0 then free[rng:NextInteger(1, #free)] else i)
				end)
			end,
		})
		model:SetAttribute("Area", tableName)
	end
	if count then
		topUp()
		return
	end
	for i = 1, #spots do
		spawnAt(i)
	end
end

function LootService.init(services: any)
	S = services
	S.Data.extra = function(player: Player): any
		return { loot = LootService.view(player) }
	end
	game:GetService("Players").PlayerRemoving:Connect(function(p)
		openFor[p] = nil
	end)
	-- loose crates: the belt and the far field each keep their own number of crates
	task.spawn(function()
		while true do
			-- read fresh each time: the world is built in the background after players join
			local spots = S.World.lootSpots or {}
			local fields = S.World.lootField or {}
			local rollAt = S.World.lootRollPos or {}
			local caps: { [string]: number } = { belt = Game.World.maxCrates, far = Game.World.farCrates or 0 }
			local active: { [string]: number }, free: { [string]: { number } } = { belt = 0, far = 0 }, { belt = {}, far = {} }
			for _, f in fields do
				if caps[f] == nil then
					-- planet halos (halo_mars, ...) each keep their own number
					caps[f] = Game.World.haloCrates or 0
					active[f], free[f] = 0, {}
				end
			end
			for i = 1, #spots do
				local f = fields[i] or "belt"
				if spotTaken[i] then
					active[f] = (active[f] or 0) + 1
				elseif free[f] then
					table.insert(free[f], i)
				end
			end
			local spawned = false
			for f, cap in caps do
				if active[f] < cap and #free[f] > 0 then
					local i = free[f][rng:NextInteger(1, #free[f])]
					LootService.spawnCrate(spots[i] * CFrame.Angles(0, rng:NextNumber(0, math.pi * 2), 0), rollContents(nil, rollAt[i] or spots[i].Position), i, { tractor = true })
					spawned = true
				end
			end
			if spawned then
				task.wait(if activeSpawned < 8 then 0.2 else Game.World.crateRespawn / 5)
			else
				task.wait(2)
			end
		end
	end)
end

return LootService
