-- Smoke test: builds every part, the starter ship, the world and a station outside Studio.
-- Needs Lune (https://github.com/lune-org/lune) and Rojo:
--   rojo build default.project.json -o build/test.rbxlx
--   lune run tests/smoke_lune.luau build/test.rbxlx
local roblox = require("@lune/roblox")
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local task = require("@lune/task")
local process = require("@lune/process")

local game = roblox.deserializePlace(fs.readFile(process.args[1]))
local Instance = roblox.Instance
local Vector3 = roblox.Vector3

roblox.implementMethod("Instance", "WaitForChild", function(self, name)
	local c = self:FindFirstChild(name)
	assert(c, "WaitForChild: missing " .. name .. " in " .. self:GetFullName())
	return c
end)
roblox.implementMethod("Workspace", "Raycast", function(self, from, dir)
	return { Position = from + dir * 0.5, Normal = roblox.Vector3.new(0, 1, 0) }
end)
roblox.implementMethod("RunService", "IsServer", function() return true end)
roblox.implementMethod("RunService", "IsStudio", function() return false end)
roblox.implementMethod("CollectionService", "GetTagged", function() return {} end)
roblox.implementMethod("CollectionService", "HasTag", function() return false end)
roblox.implementMethod("Debris", "AddItem", function() end)
local function stubSignal() return { Connect = function() return { Disconnect = function() end } end } end
roblox.implementProperty("ProximityPrompt", "Triggered", function() return stubSignal() end)
roblox.implementProperty("ProximityPrompt", "PromptButtonHoldBegan", function() return stubSignal() end)
roblox.implementMethod("Players", "GetPlayers", function() return {} end)
roblox.implementMethod("Model", "GetPivot", function(self)
	if self.PrimaryPart then
		local ok, off = pcall(function() return self.PrimaryPart.PivotOffset end)
		return self.PrimaryPart.CFrame * (if ok then off else roblox.CFrame.new())
	end
	local ok, wp = pcall(function() return self.WorldPivot end)
	return if ok then wp else roblox.CFrame.new()
end)
roblox.implementMethod("Model", "PivotTo", function(self, cf)
	local cur = self:GetPivot()
	local delta = cf * cur:Inverse()
	for _, d in self:GetDescendants() do
		if d:IsA("BasePart") then
			d.CFrame = delta * d.CFrame
		end
	end
	local ok, wp = pcall(function() return self.WorldPivot end)
	self.WorldPivot = delta * (if ok then wp else roblox.CFrame.new())
end)
roblox.implementMethod("Instance", "GetFullName", function(self)
	local n = self.Name
	local p = self.Parent
	while p do n = p.Name .. "." .. n; p = p.Parent end
	return n
end)

local env
local cache = {}
local function req(mod)
	if cache[mod] then return cache[mod] end
	local src = mod.Source
	local e = { script = mod, require = req, game = game, workspace = game.Workspace, Instance = Instance, task = task }
	for k, v in env do e[k] = v end
	local fn = luau.load(src, { debugName = mod:GetFullName(), environment = e })
	local r = fn()
	cache[mod] = r
	return r
end
env = {}
local RandomShim = {}
RandomShim.__index = RandomShim
function RandomShim.new(seed) return setmetatable({}, RandomShim) end
function RandomShim:NextNumber(a, b) a = a or 0; b = b or 1; return a + math.random() * (b - a) end
function RandomShim:NextInteger(a, b) return math.random(a, b) end
env.Random = RandomShim
env.RaycastParams = { new = function() return {} end }
env.TweenInfo = { new = function() return {} end }
-- expose standard globals
for _, k in { "Vector3", "Vector2", "CFrame", "Color3", "UDim", "UDim2", "Enum", "NumberRange", "BrickColor", "Ray", "ColorSequence", "NumberSequence" } do
	env[k] = roblox[k]
end
for k, v in { print = print, warn = print, pcall = pcall, error = error, assert = assert, type = type, typeof = typeof, tostring = tostring, tonumber = tonumber, pairs = pairs, ipairs = ipairs, table = table, string = string, math = math, setmetatable = setmetatable, select = select, next = next, os = os } do
	env[k] = v
end

local RS = game:GetService("ReplicatedStorage")
local Shared = RS.Shared
local Parts = req(Shared.Config.Parts)
local PartVisuals = req(Shared.PartVisuals)
local ShipAssembler = req(Shared.ShipAssembler)

local n = 0
for _, def in Parts.list do
	local m = PartVisuals.create(def, { main = "#3B4654", accent = "#E3E8EE" })
	assert(m.PrimaryPart, "no root for " .. def.id)
	n += 1
	local g = PartVisuals.create(def, { main = "#3B4654", accent = "#E3E8EE" }, { ghost = true, noSeat = true })
end
print("PartVisuals ok for " .. n .. " parts")

local plate = Instance.new("Part")
plate.Size = Vector3.new(36, 0.2, 52)
plate.CFrame = roblox.CFrame.new(100, 300, 50)
local origin = ShipAssembler.gridOrigin(plate)
local ship, seat = ShipAssembler.assemble(Parts.starterDesign(), origin)
assert(seat, "starter has a seat")
local count = 0
for _, d in ship:GetDescendants() do if d:IsA("BasePart") then count += 1 end end
print("Starter ship assembled with " .. count .. " parts; seat at", seat.CFrame.Position)

-- server world + station
local Services = game:GetService("ServerScriptService").Server.Services
local World = req(Services.WorldService)
World.init()
print("World ok, loot spots:", #World.lootSpots)
local Station = req(Services.StationService)
local StationCfg = req(Shared.Config.Station)
local fakePlayer = { Name = "Tester", DisplayName = "Tester", UserId = 1 }
Station.spawn(fakePlayer, { station = StationCfg.starterData() })
local info = Station.get(fakePlayer)
local sc = 0
for _, d in info.model:GetDescendants() do if d:IsA("BasePart") then sc += 1 end end
print("Station built with " .. sc .. " parts, slot " .. info.slot)
local st2 = StationCfg.starterData()
st2.modules[2].design = 2
st2.modules[3].snap = 3
Station.spawn({ Name = "T2", DisplayName = "T2", UserId = 2 }, { station = st2 })
print("Station design 2 ok")
-- a brand-new station: just the centre deck and 6 green build pads; Hangar first, then Storage
do
	local np = { Name = "New", DisplayName = "New", UserId = 77 }
	local ndata = { station = StationCfg.defaultData(), coins = 5000, level = 1, safeSlots = 1 }
	local svc = { Data = { get = function() return ndata end, push = function() end } }
	Station.spawn(np, ndata)
	local ninfo = Station.get(np)
	local pads = 0
	for _, d in ninfo.model:GetDescendants() do if d.Name == "BuildPad" then pads += 1 end end
	assert(ninfo.plate == nil and pads == 6, "new station: no hangar yet, 6 build pads (got " .. pads .. ")")
	local okW, msgW = Station._action(svc, np, "build", "workshop", 2)
	assert(not okW and msgW:find("Hangar"), "hangar must come first: " .. tostring(msgW))
	assert(Station._action(svc, np, "build", "hangar", 4), "build hangar on pad 4")
	ninfo = Station.get(np)
	assert(ninfo.plate ~= nil, "hangar plate exists after building")
	local okW2, msgW2 = Station._action(svc, np, "build", "workshop", 2)
	assert(not okW2 and msgW2:find("Storage"), "storage comes second")
	assert(Station._action(svc, np, "build", "storage", 1), "build storage on pad 1")
	assert(Station._action(svc, np, "build", "workshop", 2), "then anything anywhere")
	assert(not Station._action(svc, np, "build", "farm", 2), "pad 2 is taken")
	pads = 0
	for _, d in Station.get(np).model:GetDescendants() do if d.Name == "BuildPad" then pads += 1 end end
	-- the hangar sits on pad 4 (180 degrees), so its plate is on the far side of the deck
	local c = Station.get(np).cframe
	local rel = c:PointToObjectSpace(Station.get(np).plate.CFrame.Position)
	print("new station: pads left", pads, "hangar plate local z", math.floor(rel.Z))
	assert(pads == 3 and rel.Z > 40, "hangar built where the player chose")
	-- never two prompts on one part (they draw on top of each other)
	for _, d in Station.get(np).model:GetDescendants() do
		if d:IsA("BasePart") then
			local n = 0
			for _, c in d:GetChildren() do if c:IsA("ProximityPrompt") then n += 1 end end
			assert(n <= 1, "two prompts stacked on " .. d.Name)
		end
	end
	assert(Station._action(svc, np, "move", "workshop", 5) and StationCfg.module(ndata.station, "workshop").snap == 5, "move to another pad")
	Station.remove(np)
end
-- ship on the station pad
local o2 = ShipAssembler.gridOrigin(info.plate)
local ship2 = ShipAssembler.assemble(Parts.starterDesign(), o2)
print("Ship on pad at", ship2.PrimaryPart.CFrame.Position, "plate at", info.plate.CFrame.Position)


-- weapons: pilot fires, a bolt appears
local shipsFolder = Instance.new("Folder"); shipsFolder.Name = "Ships"; shipsFolder.Parent = game.Workspace
local armed = Parts.starterDesign() -- comes with one Laser Cannon on top
local gunShip, gunSeat = ShipAssembler.assemble(armed, o2)
gunShip.Parent = shipsFolder
local hum = Instance.new("Humanoid")
local char = Instance.new("Model"); hum.Parent = char
local shooter = { Name = "Gunner", UserId = 3, Character = char }
local okSeat = pcall(function() gunSeat.Occupant = hum end)
local Weapon = req(Services.WeaponService)
local fakeSeat = { Occupant = hum }
pcall(Weapon.init, { Ship = { get = function() return { model = gunShip, root = gunShip.PrimaryPart, seat = fakeSeat } end } }) -- remote hookup isn't emulated
local before = 0
for _, c in game.Workspace:GetChildren() do if c.Name == "Bolt" then before += 1 end end
Weapon.fire(shooter, nil)
local after = 0
for _, c in game.Workspace:GetChildren() do if c.Name == "Bolt" then after += 1 end end
print("bolts fired:", after - before)
assert(after - before == 1, "one laser should fire one bolt")

-- missile pod: a burst of rockets (no beam)
local m2 = Parts.starterDesign()
for i = #m2.parts, 1, -1 do
	if m2.parts[i].id == "laser_t1" then table.remove(m2.parts, i) end
end
table.insert(m2.parts, { id = "missile_t1", x = 8, y = 2, z = 10, r = 0 })
local mShip, _ = ShipAssembler.assemble(m2, o2)
mShip.Parent = shipsFolder
pcall(Weapon.init, { Ship = { get = function() return { model = mShip, root = mShip.PrimaryPart, seat = fakeSeat } end } })
task.wait(1) -- T1 guns fire slowly
Weapon.fire(shooter, nil)
task.wait(0.4)
local rockets = 0
for _, c in game.Workspace:GetChildren() do if c.Name == "Rocket" then rockets += 1 end end
print("rockets launched:", rockets, "(flight needs RunService.Heartbeat, which this emulator lacks)")
assert(rockets == 4, "missile pod should fire a burst of 4 rockets")

-- ship death: the 1 random wreck drop is a found part of the ship (or its paint)
do
	local ShipSvc = req(Services.ShipService)
	local d = Parts.starterDesign()
	local first = ShipSvc.rollWreckDrop(d, 0)
	assert(string.find(first.id, "^part_t") and first.data == d.parts[1].id, "roll 0 should drop the first part: " .. tostring(first.id))
	local last = ShipSvc.rollWreckDrop(d, 0.9999)
	assert(last.id == "paint_can", "top roll should drop the paint")
	print("wreck drops:", first.id, first.data, last.id, last.data)
end

-- loot areas and the crash-site event
do
	local Loot = req(Services.LootService)
	_G.SmokeLoot = Loot
	local POI = req(Services.POIService)
	POI.init({ Loot = Loot, Farm = req(Services.FarmService), Data = { get = function() return nil end } })
	local markersF = game.Workspace:FindFirstChild("Markers")
	local names = {}
	for _, m in markersF:GetChildren() do table.insert(names, m.Name) end
	print("places:", table.concat(names, ", "))
	assert(#names >= 7, "expected 7 places")
	local crates = 0
	for _, c in game.Workspace.Loot:GetChildren() do
		if c:GetAttribute("Area") then crates += 1 end
	end
	print("area crates:", crates)
	assert(crates >= 20, "areas should fill with crates")
	local site = POI.startCrash()
	assert(site, "crash event should start")
	local legend = game.Workspace.Loot:FindFirstChild("LegendaryCrate")
	assert(legend, "crash site should have a legendary cache")
	local ev = 0
	for _, m in markersF:GetChildren() do if m:GetAttribute("MarkerKind") == "event" then ev += 1 end end
	print("crash site markers:", ev, "legendary contents roll ok")
	assert(ev == 1, "crash site should be on the compass")
	-- Interstellar Trader: lands, rolls offers, never sells Founder, buys and sells
	do
		local Trader = req(Services.TraderService)
		local players = {}
		Trader.init({ POI = POI, Data = { get = function(p) return players[p] end, push = function() end, addXP = function() end } }, true)
		for _ = 1, 30 do
			for _, o in Trader.rollOffers() do
				assert(not (o.kind == "pattern" and o.id == "Founder"), "trader must never sell Founder")
				assert(o.price > 0 and o.left > 0, "offer needs a price and stock")
			end
		end
		assert(Trader.visibleCount(1) == 2 and Trader.visibleCount(99) == 5, "2 offers at level 1, 5 with every planet")
		assert(Trader.arrive(), "trader should land")
		local v = Trader._visit()
		assert(v and v.model:FindFirstChild("TraderCounter"), "trader counter")
		print("trader landed on", v.planet, "offers", #v.offers)
		Trader.leave()
		assert(Trader._visit() == nil, "trader should leave")
	end
	-- every server gets its own map: different seeds move the moons and Mars places
	local G = { World = POI._world }
	POI.shuffleLayout(11)
	local moonA, marsA = POI.BODIES.caveMoon.pos, G.World.marsSites[1][1]
	POI.shuffleLayout(12)
	local moonB, marsB = POI.BODIES.caveMoon.pos, G.World.marsSites[1][1]
	local rA = math.sqrt(moonA.X ^ 2 + moonA.Z ^ 2)
	local rB = math.sqrt(moonB.X ^ 2 + moonB.Z ^ 2)
	print("layout: cave moon", math.floor(moonA.X), math.floor(moonA.Z), "->", math.floor(moonB.X), math.floor(moonB.Z), "mars site x", marsA, "->", marsB)
	assert((moonA - moonB).Magnitude > 1 and math.abs(rA - rB) < 0.5, "moons move round their orbit, same distance")
	assert(marsA ~= marsB, "Mars places move")
	for _, b1 in POI.BODIES do
		for _, b2 in POI.BODIES do
			if b1 ~= b2 then
				assert((b1.pos - b2.pos).Magnitude > (b1.size + b2.size) / 2 + 100, "moons never overlap")
			end
		end
	end
	POI.shuffleLayout(POI.layoutSeed)

	-- guardian drones at every place; they shoot a player who comes close, die, drop loot
	local Drones = req(Services.DroneService)
	pcall(Drones.init, { POI = POI, Loot = Loot, Data = { addXP = function() end } })
	print("guardian drones:", Drones.count(), "groups", #POI.guards)
	do local per = {} for _, g in POI.guards do local best, bd = "space", math.huge for k, bb in POI.BODIES do local dd = (g.pos - bb.pos).Magnitude - bb.size / 2 if dd < bd then best, bd = k, dd end end if bd > 400 then best = "mars/space" end per[best] = (per[best] or 0) + 1 end for k, n in per do print("GUARDS", k, n) end local cp = {} for _, c in POI.cannons do local best, bd = "mars", math.huge for k, bb in POI.BODIES do local dd = (c.pos - bb.pos).Magnitude - bb.size / 2 if dd < bd then best, bd = k, dd end end cp[best] = (cp[best] or 0) + 1 end for k, n in cp do print("CANNONS", k, n) end end
	assert(#POI.guards >= 20 and Drones.count() >= #POI.guards, "bigger places, planets and cities have guards (1-3 each), small wrecks do not")
	do -- big-city guards patrol the streets (Ryan, Dec 14)
		local pts = Drones.patrols()
		assert(#pts >= 3, "big-city guard groups patrol: " .. #pts)
		local pt = pts[1]
		local before = pt.pos
		for _ = 1, 40 do
			pcall(Drones.step, 0.25)
		end
		assert((pt.pos - before).Magnitude > 1 or pt.waitUntil > 0, "a patrol moves along its streets")
		print("city patrols:", #pts, "moved", math.floor((pt.pos - before).Magnitude))
	end
	local droneTotal = Drones.count()
	-- cities: 13 towns, each with buildings and chests on their floors
	assert(#POI.cities == 16, "13 towns + 3 big cities")
	print("big city buildings:", POI.megaBuildings)
	do local vd = 0 for _, d in game.Workspace:GetDescendants() do if d.Name == "VaultDoor" then vd += 1 end end print("vault doors:", vd) assert(vd == 6, "one vault per planet") for _, d in game.Workspace:GetDescendants() do if d.Name == "VaultDoor" and d.Parent then assert(d.Parent:FindFirstChild("Ramp") == nil, "a vault has stairs") end end end
	for n, c in POI.townBuildings do print("TOWN", n, c, math.floor(POI.townRadius[n])) end
	do local tall = 0 for _, d in game.Workspace:GetDescendants() do if d.Name == "Foundation" and d.Parent and string.sub(d.Parent.Name, 1, 5) == "City_" then tall = math.max(tall, d.Size.Y) end end print("TOWN tallest foundation", tall) assert(tall < 20, "a town building sits on a tall foundation") end
	do local worst = 0 for _, d in POI.plateauDrops do print(string.format("PLATEAU %.0f %.0f drop %.0f", d.x, d.z, d.drop)) worst = math.max(worst, d.drop) end assert(worst < 120, "a plateau hangs off its planet on a tall support skirt") end
	assert(POI.megaBuildings >= 120, "big cities have lots of buildings")
	local cityParts = 0
	for _, d in game.Workspace:GetDescendants() do
		if d:IsA("BasePart") and d:FindFirstAncestorWhichIsA("Model") and string.sub((d:FindFirstAncestorWhichIsA("Model") :: any).Name, 1, 8) == "Building" then
			cityParts += 1
		end
	end
	print("cities:", #POI.cities, "building parts:", cityParts)
	local gardens = 0
	for _, d in game.Workspace:GetDescendants() do
		if d.Name == "WildGarden" then
			gardens += 1
		end
	end
	print("wild gardens:", gardens)
	assert(gardens >= 3 and gardens <= 16, "wild gardens are rare: one per big city, some towns")
	for _, c in POI.cities do
		if c.radius then
			for _, mdl in game.Workspace:GetDescendants() do
				if mdl:IsA("Model") and mdl.Name == "Cave" then
					local rk = mdl:FindFirstChild("CaveRock") :: BasePart?
					if rk then
						local p = rk.CFrame.Position
						local d = math.sqrt((p.X - c.pos.X) ^ 2 + (p.Z - c.pos.Z) ^ 2)
						assert(d > (if c.radius >= 300 then 330 else c.radius + 40) or math.abs(p.Y - c.pos.Y) > 300, "a cave sits inside " .. c.name)
					end
				end
			end
		end
	end
	-- Mars: three places on level plateaus at the planet surface, on the compass
	local mars = game.Workspace:FindFirstChild("MarsSurface", true)
	assert(mars, "Mars places should exist")
	local marsMarks = 0
	for _, m in markersF:GetChildren() do
		local t = tostring(m:GetAttribute("MarkerText"))
		if t:find("Mars") then
			marsMarks += 1
			local p = (m :: any).Position
			assert(p.Y - POI.marsY(p.X, p.Z) > 0 and p.Y - POI.marsY(p.X, p.Z) < 60, "Mars place should sit at the surface: " .. t)
		end
	end
	print("mars places:", marsMarks)
	assert(marsMarks == 3, "Mars outpost, wreck and canyon on the compass")
	local d1 = Drones._drones[1]
	local vchar = Instance.new("Model")
	local vhum = Instance.new("Humanoid"); pcall(function() vhum.Health = 100 end); vhum.Parent = vchar
	local vhrp = Instance.new("Part"); vhrp.Name = "HumanoidRootPart"; vhrp.Anchored = true
	vhrp.CFrame = roblox.CFrame.new(d1.home + Vector3.new(0, -6, 10)); vhrp.Parent = vchar
	vchar.Parent = game.Workspace
	Drones._players = { { Character = vchar } }
	for _ = 1, 30 do Drones.step(0.1) end
	local zaps = 0
	for _, c in game.Workspace:GetChildren() do if c.Name == "DroneBolt" then zaps += 1 end end
	print("drone shots at a nearby player:", zaps, "target", d1.target ~= nil)
	assert(d1.target ~= nil and zaps >= 1, "drone should shoot a close player")
	-- melee drones: every 3rd guard flies in and bumps players on foot; only top-tier drones shoot ships
	local melee = nil
	for _, d in Drones._drones do if d.kind == "melee" then melee = d break end end
	assert(melee and melee.model:GetAttribute("DroneKind") == "melee", "some guard drones should be melee drones")
	print("melee drones:", (function() local n = 0 for _, d in Drones._drones do if d.kind == "melee" then n += 1 end end return n end)())
	local mchar = Instance.new("Model")
	local mhum = Instance.new("Humanoid"); pcall(function() mhum.Health = 100 end); mhum.Parent = mchar
	local mhrp = Instance.new("Part"); mhrp.Name = "HumanoidRootPart"; mhrp.Anchored = true
	mhrp.CFrame = roblox.CFrame.new(melee.home + Vector3.new(0, -4, 12)); mhrp.Parent = mchar
	mchar.Parent = game.Workspace
	Drones._players = { { Character = mchar } }
	local bumps = 0
	for _ = 1, 40 do Drones.step(0.1) end
	for _, c in game.Workspace:GetChildren() do if c.Name == "DroneHit" then bumps += 1 end end
	print("melee bumps:", bumps, "dist", (melee.pos - mhrp.CFrame.Position).Magnitude)
	assert(bumps >= 1, "melee drone should fly in and bump a close player")
	mchar:Destroy()

	-- on-foot gear: blaster and sword hurt drones; buy/upgrade/equip; loadout tools
	local GearSvc = req(Services.GearService)
	local GearCfg = req(Shared.Config.Gear)
	local CGg = req(Shared.CargoGrid)
	local gdata = { coins = 5000, gear = GearCfg.defaultData(), vault = CGg.new(0), backpack = CGg.new(0), station = { modules = {} } }
	CGg.add(gdata.vault, 8, "wires_1", 10)
	CGg.add(gdata.vault, 8, "metal_1", 10)
	pcall(GearSvc.init, { Data = { get = function() return gdata end, push = function() end }, Raid = { canFight = function() return false end }, Station = { isAtArmory = function() return true end } })
	for _, id in { "blaster", "scatter", "sword", "shield", "scanner" } do
		assert(GearSvc.makeTool(id, 2), "tool for " .. id)
	end
	local okB, msgB = GearSvc._actions.buy({ UserId = 9 }, gdata, "sword")
	print("gear buy:", okB, msgB, "loadout", table.concat(gdata.gear.loadout, ","))
	assert(okB and gdata.gear.tiers.sword == 1 and gdata.gear.loadout[2] == "sword", "sword bought and equipped in slot 2")
	assert(not GearSvc._actions.upgrade({ UserId = 9 }, gdata, "jetpack"), "no armory, no upgrades past T1")
	gdata.station.modules = { { id = "armory", tier = 1, snap = 3 } }
	local okU, msgU = GearSvc._actions.upgrade({ UserId = 9 }, gdata, "jetpack")
	print("gear upgrade:", okU, msgU)
	assert(okU and gdata.gear.tiers.jetpack == 2, "jetpack T2")
	assert(not GearSvc._actions.equip({}, gdata, 3, "sword"), "sword can't go in the gadget slot")
	assert(GearSvc._actions.equip({}, gdata, 1, "sword") and gdata.gear.loadout[1] == "sword" and gdata.gear.loadout[2] == "blaster", "equip swaps weapons")
	local hp0 = d1.model:GetAttribute("Health")
	local hitWhat = GearSvc.applyHit({ UserId = 9 }, d1.root, 16)
	print("gear hit:", hitWhat, "drone hp", hp0, "->", d1.model:GetAttribute("Health"))
	assert(hitWhat == "drone" and d1.model:GetAttribute("Health") == hp0 - 16, "gear should hurt drones")
	Drones._die(d1)
	assert(Drones.count() == droneTotal - 1, "dead drone is removed (and respawns later)")
	Drones._players = nil
	vchar:Destroy()
end


-- a full station: workshop, farm and turrets; workshop crafting
do
	local st3 = StationCfg.starterData()
	table.insert(st3.modules, { id = "workshop", tier = 1, design = 1, snap = 3 })
	table.insert(st3.modules, { id = "farm", tier = 3, design = 1, snap = 4 })
	table.insert(st3.modules, { id = "defense", tier = 4, design = 1, snap = 0 })
	local p3 = { Name = "T3", DisplayName = "T3", UserId = 33 }
	Station.spawn(p3, { station = st3 })
	local info3 = Station.get(p3)
	print("full station: workshop", info3.workshopTerminal ~= nil, "plots", #info3.farmPlots, "turrets", #info3.turrets)
	assert(info3.workshopTerminal and #info3.farmPlots == 16 and #info3.turrets == 4, "modules should build")
	local CG = req(Shared.CargoGrid)
	local Workshop = req(Services.WorkshopService)
	local data = { station = st3, vault = CG.new(0), backpack = CG.new(0), unlocked = {}, research = {} }
	CG.add(data.vault, 8, "cogs_1", 5)
	pcall(Workshop.init, { Data = { vaultRows = function() return 8 end, backpackRows = function() return 4 end, addXP = function() end, storeAtBase = function(d, id, n, e) return CG.add(d.vault, 8, id, n, e) end } })
	local ok, msg = Workshop._actions.craft(p3, data, "cogs", 1)
	print("craft:", ok, msg)
	assert(ok and data.vault.items[1].id == "cogs_2", "5 cogs -> 1 refined cog")
	assert(info3.marketTerminal ~= nil, "station should have a market console")

	-- market: buy an offer with crystals, sell blueprint copies to the trader
	local Market = req(Services.MarketService)
	local MarketCfg = req(Shared.Market)
	local cargoStub = { container = function(_, d, c) return if c == "bag" then d.backpack else d.vault end }
	pcall(Market.init, { Cargo = cargoStub })
	local offers = MarketCfg.offers(Market.now())
	data.crystals, data.coins = 0, 0
	local okBuy = Market._actions.buy(p3, data, 1)
	assert(not okBuy, "can't buy without crystals")
	data.crystals = 500
	local okBuy2, msgBuy = Market._actions.buy(p3, data, 1)
	print("market buy:", okBuy2, msgBuy)
	assert(okBuy2 and data.unlocked[offers[1]] and data.crystals == 500 - MarketCfg.price(offers[1]), "buy should unlock and charge")
	assert(not Market._actions.buy(p3, data, 1), "can't buy the same offer twice")
	CG.add(data.backpack, 4, "bp_copy", 3, "single_t2")
	local okSell, msgSell = Market._actions.sell(p3, data, "bag", 1)
	print("trader:", okSell, msgSell)
	assert(okSell and data.coins == 3 * MarketCfg.COPY_COINS[2] and #data.backpack.items == 0, "trader buys copies")
	-- material shelf: 2x the sell price, limited supply that the buy takes from
	local q = Market.quote({ cogs_1 = 5, metal_3 = 20 })
	print("materials quote:", q.total, q.ok, q.why)
	local Items = req(Shared.Config.Items)
	assert(q.items[1].price == 5 * 2 * Items.sellPrice(Items.byId.cogs_1), "cogs cost 2x their sell price")
	assert(not q.ok, "only 8 advanced metal on the shelf, 20 is too many")
	local q2 = Market.quote({ cogs_1 = 5 })
	assert(q2.ok, "5 cogs are in stock")
	local before = Market.stock("cogs_1")
	Market.take({ cogs_1 = 5 })
	assert(Market.stock("cogs_1") == before - 5, "buying takes from the shelf")
end


-- station modules: each design line builds a different building, bigger at higher tiers;
-- an imported Mod_Storage_T2 model replaces the built-in one
do
	local counts = {}
	for design = 1, 5 do
		local stL = StationCfg.starterData()
		stL.modules[3].design = design
		stL.modules[3].tier = 2
		table.insert(stL.modules, { id = "workshop", tier = 4, design = design, snap = 3 })
		local pl = { Name = "L" .. design, DisplayName = "L" .. design, UserId = 900 + design }
		Station.spawn(pl, { station = stL })
		local info = Station.get(pl)
		local shellS = info.model:FindFirstChild("Shell_storage")
		local shellW = info.model:FindFirstChild("Shell_workshop")
		assert(shellS and shellW and info.model:FindFirstChild("Shell_command"), "module buildings for design " .. design)
		table.insert(counts, #shellS:GetChildren())
		Station.remove(pl)
	end
	print("module looks (parts per storage building, SP/RA/NN/CC/SS):", table.concat(counts, " "))
	local same = true
	for i = 2, 5 do if counts[i] ~= counts[1] then same = false end end
	assert(not same, "lines should look different")
	-- bigger at higher tier
	local function storageWidth(tier)
		local stT = StationCfg.starterData()
		stT.modules[3].tier = tier
		local pl = { Name = "W" .. tier, DisplayName = "W", UserId = 950 + tier }
		Station.spawn(pl, { station = stT })
		local sh = Station.get(pl).model.Shell_storage
		local back = sh:GetChildren()[1]
		local wdt = back.Size.X
		Station.remove(pl)
		return wdt
	end
	local w1, w5 = storageWidth(1), storageWidth(5)
	print("storage width T1 vs T5:", w1, w5)
	assert(w5 > w1 * 1.3, "tier 5 should be much bigger")
	-- imported art
	local pm = RS:FindFirstChild("PartModels") or Instance.new("Folder")
	pm.Name = "PartModels"; pm.Parent = RS
	local art = Instance.new("Model"); art.Name = "Mod_Storage_T2"
	local b = Instance.new("Part"); b.Name = "Mod_Storage_T2_Bounds"; b.Size = Vector3.new(20, 14, 18); b.CFrame = roblox.CFrame.new(0, 7, 0); b.Parent = art
	local mm = Instance.new("Part"); mm.Name = "Mod_Storage_T2_Main"; mm.Size = Vector3.new(20, 14, 18); mm.CFrame = roblox.CFrame.new(0, 7, 0); mm.Parent = art
	art.Parent = pm
	pcall(PartVisuals.gatherModels) -- refresh the model index (no change signals in this emulator)
	task.wait(0.6)
	local stA = StationCfg.starterData()
	stA.modules[3].tier = 2
	stA.modules[3].design = 3 -- Neon Nova: no Mod_Storage_NN_T2, so it falls back to Mod_Storage_T2
	local pa = { Name = "Art", DisplayName = "Art", UserId = 990 }
	Station.spawn(pa, { station = stA })
	local shA = Station.get(pa).model.Shell_storage
	print("module art:", shA:GetAttribute("Art"))
	assert(shA:GetAttribute("Art") == "Mod_Storage_T2", "imported module model should be used")
	Station.remove(pa)
	art:Destroy()
end


-- farm: plant a seed, it grows, harvest it into the bag
do
	local CG = req(Shared.CargoGrid)
	local Farm = req(Services.FarmService)
	local st4 = StationCfg.starterData()
	table.insert(st4.modules, { id = "farm", tier = 1, design = 1, snap = 3 })
	local p4 = { Name = "T4", DisplayName = "T4", UserId = 44 }
	Station.spawn(p4, { station = st4 })
	local data = { station = st4, vault = CG.new(0), backpack = CG.new(0), farm = {} }
	CG.add(data.backpack, 4, "seed_glowmoss", 2)
	local svc = {
		Station = Station,
		Data = { get = function() return data end, push = function() end, backpackRows = function() return 4 end, addXP = function() end },
	}
	pcall(Farm.init, svc)
	Farm.setup(p4)
	Farm._onPlot(p4, 1, p4)
	assert(data.farm["1"] and data.farm["1"].seed == "seed_glowmoss", "seed planted in plot 1")
	data.farm["1"].planted -= 100000 -- fast-forward
	Farm.refresh(p4)
	assert(Farm.grownCount(p4) == 1, "plant should be grown")
	Farm._onPlot(p4, 1, p4)
	local got = false
	for _, e in data.backpack.items do if e.id == "plant_glowmoss" then got = true end end
	print("farm: planted, grew, harvested:", got, "plots:", #Station.get(p4).farmPlots)
	assert(got and data.farm["1"] == nil, "harvest should put the plant in the bag")
	-- two kinds of seed: tapping the plot asks which; planting the picked one works
	local other
	for id in req(Shared.Config.Game).Farm.seeds do if id ~= "seed_glowmoss" then other = id break end end
	CG.add(data.backpack, 4, other, 1)
	Farm._onPlot(p4, 2, p4)
	assert(data.farm["2"] == nil, "two seed kinds: the picker opens instead of planting")
	local okP = Farm.plant(p4, 2, other)
	assert(okP and data.farm["2"].seed == other, "the picked seed is planted")
	print("farm: seed picker planted", other)
end

-- base drones: upgrade the Cargo Drone, build the Farm Drone, auto-sell only at level 6
do
	local BD = req(Services.BaseDroneService)
	local StationCfg = req(Shared.Config.Station)
	local st = StationCfg.starterData()
	local data = { coins = 100000, station = st }
	local p = { Name = "BD", DisplayName = "BD", UserId = 77, Parent = game }
	pcall(BD.init, { Data = { get = function() return data end, push = function() end }, Station = { UNLOAD_TIER = 1, get = function() return nil end } })
	local lv = BD.levels(data)
	assert(lv.cargo == 1 and lv.farm == 0, "drones start at cargo 1, no farm drone")
	local ok = BD.action(p, "upgradeCargo")
	assert(ok and data.bots.cargo == 2 and data.coins == 99000, "cargo drone upgrade costs coins")
	local okF = BD.action(p, "upgradeFarm")
	assert(not okF, "farm drone needs a farm")
	table.insert(st.modules, { id = "farm", tier = 1, design = 1, snap = 3 })
	for _ = 1, 6 do BD.action(p, "upgradeFarm") end
	assert(data.bots.farm == 6, "farm drone to level 6")
	assert(BD.action(p, "autoSell") and data.bots.autoSell == true, "auto-sell toggles at level 6")
	local coinsBefore = data.coins
	for _ = 1, 4 do BD.action(p, "buyGuard") end
	assert(data.bots.guards == 3 and data.coins == coinsBefore - 12000, "three scout guards, then no more")
	print("base drones: cargo", data.bots.cargo, "farm", data.bots.farm, "guards", data.bots.guards, "coins left", data.coins)
end


-- raiding: steal from a parked ship, raid window, then shield; newbies protected
do
	local CG = req(Shared.CargoGrid)
	local Raid = req(Services.RaidService)
	local owner = { Name = "Own", DisplayName = "Own", UserId = 501 }
	local thief = { Name = "Thf", DisplayName = "Thf", UserId = 502 }
	local dataOf = {
		[owner] = { level = 5, cargo = CG.new(1), backpack = CG.new(1), research = {} },
		[thief] = { level = 5, cargo = CG.new(1), backpack = CG.new(1), research = {} },
	}
	CG.add(dataOf[owner].cargo, 6, "cogs_1", 5)
	CG.add(dataOf[owner].cargo, 6, "metal_1", 3)
	pcall(Raid.init, {
		Data = { get = function(p) return dataOf[p] end, push = function() end, backpackRows = function() return 4 end, addXP = function() end },
		Ship = { updateStats = function() end },
	})
	assert(Raid.canSteal(owner, thief), "should be raidable")
	Raid.stealFromShip(owner, thief)
	assert(#dataOf[thief].backpack.items == 1, "thief got a stack")
	assert(Raid._state[owner] and Raid._state[owner].start, "raid window started")
	Raid._state[owner].start -= 1000 -- window over, shield on
	assert(not Raid.canSteal(owner, thief), "shield should protect after the window")
	Raid._state[owner] = nil
	dataOf[owner].level = 1
	assert(not Raid.canSteal(owner, thief), "new players are protected")
	print("raid: stole a stack, window then shield, newbie protection ok")
end


-- imported world art: a Crate_S model in PartModels replaces the built-in loot crate look
do
	local folderPM = RS:FindFirstChild("PartModels") or Instance.new("Folder")
	folderPM.Name = "PartModels"; folderPM.Parent = RS
	local art = Instance.new("Model"); art.Name = "Crate_S"
	local main = Instance.new("Part"); main.Name = "Crate_S_Main"; main.Size = Vector3.new(2, 1.8, 2.1); main.CFrame = roblox.CFrame.new(50, 0, 0); main.Parent = art
	local lightP = Instance.new("Part"); lightP.Name = "Crate_S_Light"; lightP.Size = Vector3.new(2, 0.2, 0.2); lightP.CFrame = roblox.CFrame.new(50, 0.5, -1); lightP.Parent = art
	local bnd = Instance.new("Part"); bnd.Name = "Crate_S_Bounds"; bnd.Size = Vector3.new(2, 1.8, 2.1); bnd.CFrame = roblox.CFrame.new(50, 0, 0); bnd.Parent = art
	art.Parent = folderPM
	local WorldArt = req(Shared.WorldArt)
	local c = WorldArt.clone("crate_s")
	assert(c and c.PrimaryPart and c.PrimaryPart.Name == "Root", "WorldArt should find Crate_S case-insensitively")
	local Loot = req(Services.LootService)
	local crate = Loot.spawnCrate(roblox.CFrame.new(0, 900, 0), { { id = "cogs_1", n = 1 } }, nil)
	local skinned = crate:FindFirstChild("Crate_S")
	print("world art: crate skinned", skinned ~= nil, "box hidden", crate.Box.Transparency)
	assert(skinned and crate.Box.Transparency == 1, "loot crate should use the imported Crate_S model")
	art:Destroy()
end

-- imported place art: POI_Hut_1 skins a hut (walls stay solid), Rock_Boulder_1 becomes the solid rock
do
	local folderPM = RS:FindFirstChild("PartModels") :: Folder
	local function fake(name: string, size: Vector3)
		local art = Instance.new("Model"); art.Name = name
		local main = Instance.new("Part"); main.Name = name .. "_Main"; main.Size = size; main.Parent = art
		local bnd = Instance.new("Part"); bnd.Name = name .. "_Bounds"; bnd.Size = size; bnd.Parent = art
		art.Parent = folderPM
		return art
	end
	local a1 = fake("POI_Hut_1", Vector3.new(16, 10.5, 14))
	local a2 = fake("Rock_Boulder_1", Vector3.new(6, 4, 6))
	local POI = req(Services.POIService)
	local host = Instance.new("Model"); host.Parent = game.Workspace
	local wall = Instance.new("Part"); wall.Parent = host
	local hutArt = POI._skin(host, { "POI_Hut_2", "POI_Hut_1" }, roblox.CFrame.new(0, 5, 0), Vector3.new(16, 10.5, 14), { wall }, roblox.Color3.new(1, 0, 0))
	assert(hutArt and hutArt.Name == "POI_Hut_1" and wall.Transparency == 1 and wall.CanCollide, "hut art falls back to POI_Hut_1 and the wall stays solid")
	local WorldArt = req(Shared.WorldArt)
	local rock = Instance.new("Part"); rock.Parent = host
	local rockArt = WorldArt.replace(host, "Rock_Boulder_1", roblox.CFrame.new(0, 2, 0), Vector3.new(6, 4, 6), { rock }, roblox.Color3.new(1, 0, 0))
	local m = rockArt and rockArt:FindFirstChild("Rock_Boulder_1_Main") :: BasePart?
	assert(m and m.CanCollide and not rock.CanCollide and m.Color == roblox.Color3.new(1, 0, 0), "rock art is solid and takes the planet colour")
	print("world art: hut skinned, rock replaced")
	a1:Destroy(); a2:Destroy(); host:Destroy()
end

-- WorldArt.face: a pad whose rail (glass) came in on the wrong side gets turned outward
do
	local folderPM = RS:FindFirstChild("PartModels") :: Folder
	local WorldArt = req(Shared.WorldArt)
	local art = Instance.new("Model"); art.Name = "Station_BuildPad"
	local bnd = Instance.new("Part"); bnd.Name = "Station_BuildPad_Bounds"; bnd.Size = Vector3.new(19, 4.45, 19); bnd.Parent = art
	local gl = Instance.new("Part"); gl.Name = "Station_BuildPad_Glass"; gl.Size = Vector3.new(18, 3, 13); gl.CFrame = roblox.CFrame.new(0, 0, 2.5); gl.Parent = art
	art.Parent = folderPM
	local host = Instance.new("Model"); host.Parent = game.Workspace
	local cfPad = roblox.CFrame.new(100, 50, 100) * roblox.CFrame.Angles(0, math.rad(60), 0)
	local placed = WorldArt.skin(host, "Station_BuildPad", cfPad, Vector3.new(19, 4.45, 19), {}, nil, nil, nil)
	assert(placed, "pad art placed")
	local before = cfPad:PointToObjectSpace((placed:FindFirstChild("Station_BuildPad_Glass") :: BasePart).CFrame.Position)
	local turned = WorldArt.face(placed, "glass", cfPad, Vector3.new(0, 0, -1))
	local after = cfPad:PointToObjectSpace((placed:FindFirstChild("Station_BuildPad_Glass") :: BasePart).CFrame.Position)
	print("world art face: turned", turned, "glass z", math.floor(before.Z * 10) / 10, "->", math.floor(after.Z * 10) / 10)
	assert(before.Z > 1 and turned == 180 and after.Z < -1, "rail turned to the outer side")
	assert(WorldArt.face(placed, "glass", cfPad, Vector3.new(0, 0, -1)) == 0, "already facing: no turn")
	art:Destroy(); host:Destroy()
end


-- loot boxes open as a grid: take one item, then take all; the emptied box disappears
do
	local Loot = req(Services.LootService)
	local CGl = req(Shared.CargoGrid)
	local pdata = { backpack = CGl.new(0), cargo = CGl.new(1) }
	local pushed = 0
	local svc = { Data = { get = function() return pdata end, push = function() pushed += 1 end, backpackRows = function() return 4 end, cargoRows = function() return 6 end, addXP = function() end }, Ship = { get = function() return nil end }, World = { lootSpots = {} } }
	pcall(Loot.init, svc)
	local taken = false
	local box = Loot.spawnCrate(roblox.CFrame.new(0, 905, 0), { { id = "cogs_1", n = 3 }, { id = "wires_1", n = 2 } }, nil, { onTaken = function() taken = true end })
	local who = { Name = "Looter", UserId = 77 }
	Loot.open(who, box)
	local view = Loot.view(who)
	print("loot box view:", view and #view.items, "rows", view and view.rows)
	assert(view and #view.items == 2, "box shows its 2 stacks")
	local Cargo = req(Services.CargoService)
	svc.Loot = Loot
	local hold = Loot.openHold(who)
	assert(CGl.transfer(hold, 1, pdata.backpack, 4, nil), "take one stack")
	Loot.afterChange(who)
	assert(box.Parent and #Loot.view(who).items == 1, "one stack left in the box")
	local okT, msgT = Loot.takeAll(who)
	Loot.afterChange(who)
	print("loot take all:", okT, msgT, "box gone", box.Parent == nil, "onTaken", taken)
	assert(okT and box.Parent == nil and taken and #pdata.backpack.items == 2, "emptied box disappears")
end


-- one Blueprint item: learn a new one (takes 1 from the stack), keep known ones to sell;
-- old Blueprint Chips with a part become Blueprints, Data Chips sell for coins
do
	local Cargo = req(Services.CargoService)
	local Data = req(Services.DataService)
	local CGb = req(Shared.CargoGrid)
	local bd = { backpack = CGb.new(1), unlocked = {}, coins = 0, crystals = 0 }
	pcall(Cargo.init, { Data = { backpackRows = function() return 4 end, addXP = function() end, get = function() return bd end, push = function() end }, Station = { isNear = function() return true end } })
	CGb.add(bd.backpack, 4, "bp_copy", 2, "single_t2")
	local ok1, m1 = Cargo._actions.learn({ Name = "Bp" }, bd, "bag", 1)
	print("learn blueprint:", ok1, m1)
	assert(ok1 and bd.unlocked.single_t2 and bd.backpack.items[1].n == 1, "learning takes one Blueprint")
	local ok2, m2 = Cargo._actions.learn({ Name = "Bp" }, bd, "bag", 1)
	print("learn known:", ok2, m2)
	assert(not ok2 and bd.backpack.items[1].n == 1, "a known Blueprint stays to sell or trade")
	local old = { backpack = { items = { { id = "bp_chip", n = 1, data = "single_t3" } }, safe = { { id = "bp_chip", n = 1, data = "single_t4" } } }, vault = { items = {} }, cargo = { items = {} }, crates = {} }
	assert(Data.migrateChips(old) == 2 and old.backpack.items[1].id == "bp_copy" and old.backpack.safe[1].id == "bp_copy", "old chips become Blueprints")
	-- a found part is learned on the spot and used up; a known one becomes its Blueprint
	bd.backpack.items = {}
	CGb.add(bd.backpack, 4, "part_t4", 1, "cockpit_t4")
	local ok3, m3 = Cargo._actions.learn({ Name = "Bp" }, bd, "bag", 1)
	print("learn part:", ok3, m3)
	assert(ok3 and bd.unlocked.cockpit_t4 and #bd.backpack.items == 0, "found part learned and used up")
	CGb.add(bd.backpack, 4, "part_t4", 1, "cockpit_t4")
	assert(not Cargo._actions.learn({ Name = "Bp" }, bd, "bag", 1), "a known part can't be learned again")
	print("blueprint merge ok")
end

-- crates never hold more than 1 Blueprint; special paints restyle the right parts
do
	local Loot = req(Services.LootService)
	for _ = 1, 300 do
		local n = 0
		for _, c in Loot.roll("crash") do
			if c.id == "bp_copy" then
				n += c.n
			end
		end
		assert(n <= 1, "never more than 1 Blueprint in a crate")
	end
	local PaintFx = req(Shared.PaintFx)
	local Util = req(Shared.Util)
	local m = Instance.new("Model")
	local parts = {}
	for i = 1, 4 do
		local p = Instance.new("Part")
		p.Size = Vector3.new(2, 2, 2)
		p.CFrame = roblox.CFrame.new(0, 0, i * 4)
		p.Color = Util.color("fx:sunset")
		p.Parent = m
		parts[i] = p
	end
	local glow = Instance.new("Part"); glow.Material = roblox.Enum.Material.Neon; glow.Color = Util.color("fx:sunset"); glow.Parent = m
	m.PrimaryPart = parts[1]
	local n = PaintFx.apply(m, { main = "fx:sunset" }, "ship")
	print("paint fx: gradient restyled", n, "parts")
	assert(n == 4 and parts[1].Color ~= parts[4].Color, "gradient fades along the ship, the neon glow is left alone")
	local m2 = Instance.new("Model")
	local q = Instance.new("Part"); q.Color = Util.color("fx:rainbow"); q.Parent = m2
	PaintFx.apply(m2, { main = "fx:rainbow" }, "ship")
	assert(q:GetAttribute("FxRainbow") ~= nil and m2:GetAttribute("RainbowMode") == "ship", "rainbow marks the hull for the client to animate")
	print("blueprint cap + paint fx ok")
end

-- parties: invite, accept, partners can't raid each other, leave
do
	local Party = req(Services.PartyService)
	local Raid = req(Services.RaidService)
	local CG = req(Shared.CargoGrid)
	local function fake(name, id)
		local attrs = {}
		return setmetatable({ Name = name, DisplayName = name, UserId = id, Parent = game }, { __index = {
			SetAttribute = function(_, k, v) attrs[k] = v end,
			GetAttribute = function(_, k) return attrs[k] end,
		} })
	end
	local a, b, c = fake("Ann", 701), fake("Bo", 702), fake("Cy", 703)
	Party._players = function() return { a, b, c } end
	pcall(Party.init, {})
	local svc = { Party = Party, Data = { get = function() return { level = 9, backpack = CG.new(1), cargo = CG.new(1) } end, push = function() end, addXP = function() end } }
	pcall(Raid.init, svc)
	assert(Raid.canSteal(a, b), "strangers can raid")
	assert(Party._actions.invite(a, 702), "invite")
	local okAcc, msgAcc = Party._actions.accept(b, 701)
	print("party:", okAcc, msgAcc, "ids", a:GetAttribute("PartyId"), b:GetAttribute("PartyId"))
	assert(okAcc and Party.same(a, b) and not Party.same(a, c), "a and b in a party")
	assert(not Raid.canSteal(a, b) and not Raid.canFight(a, b), "partners can't raid or fight")
	local _, st = Party._actions.state(a)
	assert(#st.members == 2, "state lists 2 members")
	assert(not Party._actions.accept(c, 701), "no invite, no join")
	Party._actions.leave(b)
	assert(not Party.same(a, b) and a:GetAttribute("PartyId") == nil, "party of one dissolves")
	print("party: invite, accept, protection, leave ok")
end


-- storage crates: buy, store, a raider breaks one open
do
	local CG = req(Shared.CargoGrid)
	local Crates = req(Services.CrateService)
	local Raid = req(Services.RaidService)
	local owner = { Name = "CrO", DisplayName = "CrO", UserId = 601 }
	local thief = { Name = "CrT", DisplayName = "CrT", UserId = 602 }
	local st = StationCfg.starterData()
	local dataOf = {
		[owner] = { level = 5, coins = 5000, station = st, crates = {}, backpack = CG.new(1), cargo = CG.new(1) },
		[thief] = { level = 5, coins = 0, station = StationCfg.starterData(), crates = {}, backpack = CG.new(1), cargo = CG.new(1) },
	}
	local svc = {
		Station = Station,
		Raid = Raid,
		Data = { get = function(p) return dataOf[p] end, push = function() end, backpackRows = function() return 4 end, addXP = function() end },
	}
	pcall(Raid.init, svc)
	pcall(Crates.init, svc)
	Station.spawn(owner, { station = st })
	local ok = Crates._actions.buy(owner, dataOf[owner], "M")
	assert(ok and #dataOf[owner].crates == 1 and dataOf[owner].coins == 4300, "bought a medium crate")
	Crates.setup(owner)
	CG.add(dataOf[owner].crates[1].hold, 3, "wires_2", 4)
	Crates._breakOpen(owner, 1, thief)
	assert(#dataOf[thief].backpack.items == 1 and #dataOf[owner].crates[1].hold.items == 0, "raider emptied the crate")
	print("crates: bought, filled, broken open ok; cap", StationCfg.crateCap(st))
end

-- pattern overlays shade parts painted the Main color
do
	local PaintFx = req(Shared.PaintFx)
	local m = roblox.Instance.new("Model")
	local a = roblox.Instance.new("Part")
	a.Color = roblox.Color3.fromRGB(255, 46, 136)
	a.Parent = m
	local b = roblox.Instance.new("Part")
	b.Color = roblox.Color3.fromRGB(10, 10, 10)
	b.Parent = m
	local n = PaintFx.pattern(m, "#FF2E88", "Zebra")
	print("pattern overlay parts:", n)
	assert(n == 1, "only the Main-colored part gets the pattern")
	assert(PaintFx.pattern(m, "#FF2E88", "NotAPattern") == 0, "unknown pattern does nothing")
end

do
	local Loot = _G.SmokeLoot
	local G = req(Shared.Config.Game)
	local per = {}
	local cache = {}
	print("RATE areas", #Loot.areas)
	for _, ar in Loot.areas do
		local key = "space"
		for _, pl in G.Planets do
			if (ar.pos - G.planetPos(pl)).Magnitude < pl.size / 2 + 300 then key = pl.key end
		end
		if key == "space" and math.sqrt(ar.pos.X^2 + ar.pos.Z^2) < 1400 and ar.pos.Y < 200 then key = "mars" end
		local ck = ar.tableName .. key
		if not cache[ck] then
			local bp = 0
			for _ = 1, 3000 do
				for _, c in Loot.roll(ar.tableName, ar.pos) do if c.id == "bp_copy" then bp += 1 end end
			end
			cache[ck] = bp / 3000
		end
		local chestsDay = ar.n * 86400 / (ar.respawn * 1.075)
		per[key] = per[key] or { chests = 0, bps = 0 }
		per[key].chests += chestsDay
		per[key].bps += chestsDay * cache[ck]
	end
	for k, v in per do print("RATE", k, math.floor(v.chests), "chests/day", math.floor(v.bps), "blueprints/day") end
end
print("smoke OK")
process.exit(0)
