--!strict
-- Base drones (Ryan, Dec 14): helper drones that live at your station.
--   Cargo Drone: unloads your parked ship into the vault and storage crates, a few squares per
--   trip (15 at level 1), flying back and forth until the hold is empty or storage is full.
--   Farm Drone: picks ripe plants on its own and carries them to your Storage Bay; at level 6 it can
--   sell them for you instead (toggle).
-- When they aren't working they fly around the base, and the farm drone waters the plants now
-- and then. They look like the enemy drones, in friendly colours.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")
local Items = require(Config:WaitForChild("Items"))
local Game = require(Config:WaitForChild("Game"))
local StationConfig = require(Config:WaitForChild("Station"))
local CargoGrid = require(Shared:WaitForChild("CargoGrid"))
local WorldArt = require(Shared:WaitForChild("WorldArt"))
local Remotes = require(Shared:WaitForChild("Remotes"))

local BaseDroneService = {}

local S: any = nil
local B = Game.BaseDrones

type Bot = { model: Model, root: BasePart, busy: boolean, home: CFrame, waterAt: number, level: number }
type Bots = { cargo: Bot?, farm: Bot?, guards: { Bot }, station: Instance?, farmAt: number, unloading: boolean }
local bots: { [Player]: Bots } = {}

local function rng(): Random
	return Random.new()
end

local function notify(player: Player, text: string, kind: string?)
	pcall(function()
		Remotes.event("Notify"):FireClient(player, text, kind or "info")
	end)
end

