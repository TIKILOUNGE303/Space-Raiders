--!strict
-- Guardian drones: hostile robots that float around loot places and crash sites.
-- Most shoot players on foot (high tiers also shoot piloted ships that come close); every
-- 3rd one is a spiky melee drone that flies in and bumps you. All drop loot when
-- destroyed (ship weapons and the hand blaster both hurt them). They respawn later.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Debris = game:GetService("Debris")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")
local Game = require(Config:WaitForChild("Game"))
local WorldArt = require(Shared:WaitForChild("WorldArt"))
local Util = require(Shared:WaitForChild("Util"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local Sfx = require(Shared:WaitForChild("Sfx"))

local DroneService = {}
local S: any
local D = Game.Drones
local folder: Folder?

type Drone = {
	model: Model,
	root: BasePart,
	home: Vector3,
	tier: number,
	kind: string, -- "gun" shoots, "melee" flies in and bumps
	phase: number,
	pos: Vector3,
	target: (BasePart | Model)?,
	nextShot: number,
	nextLook: number,
	backOff: number,
	respawn: boolean,
	onDead: (() -> ())?,
	dead: boolean,
	alertPlayer: any?,
	alertUntil: number?,
	patrol: Patrol?, -- city street patrol this drone follows (its home moves along it)
	offset: Vector3?, -- this drone's spot in the patrol group
	stuck: number?, -- seconds blocked in a row (it rises out after a while)
	fails: number?, -- step errors in a row
}
-- A guard group walking a city's street map (Ryan, Dec 14: city guards slowly patrol)
type Patrol = {
	route: { nodes: { Vector3 }, links: { { number } } },
	pos: Vector3,
	from: number,
	to: number,
	members: { Drone },
	waitUntil: number,
}
local drones: { Drone } = {}
local patrols: { Patrol } = {}
local PATROL_SPEED = 5 -- studs per second: a slow walk round the city
local clock = 0

local TIER_COLOR = { Color3.fromRGB(255, 70, 70), Color3.fromRGB(255, 150, 40), Color3.fromRGB(200, 80, 255), Color3.fromRGB(255, 200, 60) }
local NAMES = { "Scout Drone", "Guard Drone", "Elite Drone", "Storm Drone" }
local MELEE_NAMES = { "Bumper Drone", "Spike Drone", "Saw Drone", "Thunder Drone" }
local guardCount = 0 -- counts guards made, so every Nth one is a melee drone

local function getFolder(): Folder
	if folder and folder.Parent then
		return folder
	end
	local f = Instance.new("Folder")
	f.Name = "Drones"
	f.Parent = workspace
	folder = f
	return f
end

local function piece(model: Model, cls: string, size: Vector3, offset: CFrame, color: Color3, material: Enum.Material, shape: Enum.PartType?): BasePart
	local p = Instance.new(cls) :: BasePart
	p.Size = size
	p.Color = color
	p.Material = material
	p.Anchored = true
	p.CanCollide = false
	p.CanTouch = false
	p.CastShadow = false
	if shape then
		(p :: Part).Shape = shape
	end
	p:SetAttribute("Offset", offset)
	p.Parent = model
	return p
end

-- Melee drones get big glowing spikes all around, so kids can tell them apart at a glance.
local function addSpikes(model: Model, root: BasePart, sc: number, glow: Color3, isArt: boolean)
	local dirs = {
		CFrame.Angles(0, 0, 0),
		CFrame.Angles(math.rad(90), 0, 0),
		CFrame.Angles(math.rad(-90), 0, 0),
		CFrame.Angles(0, math.rad(90), 0),
		CFrame.Angles(0, math.rad(-90), 0),
		CFrame.Angles(math.rad(45), math.rad(45), 0),
		CFrame.Angles(math.rad(-45), math.rad(-45), 0),
		CFrame.Angles(math.rad(45), math.rad(-135), 0),
	}
	for i, rot in dirs do
		-- a cone made of a squashed wedge pair: simple but reads as a spike
		local off = rot * CFrame.new(0, 0, -2.6 * sc) * CFrame.Angles(math.rad(-90), 0, 0)
		local spike = Instance.new("Part")
		spike.Name = "Spike" .. i
		spike.Shape = Enum.PartType.Cylinder
		spike.Size = Vector3.new(1.8 * sc, 0.5 * sc, 0.5 * sc)
		spike.Color = glow
		spike.Material = Enum.Material.Neon
		spike.Anchored = true
		spike.CanCollide = false
		spike.CanTouch = false
		spike.CanQuery = true
		spike.CastShadow = false
		local cf = off * CFrame.Angles(0, 0, math.rad(90))
		if isArt then
			spike.CFrame = root.CFrame * cf
		else
			spike:SetAttribute("Offset", cf)
		end
		spike.Parent = model
	end
end

-- Built-in look: round armored core, a spinning-looking ring, side thrusters, a glowing eye.
-- A city defense cannon: round base, turning head and a long barrel (all built in).
local function buildCannon(tier: number): (Model, BasePart)
	local glow = TIER_COLOR[tier]
	local m = Instance.new("Model")
	local dark = Color3.fromRGB(52, 54, 62)
	local plate = if tier == 3 then Color3.fromRGB(70, 60, 92) else Color3.fromRGB(96, 100, 110)
	local core = piece(m, "Part", Vector3.new(5, 4, 5), CFrame.new(), plate, Enum.Material.Metal)
	core.Name = "Core"
	core.CanQuery = true
	piece(m, "Part", Vector3.new(3, 8, 8), CFrame.new(0, -4, 0) * CFrame.Angles(0, 0, math.rad(90)), dark, Enum.Material.Metal, Enum.PartType.Cylinder)
	piece(m, "Part", Vector3.new(1.4, 1.4, 7), CFrame.new(0, 0.6, -5.5), dark, Enum.Material.Metal).Name = "Barrel"
	piece(m, "Part", Vector3.new(1.6, 1.6, 0.4), CFrame.new(0, 0.6, -9), glow, Enum.Material.Neon).Name = "Muzzle"
	piece(m, "Part", Vector3.new(5.2, 0.5, 5.2), CFrame.new(0, 1.2, 0), glow, Enum.Material.Neon)
	m.PrimaryPart = core
	return m, core
end

local function buildModel(tier: number, kind: string?): (Model, BasePart)
	if kind == "cannon" then
		return buildCannon(tier)
	end
	local glow = TIER_COLOR[tier]
	local melee = kind == "melee"
	-- size (Ryan, Dec 15): 5% bigger per tier (T6 = 1.25x T1); bump/melee drones 15% smaller
	local sc0 = (1 + (tier - 1) * 0.05) * (if melee then 0.85 else 1)
	-- tier 4 has no art of its own yet: it borrows the tier 3 model with a gold glow
	local artTier = math.min(tier, 3)
	local meleeArt = if melee then WorldArt.clone("Drone_Melee_T" .. tier, { size = Vector3.new(4.5, 4.5, 4.5) * sc0, light = glow }) or WorldArt.clone("Drone_Melee_T" .. artTier, { size = Vector3.new(4.5, 4.5, 4.5) * sc0, light = glow }) else nil
	local art = meleeArt or WorldArt.clone("Drone_Guardian_T" .. tier, { size = Vector3.new(4.5, 3.6, 3.6) * sc0, light = glow }) or WorldArt.clone("Drone_Guardian_T" .. artTier, { size = Vector3.new(4.5, 3.6, 3.6) * sc0, light = glow })
	if art then
		local root = art.PrimaryPart :: BasePart
		-- the eye (_Light) must face the way the drone looks (-Z): imported drones came in
		-- turned round (Ryan, Dec 13: scouts shot "backwards"), so spin the art if needed
		local sum, n = Vector3.zero, 0
		for _, p in art:GetDescendants() do
			if p:IsA("BasePart") and p ~= root and string.find(string.lower(p.Name), "light") then
				sum += p.CFrame.Position
				n += 1
			end
		end
		if n > 0 and root.CFrame:PointToObjectSpace(sum / n).Z > 0.05 then
			local spin = root.CFrame * CFrame.Angles(0, math.pi, 0)
			for _, p in art:GetDescendants() do
				if p:IsA("BasePart") and p ~= root then
					p.CFrame = spin * root.CFrame:ToObjectSpace(p.CFrame)
				end
			end
		end
		if melee and not meleeArt then
			addSpikes(art, root, sc0, glow, true)
		end
		return art, root
	end
	local m = Instance.new("Model")
	local sc = sc0
	local dark = Color3.fromRGB(46, 48, 56)
	local plate = if tier >= 3 then Color3.fromRGB(60, 50, 80) elseif tier == 2 then Color3.fromRGB(90, 80, 70) else Color3.fromRGB(120, 124, 132)
	local core = piece(m, "Part", Vector3.one * 3 * sc, CFrame.new(), plate, Enum.Material.Metal, Enum.PartType.Ball)
	core.Name = "Core"
	core.CanQuery = true
	piece(m, "Part", Vector3.new(0.4, 4.4, 4.4) * sc, CFrame.Angles(0, 0, math.rad(90)), dark, Enum.Material.Metal, Enum.PartType.Cylinder)
	piece(m, "Part", Vector3.new(0.45, 4.0, 4.0) * sc, CFrame.Angles(0, 0, math.rad(90)), glow, Enum.Material.Neon, Enum.PartType.Cylinder)
	for _, sx in { -1, 1 } do
		piece(m, "Part", Vector3.new(1, 1, 2) * sc, CFrame.new(sx * 2.3 * sc, 0, 0.3), dark, Enum.Material.Metal)
		piece(m, "Part", Vector3.new(0.8, 0.8, 0.2) * sc, CFrame.new(sx * 2.3 * sc, 0, 1.35 * sc), glow, Enum.Material.Neon)
	end
	piece(m, "Part", Vector3.new(1.1, 1.1, 0.5) * sc, CFrame.new(0, 0.1, -1.35 * sc), glow, Enum.Material.Neon, Enum.PartType.Ball).Name = "Eye"
	if melee then
		addSpikes(m, core, sc, glow, false)
	else
		piece(m, "Part", Vector3.new(0.3, 0.3, 1.6) * sc, CFrame.new(0, -1.3 * sc, -1.0 * sc), dark, Enum.Material.Metal).Name = "Gun"
	end
	if tier >= 2 then
		piece(m, "Part", Vector3.new(0.3, 1.2, 1.4) * sc, CFrame.new(0, 1.7 * sc, 0.4), plate, Enum.Material.Metal)
	end
	m.PrimaryPart = core
	return m, core
end

-- Move a drone's pieces (all anchored) to a new CFrame.
local function place(d: Drone, cf: CFrame)
	if d.model.PrimaryPart and d.model.PrimaryPart.Name == "Root" then
		d.model:PivotTo(cf)
		return
	end
	for _, p in d.model:GetChildren() do
		if p:IsA("BasePart") then
			local off = p:GetAttribute("Offset")
			p.CFrame = cf * (if typeof(off) == "CFrame" then off else CFrame.new())
		end
	end
end

local function bolt(from: Vector3, to: Vector3, color: Color3)
	local len = (to - from).Magnitude
	if len < 0.5 then
		return
	end
	local p = Instance.new("Part")
	p.Name = "DroneBolt"
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Material = Enum.Material.Neon
	p.Color = color
	p.Size = Vector3.new(0.3, 0.3, len)
	p.CFrame = CFrame.lookAt(from, to) * CFrame.new(0, 0, -len / 2)
	p.Parent = workspace
	Debris:AddItem(p, 0.1)
end

local function boom(at: Vector3, color: Color3)
	local p = Instance.new("Part")
	p.Name = "DroneBoom"
	p.Shape = Enum.PartType.Ball
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Material = Enum.Material.Neon
	p.Color = color
	p.Size = Vector3.one * 4
	p.CFrame = CFrame.new(at)
	p.Parent = workspace
	pcall(function()
		game:GetService("TweenService"):Create(p, TweenInfo.new(0.35), { Size = Vector3.one * 12, Transparency = 1 }):Play()
	end)
	Debris:AddItem(p, 0.4)
end

----------------------------------------------------------------------------------------
-- Walls: drones stay in open air and only shoot what they can actually see.
----------------------------------------------------------------------------------------
local function rayParams(extra: { Instance }?): RaycastParams
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local ex: { Instance } = { getFolder() }
	for _, name in { "Loot", "Markers" } do
		local f = workspace:FindFirstChild(name)
		if f then
			table.insert(ex, f)
		end
	end
	if extra then
		for _, x in extra do
			table.insert(ex, x)
		end
	end
	params.FilterDescendantsInstances = ex
	return params
end

-- First solid thing between two points (see-through and non-solid bits like glows and
-- debris don't count), or nil when the way is clear.
local function solidHit(from: Vector3, to: Vector3, ignore: { Instance }?): RaycastResult?
	local params = rayParams(ignore)
	local origin = from
	for _ = 1, 5 do
		local dir = to - origin
		if dir.Magnitude < 0.05 then
			return nil
		end
		local hit = workspace:Raycast(origin, dir, params)
		if not hit or not hit.Instance then
			return nil
		end
		local part = hit.Instance
		-- invisible walls still count (imported wall art keeps the built-in wall as an
		-- invisible solid one; Ryan, Dec 13: drones shot through walls)
		if part:IsA("BasePart") and part.CanCollide == false and part.Name ~= "WindowPane" then
			origin = hit.Position + dir.Unit * 0.1 -- look past it
		else
			return hit
		end
	end
	return nil
end
DroneService._solidHit = solidHit

-- Is this spot free of rocks and walls (room for a drone)?
local function isClear(pos: Vector3): boolean
	local ok, parts = pcall(function()
		local op = OverlapParams.new()
		op.FilterType = Enum.RaycastFilterType.Exclude
		op.FilterDescendantsInstances = { getFolder() }
		return workspace:GetPartBoundsInRadius(pos, 4.5, op)
	end)
	if not ok or type(parts) ~= "table" then
		return true -- can't check here (tests): assume clear
	end
	for _, p in parts :: { BasePart } do
		if p.CanCollide then
			return false
		end
	end
	return true
end
DroneService._isClear = isClear

-- Real open air (Ryan, Dec 16: drones spawned in the ground or inside buildings and sat
-- still): nothing solid around it, nothing over it (not inside a building or under the
-- ground dome; terrain doesn't show up in isClear), and at least `minH` studs of air below.
local function openAir(pos: Vector3, minH: number): boolean
	if not isClear(pos) then
		return false
	end
	if solidHit(pos + Vector3.new(0, 60, 0), pos) then
		return false -- roof, floor above, or ground over us
	end
	if solidHit(pos, pos - Vector3.new(0, minH, 0)) then
		return false -- too close to the ground
	end
	return true
end
DroneService._openAir = openAir

-- An open-air spot near `want` for a drone to hover (tries around and above it).
-- minH: how much air it wants under it (low city guards a bit less).
local function clearSpot(center: Vector3, want: Vector3, minH: number?): Vector3
	local h0 = minH or 8
	if openAir(want, h0) then
		return want
	end
	for _, r in { 14, 20, 26, 34 } do
		for k = 0, 7 do
			local a = k / 8 * math.pi * 2
			for _, h in { 10, 16, 24 } do
				local p = center + Vector3.new(math.cos(a) * r, h, math.sin(a) * r)
				if openAir(p, h0) and not solidHit(center + Vector3.new(0, 6, 0), p) then
					return p
				end
			end
		end
	end
	for up = 10, 80, 10 do
		local p = want + Vector3.new(0, up, 0)
		if openAir(p, h0) then
			return p
		end
	end
	return want + Vector3.new(0, 40, 0)
end
DroneService._clearSpot = clearSpot

DroneService._players = nil :: { any }?
local function players(): { any }
	return DroneService._players or Players:GetPlayers()
end

-- Closest thing to attack: a player on foot within range, or (high-tier shooters only)
-- a piloted ship within shipRange.
local function findTarget(d: Drone): (BasePart | Model)?
	-- woken up by someone opening loot nearby: chase them for a while (on foot)
	if d.alertPlayer and d.alertUntil and clock < d.alertUntil then
		local char = d.alertPlayer.Character
		local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if hrp and hum and hum.Health > 0 and not hum.SeatPart and (hrp.CFrame.Position - d.home).Magnitude < 220 then
			return hrp
		end
	end
	if d.kind == "cannon" then
		-- cannons only shoot piloted ships flying in
		local best, bestDist = nil, D.cannonRange[d.tier]
		for _, plr in players() do
			local char = plr.Character
			local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
			local hum = char and char:FindFirstChildOfClass("Humanoid")
			if hrp and hum and hum.Health > 0 and hum.SeatPart then
				local ship = hum.SeatPart:FindFirstAncestorOfClass("Model")
				while ship and ship.Parent and ship.Parent.Name ~= "Ships" do
					ship = ship:FindFirstAncestorOfClass("Model")
				end
				local dist = (hrp.CFrame.Position - d.pos).Magnitude
				if ship and ship.Parent and dist < bestDist then
					best, bestDist = ship, dist
				end
			end
		end
		return best
	end
	local shootsShips = d.kind == "gun" and d.tier >= (D.shipMinTier or 1)
	local leash = if d.kind == "melee" then D.meleeLeash else D.leash
	local best, bestDist = nil, math.huge
	for _, plr in players() do
		local char = plr.Character
		local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if hrp and hum and hum.Health > 0 then
			if hum.SeatPart then
				-- flying: target the ship if it's close enough
				local ship = hum.SeatPart:FindFirstAncestorOfClass("Model")
				while ship and ship.Parent and ship.Parent.Name ~= "Ships" do
					ship = ship:FindFirstAncestorOfClass("Model")
				end
				local dist = (hrp.CFrame.Position - d.pos).Magnitude
				if shootsShips and ship and dist < D.shipRange and dist < bestDist then
					best, bestDist = ship, dist
				end
			else
				local dist = (hrp.CFrame.Position - d.pos).Magnitude
				if dist < D.range and dist < bestDist and (hrp.CFrame.Position - d.home).Magnitude < leash + D.range then
					best, bestDist = hrp, dist
				end
			end
		end
	end
	return best
end

local function targetPos(t: BasePart | Model): Vector3?
	if t:IsA("BasePart") then
		return if t.Parent then t.CFrame.Position else nil
	end
	local m = t :: Model
	return if m.Parent and m.PrimaryPart then m.PrimaryPart.CFrame.Position else nil
end

-- What counts as "the target" for line of sight: the whole character, or the whole ship.
local function targetRoot(t: BasePart | Model): Instance
	if t:IsA("BasePart") then
		return t.Parent or t
	end
	return t
end

-- True when nothing solid is between the drone and the target.
local function canSee(d: Drone, t: BasePart | Model, at: Vector3): boolean
	local hit = solidHit(d.pos, at, { d.model :: Instance })
	return hit == nil or hit.Instance:IsDescendantOf(targetRoot(t))
end
DroneService._canSee = canSee

local function shoot(d: Drone, t: BasePart | Model, at: Vector3): boolean
	-- no shooting through rocks or walls: hold fire until it has a clear view
	if not canSee(d, t, at) then
		return false
	end
	local eye = d.pos + (at - d.pos).Unit * 2
	pcall(Sfx.playAt, "Drone_Shot", eye, 1.2 - d.tier * 0.1)
	-- some shots miss: the bolt flies wide and does nothing (Ryan, Dec 14)
	if math.random() < (D.missChance or 0) then
		local side = (at - d.pos).Unit:Cross(Vector3.yAxis)
		if side.Magnitude < 0.1 then
			side = Vector3.xAxis
		end
		local wide = side.Unit * (if math.random() < 0.5 then -1 else 1) * (4 + math.random() * 5) + Vector3.new(0, math.random() * 4 - 2, 0)
		bolt(eye, at + wide, TIER_COLOR[d.tier])
		return true
	end
	bolt(eye, at, TIER_COLOR[d.tier])
	if t:IsA("BasePart") then
		local hum = t.Parent and t.Parent:FindFirstChildOfClass("Humanoid")
		if hum then
			hum:TakeDamage(D.footDamage[d.tier])
		end
	else
		local ship = t :: Model
		local hp = (ship:GetAttribute("Health") :: number?) or 0
		local dmg = if d.kind == "cannon" then D.cannonDamage[d.tier] else D.shipDamage[d.tier]
		ship:SetAttribute("Health", math.max(0, hp - dmg))
	end
	return true
end

-- Melee drones: a cartoon bump when they reach you (damage + a little shove).
local function bump(d: Drone, t: BasePart | Model, at: Vector3): boolean
	if not t:IsA("BasePart") or (at - d.pos).Magnitude > D.meleeReach or not canSee(d, t, at) then
		return false
	end
	local hum = t.Parent and t.Parent:FindFirstChildOfClass("Humanoid")
	if not hum then
		return false
	end
	local flat = Vector3.new(at.X - d.pos.X, 0, at.Z - d.pos.Z)
	local push = (if flat.Magnitude > 0.1 then flat.Unit else Vector3.new(0, 0, 1)) * 45 + Vector3.new(0, 25, 0)
	pcall(function()
		(t :: BasePart).AssemblyLinearVelocity += push
	end)
	local flash = Instance.new("Part")
	flash.Name = "DroneHit"
	flash.Shape = Enum.PartType.Ball
	flash.Anchored = true
	flash.CanCollide = false
	flash.CanQuery = false
	flash.CanTouch = false
	flash.Material = Enum.Material.Neon
	flash.Color = TIER_COLOR[d.tier]
	flash.Size = Vector3.one * 2.5
	flash.CFrame = CFrame.new(d.pos:Lerp(at, 0.6))
	flash.Parent = workspace
	Debris:AddItem(flash, 0.15)
	hum:TakeDamage(D.meleeDamage[d.tier])
	return true
end
DroneService._bump = bump

local spawnDrone: (Vector3, number, boolean, string?) -> Drone

local function die(d: Drone)
	if d.dead then
		return
	end
	d.dead = true
	local pos = d.pos
	boom(pos, TIER_COLOR[d.tier])
	local killerId = d.model:GetAttribute("LastHitBy")
	d.model:Destroy()
	local i = table.find(drones, d)
	if i then
		table.remove(drones, i)
	end
	if S and S.Loot then
		-- the loot box falls to the ground under the drone (Ryan, Dec 13: floating boxes were
		-- hard to grab); out in open space it stays where the drone was
		local at = pos - Vector3.new(0, 4, 0)
		local ok, hit = pcall(solidHit, pos, pos - Vector3.new(0, 400, 0), { d.model :: Instance, workspace:FindFirstChild("Ships") :: Instance })
		if ok and hit then
			at = hit.Position + Vector3.new(0, 1.5, 0)
		end
		pcall(S.Loot.drop, at, S.Loot.roll(D.loot[d.tier]))
	end
	if typeof(killerId) == "number" then
		pcall(function()
			local killer = Players:GetPlayerByUserId(killerId)
			if killer and S and S.Data then
				S.Data.addXP(killer, D.xp[d.tier])
				Remotes.event("Notify"):FireClient(killer, "Drone destroyed! It dropped loot.", "good")
			end
		end)
	end
	if d.onDead then
		task.spawn(d.onDead)
	end
	if d.respawn then
		local home, tier, kind = d.home, d.tier, d.kind
		task.delay(if kind == "cannon" then D.cannonRespawn * (1 + math.random() / 3) else D.respawn * (1 + math.random() * 0.2), function()
			spawnDrone(if kind == "cannon" then home else clearSpot(home, home, 6), tier, true, kind)
		end)
	end
end

function spawnDrone(home: Vector3, tier: number, respawn: boolean, kind: string?): Drone
	tier = math.clamp(tier, 1, 4)
	local k = if kind == "melee" or kind == "cannon" then kind :: string else "gun"
	local model, root = buildModel(tier, k)
	local name = if k == "melee" then MELEE_NAMES[tier] elseif k == "cannon" then "Defense Cannon" else NAMES[tier]
	model.Name = name
	model:SetAttribute("DroneKind", k)
	local maxHp = if k == "cannon" then D.cannonHealth[tier] else D.health[tier]
	model:SetAttribute("Health", maxHp)
	model:SetAttribute("MaxHealth", maxHp)
	model:SetAttribute("DroneTier", tier)
	for _, p in model:GetDescendants() do
		if p:IsA("BasePart") then
			p.CanQuery = true -- so lasers and blasters can hit it
		end
	end
	model:AddTag("ShipTarget")
	local d: Drone = {
		model = model,
		root = root,
		home = home,
		tier = tier,
		kind = k,
		phase = math.random() * math.pi * 2,
		pos = home,
		target = nil,
		nextShot = 0,
		nextLook = 0,
		backOff = 0,
		respawn = respawn,
		dead = false,
	}
	place(d, CFrame.new(home))
	model.Parent = getFolder()
	table.insert(drones, d)
	-- name + health bar over its head
	local gui = Instance.new("BillboardGui")
	gui.Name = "HealthGui"
	gui.Size = UDim2.fromOffset(120, 34)
	gui.StudsOffset = Vector3.new(0, 3.5 + tier * 0.4, 0)
	gui.MaxDistance = 160
	gui.AlwaysOnTop = true
	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.new(1, 0, 0, 18)
	label.Font = Enum.Font.GothamBold
	label.TextSize = 14
	label.TextColor3 = TIER_COLOR[tier]
	label.TextStrokeTransparency = 0.4
	label.Text = name
	label.Parent = gui
	local back = Instance.new("Frame")
	back.Position = UDim2.new(0.1, 0, 0, 20)
	back.Size = UDim2.new(0.8, 0, 0, 8)
	back.BackgroundColor3 = Color3.fromRGB(30, 30, 36)
	back.BorderSizePixel = 0
	back.Parent = gui
	local fill = Instance.new("Frame")
	fill.Size = UDim2.new(1, 0, 1, 0)
	fill.BackgroundColor3 = TIER_COLOR[tier]
	fill.BorderSizePixel = 0
	fill.Parent = back
	gui.Adornee = root
	gui.Parent = model
	pcall(function()
		model:GetAttributeChangedSignal("Health"):Connect(function()
			fill.Size = UDim2.new(math.clamp(((model:GetAttribute("Health") :: number?) or 0) / maxHp, 0, 1), 0, 1, 0)
			if ((model:GetAttribute("Health") :: number?) or 0) <= 0 then
				die(d)
			end
		end)
	end)
	return d
end

-- Add guards around a place. `lifetime` (seconds) removes them later (crash sites).
-- `low`: stay close to the ground (city streets: about head height).
-- Start a patrol at the street-map node nearest `center`.
local function newPatrol(route: any, center: Vector3): Patrol
	local best, bestD = 1, math.huge
	for i, p in route.nodes do
		local dd = (p - center).Magnitude
		if dd < bestD then
			best, bestD = i, dd
		end
	end
	local nb = route.links[best]
	local pt: Patrol = { route = route, pos = route.nodes[best], from = best, to = if #nb > 0 then nb[math.random(1, #nb)] else best, members = {}, waitUntil = 0 }
	table.insert(patrols, pt)
	return pt
end

local function stepPatrol(pt: Patrol, dt: number)
	local alive = false
	for _, d in pt.members do
		if not d.dead then
			alive = true
			if d.target then
				return -- the group holds its ground while someone is fighting
			end
		end
	end
	if not alive then
		local i = table.find(patrols, pt)
		if i then
			table.remove(patrols, i)
		end
		return
	end
	if clock < pt.waitUntil then
		return
	end
	local goal = pt.route.nodes[pt.to]
	local to = goal - pt.pos
	if to.Magnitude <= PATROL_SPEED * dt then
		pt.pos = goal
		-- pick the next street at random, not straight back unless it's a dead end
		local nb = pt.route.links[pt.to]
		local choices = {}
		for _, j in nb do
			if j ~= pt.from then
				table.insert(choices, j)
			end
		end
		if #choices == 0 then
			choices = nb
		end
		pt.from = pt.to
		pt.to = if #choices > 0 then choices[math.random(1, #choices)] else pt.to
		pt.waitUntil = clock + math.random(2, 6) -- look around a little at each corner
	else
		pt.pos += to.Unit * PATROL_SPEED * dt
	end
	for _, d in pt.members do
		d.home = pt.pos + (d.offset :: Vector3)
	end
end

function DroneService.guard(center: Vector3, tier: number, count: number, lifetime: number?, low: boolean?, route: any?): { Model }
	-- Lasting guard groups have a random 1-3 drones, rolled again each time the group comes
	-- back (Ryan, Dec 13: not always 2). The group returns once all of it is destroyed.
	local group = lifetime == nil
	if group then
		count = math.random(1, 3)
	end
	local out = {}
	local alive = count
	local pt = if route and #route.nodes > 0 then newPatrol(route, center) else nil
	for i = 1, count do
		local a = (i / count) * math.pi * 2
		local want = center + Vector3.new(math.cos(a) * 14, if low then 7 + (i % 2) else 11 + (i % 2) * 3, math.sin(a) * 14)
		local home = if low then clearSpot(center + Vector3.new(0, -4, 0), want, 6) else clearSpot(center, want, 8)
		guardCount += 1
		local every = D.meleeEvery or 0
		local kind = if every > 0 and guardCount % every == 0 then "melee" else "gun"
		local d = spawnDrone(home, tier, false, kind)
		table.insert(out, d.model)
		if pt then
			d.patrol = pt
			d.offset = Vector3.new(math.cos(a) * 8, 7 + (i % 2), math.sin(a) * 8)
			table.insert(pt.members, d)
		end
		if group then
			d.onDead = function()
				alive -= 1
				if alive <= 0 then
					task.delay(D.respawn * (1 + math.random() * 0.2), function()
						DroneService.guard(center, tier, count, nil, low, route)
					end)
				end
			end
		end
		if lifetime then
			task.delay(lifetime, function()
				if not d.dead then
					d.dead = true
					d.model:Destroy()
					local j = table.find(drones, d)
					if j then
						table.remove(drones, j)
					end
				end
			end)
		end
	end
	return out
end

-- One simulation step for every drone (Heartbeat calls this).
-- One drone's step. Each drone runs on its own, so one bad drone can't freeze the rest
-- (an error used to stop every drone after it, every frame: Ryan saw drones doing nothing).
local stepErrors = 0
local function stepDrone(d: Drone, dt: number)
	if d.dead or not d.model.Parent then
		return
	end
	if ((d.model:GetAttribute("Health") :: number?) or 0) <= 0 then
		die(d)
		return
	end
	d.phase += dt
	if clock >= d.nextLook then
		d.nextLook = clock + 0.5
		d.target = findTarget(d)
	end
	local tpos = if d.target then targetPos(d.target :: any) else nil
	if not tpos then
		d.target = nil
	end
	local want: Vector3
	local speed = 1.5
	if tpos and d.kind == "melee" then
		-- fly straight at the target (back off for a moment after each bump)
		speed = D.meleeSpeed[d.tier]
		local to = (tpos :: Vector3) - d.pos
		local toward = if clock < d.backOff and to.Magnitude > 0.1 then d.pos - to.Unit * 6 + Vector3.new(0, 3, 0) else (tpos :: Vector3)
		local fromHome = toward - d.home
		if fromHome.Magnitude > D.meleeLeash then
			toward = d.home + fromHome.Unit * D.meleeLeash
		end
		want = toward
	elseif tpos then
		-- close in a little, but stay near home
		local toward = d.pos + ((tpos :: Vector3) - d.pos).Unit * math.max(0, ((tpos :: Vector3) - d.pos).Magnitude - 22) * 0.5
		local fromHome = toward - d.home
		if fromHome.Magnitude > D.leash then
			toward = d.home + fromHome.Unit * D.leash
		end
		want = toward + Vector3.new(0, math.sin(d.phase * 3) * 1.5, 0)
	else
		want = d.home + Vector3.new(math.cos(d.phase * 0.4) * 8, math.sin(d.phase * 1.3) * 1.5, math.sin(d.phase * 0.4) * 8)
	end
	local nextPos = d.pos:Lerp(want, math.min(1, dt * speed))
	if d.kind == "cannon" then
		nextPos = d.home -- cannons stay put and only turn
	end
	-- don't fly into rocks or walls (look a little ahead of the move); the target itself
	-- doesn't block, so melee drones can reach it
	local step = nextPos - d.pos
	local ignore: { Instance } = { d.model :: Instance }
	if d.target then
		table.insert(ignore, targetRoot(d.target :: any))
	end
	if step.Magnitude > 0.01 and solidHit(d.pos, nextPos + step.Unit * 3, ignore) then
		nextPos = d.pos
		-- stuck against something for a while: rise out of it so it keeps moving
		d.stuck = (d.stuck or 0) + dt
		if d.kind ~= "cannon" and (d.stuck :: number) > 1.5 then
			local up = d.pos + Vector3.new(0, 1.5, 0)
			if not solidHit(d.pos, up + Vector3.new(0, 2, 0), ignore) then
				nextPos = up
				d.home += Vector3.new(0, 1.5, 0)
				if d.offset then -- patrol drones get their spot from the group
					d.offset = (d.offset :: Vector3) + Vector3.new(0, 1.5, 0)
				end
			end
		end
	else
		d.stuck = 0
	end
	d.pos = nextPos
	local look = if tpos then tpos :: Vector3 else d.pos + Vector3.new(-math.sin(d.phase * 0.4), 0, math.cos(d.phase * 0.4))
	if d.kind == "cannon" then
		look = Vector3.new(look.X, d.pos.Y, look.Z) -- turn only, the base stays level
	end
	if (look - d.pos).Magnitude > 0.1 then
		place(d, CFrame.lookAt(d.pos, look))
	end
	if tpos and d.target and clock >= d.nextShot then
		if d.kind == "melee" then
			local ok, hit = pcall(bump, d, d.target :: any, tpos :: Vector3)
			if ok and hit then
				d.nextShot = clock + D.meleeInterval
				d.backOff = clock + 0.6
			else
				d.nextShot = clock + 0.15
			end
		else
			local ok, fired = pcall(shoot, d, d.target :: any, tpos :: Vector3)
			d.nextShot = clock + (if ok and fired then D.interval[d.tier] else 0.4)
		end
	end
end

function DroneService.step(dt: number)
	clock += dt
	for _, pt in table.clone(patrols) do
		local okP, errP = pcall(stepPatrol, pt, dt)
		if not okP and stepErrors < 20 then
			stepErrors += 1
			warn("[Drones] patrol: " .. tostring(errP))
		end
	end
	for _, d in table.clone(drones) do
		local ok, err = pcall(stepDrone, d, dt)
		if not ok then
			if stepErrors < 20 then
				stepErrors += 1
				warn("[Drones] " .. tostring(d.model and d.model.Name) .. ": " .. tostring(err))
			end
			-- a drone that keeps failing (its model got broken) is removed
			d.fails = (d.fails or 0) + 1
			if (d.fails :: number) > 30 then
				d.dead = true
				pcall(function()
					d.model:Destroy()
				end)
				local j = table.find(drones, d)
				if j then
					table.remove(drones, j)
				end
			end
		else
			d.fails = 0
		end
	end
end

-- Someone opened loot at `pos`: guards whose home is near come after that player for 20 s.
function DroneService.alert(pos: Vector3, player: any): number
	local n = 0
	for _, d in drones do
		if not d.dead and (d.home - pos).Magnitude < 150 then
			d.alertPlayer = player
			d.alertUntil = clock + 20
			d.nextLook = clock
			n += 1
		end
	end
	return n
end

-- A defense cannon standing on the ground at `pos` (shoots incoming ships, respawns).
-- `pool` (big cities): rooftop spots to come back on. A destroyed cannon returns after
-- 15-20 min on a random free rooftop, and 1 time in 3 two come back (up to pool.max at once).
function DroneService.cannon(pos: Vector3, tier: number, pool: any?): Model
	local d = spawnDrone(pos + Vector3.new(0, 4.5, 0), tier, pool == nil, "cannon")
	if pool then
		pool.alive += 1
		pool.used[pos] = true
		d.onDead = function()
			pool.alive -= 1
			pool.used[pos] = nil
			task.delay(D.cannonRespawn * (1 + math.random() / 3), function()
				local n = if math.random() < 1 / 3 then 2 else 1
				for _ = 1, n do
					if pool.alive >= pool.max then
						break
					end
					local free = {}
					for _, p in pool.spots do
						if not pool.used[p] then
							table.insert(free, p)
						end
					end
					if #free == 0 then
						break
					end
					pcall(DroneService.cannon, free[math.random(1, #free)], tier, pool)
				end
			end)
		end
	end
	return d.model
end

-- for tests: the city patrols
function DroneService.patrols(): { any }
	return patrols
end

function DroneService.count(): number
	return #drones
end

function DroneService.init(services: any)
	S = services
	-- guards for every loot place the places service listed
	for _, g in (S.POI and S.POI.guards) or {} do
		Util.breathe()
		local ok, err = pcall(DroneService.guard, g.pos, g.tier, g.count, nil, g.low, g.route)
		if not ok then
			warn("[Drones] guard failed: " .. tostring(err))
		end
	end
	for _, c in (S.POI and S.POI.cannons) or {} do
		Util.breathe()
		pcall(DroneService.cannon, c.pos, c.tier, c.pool)
	end
	pcall(function()
		RunService.Heartbeat:Connect(function(dt: number)
			local ok, err = pcall(DroneService.step, dt)
			if not ok then
				warn("[Drones] " .. tostring(err))
			end
		end)
	end)
end

DroneService._drones = drones
DroneService._die = die

return DroneService