-- Saved levels: data.bots = { cargo = 1.., farm = 0.., autoSell = bool }
function BaseDroneService.levels(data: any): any
	if type(data.bots) ~= "table" then
		data.bots = { cargo = 1, farm = 0, autoSell = false }
	end
	data.bots.cargo = math.clamp(tonumber(data.bots.cargo) or 1, 1, #B.cargo.squares)
	data.bots.farm = math.clamp(tonumber(data.bots.farm) or 0, 0, #B.farm.plants)
	data.bots.guards = math.clamp(tonumber(data.bots.guards) or 0, 0, B.guard.max)
	return data.bots
end

-- A drone model: the imported guardian drone art if there is one, otherwise a built-in one.
local function makeModel(kind: string, level: number, parent: Instance, at: CFrame): (Model, BasePart)
	local guard = kind == "guard"
	local glow = if kind == "farm" then Color3.fromRGB(90, 255, 140) elseif guard then Color3.fromRGB(80, 200, 255) else Color3.fromRGB(255, 205, 80)
	local main = if kind == "farm" then Color3.fromRGB(70, 150, 95) elseif guard then Color3.fromRGB(60, 120, 200) else Color3.fromRGB(230, 170, 50)
	-- own art first (Drone_Cargo_T# / Drone_Farm_T#, by level), then the enemy drone look;
	-- scout guards use the scout drone look in friendly blue
	local name = WorldArt.pick(if guard then { "Drone_Guardian_T1" } else { (if kind == "farm" then "Drone_Farm_T" else "Drone_Cargo_T") .. level, "Drone_Guardian_T1" })
	local own = name ~= nil and string.find(name, "Guardian") == nil
	local art = if name then WorldArt.clone(name, { size = Vector3.new(3.4, 2.8, 2.8), light = glow }) else nil
	local m: Model
	if art then
		m = art
		pcall(WorldArt.paint, m, { main = main, accent = Color3.fromRGB(235, 235, 240), trim = Color3.fromRGB(40, 44, 52) })
		if own then
			-- Ryan's drone FBX face +Y in Blender, which lands backwards here (like the ship
			-- parts): turn the art round so the eye leads
			local root = m.PrimaryPart :: BasePart
			local spin = root.CFrame * CFrame.Angles(0, math.pi, 0)
			for _, d in m:GetDescendants() do
				if d:IsA("BasePart") and d ~= root then
					d.CFrame = spin * root.CFrame:ToObjectSpace(d.CFrame)
				end
			end
		end
	else
		m = Instance.new("Model")
		local function p(size: Vector3, cf: CFrame, color: Color3, mat: Enum.Material?, shape: Enum.PartType?): BasePart
			local part = Instance.new("Part")
			part.Size = size
			part.CFrame = cf
			part.Color = color
			part.Material = mat or Enum.Material.SmoothPlastic
			if shape then
				part.Shape = shape
			end
			part.Anchored = true
			part.CanCollide = false
			part.CanQuery = false
			part.CanTouch = false
			part.Parent = m
			return part
		end
		local root = p(Vector3.new(2.2, 2.2, 2.2), CFrame.new(), main, Enum.Material.Metal, Enum.PartType.Ball)
		root.Name = "Root"
		p(Vector3.new(3.6, 0.3, 0.6), CFrame.new(0, 0.3, 0), Color3.fromRGB(40, 44, 52), Enum.Material.Metal)
		p(Vector3.new(0.6, 0.3, 3.6), CFrame.new(0, 0.3, 0), Color3.fromRGB(40, 44, 52), Enum.Material.Metal)
		for _, x in { -1.8, 1.8 } do
			p(Vector3.new(0.15, 1.4, 1.4), CFrame.new(x, 0.55, 0) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(200, 205, 215), Enum.Material.Metal, Enum.PartType.Cylinder)
		end
		p(Vector3.new(0.8, 0.8, 0.4), CFrame.new(0, 0, -1.05), glow, Enum.Material.Neon)
		m.PrimaryPart = root
	end
	m.Name = if kind == "farm" then "FarmDrone" elseif guard then "GuardDrone" else "CargoDrone"
	for _, d in m:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
		end
	end
	m:PivotTo(at)
	m.Parent = parent
	return m, m.PrimaryPart :: BasePart
end

-- Fly a drone to `to` over `secs` (it turns to face where it's going) and wait for it.
-- every flight takes 25% longer = 20% slower (Ryan, Dec 14)
local SLOW = 1.25

local function fly(bot: Bot, to: Vector3, secs: number)
	secs *= SLOW
	local from = bot.model:GetPivot()
	local look = to - from.Position
	local target = if Vector3.new(look.X, 0, look.Z).Magnitude > 0.5 then CFrame.lookAt(to, to + Vector3.new(look.X, 0, look.Z)) else CFrame.new(to) * from.Rotation
	local v = Instance.new("CFrameValue")
	v.Value = from
	local conn = v.Changed:Connect(function(cf: CFrame)
		if bot.model.Parent then
			bot.model:PivotTo(cf)
		end
	end)
	local tw = TweenService:Create(v, TweenInfo.new(secs, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut), { Value = target })
	tw:Play()
	task.wait(secs)
	conn:Disconnect()
	v:Destroy()
	if bot.model.Parent then
		bot.model:PivotTo(target)
	end
end

-- A short blue spray under the drone (watering plants).
local function spray(bot: Bot, secs: number)
	local a = Instance.new("Attachment")
	a.Position = Vector3.new(0, -1.2, 0)
	a.Parent = bot.root
	local e = Instance.new("ParticleEmitter")
	e.Color = ColorSequence.new(Color3.fromRGB(120, 190, 255))
	e.LightEmission = 0.3
	e.Size = NumberSequence.new(0.45, 0.12)
	e.Transparency = NumberSequence.new(0.2, 1)
	e.Lifetime = NumberRange.new(0.6, 0.9)
	e.Rate = 140
	e.Speed = NumberRange.new(6, 9)
	e.SpreadAngle = Vector2.new(22, 22)
	e.EmissionDirection = Enum.NormalId.Bottom
	e.Acceleration = Vector3.new(0, -20, 0)
	e.Parent = a
	task.wait(secs)
	a:Destroy()
end

local function stationInfo(player: Player): any
	return S.Station and S.Station.get(player)
end

-- Somewhere to drift to (Ryan): over the deck, high above, below the station, or circling
-- out past the edge.
local function idleSpot(info: any): Vector3
	local r = rng()
	local ang = r:NextNumber(0, math.pi * 2)
	local base = (info.cframe :: CFrame).Position
	local zone = r:NextNumber()
	local dist, y
	if zone < 0.35 then
		dist, y = r:NextNumber(20, 46), r:NextNumber(9, 16) -- over the deck
	elseif zone < 0.55 then
		dist, y = r:NextNumber(0, 60), r:NextNumber(26, 42) -- high above
	elseif zone < 0.8 then
		dist, y = r:NextNumber(8, 45), r:NextNumber(-30, -12) -- underneath
	else
		dist, y = r:NextNumber(60, 85), r:NextNumber(-8, 18) -- around the outside
	end
	return base + Vector3.new(math.cos(ang) * dist, y, math.sin(ang) * dist)
end

-- Fly to an idle spot; going between above and below the deck, loop out round the edge
-- first instead of flying through the station.
local function roam(bot: Bot, info: any, to: Vector3, secs: number?)
	local base = (info.cframe :: CFrame).Position
	local from = bot.model:GetPivot().Position
	local fy, ty = from.Y - base.Y, to.Y - base.Y
	if (fy > 3 and ty < -3) or (fy < -3 and ty > 3) then
		local flat = Vector3.new(from.X - base.X, 0, from.Z - base.Z) + Vector3.new(to.X - base.X, 0, to.Z - base.Z)
		local dir = if flat.Magnitude > 1 then flat.Unit else Vector3.new(1, 0, 0)
		fly(bot, base + dir * 80 + Vector3.new(0, fy * 0.3, 0), rng():NextNumber(3, 4.5))
		fly(bot, base + dir * 80 + Vector3.new(0, ty * 0.3, 0), 2)
	end
	-- heading down to something on the deck level (a farm plot, the ship): cross over high
	-- first, then drop straight down, so drones don't skim through walkways
	local now = bot.model:GetPivot().Position
	local flatDist = Vector3.new(to.X - now.X, 0, to.Z - now.Z).Magnitude
	if to.Y - base.Y < 12 and to.Y - base.Y > -3 and flatDist > 10 then
		local cruise = math.max(now.Y, base.Y + 14)
		fly(bot, Vector3.new(to.X, cruise, to.Z), secs or rng():NextNumber(3, 5))
		fly(bot, to, 0.8)
		return
	end
	fly(bot, to, secs or rng():NextNumber(3, 5))
end

-- Make sure the player's drones exist (they vanish when the station is rebuilt).
local function ensure(player: Player)
	local data = S.Data.get(player)
	local info = stationInfo(player)
	if not data or not info or not info.model then
		return
	end
	local lv = BaseDroneService.levels(data)
	local b = bots[player]
	if not b or b.station ~= info.model then
		if b then
			for _, bot in { b.cargo, b.farm } do
				if bot then
					bot.model:Destroy()
				end
			end
			for _, bot in b.guards do
				bot.model:Destroy()
			end
		end
		local nb: Bots = { cargo = nil, farm = nil, guards = {}, station = info.model, farmAt = os.clock() + 10, unloading = false }
		bots[player] = nb
		b = nb
	end
	local bb = b :: Bots
	local wantCargo = StationConfig.tier(data.station, "storage") >= (S.Station.UNLOAD_TIER or 2)
	local wantFarm = lv.farm >= 1 and StationConfig.tier(data.station, "farm") >= 1
	-- a new level can mean a new look: rebuild an idle drone whose level changed
	for _, k in { "cargo", "farm" } do
		local bot = (bb :: any)[k] :: Bot?
		if bot and not bot.busy and bot.level ~= lv[k] then
			bot.model:Destroy();
			(bb :: any)[k] = nil
		end
	end
	if wantCargo and not bb.cargo then
		local at = CFrame.new(idleSpot(info))
		local m, root = makeModel("cargo", lv.cargo, info.model, at)
		bb.cargo = { model = m, root = root, busy = false, home = at, waterAt = 0, level = lv.cargo }
	elseif not wantCargo and bb.cargo then
		bb.cargo.model:Destroy()
		bb.cargo = nil
	end
	if wantFarm and not bb.farm then
		local at = CFrame.new(idleSpot(info))
		local m, root = makeModel("farm", lv.farm, info.model, at)
		bb.farm = { model = m, root = root, busy = false, home = at, waterAt = os.clock() + rng():NextNumber(15, 30), level = lv.farm }
	elseif not wantFarm and bb.farm then
		bb.farm.model:Destroy()
		bb.farm = nil
	end
	while #bb.guards < lv.guards do
		local at = CFrame.new(idleSpot(info))
		local m, root = makeModel("guard", 1, info.model, at)
		table.insert(bb.guards, { model = m, root = root, busy = false, home = at, waterAt = 0, level = 1 })
	end
end

-- A raider the guard drones go after: an enemy on foot on the deck, or anywhere near the base
-- while a raid is on (same rule as the turrets).
local function raiderNear(owner: Player, center: Vector3): (Humanoid?, BasePart?)
	local raidActive = S.Raid ~= nil and S.Raid._state ~= nil and S.Raid._state[owner] ~= nil
	local best, bestHrp, bestD = nil, nil, B.guard.range
	for _, p in Players:GetPlayers() do
		local friend = p == owner or (S.Party ~= nil and S.Party.same(owner, p))
		if not friend then
			local char = p.Character
			local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
			local hum = char and char:FindFirstChildOfClass("Humanoid")
			if hrp and hum and hum.Health > 0 and not hum.SeatPart then
				local d = (hrp.Position - center).Magnitude
				if d < bestD and (raidActive or d < 45) then
					best, bestHrp, bestD = hum, hrp, d
				end
			end
		end
	end
	return best, bestHrp
end

local function guardBolt(from: Vector3, to: Vector3)
	local p = Instance.new("Part")
	p.Name = "GuardBolt"
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Material = Enum.Material.Neon
	p.Color = Color3.fromRGB(90, 200, 255)
	p.Size = Vector3.new(0.25, 0.25, (to - from).Magnitude)
	p.CFrame = CFrame.lookAt((from + to) / 2, to)
	p.Parent = workspace
	task.delay(0.12, function()
		p:Destroy()
	end)
end

-- One guard's turn: chase and shoot a raider, or drift round the base.
local function guardRun(player: Player, bot: Bot)
	local info = stationInfo(player)
	if not info then
		return
	end
	bot.busy = true
	local hum, hrp = raiderNear(player, (info.cframe :: CFrame).Position)
	if hum and hrp then
		local r = rng()
		local spot = hrp.Position + Vector3.new(r:NextNumber(-10, 10), r:NextNumber(7, 12), r:NextNumber(-10, 10))
		fly(bot, spot, 0.6)
		local from = bot.model:GetPivot().Position
		if r:NextNumber() < B.guard.miss then
			guardBolt(from, hrp.Position + Vector3.new(r:NextNumber(-5, 5), r:NextNumber(-2, 3), r:NextNumber(-5, 5)))
		else
			guardBolt(from, hrp.Position)
			hum:TakeDamage(B.guard.damage)
		end
		task.wait(B.guard.interval)
	else
		roam(bot, info, idleSpot(info))
		task.wait(rng():NextNumber(0.5, 2))
	end
	bot.busy = false
end

-- Most valuable first, so the best loot gets the safest spots (Ryan)
local function worth(e: any): number
	local def = Items.byId[e.id]
	if not def then
		return 0
	end
	return (def.value or 0) + (def.crystals or 0) * 200 + (def.tier or 0) * 10
end

-- One Cargo Drone trip: moves whole stacks from the ship hold, up to `squares` cells' worth.
-- Returns items moved, items that had no room, and whether something was too big to carry.
local function safeLeft(data: any): boolean
	for _, e in (data.cargo and data.cargo.safe) or {} do
		if type(e) == "table" then
			return true
		end
	end
	return false
end

local function cargoTrip(player: Player, data: any, squares: number): (number, number, number, boolean)
	-- best things into the small safe vault first, then the Storage Bay, then crates (Ryan)
	local targets: { { hold: any, rows: number, vault: boolean } } = { { hold = data.vault, rows = S.Data.vaultRows(data), vault = true } }
	if data.bay then
		table.insert(targets, { hold = data.bay, rows = S.Data.bayRows(data), vault = true })
	end
	for _, wantLock in { true, false } do
		for _, c in (data.crates or {}) :: { any } do
			if type(c) == "table" and type(c.hold) == "table" and (c.lock == true) == wantLock then
				table.insert(targets, { hold = c.hold, rows = if S.Crates and S.Crates.rows then S.Crates.rows(c) else 2, vault = false })
			end
		end
	end
	local order = table.clone(data.cargo.items)
	table.sort(order, function(a, b)
		return worth(a) > worth(b)
	end)
	local budget = squares
	local moved, noRoom, toCrates = 0, 0, 0
	local tooBig = false
	for _, e in order do
		local def = Items.byId[e.id]
		if def and e.n > 0 then
			local w, h = CargoGrid.size(def, 0)
			local cells = w * h
			-- an item bigger than one load rides alone on its own trip (Ryan, Dec 16: unload
			-- everything, however many trips it takes)
			if cells <= budget or (cells > squares and budget == squares) then
				local before = e.n
				for _, t in targets do
					if e.n <= 0 then
						break
					end
					if not t.vault or def.vaultable ~= false then
						local got = CargoGrid.add(t.hold, t.rows, e.id, e.n, e.data)
						moved += got
						if not t.vault then
							toCrates += got
						end
						e.n -= got
					end
				end
				if e.n < before then
					budget -= cells
				end
				if e.n > 0 then
					noRoom += e.n
				end
			end
		end
	end
	for i = #data.cargo.items, 1, -1 do
		if data.cargo.items[i].n <= 0 then
			table.remove(data.cargo.items, i)
		end
	end
	-- the ship's safe slots go into the safe vault too, while it has room (Ryan, Dec 16)
	if budget > 0 and type(data.cargo.safe) == "table" then
		for i, e in data.cargo.safe do
			if budget <= 0 then
				break
			end
			if type(e) == "table" and e.n and e.n > 0 then
				local def = Items.byId[e.id]
				if def and def.vaultable ~= false then
					local got = CargoGrid.add(data.vault, S.Data.vaultRows(data), e.id, e.n, e.data)
					if got > 0 then
						moved += got
						e.n -= got
						budget -= 1
						if e.n <= 0 then
							data.cargo.safe[i] = false
						end
					end
				end
			end
		end
	end
	return moved, noRoom, toCrates, tooBig
end

-- The Unload Ship button: the Cargo Drone flies trips until the hold is empty or storage is full.
function BaseDroneService.unload(player: Player): (boolean, string)
	local data = S.Data.get(player)
	local info = stationInfo(player)
	if not data or not info then
		return false, "Still loading..."
	end
	if StationConfig.tier(data.station, "storage") < (S.Station.UNLOAD_TIER or 2) then
		return false, "Upgrade your Storage Bay to Tier " .. (S.Station.UNLOAD_TIER or 2) .. " to get a Cargo Drone."
	end
	local ship = S.Ship and S.Ship.get(player)
	if not ship or not ship.root or not info.plate or (ship.root.Position - info.plate.Position).Magnitude > 70 then
		return false, "Park your ship on your hangar pad first."
	end
	if #data.cargo.items == 0 and not safeLeft(data) then
		return false, "Your ship hold is empty."
	end
	ensure(player)
	local b = bots[player]
	local bot = b and b.cargo
	if not b or not bot then
		return false, "Your Cargo Drone isn't ready yet."
	end
	if b.unloading then
		return false, "Your Cargo Drone is already unloading."
	end
	b.unloading = true
	bot.busy = true
	local lv = BaseDroneService.levels(data)
	local squares = B.cargo.squares[lv.cargo]
	task.spawn(function()
		local total, trips, crates = 0, 0, 0
		local noRoom, tooBig = 0, false
		local ok = pcall(function()
			while trips < 100 and player.Parent and bot.model.Parent do
				local s = S.Ship and S.Ship.get(player)
				if not s or not s.root or (s.root.Position - info.plate.Position).Magnitude > 70 then
					break
				end
				roam(bot, info, s.root.Position + Vector3.new(0, 7, 0), B.cargo.flySeconds)
				local moved, left, toCrates, big = cargoTrip(player, data, squares)
				noRoom, tooBig = left, big
				if moved == 0 then
					break
				end
				trips += 1
				total += moved
				crates += toCrates
				local to = info.storageTerminal
				local dest = if to then (to :: BasePart).Position + Vector3.new(0, 6, 0) else info.cframe.Position + Vector3.new(0, 10, 0)
				fly(bot, dest, B.cargo.flySeconds)
				S.Data.push(player)
				task.wait(0.4)
				if #data.cargo.items == 0 and not safeLeft(data) then
					break
				end
			end
		end)
		b.unloading = false
		bot.busy = false
		if not ok then
			return
		end
		local where = if crates > 0 then " (" .. crates .. " into your storage crates)" else ""
		local msg
		if total == 0 then
			msg = if tooBig then "Your Cargo Drone can't lift that! Upgrade it to carry bigger items." else "Your vault, Storage Bay and crates are full!"
		else
			msg = "Cargo Drone moved " .. total .. " items in " .. trips .. (if trips == 1 then " trip" else " trips") .. where .. "."
			if tooBig then
				msg ..= " Some items are too big for it: upgrade your Cargo Drone."
			elseif noRoom > 0 then
				msg ..= " " .. noRoom .. " had no room, so they stayed in the ship."
			end
		end
		notify(player, msg, if total > 0 then "good" else "bad")
	end)
	return true, "Cargo Drone is on its way (" .. squares .. " squares per trip)."
end

-- Farm Drone: pick ripe plants (up to its level's count) and carry them to the vault, or sell
-- them at level 6 with auto-sell on.
local function farmRun(player: Player, b: Bots, bot: Bot)
	local data = S.Data.get(player)
	local info = stationInfo(player)
	if not data or not info or not info.farmPlots then
		return
	end
	local lv = BaseDroneService.levels(data)
	data.farm = data.farm or {}
	local ripe = {}
	for key, e in data.farm do
		if S.Farm.growth(e) >= 1 and info.farmPlots[tonumber(key) or 0] then
			table.insert(ripe, key)
		end
	end
	if #ripe == 0 then
		return
	end
	bot.busy = true
	local want = B.farm.plants[lv.farm]
	local picked: { string } = {}
	for i = 1, math.min(want, #ripe) do
		local key = ripe[i]
		local cf = info.farmPlots[tonumber(key) :: number] :: CFrame
		roam(bot, info, cf.Position + Vector3.new(0, 10, 0), 1.6) -- above the greenhouse glass (8.4)
		local e = data.farm[key]
		local seed = e and (Game.Farm.seeds :: any)[e.seed]
		if seed and S.Farm.growth(e) >= 1 then
			data.farm[key] = nil
			table.insert(picked, seed.plant)
			pcall(S.Farm.refresh, player)
		end
	end
	if #picked > 0 then
		local to = info.storageTerminal
		local dest = if to then (to :: BasePart).Position + Vector3.new(0, 6, 0) else info.cframe.Position + Vector3.new(0, 10, 0)
		fly(bot, dest, B.cargo.flySeconds)
		local sell = lv.farm >= B.farm.autoSellLevel and lv.autoSell == true
		local coins, stored, left = 0, 0, 0
		for _, id in picked do
			local def = Items.byId[id]
			if sell and def then
				coins += Items.sellPrice(def)
			elseif S.Data.storeAtBase(data, id, 1) > 0 then
				stored += 1
			else
				-- storage full: a picked plant can't go back, so sell it instead
				left += 1
				if def then
					coins += Items.sellPrice(def)
				end
			end
		end
		data.coins = (data.coins or 0) + coins
		pcall(S.Data.addXP, player, 5 * #picked)
		S.Data.push(player)
		if sell then
			notify(player, "Farm Drone sold " .. #picked .. (if #picked == 1 then " plant" else " plants") .. " for " .. coins .. " coins.", "good")
		elseif left > 0 then
			notify(player, "Farm Drone harvested " .. #picked .. ". Your storage was full, so it sold " .. left .. " for " .. coins .. " coins.", "info")
		else
			notify(player, "Farm Drone put " .. stored .. (if stored == 1 then " plant" else " plants") .. " in your Storage Bay.", "good")
		end
	end
	bot.busy = false
end

-- Idle: drift around the base; the farm drone waters a growing plant now and then.
local function idle(player: Player, b: Bots, bot: Bot, isFarm: boolean)
	local info = stationInfo(player)
	if not info then
		return
	end
	bot.busy = true
	if isFarm and os.clock() > bot.waterAt and info.farmPlots and #info.farmPlots > 0 then
		bot.waterAt = os.clock() + rng():NextNumber(25, 50)
		local data = S.Data.get(player)
		local growing = {}
		for key, e in (data and data.farm or {}) :: any do
			if S.Farm.growth(e) < 1 and info.farmPlots[tonumber(key) or 0] then
				table.insert(growing, tonumber(key))
			end
		end
		local i = if #growing > 0 then growing[rng():NextInteger(1, #growing)] else rng():NextInteger(1, #info.farmPlots)
		local cf = info.farmPlots[i] :: CFrame
		roam(bot, info, cf.Position + Vector3.new(0, 10, 0)) -- above the greenhouse glass
		spray(bot, 4.5)
	elseif info.droneDock and rng():NextNumber() < 0.3 then
		-- rest on the shared pad in the centre of the base for a while (Ryan)
		local side = if isFarm then 1.6 else -1.6
		roam(bot, info, ((info.droneDock :: CFrame) * CFrame.new(side, 0, 0)).Position)
		task.wait(rng():NextNumber(8, 20))
	else
		roam(bot, info, idleSpot(info))
		task.wait(rng():NextNumber(0.5, 2))
	end
	bot.busy = false
end

local function tick(player: Player)
	ensure(player)
	local b = bots[player]
	if not b then
		return
	end
	if b.cargo and not b.cargo.busy and not b.unloading then
		task.spawn(function()
			pcall(idle, player, b, b.cargo :: Bot, false)
		end)
	end
	for _, g in b.guards do
		if not g.busy then
			task.spawn(function()
				local ok = pcall(guardRun, player, g)
				if not ok then
					g.busy = false
				end
			end)
		end
	end
	local farm = b.farm
	if farm and not farm.busy then
		local data = S.Data.get(player)
		local lv = data and BaseDroneService.levels(data)
		if lv and os.clock() >= b.farmAt then
			b.farmAt = os.clock() + B.farm.every[lv.farm]
			task.spawn(function()
				local ok = pcall(farmRun, player, b, farm)
				farm.busy = false
				if ok and not farm.busy then
					pcall(idle, player, b, farm, true)
				end
			end)
		else
			task.spawn(function()
				pcall(idle, player, b, farm, true)
			end)
		end
	end
end

function BaseDroneService.action(player: Player, action: any): (boolean, string)
	local data = S.Data.get(player)
	if not data then
		return false, "Still loading..."
	end
	local lv = BaseDroneService.levels(data)
	if action == "unload" then
		return BaseDroneService.unload(player)
	elseif action == "upgradeCargo" then
		if StationConfig.tier(data.station, "storage") < (S.Station.UNLOAD_TIER or 2) then
			return false, "Upgrade your Storage Bay to Tier " .. (S.Station.UNLOAD_TIER or 2) .. " first."
		end
		local nextLv = lv.cargo + 1
		local cost = B.cargo.cost[nextLv]
		if not cost then
			return false, "Your Cargo Drone is already max level."
		end
		if (data.coins or 0) < cost then
			return false, "You need " .. cost .. " coins."
		end
		data.coins -= cost
		lv.cargo = nextLv
		S.Data.push(player)
		return true, "Cargo Drone is now level " .. nextLv .. ": " .. B.cargo.squares[nextLv] .. " squares per trip!"
	elseif action == "upgradeFarm" then
		if StationConfig.tier(data.station, "farm") < 1 then
			return false, "Build a Farm first."
		end
		local nextLv = lv.farm + 1
		local cost = B.farm.cost[nextLv]
		if not cost then
			return false, "Your Farm Drone is already max level."
		end
		if (data.coins or 0) < cost then
			return false, "You need " .. cost .. " coins."
		end
		data.coins -= cost
		lv.farm = nextLv
		S.Data.push(player)
		ensure(player)
		if nextLv == 1 then
			return true, "Farm Drone built! It picks ripe plants and takes them to your Storage Bay."
		end
		return true, "Farm Drone is now level " .. nextLv .. "!"
	elseif action == "buyGuard" then
		local nextN = lv.guards + 1
		local cost = B.guard.cost[nextN]
		if not cost then
			return false, "You already have all " .. B.guard.max .. " Scout Guards."
		end
		if (data.coins or 0) < cost then
			return false, "You need " .. cost .. " coins."
		end
		data.coins -= cost
		lv.guards = nextN
		S.Data.push(player)
		ensure(player)
		return true, "Scout Guard " .. nextN .. " is on patrol! It shoots raiders on your base."
	elseif action == "autoSell" then
		if lv.farm < B.farm.autoSellLevel then
			return false, "Auto-sell unlocks at Farm Drone level " .. B.farm.autoSellLevel .. "."
		end
		lv.autoSell = not lv.autoSell
		S.Data.push(player)
		return true, if lv.autoSell then "Auto-sell is ON: your Farm Drone sells plants for you." else "Auto-sell is OFF: plants go to your Storage Bay."
	end
	return false, "Unknown action."
end

function BaseDroneService.init(services: any)
	S = services
	Remotes.func("DroneAction").OnServerInvoke = function(player: Player, action: any)
		local ok, a, b = pcall(BaseDroneService.action, player, action)
		if not ok then
			return false, "Something went wrong."
		end
		return a, b
	end
	task.spawn(function()
		while true do
			for _, p in Players:GetPlayers() do
				pcall(tick, p)
			end
			task.wait(1)
		end
	end)
	Players.PlayerRemoving:Connect(function(p: Player)
		local b = bots[p]
		if b then
			for _, bot in { b.cargo, b.farm } do
				if bot then
					pcall(function()
						bot.model:Destroy()
					end)
				end
			end
			for _, bot in b.guards do
				pcall(function()
					bot.model:Destroy()
				end)
			end
		end
		bots[p] = nil
	end)
end

return BaseDroneService
