--!strict
-- Loot areas around the world and crash-site events.
--
-- Areas (always there, crates refill over time):
--   * Derelict wrecks floating in the asteroid belt
--   * Rundown outpost on the grey moon
--   * Crystal cave on the red moon (on foot only: ships don't fit)
--   * Alien ruins on the blue moon
--   * Five outer planets around Mars, each locked until a player level (Game.Planets):
--     Ember (lava camp + cave), Frostara (ice caves), Verdan (jungle ruins), Crystalis
--     (crystal fields) and the gas giant Jovia (floating sky rigs)
--   * A frozen wreck on the ice moon
-- Crystal deposits in caves and ruins can be mined (hold "Mine") and regrow.
--
-- Events: every few minutes a ship crashes somewhere in the belt. Everyone is told, the site
-- shows on the compass, and the first to grab its legendary cache wins the big loot.
--
-- Every place and event gets a marker part in workspace.Markers (attributes MarkerText,
-- MarkerColor, MarkerKind) that the client compass shows.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")
local Game = require(Config:WaitForChild("Game"))
local CargoGrid = require(Shared:WaitForChild("CargoGrid"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local WorldArt = require(Shared:WaitForChild("WorldArt"))
local Util = require(Shared:WaitForChild("Util"))
local Gear = require(Config:WaitForChild("Gear"))

local POIService = {}

local S: any
local rng = Random.new()
local folder: Folder
local markers: Folder

local ROCK = Color3.fromRGB(96, 88, 84)
local DARK = Color3.fromRGB(40, 42, 48)
local METAL = Color3.fromRGB(110, 118, 128)
local RUST = Color3.fromRGB(140, 86, 52)

-- Imported art (see docs/WORLD_ART.md for names and sizes): the first imported name in
-- `names` replaces the built-in look of `hide` (they stay as invisible collisions).
local function skin(parent: Instance, names: { string }, cf: CFrame, size: Vector3, hide: { BasePart }, main: Color3?): Model?
	local name = WorldArt.pick(names)
	if not name then
		return nil
	end
	local ok, art = pcall(WorldArt.skin, parent, name, cf, size, hide, nil, nil, main)
	return if ok then art else nil
end
-- Same, but the art is solid and the built-in pieces stop colliding (rocks).
local function rockArt(parent: Instance, names: { string }, cf: CFrame, size: Vector3, hide: { BasePart }, main: Color3?): Model?
	local name = WorldArt.pick(names)
	if not name then
		return nil
	end
	local ok, art = pcall(WorldArt.replace, parent, name, cf, size, hide, main)
	return if ok then art else nil
end
POIService._skin = skin

-- Guardian drone groups the drone service spawns: { pos, tier, count }.
POIService.guards = {} :: { { pos: Vector3, tier: number, count: number, low: boolean?, route: any? } }
-- `low`: patrol close to the ground (city streets) instead of hovering up high.
-- `route`: { nodes = { Vector3 }, links = { { number } } } street map the group wanders along
local function guards(pos: Vector3, tier: number, count: number, low: boolean?, route: any?)
	table.insert(POIService.guards, { pos = pos, tier = tier, count = count, low = low, route = route })
end
-- city defense cannons that shoot incoming ships (DroneService builds them)
POIService.cannons = {} :: { { pos: Vector3, tier: number, pool: any? } }
POIService.megaAngle = {} :: { [string]: number }
POIService.marsRing = { 1, 2, 3, 4, 5, 6 } :: { number }

-- Places (moons and planet) shared with WorldService: center, size, name.
POIService.BODIES = ({
	outpostMoon = { pos = Vector3.new(1900, 700, -400), size = 300, color = Color3.fromRGB(170, 170, 185), name = "Grey Moon" },
	caveMoon = { pos = Vector3.new(-1700, 520, 1300), size = 220, color = Color3.fromRGB(190, 120, 90), name = "Red Moon" },
	ruinsMoon = { pos = Vector3.new(-500, 950, -2000), size = 260, color = Color3.fromRGB(120, 140, 200), name = "Blue Moon" },
	iceMoon = { pos = Vector3.new(2300, 1150, 1500), size = 200, color = Color3.fromRGB(200, 230, 245), name = "Ice Moon" },
} :: any) :: { [string]: any }
-- the five outer planets sit at fixed spots around Mars (Game.Planets)
for _, p in Game.Planets do
	POIService.BODIES[p.key] = { pos = Game.planetPos(p), size = p.size, color = Color3.fromHex(p.color), name = p.name, planet = p }
end

-- Planets with a big city: the city covers the middle of the top, and the planet's own places
-- (landing pad, towns, Mars sites) sit at these spots round it (city's own x/z, studs).
local RING_SPOTS = { Vector2.new(440, -220), Vector2.new(440, 220), Vector2.new(-440, -220), Vector2.new(-440, 220), Vector2.new(0, 515), Vector2.new(0, -515) }
local function megaOn(planetKey: string): any?
	for _, c in Game.MegaCities do
		if c.planet == planetKey then
			return c
		end
	end
	return nil
end
-- World x, z of ring spot `i` on a planet with a big city (nil if it has none).
function POIService.ringSpot(planetKey: string, i: number): (number?, number?)
	local c = megaOn(planetKey)
	if not c then
		return nil, nil
	end
	local a = (POIService.megaAngle or {})[c.key] or 0
	local center = if planetKey == "mars" then Vector3.zero else POIService.BODIES[planetKey].pos
	local p = (CFrame.new(center.X, 0, center.Z) * CFrame.Angles(0, a, 0)) * Vector3.new(RING_SPOTS[i].X, 0, RING_SPOTS[i].Y)
	return p.X, p.Z
end
-- A place beside a big city faces away from it, so its cave or hill never pokes into the
-- streets (Ryan, Dec 13). Elsewhere it keeps its random turn.
local function awayFromCity(planetKey: string, top: Vector3, yaw: number): CFrame
	local c = megaOn(planetKey)
	if not c then
		return CFrame.new(top) * CFrame.Angles(0, yaw, 0)
	end
	local center = if planetKey == "mars" then Vector3.zero else POIService.BODIES[planetKey].pos
	local out = Vector3.new(top.X - center.X, 0, top.Z - center.Z)
	if out.Magnitude < 1 then
		return CFrame.new(top) * CFrame.Angles(0, yaw, 0)
	end
	return CFrame.lookAt(top, top + out.Unit)
end

-- Every server gets its own map (Ryan, Dec 12): moons sit at a random spot on their orbit,
-- Mars places land on random plateaus, belt wrecks drift to random angles, and each place is
-- turned a random way (its crates, deposits and guards turn with it). Crate contents roll
-- fresh every refill. Runs when this module loads, before the world is built.
POIService.layoutSeed = rng:NextInteger(1, 2 ^ 30)
function POIService.shuffleLayout(seed: number)
	local r = Random.new(seed)
	-- moons: same distance and height, random angle, never too close to each other or to
	-- the planets (which stay put)
	local placed: { any } = {}
	for _, p in Game.Planets do
		table.insert(placed, POIService.BODIES[p.key])
	end
	local order = { "outpostMoon", "caveMoon", "ruinsMoon", "iceMoon" }
	for _, key in order do
		local b = POIService.BODIES[key]
		local base = b.basePos or b.pos
		b.basePos = base
		local radius = Vector2.new(base.X, base.Z).Magnitude
		local best, bestGap = base, -math.huge
		for _ = 1, 40 do
			local a = r:NextNumber(0, math.pi * 2)
			local pos = Vector3.new(math.cos(a) * radius, base.Y, math.sin(a) * radius)
			local gap = math.huge
			for _, o in placed do
				gap = math.min(gap, (pos - o.pos).Magnitude - (b.size + o.size) / 2)
			end
			if gap > 500 then
				best = pos
				break
			elseif gap > bestGap then
				best, bestGap = pos, gap
			end
		end
		b.pos = best
		table.insert(placed, b)
	end
	-- Mars places: 3 plateaus spread around the planet top, each a random distance out
	local W = Game.World :: any
	W.marsSitesBase = W.marsSitesBase or table.clone(W.marsSites)
	-- big cities cover the middle of their planet's top, turned a random way; on Mars the
	-- three places and two towns sit round Neo Harbor
	POIService.megaAngle = {}
	for _, c in Game.MegaCities do
		POIService.megaAngle[c.key] = r:NextNumber(0, math.pi * 2)
	end
	local order = { 1, 2, 3, 4, 5, 6 }
	for i = #order, 2, -1 do
		local j = r:NextInteger(1, i)
		order[i], order[j] = order[j], order[i]
	end
	POIService.marsRing = order -- sites take ring spots 1-3 of this order, towns 4-5
	local sites = {}
	for i, s in W.marsSitesBase do
		local x, z = POIService.ringSpot("mars", order[i])
		sites[i] = { math.floor(x or 0), math.floor(z or 0), s[3] }
	end
	W.marsSites = sites
	-- belt wrecks: two random angles at least ~90 degrees apart; each place turns a random way
	local w1 = r:NextNumber(0, math.pi * 2)
	POIService.beltAngles = { w1, w1 + r:NextNumber(1.6, math.pi * 2 - 1.6) }
	POIService.yaw = {}
	for _, k in { "outpost", "cave", "ruins", "ember", "ice", "marsOutpost", "marsWreck", "marsCave" } do
		POIService.yaw[k] = r:NextNumber(0, math.pi * 2)
	end
	-- which 2 of the ruins' 5 crystal spots grow crystals this server
	POIService.ruinsDeposits = {} :: { number }
	local pool = { 1, 2, 3, 4, 5 }
	for _ = 1, 2 do
		table.insert(POIService.ruinsDeposits, table.remove(pool, r:NextInteger(1, #pool)) :: number)
	end
end
POIService.shuffleLayout(POIService.layoutSeed)
POIService._world = Game.World

local function part(parent: Instance, props: { [string]: any }): BasePart
	local className = props.ClassName or "Part"
	local p = Instance.new(className) :: BasePart
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	for k, v in props do
		if k ~= "ClassName" then
			(p :: any)[k] = v
		end
	end
	p.Parent = parent
	return p
end

local function marker(pos: Vector3, text: string, color: Color3, kind: string): BasePart
	local m = part(markers, {
		Name = text,
		Size = Vector3.new(1, 1, 1),
		Position = pos,
		Transparency = 1,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
	})
	m:SetAttribute("MarkerText", text)
	m:SetAttribute("MarkerColor", color)
	m:SetAttribute("MarkerKind", kind)
	return m
end

-- Where a crate sits: on the solid floor just below `pos` (spots are given at floor level).
-- Looks down from just above the spot, so roofs, hulls and the cave hill never catch it, and
-- skips art, invisible and non-solid parts so crates don't float (Ryan's live test, Dec 12).
local function groundSpot(pos: Vector3, within: Instance, from: number?): CFrame
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	-- the place itself, plus terrain (the flattened planet tops are terrain: Ryan, Dec 13,
	-- found chests under the ground)
	params.FilterDescendantsInstances = { within, workspace.Terrain }
	local start = pos + Vector3.new(0, from or 3, 0)
	for _ = 1, 8 do
		local hit = workspace:Raycast(start, Vector3.new(0, -60, 0), params)
		if not hit then
			break
		end
		local p = hit.Instance
		if not p or (p:IsA("BasePart") and p.CanCollide and p.Transparency < 1) then
			return CFrame.new(hit.Position + Vector3.new(0, 1.3, 0))
		end
		start = hit.Position - Vector3.new(0, 0.05, 0)
	end
	return CFrame.new(pos + Vector3.new(0, 1.3, 0))
end

-- Flat landing disc on top of a round body. Returns the top center (ground level).
local plateauFn: (Instance, any, number, number, number, Color3, Color3?) -> Vector3
local function pad(parent: Instance, body: any, diameter: number, color: Color3): Vector3
	-- a planet with a big city: its landing pad sits beside the city on a level rock table
	-- (two lines on purpose: an if-expression keeps only the first of ringSpot's two values,
	-- which put Frostara's pad and cave in the middle of Iron Bay)
	local rx, rz = nil, nil
	if body.planet then
		rx, rz = POIService.ringSpot(body.planet.key, 1)
	end
	if rx and rz then
		return plateauFn(parent, body, rx, rz, diameter + 10, color)
	end
	local top = body.pos + Vector3.new(0, body.size / 2, 0)
	local disc = part(parent, {
		Name = "Pad",
		Size = Vector3.new(6, diameter, diameter),
		CFrame = CFrame.new(top - Vector3.new(0, 1.5, 0)) * CFrame.Angles(0, 0, math.rad(90)),
		Color = color,
		Material = Enum.Material.Slate,
	})
	;(disc :: Part).Shape = Enum.PartType.Cylinder
	return top + Vector3.new(0, 1.5, 0)
end

local function body(parent: Instance, b: any)
	local p = part(parent, {
		Name = b.name,
		Size = Vector3.one * b.size,
		Position = b.pos,
		Color = b.color,
		Material = if b.size > 600 then Enum.Material.Basalt else Enum.Material.Slate,
	})
	;(p :: Part).Shape = Enum.PartType.Ball
end

----------------------------------------------------------------------------------------
-- Crystal deposits (mine for crystal shards; they regrow)
----------------------------------------------------------------------------------------
local function deposit(parent: Instance, cf: CFrame)
	local m = Instance.new("Model")
	m.Name = "CrystalDeposit"
	local tier = Game.depositTier(cf.Position, rng:NextNumber())
	local T = Game.Deposits[tier]
	m:SetAttribute("Tier", tier)
	local colors = { Color3.fromHex(T.colors[1]), Color3.fromHex(T.colors[2]) }
	local crystals: { BasePart } = {}
	local base = part(m, { Name = "Base", Size = Vector3.new(4, 1.2, 4), CFrame = cf, Color = DARK, Material = Enum.Material.Basalt })
	local artGlow: { BasePart } = {}
	for i = 1, 4 do
		local c = part(m, {
			ClassName = "WedgePart",
			Name = "Crystal",
			Size = Vector3.new(1.2, rng:NextNumber(2.5, 4.5), 1.6),
			CFrame = cf * CFrame.new(rng:NextNumber(-1.2, 1.2), 2, rng:NextNumber(-1.2, 1.2)) * CFrame.Angles(rng:NextNumber(-0.3, 0.3), rng:NextNumber(0, 6.2), rng:NextNumber(-0.3, 0.3)),
			Color = colors[(i % 2) + 1],
			Material = Enum.Material.Neon,
			CanCollide = false,
		})
		table.insert(crystals, c)
	end
	local hideAll = table.clone(crystals)
	table.insert(hideAll, base)
	local art = skin(m, { "POI_CrystalCluster" }, cf * CFrame.new(0, 1.9, 0), Vector3.new(4, 5, 4), hideAll)
	if art then
		-- imported art: tint its glowing bits to the tier colour
		for _, d in art:GetDescendants() do
			if d:IsA("BasePart") and d.Name:lower():find("_light") then
				d.Color = colors[1]
			end
		end
	end
	if art then
		crystals = {}
		for _, d in art:GetDescendants() do
			if d:IsA("BasePart") and d.Name:lower():find("_light") then
				table.insert(artGlow, d)
			end
		end
	end
	local light = Instance.new("PointLight")
	light.Color = colors[1]
	light.Range = 14
	light.Brightness = 2
	light.Parent = base
	local pp = Instance.new("ProximityPrompt")
	pp.ActionText = "Mine"
	local title = "Tier " .. tier .. " Crystal Deposit"
	pp.ObjectText = title
	local A = Game.Areas
	pp.HoldDuration = A.depositHold
	pp.MaxActivationDistance = 12
	pp.RequiresLineOfSight = false
	pp.Parent = base
	-- how many cracks it takes is rolled fresh each time (Ryan, Dec 14): usual -1 to +2
	local function rollNeed(): number
		return math.max(2, T.hits + rng:NextInteger(-1, 2))
	end
	local hits, lastHit, need = 0, 0, rollNeed()
	local function setText()
		pp.ObjectText = if hits > 0 then title .. " (cracked " .. hits .. "x)" else title
	end
	pp.Triggered:Connect(function(player: Player)
		local data = S.Data.get(player)
		if not data or not pp.Enabled then
			return
		end
		local locked = Game.lockedPlanetAt(base.CFrame.Position, data.level or 1)
		if locked then
			Remotes.event("Notify"):FireClient(player, "Reach level " .. locked.level .. " to mine on " .. locked.name .. "!", "bad")
			return
		end
		local best = math.max(Gear.tier(data.gear, "blaster"), Gear.tier(data.gear, "scatter"), Gear.tier(data.gear, "sword"))
		if best < tier then
			Remotes.event("Notify"):FireClient(player, "Too hard! You need a Tier " .. tier .. " weapon (Blaster, Scatter or Sword). Upgrade one at your Armory.", "bad")
			return
		end
		if os.clock() - lastHit > A.depositForget then
			hits = 0
			need = rollNeed()
		end
		hits += 1
		lastHit = os.clock()
		if hits < need then
			setText()
			Remotes.event("Notify"):FireClient(player, if need - hits == 1 then "Crack! It's about to break..." else "Crack! Keep mining.", "info")
			return
		end
		hits = 0
		need = rollNeed()
		setText()
		local n = T.shards + (if rng:NextNumber() < T.bonus then 1 else 0)
		local jackpot = rng:NextNumber() < Game.DepositJackpot.chance
		if jackpot then
			n = T.shards * Game.DepositJackpot.mult
		end
		local added = CargoGrid.add(data.backpack, S.Data.backpackRows(data), "crystal_shard", n)
		if added == 0 then
			Remotes.event("Notify"):FireClient(player, "Your bag is full!", "bad")
			return
		end
		Remotes.event("Notify"):FireClient(player, (if jackpot then "JACKPOT! The deposit burst open: +" else "+") .. added .. " Crystal Shard" .. (if added == 1 then "" else "s"), "good")
		S.Data.addXP(player, 15 * (tier - 1))
		S.Data.push(player)
		pp.Enabled = false
		light.Enabled = false
		for _, c in crystals do
			c.Transparency = 1
		end
		for _, c in artGlow do
			c.Transparency = 1
		end
		task.delay(T.respawn, function()
			pp.Enabled = true
			light.Enabled = true
			for _, c in crystals do
				c.Transparency = 0
			end
			for _, c in artGlow do
				c.Transparency = 0
			end
		end)
	end)
	m.Parent = parent
end

----------------------------------------------------------------------------------------
-- Building blocks
----------------------------------------------------------------------------------------

-- A broken ship hull lying at `cf` (ground level). Returns spots for crates around it.
local function wreck(parent: Instance, cf: CFrame, scale: number, burning: boolean, art: string?): { Vector3 }
	local m = Instance.new("Model")
	m.Name = "Wreck"
	local tilt = cf * CFrame.Angles(math.rad(8), 0, math.rad(-12))
	local hullParts: { BasePart } = {}
	local function keep(p: BasePart): BasePart
		table.insert(hullParts, p)
		return p
	end
	keep(part(m, { Name = "Hull", Size = Vector3.new(10, 6, 30) * scale, CFrame = tilt * CFrame.new(0, 3 * scale, 0), Color = METAL, Material = Enum.Material.Metal }))
	keep(part(m, { ClassName = "WedgePart", Name = "Nose", Size = Vector3.new(10, 6, 10) * scale, CFrame = tilt * CFrame.new(0, 3 * scale, -20 * scale), Color = METAL, Material = Enum.Material.Metal }))
	keep(part(m, { Name = "Stripe", Size = Vector3.new(10.2, 1, 22) * scale, CFrame = tilt * CFrame.new(0, 4.5 * scale, 2 * scale), Color = RUST, Material = Enum.Material.CorrodedMetal }))
	keep(part(m, { Name = "Canopy", Size = Vector3.new(7, 3, 6) * scale, CFrame = tilt * CFrame.new(0, 7 * scale, -10 * scale), Color = Color3.fromRGB(60, 120, 150), Material = Enum.Material.Glass, Transparency = 0.4 }))
	keep(part(m, { Name = "Wing", Size = Vector3.new(16, 1, 9) * scale, CFrame = tilt * CFrame.new(-12 * scale, 2 * scale, 4 * scale) * CFrame.Angles(0, 0, math.rad(-18)), Color = DARK, Material = Enum.Material.Metal }))
	keep(part(m, { Name = "BrokenWing", Size = Vector3.new(9, 1, 8) * scale, CFrame = cf * CFrame.new(18 * scale, 0.6 * scale, 10 * scale) * CFrame.Angles(math.rad(10), math.rad(30), math.rad(70)), Color = DARK, Material = Enum.Material.Metal }))
	for _, sx in { -2.5, 2.5 } do
		local e = keep(part(m, { Name = "Engine", Size = Vector3.new(8, 4.2, 4.2) * scale, CFrame = tilt * CFrame.new(sx * scale, 3 * scale, 17 * scale) * CFrame.Angles(0, math.rad(90), 0), Color = DARK, Material = Enum.Material.Metal }))
		;(e :: Part).Shape = Enum.PartType.Cylinder
	end
	-- debris
	for _ = 1, 6 do
		part(m, {
			Name = "Debris",
			Size = Vector3.new(rng:NextNumber(1, 3), rng:NextNumber(0.4, 1.2), rng:NextNumber(1, 4)) * scale,
			CFrame = cf * CFrame.new(rng:NextNumber(-16, 16) * scale, 0.4, rng:NextNumber(-20, 24) * scale) * CFrame.Angles(rng:NextNumber(-0.5, 0.5), rng:NextNumber(0, 6), rng:NextNumber(-0.5, 0.5)),
			Color = if rng:NextNumber() < 0.5 then METAL else RUST,
			Material = Enum.Material.Metal,
			CanCollide = false,
		})
	end
	-- the imported wreck is the solid thing (Ryan walked through the freighter's body)
	local wart = rockArt(m, { art or "POI_Wreck_Fighter", "POI_Wreck_Fighter" }, cf * CFrame.new(1 * scale, 6 * scale, -1.5 * scale), Vector3.new(44, 12, 48) * scale, hullParts)
	if wart then
		-- the imported wrecks come in plain gray: give each one a worn paint job (a ship
		-- color, a faded stripe, scorched trim), different every time (Ryan, Dec 16)
		local hulls = { Color3.fromRGB(150, 155, 162), Color3.fromRGB(60, 78, 110), Color3.fromRGB(96, 104, 70), Color3.fromRGB(130, 52, 44), Color3.fromRGB(200, 196, 184), Color3.fromRGB(70, 74, 82) }
		local stripes = { Color3.fromRGB(220, 130, 40), Color3.fromRGB(230, 190, 60), Color3.fromRGB(200, 60, 50), Color3.fromRGB(70, 150, 200) }
		local scorch = Color3.fromRGB(38, 34, 32)
		WorldArt.paint(wart, {
			main = hulls[rng:NextInteger(1, #hulls)]:Lerp(scorch, rng:NextNumber(0.1, 0.3)),
			accent = stripes[rng:NextInteger(1, #stripes)]:Lerp(scorch, 0.25),
			trim = scorch,
		})
	end
	if burning then
		local hull = m:FindFirstChild("Hull") :: BasePart
		local fire = Instance.new("Fire")
		fire.Size = 12
		fire.Heat = 12
		fire.Parent = hull
		local smoke = Instance.new("Smoke")
		smoke.RiseVelocity = 12
		smoke.Size = 6
		smoke.Opacity = 0.25
		smoke.Parent = hull
	end
	m.Parent = parent
	-- crates sit around the wreck, outside the imported model's footprint (44 x 48)
	return {
		(cf * CFrame.new(-26 * scale, 0, -8 * scale)).Position,
		(cf * CFrame.new(27 * scale, 0, 0)).Position,
		(cf * CFrame.new(-24 * scale, 0, 20 * scale)).Position,
		(cf * CFrame.new(25 * scale, 0, 22 * scale)).Position,
	}
end

-- Floating rock slab in space for a wreck to sit on. Returns its top-center (ground level).
local function slab(parent: Instance, center: Vector3, size: number): Vector3
	local m = Instance.new("Model")
	m.Name = "Slab"
	local topPart = part(m, { Name = "Top", Size = Vector3.new(size, 4, size * 1.2), CFrame = CFrame.new(center) * CFrame.Angles(0, rng:NextNumber(0, 6), 0), Color = ROCK, Material = Enum.Material.Basalt })
	local pieces = { topPart }
	for _ = 1, 3 do
		table.insert(pieces, part(m, {
			Name = "Rock",
			Size = Vector3.new(size * rng:NextNumber(0.4, 0.7), size * rng:NextNumber(0.25, 0.45), size * rng:NextNumber(0.4, 0.7)),
			CFrame = CFrame.new(center + Vector3.new(rng:NextNumber(-size * 0.2, size * 0.2), -size * 0.18, rng:NextNumber(-size * 0.2, size * 0.2))) * CFrame.Angles(rng:NextNumber(-0.4, 0.4), rng:NextNumber(0, 6), rng:NextNumber(-0.4, 0.4)),
			Color = ROCK,
			Material = Enum.Material.Slate,
		}))
	end
	-- imported floating rock: flat top at the same height as the built-in one
	local h = 2 + size * 0.4
	skin(m, { "Rock_Slab" }, topPart.CFrame * CFrame.new(0, 2 - h / 2, 0), Vector3.new(size * 1.1, h, size * 1.3), pieces, ROCK)
	m.Parent = parent
	return center + Vector3.new(0, 2, 0)
end

local hutCount = 0
local function hut(parent: Instance, cf: CFrame, w: number, d: number, color: Color3)
	local h = 9
	-- back + sides, open front facing -Z
	local parts = {
		part(parent, { Name = "Wall", Size = Vector3.new(w, h, 1), CFrame = cf * CFrame.new(0, h / 2, d / 2), Color = color, Material = Enum.Material.CorrodedMetal }),
		part(parent, { Name = "Wall", Size = Vector3.new(1, h, d), CFrame = cf * CFrame.new(-w / 2, h / 2, 0), Color = color, Material = Enum.Material.CorrodedMetal }),
		part(parent, { Name = "Wall", Size = Vector3.new(1, h, d), CFrame = cf * CFrame.new(w / 2, h / 2, 0), Color = color, Material = Enum.Material.CorrodedMetal }),
		part(parent, { Name = "Roof", Size = Vector3.new(w + 2, 1, d + 2), CFrame = cf * CFrame.new(0, h + 0.5, 0) * CFrame.Angles(math.rad(-6), 0, 0), Color = RUST, Material = Enum.Material.CorrodedMetal }),
		part(parent, { Name = "Lamp", Size = Vector3.new(w * 0.6, 0.3, 0.3), CFrame = cf * CFrame.new(0, h - 0.6, -d / 2 + 0.6), Color = Color3.fromRGB(255, 190, 90), Material = Enum.Material.Neon, CanCollide = false }),
	}
	hutCount += 1
	local v = (hutCount - 1) % 3 + 1
	local art = skin(parent, { "POI_Hut_" .. v, "POI_Hut_1" }, cf * CFrame.new(0, 5.25, 0), Vector3.new(w + 2, 10.5, d + 2), parts, color)
	if art then
		-- turn the art so its doorway lamp (Light) is on the open side, -Z (Ryan, Dec 14: huts
		-- were backwards and the hidden back wall trapped him)
		pcall(WorldArt.face, art, "light", cf * CFrame.new(0, 5.25, 0), Vector3.new(0, 0, -1))
	end
end

-- Top of the POI_CaveHill shell (both looks match within 2 studs), rows from the front
-- (z = 6) to the back (z = 70), columns x = -36 ... 36, heights above the entrance floor.
local CAVE_HILL_TOP = {
	{ 13, 23, 25, 26, 26, 26, 26, 25, 23, 13 },
	{ 15, 27, 30, 31, 31, 31, 31, 29, 27, 16 },
	{ 15, 28, 32, 33, 34, 34, 33, 32, 28, 16 },
	{ 15, 28, 32, 34, 34, 34, 34, 32, 28, 16 },
	{ 15, 27, 32, 34, 34, 34, 34, 32, 29, 16 },
	{ 15, 27, 32, 34, 34, 34, 34, 32, 28, 16 },
	{ 15, 27, 31, 32, 32, 32, 32, 31, 28, 16 },
	{ 15, 25, 29, 28, 28, 28, 28, 28, 25, 17 },
	{ 0, 10, 10, 10, 10, 10, 10, 10, 10, 0 },
}

-- Cave: a rocky hill with a narrow tunnel (people fit, ships don't) into a dark chamber.
-- `cf` = entrance at ground level, tunnel runs toward +Z. Returns inside spots + deposit spots.
POIService.caveSpots = {} :: { Vector3 }
local function cave(parent: Instance, cf: CFrame, mars: boolean?): ({ Vector3 }, { CFrame })
	table.insert(POIService.caveSpots, cf.Position)
	local m = Instance.new("Model")
	m.Name = "Cave"
	local W, H, L = 7, 9, 26 -- tunnel
	local CW, CH, CL = 34, 16, 30 -- chamber
	local rock = Color3.fromRGB(80, 66, 60)
	local function wall(size: Vector3, offset: CFrame)
		part(m, { Name = "CaveRock", Size = size, CFrame = cf * offset, Color = rock, Material = Enum.Material.Slate })
	end
	-- floor
	wall(Vector3.new(CW + 4, 2, L + CL + 4), CFrame.new(0, -1, (L + CL) / 2))
	-- tunnel walls + ceiling
	wall(Vector3.new(6, H, L), CFrame.new(-(W / 2 + 3), H / 2, L / 2))
	wall(Vector3.new(6, H, L), CFrame.new(W / 2 + 3, H / 2, L / 2))
	wall(Vector3.new(W + 12, 6, L), CFrame.new(0, H + 3, L / 2))
	-- chamber walls + ceiling
	wall(Vector3.new(6, CH, CL), CFrame.new(-(CW / 2 + 3), CH / 2, L + CL / 2))
	wall(Vector3.new(6, CH, CL), CFrame.new(CW / 2 + 3, CH / 2, L + CL / 2))
	wall(Vector3.new(CW + 12, CH, 6), CFrame.new(0, CH / 2, L + CL + 3))
	wall(Vector3.new((CW - W) / 2, CH, 6), CFrame.new(-(W / 2 + (CW - W) / 4), CH / 2, L + 3))
	wall(Vector3.new((CW - W) / 2, CH, 6), CFrame.new(W / 2 + (CW - W) / 4, CH / 2, L + 3))
	wall(Vector3.new(CW + 12, 6, CL + 6), CFrame.new(0, CH + 3, L + CL / 2))
	-- outside: lumpy hill so it reads as a cave
	local hills: { BasePart } = {}
	for i = 1, 7 do
		table.insert(hills, part(m, {
			Name = "Hill",
			Size = Vector3.new(rng:NextNumber(18, 30), rng:NextNumber(12, 22), rng:NextNumber(18, 30)),
			CFrame = cf * CFrame.new(rng:NextNumber(-24, 24), CH + 9 + rng:NextNumber(0, 6), L + rng:NextNumber(-6, CL)) * CFrame.Angles(rng:NextNumber(-0.3, 0.3), rng:NextNumber(0, 6), rng:NextNumber(-0.3, 0.3)),
			Color = rock,
			Material = Enum.Material.Rock,
		}))
		if i <= 2 then
			table.insert(hills, part(m, {
				Name = "Hill",
				Size = Vector3.new(14, 14, 10),
				CFrame = cf * CFrame.new((i == 1 and -1 or 1) * (W / 2 + 8), 6, 2) * CFrame.Angles(0, rng:NextNumber(-0.4, 0.4), 0),
				Color = rock,
				Material = Enum.Material.Rock,
			}))
		end
	end
	-- imported hill shell over the tunnel (the tunnel and chamber walls stay as built)
	-- The shell is hollow and never solid; the hidden lumps stop colliding too, so the only
	-- walls are the tunnel and room above. The mouth (its glowing bits) is turned to the entrance.
	local hillCF = cf * CFrame.new(0, 17, 34)
	local hillArt = skin(m, if mars then { "POI_CaveHill_Mars", "POI_CaveHill" } else { "POI_CaveHill" }, hillCF, Vector3.new(80, 34, 74), hills, if mars then Color3.fromRGB(176, 88, 54) else rock)
	if hillArt then
		pcall(WorldArt.face, hillArt, "light", hillCF, Vector3.new(0, 0, -1))
		for _, h in hills do
			h.CanCollide = false
			h.CanQuery = false
		end
		-- the shell isn't solid, so invisible blocks follow its outside (sampled from the
		-- POI_CaveHill models, 8-stud cells): you can stand on the hill and can't walk into it.
		-- Over the tunnel and room the blocks start on their roofs, so the inside stays open.
		local shellCF = hillCF * CFrame.new(0, -17, -34) -- back to the entrance, ground level
		for row, heights in CAVE_HILL_TOP do
			local z = -2 + row * 8 -- cell centres z = 6 ... 70
			for col, h in heights do
				local x = -44 + col * 8 -- cell centres x = -36 ... 36
				local bottom = 0
				if z - 4 < L + CL + 6 and math.abs(x) - 4 < CW / 2 + 6 and z + 4 > L then
					bottom = CH + 6 -- above the room
				elseif z - 4 < L and math.abs(x) - 4 < W / 2 + 6 then
					bottom = H + 6 -- above the tunnel
				end
				local top = h - 0.6
				if top - bottom > 1 then
					part(m, {
						Name = "HillCollider",
						Size = Vector3.new(8, top - bottom, 8),
						CFrame = shellCF * CFrame.new(x, (top + bottom) / 2, z),
						Transparency = 1,
						Color = rock,
						CanTouch = false,
					})
				end
			end
		end
	end
	-- glowing mushrooms along the tunnel so it isn't pitch black
	for z = 6, L - 2, 8 do
		local g = part(m, { Name = "Glow", Size = Vector3.new(0.8, 0.8, 0.8), CFrame = cf * CFrame.new((z % 16 == 6) and -2.8 or 2.8, 0.4, z), Color = Color3.fromRGB(90, 255, 180), Material = Enum.Material.Neon, CanCollide = false })
		;(g :: Part).Shape = Enum.PartType.Ball
		local l = Instance.new("PointLight")
		l.Color = g.Color
		l.Range = 10
		l.Brightness = 1.2
		l.Parent = g
	end
	m.Parent = parent
	local crates = {
		(cf * CFrame.new(-10, 0, L + CL - 6)).Position,
		(cf * CFrame.new(10, 0, L + CL - 8)).Position,
	}
	local deposits = {
		cf * CFrame.new(-13, 0.6, L + 8),
		cf * CFrame.new(13, 0.6, L + 10),
		cf * CFrame.new(0, 0.6, L + CL - 3),
		cf * CFrame.new(-4, 0.6, L + 16),
	}
	return crates, deposits
end


-- Height of a round body's ball straight below (x, z) (its top half).
local function sphereY(body: any, x: number, z: number): number
	local R = body.size / 2
	local dx, dz = x - body.pos.X, z - body.pos.Z
	local r2 = math.min(dx * dx + dz * dz, (R - 1) * (R - 1))
	return body.pos.Y + math.sqrt(R * R - r2)
end

-- Planets with a big city get a flatter top (Ryan, Dec 13: too curved): terrain fills the
-- ball up to a much wider dome out to r0, then blends back down to the ball by r1.
local FLAT = { r0 = 620, r1 = 950, dome = 3200 }
POIService.FLAT = FLAT
local function surfaceY(body: any, x: number, z: number): number
	local base = sphereY(body, x, z)
	if not body.flatTop then
		return base
	end
	local F = body.flat or FLAT
	local r = Vector2.new(x - body.pos.X, z - body.pos.Z).Magnitude
	if r >= F.r1 then
		return base
	end
	local top = body.pos.Y + body.size / 2
	local dome = top - (F.dome - math.sqrt(F.dome * F.dome - r * r))
	if r <= F.r0 then
		return math.max(base, dome)
	end
	local t = (r - F.r0) / (F.r1 - F.r0)
	t = t * t * (3 - 2 * t)
	return math.max(base, dome * (1 - t) + base * t)
end

local MARS_BODY = { pos = Vector3.new(0, Game.World.planetCenterY, 0), size = Game.World.planetSize, flatTop = true }
for _, c in Game.MegaCities do
	if c.planet ~= "mars" and POIService.BODIES[c.planet] then
		POIService.BODIES[c.planet].flatTop = true
	end
end
-- The smaller rocky planets get the same gentle top, sized to the planet (Ryan, Dec 13: they
-- had too much up-and-down). The gas giant Jovia stays round (its rigs float).
for _, key in { "ember", "crystalis" } do
	local b = POIService.BODIES[key]
	if b then
		local R = b.size / 2
		b.flatTop = true
		b.flat = { r0 = math.min(FLAT.r0, R * 0.62), r1 = math.min(FLAT.r1, R * 0.95), dome = FLAT.dome }
	end
end

-- Height of the home planet (Mars) ground straight below horizontal spot (x, z).
local function marsY(x: number, z: number): number
	return surfaceY(MARS_BODY, x, z)
end
POIService.marsY = marsY

-- Fill the flatter top with terrain (columns from just inside the ball up to the new ground).
local TERRAIN_LOOK = {
	mars = { mat = Enum.Material.Ground, color = Color3.fromRGB(176, 92, 56) },
	frostara = { mat = Enum.Material.Snow, color = Color3.fromRGB(225, 238, 248) },
	verdan = { mat = Enum.Material.Grass, color = Color3.fromRGB(80, 140, 64) },
	ember = { mat = Enum.Material.Basalt, color = Color3.fromRGB(96, 52, 38) },
	crystalis = { mat = Enum.Material.Glacier, color = Color3.fromRGB(120, 90, 190) },
} :: { [string]: { mat: Enum.Material, color: Color3 } }
local function flattenTop(key: string, body: any)
	local look = TERRAIN_LOOK[key] or TERRAIN_LOOK.mars
	local terrain = workspace.Terrain
	pcall(function()
		terrain:SetMaterialColor(look.mat, look.color)
	end)
	local step = 16
	local r1 = (body.flat or FLAT).r1
	for x = -r1, r1, step do
		for z = -r1, r1, step do
			if x * x + z * z < r1 * r1 then
				local wx, wz = body.pos.X + x, body.pos.Z + z
				local lo = sphereY(body, wx, wz) - 8
				local hi = surfaceY(body, wx, wz)
				if hi - lo > 9 then
					pcall(function()
						terrain:FillBlock(CFrame.new(wx, (lo + hi) / 2, wz), Vector3.new(step, hi - lo, step), look.mat)
					end)
				end
			end
		end
	end
end
local function buildFlatTops()
	flattenTop("mars", MARS_BODY)
	for _, c in Game.MegaCities do
		if c.planet ~= "mars" then
			flattenTop(c.planet, POIService.BODIES[c.planet])
		end
	end
	for _, key in { "ember", "crystalis" } do
		if POIService.BODIES[key] then
			flattenTop(key, POIService.BODIES[key])
		end
	end
end

-- Flat-topped rock plateau on a round body (Mars or another planet) so places sit level,
-- with a sloped rock skirt all the way round down into the ground (Ryan, Dec 12: not a flat
-- hat brim). Returns the top center (ground level).
POIService.plateauDrops = {} :: { any }
local function plateau(parent: Instance, body: any, x: number, z: number, diameter: number, color: Color3, skirtColor: Color3?): Vector3
	local dx, dz = x - body.pos.X, z - body.pos.Z
	local r = math.sqrt(dx * dx + dz * dz)
	local ux, uz = if r > 0.01 then dx / r else 1, if r > 0.01 then dz / r else 0
	local function at(rr: number): number
		return surfaceY(body, body.pos.X + ux * rr, body.pos.Z + uz * rr)
	end
	local high = at(math.max(0, r - diameter / 2))
	local low = at(r + diameter / 2)
	local topY = high + 2
	local h = math.min(topY - low + 12, 2040)
	table.insert(POIService.plateauDrops, { x = x, z = z, drop = topY - low })
	local m = part(parent, {
		Name = "Mesa",
		Size = Vector3.new(h, diameter, diameter),
		CFrame = CFrame.new(x, topY - h / 2, z) * CFrame.Angles(0, 0, math.rad(90)),
		Color = color,
		Material = Enum.Material.Sandstone,
	})
	;(m :: Part).Shape = Enum.PartType.Cylinder
	local N = 20
	local r0 = diameter / 2 - 1
	local skirt = skirtColor or Color3.fromRGB(150, 74, 44):Lerp(color, 0.5)
	for k = 0, N - 1 do
		local a = (k + 0.5) / N * math.pi * 2
		local dir = Vector3.new(math.cos(a), 0, math.sin(a))
		local inner = Vector3.new(x, 0, z) + dir * r0
		local drop = topY - surfaceY(body, inner.X, inner.Z)
		local run = math.max(10, drop * 1.7)
		local outer = inner + dir * run
		local hgt = math.min(topY - surfaceY(body, outer.X, outer.Z) + 6, 2040)
		local mid = inner + dir * (run / 2)
		local w = 2 * math.pi * (r0 + run * 0.5) / N * 1.15
		part(parent, {
			ClassName = "WedgePart",
			Name = "MesaSlope",
			Size = Vector3.new(w, hgt, run),
			-- a wedge's front (look direction) is its low edge: point it outward
			CFrame = CFrame.lookAt(Vector3.new(mid.X, topY - hgt / 2, mid.Z), Vector3.new(mid.X, topY - hgt / 2, mid.Z) + dir),
			Color = if k % 2 == 0 then skirt else skirt:Lerp(Color3.new(0, 0, 0), 0.08),
			Material = Enum.Material.Rock,
		})
	end
	return Vector3.new(x, topY, z)
end
plateauFn = plateau

local function mesa(parent: Instance, x: number, z: number, diameter: number, color: Color3): Vector3
	return plateau(parent, MARS_BODY, x, z, diameter, color)
end

----------------------------------------------------------------------------------------
-- The places
----------------------------------------------------------------------------------------
local function areaLoot(spots: { Vector3 }, within: Instance, tableName: string, respawn: number, label: string, from: number?, count: { number }?)
	local cfs = {}
	for _, p in spots do
		table.insert(cfs, groundSpot(p, within, from))
	end
	S.Loot.addArea(cfs, tableName, respawn, label, count)
end

local function buildBeltWrecks()
	local W = Game.World
	for i, angle in POIService.beltAngles do
		local r = (W.asteroidInner + W.asteroidOuter) / 2
		local center = Vector3.new(math.cos(angle) * r, W.orbitHeight + 40, math.sin(angle) * r)
		local m = Instance.new("Model")
		m.Name = "DerelictWreck" .. i
		m.Parent = folder
		local top = slab(m, center, 80)
		local spots = wreck(m, CFrame.new(top) * CFrame.Angles(0, angle, 0), 1, false)
		areaLoot(spots, m, "wreck", Game.Areas.wreckRespawn, "Wreck Crate")
		marker(top, "Wreck", Color3.fromRGB(200, 200, 210), "poi")
		-- small wrecks are free loot: no guards
	end
end

local function buildOutpost()
	local b = POIService.BODIES.outpostMoon
	local m = Instance.new("Model")
	m.Name = "Outpost"
	m.Parent = folder
	body(m, b)
	local top = pad(m, b, 130, Color3.fromRGB(120, 120, 132))
	local base = CFrame.new(top) * CFrame.Angles(0, POIService.yaw.outpost, 0)
	local spots = {}
	for i, off in { Vector3.new(-26, 0, -10), Vector3.new(0, 0, 22), Vector3.new(28, 0, -6) } do
		local jitter = Vector3.new(rng:NextNumber(-4, 4), 0, rng:NextNumber(-4, 4))
		local cf = base * CFrame.new(off + jitter) * CFrame.Angles(0, math.rad(i * 70) + rng:NextNumber(-0.4, 0.4), 0)
		hut(m, cf, 14, 12, if i == 2 then Color3.fromRGB(90, 100, 110) else Color3.fromRGB(110, 96, 82))
		table.insert(spots, (cf * CFrame.new(0, 0, 2)).Position)
	end
	table.insert(spots, (base * CFrame.new(6, 0, -24)).Position)
	-- antenna tower with a blinking light
	local tower = part(m, { Name = "Tower", Size = Vector3.new(1.5, 34, 1.5), CFrame = base * CFrame.new(-6, 17, 4), Color = DARK, Material = Enum.Material.Metal })
	local blink = part(m, { Name = "Blink", Size = Vector3.new(2, 2, 2), CFrame = base * CFrame.new(-6, 35, 4), Color = Color3.fromRGB(255, 60, 60), Material = Enum.Material.Neon, CanCollide = false })
	-- the beacon blinks: the built-in light, or the imported mast's _Light pieces
	local antenna = skin(m, { "POI_Antenna" }, base * CFrame.new(-6, 18, 4), Vector3.new(4, 36, 4), { tower, blink })
	local blinkers: { BasePart } = { blink }
	if antenna then
		blinkers = {}
		for _, d in antenna:GetDescendants() do
			if d:IsA("BasePart") and d.Name:lower():find("_light") then
				table.insert(blinkers, d)
			end
		end
	end
	for _, bl in blinkers do
		pcall(function()
			TweenService:Create(bl, TweenInfo.new(0.8, Enum.EasingStyle.Linear, Enum.EasingDirection.InOut, -1, true), { Transparency = 0.8 }):Play()
		end)
	end
	-- fuel tanks
	local tanks = {}
	for i = -1, 1 do
		local t = part(m, { Name = "Tank", Size = Vector3.new(8, 5, 5), CFrame = base * CFrame.new(18 + i * 6, 4, 26) * CFrame.Angles(0, 0, math.rad(90)), Color = Color3.fromRGB(200, 180, 60), Material = Enum.Material.Metal })
		;(t :: Part).Shape = Enum.PartType.Cylinder
		table.insert(tanks, t)
	end
	skin(m, { "POI_FuelTanks" }, base * CFrame.new(18, 4, 26), Vector3.new(20, 5, 5), tanks)
	areaLoot(spots, m, "outpost", Game.Areas.outpostRespawn, "Supply Crate")
	marker(top, "Outpost", Color3.fromRGB(255, 190, 90), "poi")
	guards(top, 1, 2)
end

local function buildCaveMoon()
	local b = POIService.BODIES.caveMoon
	local m = Instance.new("Model")
	m.Name = "CrystalCave"
	m.Parent = folder
	body(m, b)
	local top = pad(m, b, 110, Color3.fromRGB(150, 100, 80))
	local crates, deposits = cave(m, CFrame.new(top) * CFrame.Angles(0, POIService.yaw.cave, 0) * CFrame.new(0, 0, -36))
	for _, cf in deposits do
		deposit(m, cf)
	end
	areaLoot(crates, m, "cave", Game.Areas.caveRespawn, "Cave Cache")
	marker(top, "Crystal Cave", Color3.fromRGB(212, 107, 255), "poi")
	guards(top, 2, 2)
end

local function buildRuins()
	local b = POIService.BODIES.ruinsMoon
	local m = Instance.new("Model")
	m.Name = "AlienRuins"
	m.Parent = folder
	body(m, b)
	local top = pad(m, b, 120, Color3.fromRGB(90, 100, 140))
	local base = CFrame.new(top) * CFrame.Angles(0, POIService.yaw.ruins, 0)
	local stone = Color3.fromRGB(150, 160, 175)
	local glyph = Color3.fromRGB(80, 255, 210)
	for i = 1, 10 do
		local a = i / 10 * math.pi * 2
		local cf = base * CFrame.new(math.cos(a) * 34, 0, math.sin(a) * 34)
		local h = if i % 3 == 0 then 6 else 16
		local pcf = cf * CFrame.new(0, h / 2, 0) * CFrame.Angles(0, a, if i % 3 == 0 then 0.2 else 0)
		local pieces = { part(m, { Name = "Pillar", Size = Vector3.new(4, h, 4), CFrame = pcf, Color = stone, Material = Enum.Material.Marble }) }
		if h > 10 then
			table.insert(pieces, part(m, { Name = "Glyph", Size = Vector3.new(4.2, 1.2, 4.2), CFrame = cf * CFrame.new(0, h - 3, 0) * CFrame.Angles(0, a, 0), Color = glyph, Material = Enum.Material.Neon, CanCollide = false }))
		end
		skin(m, { if h > 10 then "POI_Ruins_Pillar" else "POI_Ruins_PillarBroken" }, pcf, Vector3.new(4.2, h, 4.2), pieces)
	end
	-- arch and altar
	local arch = {
		part(m, { Name = "Arch", Size = Vector3.new(4, 20, 4), CFrame = base * CFrame.new(-8, 10, -12), Color = stone, Material = Enum.Material.Marble }),
		part(m, { Name = "Arch", Size = Vector3.new(4, 20, 4), CFrame = base * CFrame.new(8, 10, -12), Color = stone, Material = Enum.Material.Marble }),
		part(m, { Name = "Arch", Size = Vector3.new(22, 4, 5), CFrame = base * CFrame.new(0, 21, -12), Color = stone, Material = Enum.Material.Marble }),
		part(m, { Name = "ArchGlyph", Size = Vector3.new(12, 1, 5.2), CFrame = base * CFrame.new(0, 21, -12), Color = glyph, Material = Enum.Material.Neon, CanCollide = false }),
	}
	skin(m, { "POI_Ruins_Arch" }, base * CFrame.new(0, 11.5, -12), Vector3.new(22, 23, 5.2), arch)
	local altar = part(m, { Name = "Altar", Size = Vector3.new(12, 3, 12), CFrame = base * CFrame.new(0, 1.5, 8), Color = stone, Material = Enum.Material.Marble })
	skin(m, { "POI_Ruins_Altar" }, altar.CFrame, Vector3.new(12, 3, 12), { altar })
	areaLoot({ (base * CFrame.new(0, 3, 8)).Position, (base * CFrame.new(-22, 0, 10)).Position, (base * CFrame.new(20, 0, -14)).Position }, m, "ruins", Game.Areas.ruinsRespawn, "Ancient Cache")
	local depositSpots = { Vector3.new(-18, 0.6, -20), Vector3.new(24, 0.6, 16), Vector3.new(-26, 0.6, 2), Vector3.new(14, 0.6, -24), Vector3.new(-6, 0.6, 26) }
	for _, k in POIService.ruinsDeposits do
		deposit(m, base * CFrame.new(depositSpots[k] :: Vector3))
	end
	marker(top, "Alien Ruins", glyph, "poi")
	guards(top, 3, 2)
end

-- Planet label on the compass: "Name (Level X)" so kids know when they can go.
local function planetMarker(pos: Vector3, key: string, color: Color3)
	local b = POIService.BODIES[key]
	local lv = b and b.planet and b.planet.level or 1
	marker(pos, b.name .. " (Level " .. lv .. ")", color, "poi")
end

local function buildEmber()
	local b = POIService.BODIES.ember
	local m = Instance.new("Model")
	m.Name = "Ember"
	m.Parent = folder
	body(m, b)
	-- lava cracks
	for _ = 1, 8 do
		local dir = Vector3.new(rng:NextNumber(-0.5, 0.5), 1, rng:NextNumber(-0.5, 0.5)).Unit
		local pos = b.pos + dir * (b.size / 2 - 1)
		pos = Vector3.new(pos.X, math.max(pos.Y, surfaceY(b, pos.X, pos.Z) + 0.5), pos.Z)
		part(m, { Name = "Lava", Size = Vector3.new(2, rng:NextNumber(30, 70), 6), CFrame = CFrame.lookAt(pos, pos + dir) * CFrame.Angles(math.rad(90), 0, rng:NextNumber(0, 6)), Color = Color3.fromRGB(255, 110, 30), Material = Enum.Material.Neon, CanCollide = false })
	end
	local top = pad(m, b, 170, Color3.fromRGB(110, 60, 40))
	local base = CFrame.new(top) * CFrame.Angles(0, POIService.yaw.ember, 0)
	hut(m, base * CFrame.new(-40, 0, 20), 16, 12, Color3.fromRGB(120, 80, 60))
	hut(m, base * CFrame.new(-40, 0, -10) * CFrame.Angles(0, math.rad(20), 0), 12, 10, Color3.fromRGB(100, 90, 80))
	areaLoot({ (base * CFrame.new(-40, 0, 22)).Position, (base * CFrame.new(-40, 0, -8)).Position, (base * CFrame.new(-10, 0, 40)).Position }, m, "outpost", Game.Areas.outpostRespawn, "Mining Crate")
	local crates, deposits = cave(m, base * CFrame.new(30, 0, -50))
	for _, cf in deposits do
		deposit(m, cf)
	end
	areaLoot(crates, m, "cave", Game.Areas.caveRespawn, "Cave Cache")
	planetMarker(top, "ember", Color3.fromRGB(255, 120, 60))
	guards(top, 2, 3)
end


-- Frostara: an ice planet with an ice cave full of crystals.
local function buildFrostara()
	local b = POIService.BODIES.frostara
	local m = Instance.new("Model")
	m.Name = "Frostara"
	m.Parent = folder
	body(m, b)
	local top = pad(m, b, 150, Color3.fromRGB(215, 235, 250))
	local base = awayFromCity("frostara", top, rng:NextNumber(0, 6))
	for k = 1, 14 do
		local ih = rng:NextNumber(8, 22)
		local ice = part(m, { ClassName = "WedgePart", Name = "Ice", Size = Vector3.new(4, ih, 5), CFrame = CFrame.new(top + Vector3.new(rng:NextNumber(-65, 65), ih / 2 - 1, rng:NextNumber(-65, 65))) * CFrame.Angles(0, rng:NextNumber(0, 6), 0), Color = Color3.fromRGB(170, 230, 255), Material = Enum.Material.Ice, Transparency = 0.15 })
		rockArt(m, { "Rock_IceShard_" .. ((k - 1) % 2 + 1) }, ice.CFrame, ice.Size, { ice })
	end
	local crates, deposits = cave(m, base * CFrame.new(0, 0, -45))
	for _, cf in deposits do
		deposit(m, cf)
	end
	areaLoot(crates, m, "cave", Game.Areas.caveRespawn, "Ice Cave Cache")
	areaLoot({ (base * CFrame.new(-40, 0, 30)).Position, (base * CFrame.new(42, 0, 25)).Position }, m, "wreck", Game.Areas.wreckRespawn, "Frozen Crate")
	planetMarker(top, "frostara", Color3.fromRGB(170, 230, 255))
	guards(top, 2, 3)
end

-- Verdan: a jungle planet with giant alien plants around old ruins (lots of seeds).
local function buildVerdan()
	local b = POIService.BODIES.verdan
	local m = Instance.new("Model")
	m.Name = "Verdan"
	m.Parent = folder
	body(m, b)
	local top = pad(m, b, 170, Color3.fromRGB(60, 110, 60))
	local base = CFrame.new(top) * CFrame.Angles(0, rng:NextNumber(0, 6), 0)
	local leafColors = { Color3.fromRGB(80, 200, 90), Color3.fromRGB(40, 160, 120), Color3.fromRGB(150, 220, 60) }
	for k = 1, 12 do
		local a = k / 12 * math.pi * 2 + rng:NextNumber(-0.2, 0.2)
		local r = rng:NextNumber(45, 75)
		local h = rng:NextNumber(18, 40)
		local cf = base * CFrame.new(math.cos(a) * r, 0, math.sin(a) * r)
		part(m, { Name = "Stalk", Size = Vector3.new(2.5, h, 2.5), CFrame = cf * CFrame.new(0, h / 2, 0) * CFrame.Angles(rng:NextNumber(-0.15, 0.15), 0, rng:NextNumber(-0.15, 0.15)), Color = Color3.fromRGB(60, 120, 50), Material = Enum.Material.Grass })
		local cap = part(m, { Name = "Leaf", Size = Vector3.new(3, rng:NextNumber(12, 20), rng:NextNumber(12, 20)), CFrame = cf * CFrame.new(0, h, 0) * CFrame.Angles(0, 0, math.rad(90)), Color = leafColors[(k - 1) % 3 + 1], Material = Enum.Material.Grass })
		;(cap :: Part).Shape = Enum.PartType.Cylinder
		part(m, { Name = "Glow", Shape = Enum.PartType.Ball, Size = Vector3.one * 2.5, CFrame = cf * CFrame.new(0, h - 2.5, 0), Color = Color3.fromRGB(230, 255, 120), Material = Enum.Material.Neon, CanCollide = false })
	end
	local stone = Color3.fromRGB(120, 140, 120)
	local glyph = Color3.fromRGB(140, 255, 120)
	for i = 1, 6 do
		local a = i / 6 * math.pi * 2
		local cf = base * CFrame.new(math.cos(a) * 24, 0, math.sin(a) * 24)
		local h = if i % 2 == 0 then 7 else 14
		local pcf = cf * CFrame.new(0, h / 2, 0) * CFrame.Angles(0, a, 0)
		local pieces = { part(m, { Name = "Pillar", Size = Vector3.new(4, h, 4), CFrame = pcf, Color = stone, Material = Enum.Material.Marble }) }
		if h > 10 then
			table.insert(pieces, part(m, { Name = "Glyph", Size = Vector3.new(4.2, 1.2, 4.2), CFrame = cf * CFrame.new(0, h - 3, 0) * CFrame.Angles(0, a, 0), Color = glyph, Material = Enum.Material.Neon, CanCollide = false }))
		end
		skin(m, { if h > 10 then "POI_Ruins_Pillar" else "POI_Ruins_PillarBroken" }, pcf, Vector3.new(4.2, h, 4.2), pieces)
	end
	areaLoot({ (base * CFrame.new(0, 0, 0)).Position, (base * CFrame.new(-30, 0, 30)).Position, (base * CFrame.new(32, 0, -28)).Position, (base * CFrame.new(10, 0, 40)).Position }, m, "jungle", Game.Areas.ruinsRespawn, "Jungle Cache")
	planetMarker(top, "verdan", glyph)
	guards(top, 3, 3)
end

-- Crystalis: a purple crystal planet. Giant crystals and lots of deposits to mine.
local function buildCrystalis()
	local b = POIService.BODIES.crystalis
	local m = Instance.new("Model")
	m.Name = "Crystalis"
	m.Parent = folder
	body(m, b)
	local top = pad(m, b, 140, Color3.fromRGB(70, 50, 110))
	local base = CFrame.new(top) * CFrame.Angles(0, rng:NextNumber(0, 6), 0)
	local cc = { Color3.fromRGB(212, 107, 255), Color3.fromRGB(80, 230, 255), Color3.fromRGB(255, 120, 200) }
	for k = 1, 16 do
		local a = rng:NextNumber(0, math.pi * 2)
		local r = rng:NextNumber(30, 66)
		local h = rng:NextNumber(10, 34)
		part(m, { ClassName = "WedgePart", Name = "BigCrystal", Size = Vector3.new(4, h, 5), CFrame = base * CFrame.new(math.cos(a) * r, h / 2 - 1, math.sin(a) * r) * CFrame.Angles(rng:NextNumber(-0.3, 0.3), rng:NextNumber(0, 6), rng:NextNumber(-0.3, 0.3)), Color = cc[(k - 1) % 3 + 1], Material = Enum.Material.Neon })
	end
	-- surface crystals glow from far away; more deposits here than anywhere else
	for i = 1, 4 do
		local a = i / 4 * math.pi * 2 + 0.4
		deposit(m, base * CFrame.new(math.cos(a) * 22, 0.6, math.sin(a) * 22))
	end
	local crates, deposits = cave(m, base * CFrame.new(0, 0, -40))
	for _, cf in deposits do
		deposit(m, cf)
	end
	areaLoot(crates, m, "cave", Game.Areas.caveRespawn, "Crystal Cache")
	planetMarker(top, "crystalis", cc[1])
	guards(top, 3, 3)
end

-- Jovia: a giant striped gas planet with rings. You can't land in the gas, so loot is on
-- floating sky rigs above its clouds.
local function buildJovia()
	local b = POIService.BODIES.jovia
	local m = Instance.new("Model")
	m.Name = "Jovia"
	m.Parent = folder
	body(m, b)
	local R = b.size / 2
	local bands = { Color3.fromRGB(190, 140, 95), Color3.fromRGB(235, 215, 180), Color3.fromRGB(170, 110, 75), Color3.fromRGB(225, 195, 150) }
	for i = -5, 5 do
		local y = i * R * 0.16
		local d = math.min(2047, 2 * math.sqrt(math.max(0, R * R - y * y)) + 3)
		local band = part(m, { Name = "Band", Size = Vector3.new(R * 0.09, d, d), CFrame = CFrame.new(b.pos + Vector3.new(0, y, 0)) * CFrame.Angles(0, 0, math.rad(90)), Color = bands[(i + 5) % #bands + 1], Material = Enum.Material.SmoothPlastic, CanCollide = false })
		;(band :: Part).Shape = Enum.PartType.Cylinder
	end
	-- the big storm
	local sdir = Vector3.new(0.5, -0.25, 0.83).Unit
	local storm = part(m, { Name = "Storm", Size = Vector3.new(6, 220, 220), CFrame = CFrame.lookAt(b.pos + sdir * (R + 1), b.pos + sdir * (R + 10)) * CFrame.Angles(0, math.rad(90), 0), Color = Color3.fromRGB(200, 80, 60), Material = Enum.Material.SmoothPlastic, CanCollide = false })
	;(storm :: Part).Shape = Enum.PartType.Cylinder
	-- tilted rings (made of flat pieces; ships fly through them)
	local tilt = CFrame.new(b.pos) * CFrame.Angles(math.rad(14), 0, math.rad(8))
	local N, rr = 40, R + 380
	for i = 1, N do
		local a = i / N * math.pi * 2
		part(m, { Name = "Ring", Size = Vector3.new(2 * math.pi * rr / N * 1.06, 2, 300), CFrame = tilt * CFrame.Angles(0, -a, 0) * CFrame.new(0, 0, -rr), Color = if i % 2 == 0 then Color3.fromRGB(220, 200, 170) else Color3.fromRGB(200, 175, 140), Material = Enum.Material.SmoothPlastic, Transparency = 0.35, CanCollide = false, CanQuery = false })
	end
	-- three sky rigs floating above the clouds
	local first: Vector3? = nil
	for k = 1, 3 do
		local a = k / 3 * math.pi * 2 + rng:NextNumber(-0.3, 0.3)
		local dir = Vector3.new(math.cos(a) * 0.55, 0.83, math.sin(a) * 0.55).Unit
		local top = slab(m, b.pos + dir * (R + 70), 64)
		first = first or top
		local base = CFrame.new(top) * CFrame.Angles(0, rng:NextNumber(0, 6), 0)
		hut(m, base * CFrame.new(-14, 0, 6), 14, 12, Color3.fromRGB(150, 150, 160))
		local tank = part(m, { Name = "GasTank", Shape = Enum.PartType.Ball, Size = Vector3.one * 9, CFrame = base * CFrame.new(14, 4.5, 8), Color = Color3.fromRGB(235, 160, 70), Material = Enum.Material.Metal })
		part(m, { Name = "TankGlow", Size = Vector3.new(9.4, 0.6, 9.4), CFrame = tank.CFrame, Color = Color3.fromRGB(255, 200, 90), Material = Enum.Material.Neon, CanCollide = false })
		areaLoot({ (base * CFrame.new(-14, 0, 8)).Position, (base * CFrame.new(6, 0, -14)).Position, (base * CFrame.new(18, 0, -4)).Position }, m, "skyrig", Game.Areas.outpostRespawn, "Sky Rig Crate")
		guards(top, 4, 2) -- Jovia: tier 4 drones (Ryan, Dec 15)
	end
	if first then
		planetMarker(first :: Vector3, "jovia", Color3.fromRGB(235, 200, 150))
	end
end

local function buildIceMoon()
	local b = POIService.BODIES.iceMoon
	local m = Instance.new("Model")
	m.Name = "FrozenWreck"
	m.Parent = folder
	body(m, b)
	local top = pad(m, b, 110, Color3.fromRGB(210, 235, 250))
	local spots = wreck(m, CFrame.new(top) * CFrame.Angles(0, POIService.yaw.ice, 0), 1.2, false, "POI_Wreck_Frozen")
	for k = 1, 8 do
		local ih = rng:NextNumber(5, 12)
		local ice = part(m, { ClassName = "WedgePart", Name = "Ice", Size = Vector3.new(3, ih, 4), CFrame = CFrame.new(top + Vector3.new(rng:NextNumber(-45, 45), 3, rng:NextNumber(-45, 45))) * CFrame.Angles(0, rng:NextNumber(0, 6), 0), Color = Color3.fromRGB(170, 230, 255), Material = Enum.Material.Ice, Transparency = 0.2 })
		rockArt(m, { "Rock_IceShard_" .. ((k - 1) % 2 + 1) }, ice.CFrame, Vector3.new(3, ih, 4), { ice })
	end
	areaLoot(spots, m, "wreck", Game.Areas.wreckRespawn, "Frozen Crate")
	marker(top, "Frozen Wreck", Color3.fromRGB(170, 230, 255), "poi")
	-- unguarded: the cold is the danger here
end


-- Home planet (Mars): a mining outpost, a crashed freighter and a canyon cave,
-- each on a level red rock plateau just below the stations.
local MARS_RED = Color3.fromRGB(184, 96, 58)
local function buildMars()
	local m = Instance.new("Model")
	m.Name = "MarsSurface"
	m.Parent = folder
	-- Mars Outpost
	local sites = Game.World.marsSites
	local top = mesa(m, sites[1][1], sites[1][2], sites[1][3], MARS_RED)
	local base = CFrame.new(top) * CFrame.Angles(0, POIService.yaw.marsOutpost, 0)
	local spots = {}
	for i, off in { Vector3.new(-26, 0, -8), Vector3.new(2, 0, 24), Vector3.new(28, 0, -4) } do
		local cf = base * CFrame.new(off) * CFrame.Angles(0, math.rad(40 + i * 65), 0)
		hut(m, cf, 14, 12, if i == 2 then Color3.fromRGB(200, 200, 205) else Color3.fromRGB(120, 92, 74))
		table.insert(spots, (cf * CFrame.new(0, 0, 2)).Position)
	end
	table.insert(spots, (base * CFrame.new(4, 0, -26)).Position)
	local dish = part(m, { Name = "Dish", Size = Vector3.new(1, 14, 14), CFrame = base * CFrame.new(-8, 14, 6) * CFrame.Angles(0, 0, math.rad(60)), Color = Color3.fromRGB(220, 220, 225), Material = Enum.Material.Metal })
	local mast = part(m, { Name = "Mast", Size = Vector3.new(1.5, 14, 1.5), CFrame = base * CFrame.new(-8, 7, 6), Color = DARK, Material = Enum.Material.Metal })
	skin(m, { "POI_RadarDish" }, base * CFrame.new(-8, 10.5, 6), Vector3.new(14, 21, 14), { dish, mast })
	areaLoot(spots, m, "outpost", Game.Areas.outpostRespawn, "Mars Supply Crate")
	marker(top, "Mars Outpost", Color3.fromRGB(255, 150, 90), "poi")
	guards(top, 1, 1) -- one scout: Mars is the starter area

	-- Crashed freighter
	local wtop = mesa(m, sites[2][1], sites[2][2], sites[2][3], MARS_RED)
	local wspots = wreck(m, CFrame.new(wtop) * CFrame.Angles(0, POIService.yaw.marsWreck, 0), 1.3, false, "POI_Wreck_Freighter")
	for k = 1, 6 do
		local bcol = Color3.fromRGB(140, 70, 44)
		local boulder = part(m, { Name = "Boulder", Size = Vector3.new(rng:NextNumber(3, 8), rng:NextNumber(2, 5), rng:NextNumber(3, 8)), CFrame = CFrame.new(wtop + Vector3.new(rng:NextNumber(-45, 45), 1, rng:NextNumber(-45, 45))) * CFrame.Angles(rng:NextNumber(-0.4, 0.4), rng:NextNumber(0, 6), rng:NextNumber(-0.4, 0.4)), Color = bcol, Material = Enum.Material.Rock })
		rockArt(m, { "Rock_Boulder_" .. ((k - 1) % 4 + 1) }, boulder.CFrame, boulder.Size, { boulder }, bcol)
	end
	areaLoot(wspots, m, "wreck", Game.Areas.wreckRespawn, "Freighter Crate")
	marker(wtop, "Mars Wreck", Color3.fromRGB(230, 200, 180), "poi")
	-- the crashed freighter is unguarded

	-- Canyon cave
	local ctop = mesa(m, sites[3][1], sites[3][2], sites[3][3], Color3.fromRGB(160, 80, 50))
	local crates, deposits = cave(m, awayFromCity("mars", ctop, POIService.yaw.marsCave) * CFrame.new(0, 0, -40), true)
	for _, cf in deposits do
		deposit(m, cf)
	end
	areaLoot(crates, m, "cave", Game.Areas.caveRespawn, "Canyon Cache")
	marker(ctop, "Mars Canyon", Color3.fromRGB(255, 120, 80), "poi")
	guards(ctop, 2, 2)
end

----------------------------------------------------------------------------------------
-- Cities (Ryan, Dec 13): 2-3 permanent walk-in towns on every planet. Buildings are 1-3
-- stories with ramps between floors; chests spawn inside. Built from plain parts (solid
-- walls, real floors), and each wall piece / ramp is skinned with City_<STYLE>_* art when
-- Ryan imports it (docs/WORLD_ART.md). Grid: 4-stud wall pieces, 10-stud stories.
----------------------------------------------------------------------------------------
local CITY_STYLES = {
	MARS = { wall = Color3.fromRGB(196, 150, 112), trim = Color3.fromRGB(120, 70, 45), light = Color3.fromRGB(255, 180, 90), floor = Color3.fromRGB(150, 110, 85), mat = Enum.Material.Sandstone },
	EMBER = { wall = Color3.fromRGB(70, 62, 60), trim = Color3.fromRGB(40, 36, 36), light = Color3.fromRGB(255, 110, 30), floor = Color3.fromRGB(90, 70, 60), mat = Enum.Material.Basalt },
	FROST = { wall = Color3.fromRGB(230, 238, 245), trim = Color3.fromRGB(120, 160, 200), light = Color3.fromRGB(120, 220, 255), floor = Color3.fromRGB(190, 210, 225), mat = Enum.Material.SmoothPlastic },
	VERDAN = { wall = Color3.fromRGB(130, 150, 120), trim = Color3.fromRGB(70, 100, 60), light = Color3.fromRGB(170, 255, 120), floor = Color3.fromRGB(110, 120, 95), mat = Enum.Material.Cobblestone },
	CRYSTAL = { wall = Color3.fromRGB(90, 70, 140), trim = Color3.fromRGB(50, 40, 90), light = Color3.fromRGB(255, 120, 220), floor = Color3.fromRGB(80, 70, 110), mat = Enum.Material.Glass },
	SKY = { wall = Color3.fromRGB(235, 232, 225), trim = Color3.fromRGB(190, 150, 80), light = Color3.fromRGB(255, 210, 110), floor = Color3.fromRGB(200, 195, 185), mat = Enum.Material.SmoothPlastic },
}
local CITY_STORY = 12 -- taller rooms (Ryan, Dec 13: insides felt cramped)
local CITY_SEG = 4
-- every city building is built at normal size, then grown 20% (Ryan, Dec 15: scale)
local BUILDING_SCALE = 1.2
-- props scattered inside buildings (imported art if present, else a plain crate)
local PROPS = {
	{ names = { "POI_CrystalCluster" }, size = Vector3.new(3, 3, 3), color = Color3.fromRGB(150, 90, 220) },
	{ names = { "POI_Ruins_Altar" }, size = Vector3.new(4, 3, 3), color = Color3.fromRGB(120, 140, 120) },
	-- fuel tanks 3x bigger (Ryan, Dec 15: tiny); no crates here, they looked like chests (Ryan)
	{ names = { "POI_FuelTanks" }, size = Vector3.new(14, 7, 7), color = Color3.fromRGB(90, 96, 104) },
}
local ART_WALL_H = 10 -- height of the imported city kit's wall and corner pieces

-- One wall piece (4 wide, 10 tall, 1 thick) at `cf` (its -Z faces outside). kind = "wall",
-- "window" or "door". Built-in parts stay as the solid wall; imported art covers them.
local function wallPiece(parent: Instance, cf: CFrame, kind: string, style: string, st: any)
	local pieces: { BasePart } = {}
	local function block(y0: number, y1: number)
		table.insert(pieces, part(parent, { Name = "Wall", Size = Vector3.new(CITY_SEG, y1 - y0, 1), CFrame = cf * CFrame.new(0, (y0 + y1) / 2, 0), Color = st.wall, Material = st.mat }))
	end
	if kind == "door" then
		block(9, CITY_STORY)
	elseif kind == "window" then
		block(0, 3.5)
		block(8.5, CITY_STORY)
		-- invisible pane: drones can't see or shoot through windows (Ryan, Dec 14)
		-- about 60% open holes you can climb through, the rest closed glass (Ryan, Dec 15)
		if rng:NextNumber() < 0.6 then
			part(parent, { Name = "WindowPane", Size = Vector3.new(CITY_SEG, 5, 0.3), CFrame = cf * CFrame.new(0, 6, 0), Transparency = 1, CanCollide = false, Color = st.wall })
		else
			part(parent, { Name = "WindowPane", Size = Vector3.new(CITY_SEG, 5, 0.3), CFrame = cf * CFrame.new(0, 6, 0), Transparency = 0.55, CanCollide = true, Color = Color3.fromRGB(150, 200, 230), Material = Enum.Material.Glass })
		end
	else
		block(0, CITY_STORY)
	end
	local names = { door = "WallDoor", window = "WallWindow", wall = "Wall" }
	-- the kit's wall pieces are 10 tall and keep their shape, so they fill the bottom 10 of
	-- the story and a plain band closes the rest (Ryan, Dec 13: gap between floors)
	local art = skin(parent, { "City_" .. style .. "_" .. names[kind] }, cf * CFrame.new(0, ART_WALL_H / 2, 0), Vector3.new(CITY_SEG, ART_WALL_H, 1), pieces, st.wall)
	if art and CITY_STORY > ART_WALL_H then
		part(parent, { Name = "WallBand", Size = Vector3.new(CITY_SEG, CITY_STORY - ART_WALL_H, 1), CFrame = cf * CFrame.new(0, (CITY_STORY + ART_WALL_H) / 2, 0), Color = st.wall, Material = st.mat })
	end
end

-- One building block: `w` x `d` studs (multiples of 4), `stories` tall (max 3), front door
-- facing -Z. Ramps between floors switch sides each floor (right, then left) so no ramp sits
-- over the stairwell below. opts:
--   roof       a ramp up to a walkable rooftop with a low wall round it (chest spot up there)
--   warehouse  one big 20-tall room with a garage door, shelves, 2 chest spots
--   simple     fewer parts (big cities): plain side and back walls, one piece per side
--   lamp       a light inside (big cities light only some buildings)
-- Returns chest spots (one per floor, plus the rooftop).
type BuildOpts = { roof: boolean?, warehouse: boolean?, simple: boolean?, lamp: boolean?, vault: boolean? }

-- Vault doors (Ryan, Dec 15): a Vault Key from the bag or ship hold opens one for everyone
-- for a while, then it shuts again.
local function takeKey(data: any, planet: string): boolean
	for _, hold in { data.backpack, data.cargo } do
		if type(hold) == "table" and type(hold.items) == "table" then
			for i, e in hold.items do
				if e.id == "vault_key" and (e.data == nil or e.data == planet) then
					e.n -= 1
					if e.n <= 0 then
						table.remove(hold.items, i)
					end
					return true
				end
			end
		end
	end
	-- a key kept in a safe slot counts too (and is used up the same way)
	for _, hold in { data.backpack, data.cargo } do
		if type(hold) == "table" and type(hold.safe) == "table" then
			for i, e in hold.safe do
				if type(e) == "table" and e.id == "vault_key" and (e.data == nil or e.data == planet) then
					e.n -= 1
					if e.n <= 0 then
						hold.safe[i] = false
					end
					return true
				end
			end
		end
	end
	return false
end
local function vaultDoor(door: BasePart)
	local pp = Instance.new("ProximityPrompt")
	pp.ActionText = "Unlock"
	pp.ObjectText = "Vault (needs a Vault Key)"
	pp.HoldDuration = 0.6
	pp.MaxActivationDistance = 10
	pp.RequiresLineOfSight = false
	pp.Parent = door
	local open = false
	pp.Triggered:Connect(function(player: Player)
		if open or not S then
			return
		end
		local data = S.Data.get(player)
		local function say(msg: string, kind: string)
			pcall(function()
				Remotes.event("Notify"):FireClient(player, msg, kind)
			end)
		end
		if not data then
			return
		end
		local locked = Game.lockedPlanetAt(door.Position, data.level or 1)
		if locked then
			say("Reach level " .. locked.level .. " to open vaults on " .. locked.name .. "!", "bad")
			return
		end
		local planet = Game.planetKeyAt(door.Position)
		if not takeKey(data, planet) then
			say("You need a " .. Game.planetName(planet) .. " Vault Key. Look in city chests on " .. Game.planetName(planet) .. "!", "bad")
			return
		end
		open = true
		pp.Enabled = false
		door.Transparency = 0.85
		door.CanCollide = false
		pcall(S.Data.push, player)
		say("Vault open! Grab the loot before it shuts.", "good")
		if S.Drones and S.Drones.alert then
			pcall(S.Drones.alert, door.Position, player)
		end
		task.delay(Game.Vaults.openSeconds, function()
			open = false
			door.Transparency = 0
			door.CanCollide = true
			pp.Enabled = true
		end)
	end)
end
local function cityBuilding(parent: Instance, bcf: CFrame, w: number, d: number, stories: number, style: string, opts: BuildOpts?): { Vector3 }
	Util.breathe()
	local o: BuildOpts = opts or {}
	-- a vault is one closed room: no stairs, no roof hole, no upper floors (Ryan, Dec 15)
	if o.vault then
		stories = 1
		o.roof = false
	end
	local st = CITY_STYLES[style]
	local m = Instance.new("Model")
	m.Name = "Building"
	local spots = {}
	local wallArt = WorldArt.pick({ "City_" .. style .. "_Wall" }) ~= nil
	local warehouse = o.warehouse == true
	local rows = if warehouse then 2 else stories
	local top = rows * CITY_STORY
	local sides = {
		{ len = w, cf = CFrame.new(0, 0, -d / 2), front = true },
		{ len = w, cf = CFrame.new(0, 0, d / 2) * CFrame.Angles(0, math.pi, 0), front = false },
		{ len = d, cf = CFrame.new(w / 2, 0, 0) * CFrame.Angles(0, -math.pi / 2, 0), front = false },
		{ len = d, cf = CFrame.new(-w / 2, 0, 0) * CFrame.Angles(0, math.pi / 2, 0), front = false },
	}
	-- plain walls in one piece for the whole height (fewer parts) where there are no windows
	local plainSides = (o.simple or warehouse) and not wallArt
	for i, side in sides do
		if plainSides and not side.front then
			part(m, { Name = "Wall", Size = Vector3.new(side.len, top, 1), CFrame = bcf * side.cf * CFrame.new(0, top / 2, 0), Color = st.wall, Material = st.mat })
			continue
		end
		for s = 0, rows - 1 do
			local y = s * CITY_STORY
			local n = side.len // CITY_SEG
			local doorAt = n // 2
			local run = 0
			local function flush(k: number)
				if run > 0 then
					local x0 = -side.len / 2 + (k - run) * CITY_SEG
					local L = run * CITY_SEG
					part(m, { Name = "Wall", Size = Vector3.new(L, CITY_STORY, 1), CFrame = bcf * side.cf * CFrame.new(x0 + L / 2, y + CITY_STORY / 2, 0), Color = st.wall, Material = st.mat })
					run = 0
				end
			end
			for k = 0, n - 1 do
				local x = -side.len / 2 + CITY_SEG / 2 + k * CITY_SEG
				local door = side.front and s == 0 and (k == doorAt or (warehouse and k == doorAt - 1 and n >= 6))
				-- 30% fewer windows (Ryan, Dec 14)
				local window = not door and k % 2 == 1 and k ~= 0 and k ~= n - 1 and not (warehouse and s == 0) and not o.vault and rng:NextNumber() > 0.3 -- vaults: no windows (Ryan)
				local kind = if door then "door" elseif window then "window" else "wall"
				if kind == "wall" and not wallArt then
					run += 1
				else
					flush(k)
					wallPiece(m, bcf * side.cf * CFrame.new(x, y, 0), kind, style, st)
				end
			end
			flush(n)
		end
	end
	part(m, { Name = "Floor", Size = Vector3.new(w - 1, 0.4, d - 1), CFrame = bcf * CFrame.new(0, 0.2, 0), Color = st.floor, Material = Enum.Material.Concrete })
	local roofHole = 0 -- side (+1 right, -1 left) of the hole in the roof, 0 = none
	if warehouse then
		-- shelves along the back, chests on the floor in front of them
		for _, sx in { -1, 1 } do
			part(m, { Name = "Shelf", Size = Vector3.new(math.min(16, w / 2 - 3), 6, 2.5), CFrame = bcf * CFrame.new(sx * w / 4, 3.2, d / 2 - 2.5), Color = st.trim, Material = Enum.Material.Metal })
			table.insert(spots, (bcf * CFrame.new(sx * w / 4 + rng:NextNumber(-2, 2), 0.4, rng:NextNumber(-d / 4, d / 4))).Position)
		end
	else
		local function rampSide(s: number): number
			return if s % 2 == 0 then 1 else -1
		end
		for s = 0, stories - 1 do
			local y = s * CITY_STORY
			-- floors above the ground have a hole over the ramp that comes up from below
			if s > 0 then
				local sg = rampSide(s - 1)
				local hw, hz = 7.5, d / 2 - 19.5
				local mainW = w - hw
				part(m, { Name = "Floor", Size = Vector3.new(mainW, 1, d), CFrame = bcf * CFrame.new(-sg * (w - mainW) / 2, y - 0.5, 0), Color = st.floor, Material = Enum.Material.Concrete })
				part(m, { Name = "Floor", Size = Vector3.new(hw, 1, hz + d / 2), CFrame = bcf * CFrame.new(sg * (w / 2 - hw / 2), y - 0.5, (hz - d / 2) / 2), Color = st.floor, Material = Enum.Material.Concrete })
			end
			-- ramp up to the next floor (or the roof), low end at the back
			local toRoof = s == stories - 1 and o.roof == true
			if s < stories - 1 or toRoof then
				local sg = rampSide(s)
				local rcf = bcf * CFrame.new(sg * (w / 2 - 4), y + CITY_STORY / 2, d / 2 - 10) * CFrame.Angles(0, math.pi, 0)
				local ramp = part(m, { ClassName = "WedgePart", Name = "Ramp", Size = Vector3.new(6, CITY_STORY, 18), CFrame = rcf, Color = st.trim, Material = Enum.Material.DiamondPlate })
				-- the kit's stairs climb toward their own back, the ramp toward its front: turn the art
				skin(m, { "City_" .. style .. "_Stairs" }, rcf * CFrame.Angles(0, math.pi, 0), Vector3.new(6, CITY_STORY, 18), { ramp }, st.trim)
				if toRoof then
					roofHole = sg
				end
			end
			-- a chest spot in the middle of this floor (clear of both ramp sides)
			local half = if stories == 1 and not o.roof then w / 2 - 2.5 else math.max(0.5, w / 2 - 8.5)
			table.insert(spots, (bcf * CFrame.new(rng:NextNumber(-half, half), y + 0.4, rng:NextNumber(-d / 2 + 3, d / 2 - 3))).Position)
		end
	end
	-- roof (with a hole and a low wall round it when you can walk up there)
	if roofHole ~= 0 then
		local hw, hz = 7.5, d / 2 - 19.5
		local mainW = w - hw
		part(m, { Name = "Roof", Size = Vector3.new(mainW + 0.5, 1, d + 1), CFrame = bcf * CFrame.new(-roofHole * (w - mainW) / 2 - roofHole * 0.25, top + 0.5, 0), Color = st.trim, Material = Enum.Material.Metal })
		part(m, { Name = "Roof", Size = Vector3.new(hw + 0.5, 1, hz + d / 2 + 0.5), CFrame = bcf * CFrame.new(roofHole * (w / 2 - hw / 2 + 0.25), top + 0.5, (hz - d / 2) / 2 - 0.25), Color = st.trim, Material = Enum.Material.Metal })
		for _, side in sides do
			part(m, { Name = "Parapet", Size = Vector3.new(side.len + 1, 3, 0.8), CFrame = bcf * side.cf * CFrame.new(0, top + 2.5, 0), Color = st.wall, Material = st.mat })
		end
		local half = math.max(0.5, w / 2 - 8.5)
		table.insert(spots, (bcf * CFrame.new(rng:NextNumber(-half, half), top + 1.4, rng:NextNumber(-d / 2 + 3, -d / 2 + 8))).Position)
	else
		part(m, { Name = "Roof", Size = Vector3.new(w + 1, 1, d + 1), CFrame = bcf * CFrame.new(0, top + 0.5, 0), Color = st.trim, Material = Enum.Material.Metal })
	end
	-- glowing roof edge (Ryan, Dec 13: it lit up the whole ceiling inside): a slab hidden inside
	-- the roof so only its rim shows, or four edge strips when the roof has a stair hole
	if roofHole == 0 then
		part(m, { Name = "RoofLight", Size = Vector3.new(w + 1.2, 0.3, d + 1.2), CFrame = bcf * CFrame.new(0, top + 0.5, 0), Color = st.light, Material = Enum.Material.Neon, CanCollide = false })
	else
		for _, side in sides do
			part(m, { Name = "RoofLight", Size = Vector3.new(side.len + 1.2, 0.3, 0.3), CFrame = bcf * side.cf * CFrame.new(0, top + 0.5, -0.75), Color = st.light, Material = Enum.Material.Neon, CanCollide = false })
		end
	end
	-- corner posts: one tall post (small towns), one per floor with imported Corner art
	local cornerArt = WorldArt.pick({ "City_" .. style .. "_Corner" }) ~= nil
	if cornerArt or not o.simple then
		for _, sx in { -1, 1 } do
			for _, sz in { -1, 1 } do
				for s = 0, if cornerArt then rows - 1 else 0 do
					local h = if cornerArt then CITY_STORY else top
					local post = part(m, { Name = "Corner", Size = Vector3.new(1.4, h, 1.4), CFrame = bcf * CFrame.new(sx * w / 2, s * CITY_STORY + h / 2, sz * d / 2), Color = st.trim, Material = Enum.Material.Metal })
					-- corner art is 10 tall: it covers the bottom of the post, the post shows above
					skin(m, { "City_" .. style .. "_Corner" }, post.CFrame * CFrame.new(0, (ART_WALL_H - h) / 2, 0), Vector3.new(1.4, ART_WALL_H, 1.4), {}, st.trim)
				end
			end
		end
	end
	-- a vault: windows are solid and a locked door fills the doorway
	if o.vault then
		for _, d2 in m:GetDescendants() do
			if d2:IsA("BasePart") and d2.Name == "WindowPane" then
				-- vault windows: thick dark armoured glass
				d2.CanCollide = true
				d2.Transparency = 0.2
				d2.Color = Color3.fromRGB(60, 50, 30)
			end
		end
		local n = w // CITY_SEG
		local x = -w / 2 + CITY_SEG / 2 + (n // 2) * CITY_SEG
		local door = part(m, { Name = "VaultDoor", Size = Vector3.new(CITY_SEG, 9, 1.4), CFrame = bcf * CFrame.new(x, 4.5, -d / 2), Color = Color3.fromRGB(200, 160, 40), Material = Enum.Material.DiamondPlate })
		part(m, { Name = "VaultLight", Size = Vector3.new(CITY_SEG + 0.4, 0.4, 1.6), CFrame = bcf * CFrame.new(x, 9.2, -d / 2), Color = Color3.fromRGB(255, 70, 70), Material = Enum.Material.Neon, CanCollide = false })
		vaultDoor(door :: BasePart)
	end
	-- a few props inside (Ryan, Dec 15): imported alien pieces, crates, tanks. 0-2 per floor,
	-- front half of the room (ramps are at the back), never on a chest spot. Few parts: phones.
	do
		local floors = if warehouse then 1 else stories
		for s = 0, floors - 1 do
			local n = if o.simple then (if rng:NextNumber() < 0.5 then 1 else 0) else rng:NextInteger(0, 2)
			for _ = 1, n do
				local pick = PROPS[rng:NextInteger(1, #PROPS)]
				if w > pick.size.X + 6 and d > pick.size.Z + 8 then
					local px = rng:NextNumber(-w / 2 + pick.size.X / 2 + 2, w / 2 - pick.size.X / 2 - 2)
					local pz = rng:NextNumber(-d / 2 + pick.size.Z / 2 + 2, -2)
					local pcf = bcf * CFrame.new(px, s * CITY_STORY + pick.size.Y / 2, pz) * CFrame.Angles(0, if pick.size.X > 8 then (if rng:NextNumber() < 0.5 then 0 else math.pi) else rng:NextNumber(0, math.pi * 2), 0)
					local clear = math.abs(px) > 3 + pick.size.X / 2 or pz < -6 - pick.size.Z / 2 -- keep the front door way open
					for _, sp in spots do
						if (sp - pcf.Position).Magnitude < 4 + pick.size.X / 2 then
							clear = false
						end
					end
					if clear then
						local base = part(m, { Name = "Prop", Size = pick.size, CFrame = pcf, Color = pick.color, Material = Enum.Material.Metal })
						skin(m, pick.names, pcf, pick.size, { base }, pick.color)
					end
				end
			end
		end
	end
	if o.lamp ~= false then
		local lamp = part(m, { Name = "Lamp", Size = Vector3.new(2, 0.3, 2), CFrame = bcf * CFrame.new(0, CITY_STORY - 1.2, -d / 4), Color = st.light, Material = Enum.Material.Neon, CanCollide = false })
		local pl = Instance.new("PointLight")
		pl.Color = st.light
		pl.Range = 30
		pl.Brightness = 1.2
		pl.Parent = lamp
	end
	m.Parent = parent
	-- everything 20% bigger (Ryan, Dec 15), grown from the building's ground centre
	if BUILDING_SCALE ~= 1 then
		local ok = pcall(function()
			m.WorldPivot = bcf
			m:ScaleTo(BUILDING_SCALE)
		end)
		if ok then
			for i, sp in spots do
				spots[i] = bcf.Position + (sp - bcf.Position) * BUILDING_SCALE
			end
		end
	end
	return spots
end

-- Building layouts (Ryan, Dec 13: 20+ kinds, mixes like a warehouse with apartments on one
-- side). Each fits a lot W wide x D deep (front = -Z, the street side). Blocks:
-- { x, z (centre in the lot), w, d, stories, kind ("b" building, "wh" warehouse), roof }.
type Block = { x: number, z: number, w: number, d: number, s: number, wh: boolean?, roof: boolean? }
type Layout = { name: string, W: number, D: number, blocks: { Block } }
local LAYOUTS: { Layout } = {
	{ name = "Shack", W = 12, D = 12, blocks = { { x = 0, z = 0, w = 12, d = 12, s = 1 } } },
	{ name = "House", W = 16, D = 20, blocks = { { x = 0, z = 0, w = 16, d = 20, s = 1, roof = true } } },
	{ name = "Two-Story House", W = 16, D = 20, blocks = { { x = 0, z = 0, w = 16, d = 20, s = 2 } } },
	{ name = "Rooftop House", W = 16, D = 24, blocks = { { x = 0, z = 0, w = 16, d = 24, s = 2, roof = true } } },
	{ name = "Apartment", W = 20, D = 24, blocks = { { x = 0, z = 0, w = 20, d = 24, s = 3, roof = true } } },
	{ name = "Wide Apartment", W = 28, D = 24, blocks = { { x = 0, z = 0, w = 28, d = 24, s = 3 } } },
	{ name = "Corner Store", W = 20, D = 20, blocks = { { x = 0, z = 0, w = 20, d = 20, s = 1, roof = true } } },
	{ name = "Big Hall", W = 32, D = 24, blocks = { { x = 0, z = 0, w = 32, d = 24, s = 1 } } },
	{ name = "Small Warehouse", W = 28, D = 28, blocks = { { x = 0, z = 0, w = 28, d = 28, s = 1, wh = true } } },
	{ name = "Big Warehouse", W = 40, D = 32, blocks = { { x = 0, z = 0, w = 40, d = 32, s = 1, wh = true } } },
	{ name = "Warehouse + Apartments", W = 48, D = 32, blocks = { { x = -8, z = 0, w = 32, d = 32, s = 1, wh = true }, { x = 16, z = -4, w = 16, d = 24, s = 3, roof = true } } },
	{ name = "Warehouse + Office", W = 44, D = 28, blocks = { { x = 8, z = 0, w = 28, d = 28, s = 1, wh = true }, { x = -14, z = -4, w = 16, d = 20, s = 2 } } },
	{ name = "Depot", W = 24, D = 36, blocks = { { x = 0, z = 6, w = 24, d = 24, s = 1, wh = true }, { x = 4, z = -12, w = 12, d = 12, s = 1 } } },
	{ name = "L House", W = 28, D = 32, blocks = { { x = -6, z = -6, w = 16, d = 20, s = 2 }, { x = 8, z = 0, w = 12, d = 32, s = 1 } } },
	{ name = "L Shop", W = 36, D = 32, blocks = { { x = 6, z = -6, w = 24, d = 20, s = 1, roof = true }, { x = -12, z = 0, w = 12, d = 32, s = 1 } } },
	{ name = "L Tower", W = 32, D = 32, blocks = { { x = -8, z = -4, w = 16, d = 24, s = 3, roof = true }, { x = 10, z = 4, w = 12, d = 24, s = 1 } } },
	{ name = "Townhouses", W = 48, D = 20, blocks = { { x = -16, z = 0, w = 16, d = 20, s = 2 }, { x = 0, z = 0, w = 16, d = 20, s = 3 }, { x = 16, z = 0, w = 16, d = 20, s = 2, roof = true } } },
	{ name = "Duplex", W = 32, D = 20, blocks = { { x = -8, z = 0, w = 16, d = 20, s = 2 }, { x = 8, z = 0, w = 16, d = 20, s = 2, roof = true } } },
	{ name = "Twin Towers", W = 40, D = 24, blocks = { { x = -12, z = 0, w = 16, d = 24, s = 3, roof = true }, { x = 12, z = 0, w = 16, d = 24, s = 3 } } },
	{ name = "U Block", W = 40, D = 32, blocks = { { x = -14, z = 0, w = 12, d = 32, s = 1 }, { x = 14, z = 0, w = 12, d = 32, s = 1 }, { x = 0, z = 10, w = 16, d = 12, s = 1 } } },
	{ name = "Garage House", W = 32, D = 20, blocks = { { x = -10, z = 2, w = 12, d = 16, s = 1 }, { x = 6, z = 0, w = 20, d = 20, s = 2 } } },
	{ name = "Tower + Shop", W = 36, D = 24, blocks = { { x = -10, z = 0, w = 16, d = 24, s = 3, roof = true }, { x = 8, z = -4, w = 20, d = 16, s = 1 } } },
	{ name = "Stepped Block", W = 48, D = 24, blocks = { { x = -16, z = 0, w = 16, d = 24, s = 3 }, { x = 0, z = 0, w = 16, d = 24, s = 2 }, { x = 16, z = 0, w = 16, d = 24, s = 1, roof = true } } },
	{ name = "Mini Mall", W = 36, D = 20, blocks = { { x = -12, z = 0, w = 12, d = 20, s = 1 }, { x = 0, z = 0, w = 12, d = 20, s = 1 }, { x = 12, z = 0, w = 12, d = 20, s = 1 } } },
	{ name = "Warehouse Row", W = 56, D = 28, blocks = { { x = -14, z = 0, w = 28, d = 28, s = 1, wh = true }, { x = 14, z = 0, w = 28, d = 28, s = 1, wh = true } } },
}
-- Everything twice as wide and deep as first built: 4x the room inside (Ryan, Dec 13).
-- Lots and block spots grow another 20% to fit the bigger buildings (BUILDING_SCALE); the
-- block sizes stay as built (the building model is scaled up afterwards).
local LAYOUT_SCALE = 2
for _, L in LAYOUTS do
	L.W *= LAYOUT_SCALE * BUILDING_SCALE
	L.D *= LAYOUT_SCALE * BUILDING_SCALE
	for _, b in L.blocks do
		b.x *= LAYOUT_SCALE * BUILDING_SCALE
		b.z *= LAYOUT_SCALE * BUILDING_SCALE
		b.w *= LAYOUT_SCALE
		b.d *= LAYOUT_SCALE
	end
end
POIService.LAYOUTS = LAYOUTS

-- Build one layout on a lot. `lcf` = lot centre (front faces -Z). Returns chest spots and how
-- many building blocks went up.
-- `vault`: make one single-story block a locked vault; its chest spots come back third.
local function layoutAt(parent: Instance, lcf: CFrame, L: Layout, style: string, simple: boolean, vault: boolean?): ({ Vector3 }, number, { Vector3 }?, Block?)
	local spots = {}
	local vaultBlock: Block? = nil
	local vaultSpots: { Vector3 }? = nil
	for _, b in L.blocks do
		local bcf = lcf * CFrame.new(b.x, 0, b.z)
		local isVault = vault == true and vaultSpots == nil and not b.wh
		local got = cityBuilding(parent, bcf, b.w, b.d, b.s, style, { roof = b.roof, warehouse = b.wh, simple = simple, lamp = not simple or rng:NextNumber() < 0.25, vault = isVault })
		if isVault then
			vaultSpots = got
			vaultBlock = b
		else
			for _, sp in got do
				table.insert(spots, sp)
			end
		end
	end
	return spots, #L.blocks, vaultSpots, vaultBlock
end

-- A random layout that fits in `maxW` x `maxD`.
local function pickLayout(maxW: number, maxD: number): Layout?
	local fits = {}
	for _, L in LAYOUTS do
		if L.W <= maxW and L.D <= maxD then
			table.insert(fits, L)
		end
	end
	return if #fits > 0 then fits[rng:NextInteger(1, #fits)] else nil
end

-- Every city in this server: { name, pos (plaza centre), body (nil = floating), planet }.
POIService.cities = {} :: { { name: string, pos: Vector3, body: any?, planet: string, radius: number? } }

-- A city on the ground at `top` (plaza centre). Buildings ring the plaza with doors facing in.
-- Ground height samples under a lot of size w x d at `cf` (its x/z only).
local function lotSpan(body: any, cf: CFrame, w: number, d: number): (number, number)
	local hi, lo = -math.huge, math.huge
	for _, cx in { -0.5, 0, 0.5 } do
		for _, cz in { -0.5, 0, 0.5 } do
			local q = cf * Vector3.new(cx * w, 0, cz * d)
			local y = surfaceY(body, q.X, q.Z)
			hi, lo = math.max(hi, y), math.min(lo, y)
		end
	end
	return hi, lo
end

-- A town building that sits right on the planet (Ryan, Dec 15: "one planet unit, no
-- outcropping"): level, on a ground-coloured foundation just big enough for the slope under
-- it, with steps up to each door. Returns the levelled lot frame.
local function seatLot(m: Instance, body: any, cf: CFrame, L: Layout, footing: Color3): CFrame
	local hi, lo = lotSpan(body, cf, L.W, L.D)
	local lcf = cf - Vector3.new(0, cf.Position.Y, 0) + Vector3.new(0, hi + 0.3, 0)
	local fh = hi - lo + 4
	part(m, { Name = "Foundation", Size = Vector3.new(L.W + 6, fh, L.D + 4), CFrame = lcf * CFrame.new(0, -fh / 2, 0), Color = footing, Material = Enum.Material.Ground })
	for _, b in L.blocks do
		local door = lcf * Vector3.new(b.x, 0, b.z - b.d * BUILDING_SCALE / 2)
		local drop = hi + 0.3 - surfaceY(body, door.X, door.Z)
		if drop > 1.5 then
			local run = drop * 2
			part(m, { ClassName = "WedgePart", Name = "Steps", Size = Vector3.new(8, drop + 1, run), CFrame = lcf * CFrame.new(b.x, -(drop + 1) / 2, b.z - b.d * BUILDING_SCALE / 2 - run / 2), Color = footing, Material = Enum.Material.Concrete })
		end
	end
	return lcf
end

-- ONE vault per planet (Ryan, Dec 15): each server picks which of the planet's cities has it.
local VAULT_CANDIDATES: { [string]: { string } } = {
	mars = { "Neo Harbor", "Red Rock City", "Dusty Port" },
	ember = { "Cinder Town", "Lava Gate" },
	frostara = { "Iron Bay", "Snowcap", "Icehold" },
	verdan = { "Titan Metro", "Vine Town", "Leafport", "Mossville" },
	crystalis = { "Prism City", "Shardhaven" },
	jovia = { "Sky Harbor", "Stormview" },
}
POIService.vaultCity = {} :: { [string]: string }
for planet, names in VAULT_CANDIDATES do
	POIService.vaultCity[planet] = names[rng:NextInteger(1, #names)]
end
local function hasVault(planet: string, name: string): boolean
	return POIService.vaultCity[planet] == name
end
POIService.townBuildings = {} :: { [string]: number }
POIService.townRadius = {} :: { [string]: number }
-- A low round pad right on the ground (no plateau): crash sites (Ryan, Dec 15: no ledges)
local function groundPad(parent: Instance, body: any, x: number, z: number, diameter: number, color: Color3): Vector3
	local hi, lo = lotSpan(body, CFrame.new(x, 0, z), diameter * 0.8, diameter * 0.8)
	local fh = hi - lo + 3
	part(parent, { Name = "CrashPad", Size = Vector3.new(fh, diameter, diameter), CFrame = CFrame.new(x, hi - fh / 2 + 0.5, z) * CFrame.Angles(0, 0, math.rad(90)), Color = color, Material = Enum.Material.Ground, Shape = Enum.PartType.Cylinder })
	return Vector3.new(x, hi + 0.5, z)
end

local function city(parent: Instance, top: Vector3, name: string, style: string, planetKey: string, body: any?, guardTier: number, big: boolean?, squeeze: number?, footing: Color3?)
	local m = Instance.new("Model")
	m.Name = "City_" .. name
	m.Parent = parent
	local st = CITY_STYLES[style]
	-- `footing` given: the town hugs the planet (no plateau under it)
	local hug = footing ~= nil and body ~= nil
	if hug then
		local hi, lo = lotSpan(body, CFrame.new(top), 70, 70)
		top = Vector3.new(top.X, hi, top.Z)
		local fh = hi - lo + 4
		part(m, { Name = "PlazaBase", Size = Vector3.new(fh, 74, 74), CFrame = CFrame.new(top - Vector3.new(0, fh / 2, 0)) * CFrame.Angles(0, 0, math.rad(90)), Color = footing, Material = Enum.Material.Ground, Shape = Enum.PartType.Cylinder })
	end
	local base = CFrame.new(top) * CFrame.Angles(0, rng:NextNumber(0, math.pi * 2), 0)
	-- plaza: glowing ring and a landing circle for ships
	part(m, { Name = "Plaza", Size = Vector3.new(0.3, 70, 70), CFrame = base * CFrame.new(0, 0.1, 0) * CFrame.Angles(0, 0, math.rad(90)), Color = st.floor, Material = Enum.Material.Concrete, Shape = Enum.PartType.Cylinder })
	part(m, { Name = "PlazaRing", Size = Vector3.new(0.35, 71, 71), CFrame = base * CFrame.new(0, 0.05, 0) * CFrame.Angles(0, 0, math.rad(90)), Color = st.light, Material = Enum.Material.Neon, Shape = Enum.PartType.Cylinder, CanCollide = false })
	-- a little wild garden at the plaza's edge (Ryan, Dec 13)
	-- (rare, Ryan: only about 1 town in 4 has one)
	if S and S.Farm and rng:NextNumber() < 0.25 then
		pcall(S.Farm.wildPlot, m, base * CFrame.new(0, 0.25, 27))
	end
	local allSpots: { Vector3 } = {}
	-- big towns (Ryan, Dec 14: Ember and Crystalis felt small next to Mars) add an outer ring
	-- Ryan, Dec 14: a planet without a big city gets two towns of 15-25 buildings each
	local vaultSpots: { Vector3 }? = nil
	local vaultFrom = rng:NextInteger(1, 2) -- a random building gets the vault
	local wantVault = hasVault(planetKey, name)
	-- buildings ring the plaza; each ring only takes as many as fit side by side, so neighbours
	-- never push into each other (Ryan, Dec 15), and the outer ring starts past the inner one
	local rings: { { n: number, r: number } } = if big then { { n = 7, r = 50 }, { n = if squeeze then 13 else 18, r = 0 } } else { { n = rng:NextInteger(5, 7), r = 56 } }
	local GAP = 6
	local nextR = 0
	for ri, ring in rings do
		local r = math.max(ring.r, nextR)
		local picks: { Layout } = {}
		local used, deepest = 0, 0
		for _ = 1, ring.n do
			local L = pickLayout(48, 48) :: Layout
			local need = (L.W + GAP) / r
			if used + need > math.pi * 2 then
				break
			end
			used += need
			deepest = math.max(deepest, L.D)
			table.insert(picks, L)
		end
		nextR = r + deepest + 10
		local spare = (math.pi * 2 - used) / math.max(#picks, 1)
		local a = rng:NextNumber(0, math.pi * 2)
		for i, L in picks do
			local half = (L.W + GAP) / r / 2
			a += half
			local bcf = base * CFrame.Angles(0, a, 0) * CFrame.new(0, 0, -(r + L.D / 2)) * CFrame.Angles(0, math.pi, 0)
			a += half + spare
			if hug then
				bcf = seatLot(m, body, bcf, L, footing :: Color3)
			end
			local sp, _, vs = layoutAt(m, bcf, L, style, false, wantVault and vaultSpots == nil and (ri > 1 or i >= vaultFrom))
			for _, p2 in sp do
				table.insert(allSpots, p2)
			end
			if vs and #vs > 0 then
				vaultSpots = vs
			end
		end
		POIService.townBuildings[name] = (POIService.townBuildings[name] or 0) + #picks
		POIService.townRadius[name] = r + deepest
	end
	-- 5-10 chests in random buildings and floors (a fresh number every refill, Ryan); big towns 10-18
	areaLoot(allSpots, m, "city", Game.Areas.cityRespawn, name .. " Chest", 6, if big then { 10, 18 } else { 5, 10 })
	if vaultSpots then
		areaLoot(vaultSpots, m, "vault", Game.Vaults.respawn, name .. " Vault Chest", 6, { 1, 1 })
	end
	marker(top + Vector3.new(0, 4, 0), name, st.light, "poi")
	guards(top, guardTier, 2, true)
	if big then
		guards(top + (base.LookVector * 130), guardTier, 2, true)
	end
	table.insert(POIService.cities, { name = name, pos = top, body = body, planet = planetKey, radius = math.max(POIService.townRadius[name] or 0, if big then 180 else 100) })
end

local CITY_DIAMETER = 230 -- room for the 20% bigger buildings (Ryan, Dec 15)

-- Cities on a round planet, spread around its top (clear of its landing pad).
local function planetCities(key: string, names: { string }, style: string, padDiameter: number, guardTier: number, color: Color3, cannonTier: number?, big: boolean?)
	local b = POIService.BODIES[key]
	local R = b.size / 2
	local onMega = megaOn(key) ~= nil
	-- beside a big city there is only room for small towns on the flat top (Ryan, Dec 15: big
	-- towns there hung off the planet or sat on tall foundations down its curve)
	if onMega then
		big = false
	end
	local D = if big then CITY_DIAMETER * 1.8 else CITY_DIAMETER
	local horiz = math.min(padDiameter / 2 + D / 2 + (if big then 60 else 30), R * 0.55)
	-- a town that would poke past the planet's flat top goes compact (Crystalis and Ember are
	-- small planets; next to a big city there's no room either)
	local flatR = if b.flatTop then (b.flat or FLAT).r0 else R * 0.5
	local compact = big and (onMega or horiz + D / 2 > flatR)
	if compact then
		D = 310 -- two packed rings reach about 155 studs out
		horiz = math.min(padDiameter / 2 + D / 2 + 10, flatR - D / 2 + 30)
	end
	-- turn the towns so they stay clear of caves already on this planet (Ember's sits by its pad)
	local a0, best = rng:NextNumber(0, math.pi * 2), -1
	for k = 0, 23 do
		local tryA = k / 24 * math.pi * 2
		local worst = math.huge
		for i = 1, #names do
			local a = tryA + (i - 1) / #names * math.pi * 2
			local c = Vector3.new(b.pos.X + math.cos(a) * horiz, 0, b.pos.Z + math.sin(a) * horiz)
			for _, cp in POIService.caveSpots do
				if Vector2.new(cp.X - b.pos.X, cp.Z - b.pos.Z).Magnitude < R then
					worst = math.min(worst, Vector2.new(cp.X - c.X, cp.Z - c.Z).Magnitude)
				end
			end
		end
		if worst > best + 1 then
			best, a0 = worst, tryA
		end
	end
	for i, name in names do
		local a = a0 + (i - 1) / #names * math.pi * 2
		local x, z = b.pos.X + math.cos(a) * horiz, b.pos.Z + math.sin(a) * horiz
		-- a planet with a big city: towns sit round the city (spot 1 is its landing pad)
		local rx, rz = POIService.ringSpot(key, i + 2)
		if rx and rz then
			x, z = rx, rz
		end
		local top = Vector3.new(x, surfaceY(b, x, z), z)
		local ground = color:Lerp(Color3.new(0, 0, 0), 0.15)
		if not b.flatTop then
			top = plateau(folder, b, x, z, D, color, color:Lerp(Color3.new(0, 0, 0), 0.25))
			ground = nil :: any
		end
		city(folder, top, name, style, key, b, guardTier, big, if compact then 0.72 else nil, ground)
		-- planets without a big city: their cannons stand round the towns (Game.PlanetCannons)
		local pc = Game.PlanetCannons[key]
		if pc and not onMega then
			local total = rng:NextInteger(pc.min, pc.max)
			local n = math.floor(total / #names) + (if i <= total % #names then 1 else 0)
			local rr = (POIService.townRadius[name] or D / 2) + 14
			for k = 1, n do
				local ca = k / n * math.pi * 2 + rng:NextNumber(-0.3, 0.3)
				local cx, cz = top.X + math.cos(ca) * rr, top.Z + math.sin(ca) * rr
				table.insert(POIService.cannons, { pos = Vector3.new(cx, surfaceY(b, cx, cz), cz), tier = pc.tier })
			end
		end
	end
end

local function buildCities()
	-- Mars: two towns farther out than its other places
	for i, name in { "Red Rock City", "Dusty Port" } do
		local rx, rz = POIService.ringSpot("mars", (POIService.marsRing or { 1, 2, 3, 4, 5 })[i + 3])
		local x: number, z: number = rx or 520 * i, rz or 0
		-- Mars towns hug the ground too (Ryan, Dec 15: no ledges)
		city(folder, Vector3.new(x, marsY(x, z), z), name, "MARS", "mars", MARS_BODY, 1, nil, nil, Color3.fromRGB(150, 78, 48))
	end
	planetCities("ember", { "Cinder Town", "Lava Gate" }, "EMBER", 170, 2, Color3.fromRGB(110, 60, 40), nil, true)
	planetCities("frostara", { "Snowcap", "Icehold" }, "FROST", 150, 2, Color3.fromRGB(215, 235, 250), nil, true)
	planetCities("verdan", { "Vine Town", "Leafport", "Mossville" }, "VERDAN", 170, 3, Color3.fromRGB(70, 120, 60), nil, true)
	planetCities("crystalis", { "Prism City", "Shardhaven" }, "CRYSTAL", 140, 3, Color3.fromRGB(70, 50, 110), 3, true)
	-- Jovia: floating sky towns above the clouds
	local b = POIService.BODIES.jovia
	local R = b.size / 2
	local a0 = rng:NextNumber(0, math.pi * 2)
	local SKY_D = CITY_DIAMETER * 1.9 -- big sky towns (15-25 buildings each, Ryan)
	local joviaCannons = rng:NextInteger(Game.PlanetCannons.jovia.min, Game.PlanetCannons.jovia.max)
	for i, name in { "Sky Harbor", "Stormview" } do
		local a = a0 + (i - 1) * math.pi + math.pi / 3
		local dir = Vector3.new(math.cos(a) * 0.77, 0.64, math.sin(a) * 0.77).Unit
		local center = b.pos + dir * (R + 160)
		local disc = part(folder, { Name = "SkyDisc", Size = Vector3.new(6, SKY_D, SKY_D), CFrame = CFrame.new(center - Vector3.new(0, 3, 0)) * CFrame.Angles(0, 0, math.rad(90)), Color = Color3.fromRGB(225, 220, 210), Material = Enum.Material.Metal, Shape = Enum.PartType.Cylinder })
		part(folder, { Name = "SkyRim", Size = Vector3.new(1, SKY_D + 1, SKY_D + 1), CFrame = disc.CFrame * CFrame.new(-2.6, 0, 0), Color = Color3.fromRGB(255, 200, 90), Material = Enum.Material.Neon, Shape = Enum.PartType.Cylinder, CanCollide = false })
		local under = part(folder, { Name = "SkyHull", Size = Vector3.new(30, SKY_D * 0.75, SKY_D * 0.75), CFrame = CFrame.new(center - Vector3.new(0, 20, 0)) * CFrame.Angles(0, 0, math.rad(90)), Color = Color3.fromRGB(160, 150, 140), Material = Enum.Material.Metal, Shape = Enum.PartType.Cylinder })
		local _ = under
		city(folder, center, name, "SKY", "jovia", nil, 4, true)
		-- Jovia has the most and strongest cannons (Game.PlanetCannons), round each sky disc's rim
		local pc = Game.PlanetCannons.jovia
		local n = joviaCannons
		n = math.floor(n / 2) + (if i == 1 then n % 2 else 0)
		for k = 1, n do
			local ca = k / n * math.pi * 2 + rng:NextNumber(-0.2, 0.2)
			table.insert(POIService.cannons, { pos = center + Vector3.new(math.cos(ca), 0, math.sin(ca)) * (SKY_D / 2 - 10), tier = pc.tier })
		end
	end
end


-- Big city (Ryan, Dec 13): a huge floating platform with a main avenue down the middle, cross
-- streets ending in cul-de-sacs, and ~100 buildings from the layout list (warehouses,
-- apartments, L shapes, rooftops). Built with fewer parts per building for phones.
local function buildMegaCity(c: any)
	local W, Lz = c.size[1], c.size[2]
	local body = if c.planet == "mars" then MARS_BODY else POIService.BODIES[c.planet]
	local a = (POIService.megaAngle or {})[c.key] or 0
	local st = CITY_STYLES[c.style]
	local m = Instance.new("Model")
	m.Name = "MegaCity_" .. c.key
	m.Parent = folder
	-- The city follows the round planet (Ryan, Dec 13: a flat slab looked like it floated):
	-- streets lie on the ground, and each building stands level on its own foundation.
	-- `flat` = the city's own x/z directions at height 0 over the planet's middle.
	local flat = CFrame.new(body.pos.X, 0, body.pos.Z) * CFrame.Angles(0, a, 0)
	local function ground(lx: number, lz: number): Vector3
		local p = flat * Vector3.new(lx, 0, lz)
		return Vector3.new(p.X, surfaceY(body, p.X, p.Z), p.Z)
	end
	-- lying on the ground at a spot, the city's -Z still pointing "forward"
	local function onGround(lx: number, lz: number): CFrame
		local p = ground(lx, lz)
		local up = (p - body.pos).Unit
		local right = flat.LookVector:Cross(up).Unit
		return CFrame.fromMatrix(p, right, up)
	end
	local pos = ground(0, 0)
	local asphalt = Color3.fromRGB(45, 47, 52)
	-- a straight road from local (x0, z0) to (x1, z1), `width` wide, in short pieces so it
	-- hugs the curve
	local function road(x0: number, z0: number, x1: number, z1: number, width: number, color: Color3?, name: string?)
		local len = math.sqrt((x1 - x0) ^ 2 + (z1 - z0) ^ 2)
		local n = math.max(1, math.ceil(len / 30))
		local alongX = math.abs(x1 - x0) > math.abs(z1 - z0)
		for i = 0, n - 1 do
			local t = (i + 0.5) / n
			local cf = onGround(x0 + (x1 - x0) * t, z0 + (z1 - z0) * t)
			local l = len / n + 1
			part(m, {
				Name = name or "Road",
				Size = if alongX then Vector3.new(l, 0.6, width) else Vector3.new(width, 0.6, l),
				CFrame = cf * CFrame.new(0, if name then 0.15 else 0, 0),
				Color = color or asphalt,
				Material = if name then Enum.Material.Neon else Enum.Material.Asphalt,
				CanCollide = false,
			})
		end
	end
	local AV = 18 * 1.05 -- half the avenue width (5% wider, Ryan Dec 15)
	road(0, -Lz / 2, 0, Lz / 2, AV * 2)
	road(0, -Lz / 2 + 5, 0, Lz / 2 - 5, 0.6, st.light, "Lane")
	-- street lamps along the avenue (glow only, no real lights: cheaper on phones)
	for z = -Lz / 2 + 20, Lz / 2 - 20, 40 do
		for _, sx in { -1, 1 } do
			local g = ground(sx * (AV + 1), z)
			part(m, { Name = "LampPost", Size = Vector3.new(0.6, 10, 0.6), CFrame = CFrame.new(g + Vector3.new(0, 4.5, 0)), Color = st.trim, Material = Enum.Material.Metal })
			part(m, { Name = "LampTop", Size = Vector3.new(1.6, 0.6, 1.6), CFrame = CFrame.new(g + Vector3.new(0, 9.7, 0)), Color = st.light, Material = Enum.Material.Neon, CanCollide = false })
		end
	end
	-- foundations look like the planet's own ground (terraces, not dark walls)
	local footing = Color3.fromHex(c.ground)
	-- rooftop extras (Ryan, Dec 13: mix in the radars, towers and tanks we already have)
	local function roofProp(cf: CFrame)
		local pick = rng:NextInteger(1, 3)
		if pick == 1 then
			local tower = part(m, { Name = "Tower", Size = Vector3.new(0.8, 17, 0.8), CFrame = cf * CFrame.new(0, 8.5, 0), Color = DARK, Material = Enum.Material.Metal })
			local blink = part(m, { Name = "Blink", Size = Vector3.new(1.2, 1.2, 1.2), CFrame = cf * CFrame.new(0, 17.5, 0), Color = Color3.fromRGB(255, 60, 60), Material = Enum.Material.Neon, CanCollide = false })
			skin(m, { "POI_Antenna" }, cf * CFrame.new(0, 9, 0), Vector3.new(2, 18, 2), { tower, blink })
		elseif pick == 2 then
			local dish = part(m, { Name = "Dish", Size = Vector3.new(0.6, 7, 7), CFrame = cf * CFrame.new(0, 7, 0) * CFrame.Angles(0, 0, math.rad(60)), Color = Color3.fromRGB(220, 220, 225), Material = Enum.Material.Metal })
			local mast = part(m, { Name = "Mast", Size = Vector3.new(0.8, 7, 0.8), CFrame = cf * CFrame.new(0, 3.5, 0), Color = DARK, Material = Enum.Material.Metal })
			skin(m, { "POI_RadarDish" }, cf * CFrame.new(0, 5.25, 0), Vector3.new(7, 10.5, 7), { dish, mast })
		else
			local tanks = {}
			for i = -1, 1 do
				local t = part(m, { Name = "Tank", Size = Vector3.new(4, 2.5, 2.5), CFrame = cf * CFrame.new(i * 3, 1.25, 0) * CFrame.Angles(0, 0, math.rad(90)), Color = Color3.fromRGB(200, 180, 60), Material = Enum.Material.Metal, Shape = Enum.PartType.Cylinder })
				table.insert(tanks, t)
			end
			skin(m, { "POI_FuelTanks" }, cf * CFrame.new(0, 1.25, 0), Vector3.new(20, 5, 5), tanks)
		end
	end
	local spots: { Vector3 } = {}
	local roofTops: { Vector3 } = {} -- plain roofs of tall buildings (cannon spots)
	-- one locked vault building somewhere in the city (Ryan, Dec 15)
	local megaVault: { Vector3 }? = nil
	local vaultAfter = rng:NextInteger(10, 60)
	local buildings = 0
	-- a layout on a lot (`lc` in the city's own x/z): level, on a foundation that fills the
	-- slope underneath
	local function put(lc: CFrame, L: Layout)
		local hi, lo = -math.huge, math.huge
		for _, cx in { -0.5, 0, 0.5 } do
			for _, cz in { -0.5, 0, 0.5 } do
				local q = lc * Vector3.new(cx * L.W, 0, cz * L.D)
				local y = ground(q.X, q.Z).Y
				hi, lo = math.max(hi, y), math.min(lo, y)
			end
		end
		local lcf = (flat * lc) + Vector3.new(0, hi + 0.3, 0)
		local fh = hi - lo + 4
		-- a bit wider than the lot so next-door foundations meet: no deep gaps between them
		-- (Ryan, Dec 13: walked into a trench with no floor)
		part(m, { Name = "Foundation", Size = Vector3.new(L.W + 8, fh, L.D + 4), CFrame = lcf * CFrame.new(0, -fh / 2, 0), Color = footing, Material = Enum.Material.Ground })
		-- a ramp from the street up to each front door when the slope leaves it high
		for _, b in L.blocks do
			local door = lc * Vector3.new(b.x, 0, b.z - b.d * BUILDING_SCALE / 2)
			local drop = hi + 0.3 - ground(door.X, door.Z).Y
			if drop > 1.5 then
				local run = drop * 2
				part(m, { ClassName = "WedgePart", Name = "Steps", Size = Vector3.new(8, drop + 1, run), CFrame = lcf * CFrame.new(b.x, -(drop + 1) / 2, b.z - b.d * BUILDING_SCALE / 2 - run / 2), Color = footing, Material = Enum.Material.Concrete })
			end
		end
		local sp, n, vs, vb = layoutAt(m, lcf, L, c.style, true, hasVault(c.planet, c.name) and megaVault == nil and buildings >= vaultAfter)
		buildings += n
		if vs and #vs > 0 then
			megaVault = vs
		end
		for _, b in L.blocks do
			if b == vb then
				continue -- the vault is one low closed room: nothing on its roof
			end
			if b.s >= 2 and not b.roof and not b.wh then
				table.insert(roofTops, (lcf * CFrame.new(b.x, b.s * CITY_STORY * BUILDING_SCALE + 1, b.z)).Position)
			end
			-- tall buildings with a plain roof sometimes get a mast, dish or tanks up top
			if b.s >= 2 and not b.roof and not b.wh and rng:NextNumber() < 0.35 then
				roofProp(lcf * CFrame.new(b.x + rng:NextNumber(-b.w / 4, b.w / 4), b.s * CITY_STORY * BUILDING_SCALE + 1, b.z + rng:NextNumber(-b.d / 4, b.d / 4)) * CFrame.Angles(0, rng:NextNumber(0, 6), 0))
			end
		end
		for _, p in sp do
			table.insert(spots, p)
		end
	end
	-- fill a frontage from `a` to `b` (along the lot's own x) with layouts up to `maxD` deep
	local function frontage(a: number, b: number, maxD: number, place: (number, Layout) -> ())
		local x = a
		while true do
			local L = pickLayout(b - x, maxD)
			if not L then
				break
			end
			place(x + L.W / 2, L)
			x += L.W + rng:NextInteger(2, 4)
		end
	end
	-- cross streets every 90 studs, each ending in a round cul-de-sac on both sides
	local streets = {}
	for z = -Lz / 2 + 110, Lz / 2 - 80, 150 do
		table.insert(streets, z)
	end
	local SW = 10 * 1.05 -- half a cross street's width (5% wider)
	local culX = W / 2 - 70
	for _, zs in streets do
		for _, sx in { -1, 1 } do
			road(sx * AV, zs, sx * culX, zs, SW * 2)
			part(m, { Name = "CulDeSac", Size = Vector3.new(0.6, 60, 60), CFrame = onGround(sx * culX, zs) * CFrame.Angles(0, 0, math.rad(90)), Color = asphalt, Material = Enum.Material.Asphalt, Shape = Enum.PartType.Cylinder, CanCollide = false })
			-- lots along both sides of the cross street, doors facing it
			for _, sz in { -1, 1 } do
				frontage(AV + 76, culX - 36, 64, function(x: number, L: Layout)
					local lz = zs + sz * (SW + 2 + L.D / 2)
					put(CFrame.new(sx * x, 0, lz) * CFrame.Angles(0, if sz > 0 then 0 else math.pi, 0), L)
				end)
			end
			-- 3 small houses round the cul-de-sac, facing its centre
			for _, deg in { -55, 0, 55 } do
				local L = pickLayout(32, 40)
				if L then
					local a = math.rad(deg)
					local dir = Vector3.new(sx * math.cos(a), 0, math.sin(a))
					local r = 30 + 2 + L.D / 2
					local p = Vector3.new(sx * culX, 0, zs) + dir * r
					put(CFrame.lookAt(p, p - dir), L :: Layout)
				end
			end
		end
	end
	-- two crashed ships in random cul-de-sacs (their crates join the city's chest spots)
	local culs = {}
	for _, zs in streets do
		for _, sx in { -1, 1 } do
			table.insert(culs, Vector2.new(sx * culX, zs))
		end
	end
	for _ = 1, math.min(2, #culs) do
		local cpos = table.remove(culs, rng:NextInteger(1, #culs)) :: Vector2
		local art = if rng:NextNumber() < 0.5 then "POI_Wreck_Freighter" else "POI_Wreck_Fighter"
		for _, p in wreck(m, onGround(cpos.X, cpos.Y) * CFrame.Angles(0, rng:NextNumber(0, 6), 0), 0.55, false, art) do
			table.insert(spots, p)
		end
	end
	-- the other cul-de-sacs get a wild garden or an alien outpost corner (Ryan, Dec 13: more
	-- depth from the assets we have, and gardens where seeds and plants can be picked)
	-- gardens are rare (Ryan): just one corner per big city has one
	local gardenAt = rng:NextInteger(1, math.max(1, #culs))
	for i, cpos in culs do
		local sx = if cpos.X > 0 then 1 else -1
		-- the cul-de-sac's own frame: -Z points back up the street toward the avenue
		local ccf = onGround(cpos.X, cpos.Y) * CFrame.Angles(0, if sx > 0 then math.pi / 2 else -math.pi / 2, 0)
		if i == gardenAt then
			pcall(S.Farm.wildPlot, m, ccf * CFrame.new(0, 0, 4))
			hut(m, ccf * CFrame.new(0, 0, 18), 12, 8, Color3.fromRGB(120, 100, 84)) -- open front faces the garden
			table.insert(spots, (ccf * CFrame.new(0, 1.3, 18)).Position)
		else
			local hcf = ccf * CFrame.new(-10, 0, 14) * CFrame.Angles(0, 0.3, 0)
			hut(m, hcf, 12, 9, Color3.fromRGB(110, 96, 86))
			table.insert(spots, (hcf * CFrame.new(0, 1.3, 0)).Position)
			roofProp(ccf * CFrame.new(12, 0.2, 12) * CFrame.Angles(0, rng:NextNumber(0, 6), 0))
			roofProp(ccf * CFrame.new(4, 0.2, -2) * CFrame.Angles(0, rng:NextNumber(0, 6), 0))
		end
	end
	-- the avenue frontage: both sides, in the gaps between cross streets
	local cuts = { -Lz / 2 + 6 }
	for _, zs in streets do
		table.insert(cuts, zs - SW - 2)
		table.insert(cuts, zs + SW + 2)
	end
	table.insert(cuts, Lz / 2 - 6)
	for i = 1, #cuts - 1, 2 do
		for _, sx in { -1, 1 } do
			frontage(cuts[i], cuts[i + 1], 72, function(z: number, L: Layout)
				local x = sx * (AV + 3 + L.D / 2)
				put(CFrame.new(x, 0, z) * CFrame.Angles(0, sx * math.pi / 2, 0), L)
			end)
		end
	end
	-- 20-45 chests in random spots, a fresh number every refill (Ryan, Dec 13)
	areaLoot(spots, m, "city", Game.Areas.cityRespawn, c.name .. " Chest", 6, { 20, 45 })
	if megaVault then
		areaLoot(megaVault, m, "vault", Game.Vaults.respawn, c.name .. " Vault Chest", 6, { 1, 1 })
	end
	-- guards walk the streets close to the ground and slowly patrol the whole city
	-- (Ryan, Dec 14): a street map of the avenue and every cross street out to its cul-de-sac
	local nodes, links = {}, {}
	local function node(p: Vector3): number
		table.insert(nodes, p)
		table.insert(links, {})
		return #nodes
	end
	local function link(i: number, j: number)
		table.insert(links[i], j)
		table.insert(links[j], i)
	end
	local prev = node(ground(0, -Lz / 2 + 30))
	for _, zs in streets do
		local mid = node(ground(0, zs))
		link(prev, mid)
		for _, sx in { -1, 1 } do
			link(mid, node(ground(sx * (culX - 8), zs)))
		end
		prev = mid
	end
	link(prev, node(ground(0, Lz / 2 - 30)))
	local route = { nodes = nodes, links = links }
	local tier = c.guardTier or 1
	for k = 1, 4 do
		guards(ground(0, -Lz / 2 + k * Lz / 5), tier, 2, true, route)
	end
	for i, zs in streets do
		if i % 2 == 1 then
			guards(ground((if i % 4 == 1 then 1 else -1) * (AV + (culX - AV) / 2), zs), tier, 2, true, route)
		end
	end
	-- defense cannons round the edges shoot ships flying in (higher-level cities only)
	local pc = Game.PlanetCannons[c.planet]
	local cn = if pc then { tier = pc.tier, count = rng:NextInteger(pc.min, pc.max) } elseif c.planet == "mars" then nil else c.cannons
	if cn then
		-- up on rooftops so they can see ships coming (Ryan, Dec 13: they never fired)
		-- a destroyed cannon comes back on a random rooftop, sometimes two (Ryan, Dec 13)
		local pool = { spots = table.clone(roofTops), used = {}, alive = 0, max = if pc then pc.max else cn.count + 2 }
		-- a random number each server (Ryan: random keeps it fresh)
		for _ = 1, cn.count do
			if #roofTops == 0 then
				break
			end
			table.insert(POIService.cannons, { pos = table.remove(roofTops, rng:NextInteger(1, #roofTops)) :: Vector3, tier = cn.tier, pool = pool })
		end
	end
	local planetDef = if c.planet == "mars" then nil else POIService.BODIES[c.planet].planet
	local label = if planetDef then c.name .. " (Level " .. planetDef.level .. ")" else c.name
	marker(pos + Vector3.new(0, 6, 0), label, st.light, "poi")
	table.insert(POIService.cities, { name = c.name, pos = pos, body = body, planet = c.planet, radius = Lz / 2 })
	POIService.megaBuildings = (POIService.megaBuildings or 0) + buildings
end

-- Keep a random number of guard groups on each planet (Game.PlanetDroneGroups).
local function trimGuards()
	local function planetOf(pos: Vector3): string?
		if (pos - MARS_BODY.pos).Magnitude < MARS_BODY.size / 2 + 400 then
			return "mars"
		end
		for key in Game.PlanetDroneGroups do
			local b = POIService.BODIES[key]
			if b and (pos - b.pos).Magnitude < b.size / 2 + 500 then
				return key
			end
		end
		return nil
	end
	local byPlanet: { [string]: { number } } = {}
	for i, g in POIService.guards do
		local k = planetOf(g.pos)
		if k then
			byPlanet[k] = byPlanet[k] or {}
			table.insert(byPlanet[k], i)
		end
	end
	local drop: { [number]: boolean } = {}
	for k, list in byPlanet do
		local want = rng:NextInteger(Game.PlanetDroneGroups[k].min, Game.PlanetDroneGroups[k].max)
		-- shuffle, then drop the extras
		for i = #list, 2, -1 do
			local j = rng:NextInteger(1, i)
			list[i], list[j] = list[j], list[i]
		end
		-- a big city always keeps at least one street patrol
		for i, gi in list do
			if POIService.guards[gi].route then
				list[1], list[i] = list[i], list[1]
				break
			end
		end
		for i = want + 1, #list do
			drop[list[i]] = true
		end
	end
	local kept = {}
	for i, g in POIService.guards do
		if not drop[i] then
			table.insert(kept, g)
		end
	end
	POIService.guards = kept
end

local function buildMegaCities()
	for _, c in Game.MegaCities do
		buildMegaCity(c)
	end
end

----------------------------------------------------------------------------------------
-- Crash-site events
----------------------------------------------------------------------------------------
local crashActive = false

local function announce(text: string, kind: string?)
	for _, p in Players:GetPlayers() do
		Remotes.event("Notify"):FireClient(p, text, kind or "info")
	end
end

-- An open landing spot on a planet's top (Mars or any Game.Planets body), away from its
-- towns, cities and Mars sites; lays a ground pad there and returns the pad's top.
-- Used by the Interstellar Trader.
POIService.MARS_BODY = MARS_BODY
POIService.marker = marker
function POIService.landingSpot(site: Instance, body: any, rng: Random): Vector3
	local isMars = body == MARS_BODY
	local minR, maxR = 90, math.min(body.size * 0.28, 520)
	if isMars then
		minR, maxR = 120, 420
	end
	local x, z = body.pos.X, body.pos.Z
	for _ = 1, 40 do
		local a, mr = rng:NextNumber(0, math.pi * 2), rng:NextNumber(minR, maxR)
		x, z = body.pos.X + math.cos(a) * mr, body.pos.Z + math.sin(a) * mr
		local clear = true
		for _, c in POIService.cities do
			if Vector2.new(x - c.pos.X, z - c.pos.Z).Magnitude < (c.radius or 60) + 80 then
				clear = false
				break
			end
		end
		if clear and isMars then
			for _, s in Game.World.marsSites do
				if Vector2.new(x - s[1], z - s[2]).Magnitude < s[3] / 2 + 80 then
					clear = false
				end
			end
		end
		if clear then
			break
		end
	end
	local color = if isMars then Color3.fromRGB(150, 78, 48) else (body.color or Color3.fromRGB(120, 110, 100)):Lerp(Color3.fromRGB(60, 50, 45), 0.4)
	return groundPad(site, body, x, z, 90, color)
end

function POIService.startCrash(at: Vector3?): Model?
	if crashActive then
		return nil
	end
	crashActive = true
	local W = Game.World
	local angle = rng:NextNumber(0, math.pi * 2)
	local r = rng:NextNumber(W.asteroidInner - 150, W.asteroidOuter + 100)
	local roll = rng:NextNumber()
	local onMars = at == nil and roll < Game.Events.crashMarsChance
	-- some crashes land right beside a city (Ryan, Dec 13)
	-- out on one of the other planets (Ryan, Dec 16: crash events on every planet)
	local E = Game.Events
	local onPlanet: any = nil
	if at == nil and not onMars and roll < E.crashMarsChance + (E.crashPlanetChance or 0) then
		local keys = {}
		for _, p in Game.Planets do
			if POIService.BODIES[p.key] then
				table.insert(keys, p.key)
			end
		end
		if #keys > 0 then
			onPlanet = POIService.BODIES[keys[rng:NextInteger(1, #keys)]]
		end
	end
	local nearCity = if at == nil and not onMars and not onPlanet and #POIService.cities > 0 and roll < E.crashMarsChance + (E.crashPlanetChance or 0) + E.crashCityChance
		then POIService.cities[rng:NextInteger(1, #POIService.cities)]
		else nil
	local center = at or Vector3.new(math.cos(angle) * r, W.orbitHeight + rng:NextNumber(-60, 100), math.sin(angle) * r)
	local site = Instance.new("Model")
	site.Name = "CrashSite"
	site.Parent = folder
	local top: Vector3
	if onMars then
		-- somewhere on the upper side of the planet, away from the stations' landing ring
		local x, z = 0, 0
		for _ = 1, 30 do
			local a, mr = rng:NextNumber(0, math.pi * 2), rng:NextNumber(120, 420)
			x, z = math.cos(a) * mr, math.sin(a) * mr
			local clear = true
			for _, s in W.marsSites do
				if Vector2.new(x - s[1], z - s[2]).Magnitude < s[3] / 2 + 70 then
					clear = false
				end
			end
			if clear then
				break
			end
		end
		top = groundPad(site, MARS_BODY, x, z, 80, Color3.fromRGB(150, 78, 48))
	elseif onPlanet then
		-- a random open spot on the planet's top, away from its towns and cities
		local b = onPlanet
		local maxR = math.min(b.size * 0.28, 520)
		local x, z = b.pos.X, b.pos.Z
		for _ = 1, 30 do
			local a, mr = rng:NextNumber(0, math.pi * 2), rng:NextNumber(90, maxR)
			x, z = b.pos.X + math.cos(a) * mr, b.pos.Z + math.sin(a) * mr
			local clear = true
			for _, c in POIService.cities do
				if Vector2.new(x - c.pos.X, z - c.pos.Z).Magnitude < (c.radius or 60) + 70 then
					clear = false
					break
				end
			end
			if clear then
				break
			end
		end
		top = groundPad(site, b, x, z, 80, b.color:Lerp(Color3.fromRGB(60, 50, 45), 0.4))
	elseif nearCity then
		local c = nearCity :: any
		local far = (c.radius or 0) + 125
		-- the side of the city nearest the planet's middle, so the wreck lands on the flat top
		local spot = c.pos
		local bestR = math.huge
		for _ = 1, 12 do
			local a = rng:NextNumber(0, math.pi * 2)
			local s2 = c.pos + Vector3.new(math.cos(a) * far, 0, math.sin(a) * far)
			local rr = if c.body then Vector2.new(s2.X - c.body.pos.X, s2.Z - c.body.pos.Z).Magnitude else 0
			if rr < bestR then
				spot, bestR = s2, rr
			end
		end
		if c.body then
			top = groundPad(site, c.body, spot.X, spot.Z, 80, Color3.fromRGB(120, 72, 52))
		else
			top = slab(site, spot + Vector3.new(0, -8, 0), 70)
		end
	else
		top = slab(site, center, 70)
	end
	local siteMarker = marker(top, "CRASH SITE", Color3.fromRGB(255, 80, 60), "event")
	announce(if onMars
		then "A ship is crashing on Mars! Fly down to the crash site (red on your compass) for its legendary cache!"
		elseif onPlanet then "A ship is crashing on " .. tostring(onPlanet.name) .. "! Fly to the crash site (red on your compass) for its legendary cache!"
		elseif nearCity then "A ship is crashing next to " .. (nearCity :: any).name .. "! Race to the crash site (red on your compass) for its legendary cache!"
		else "A ship is crashing in the asteroid belt! Race to the crash site (red on your compass) for its legendary cache!", "good")

	-- falling fireball
	local ball = part(site, { Name = "Fireball", Shape = Enum.PartType.Ball, Size = Vector3.new(8, 8, 8), Position = top + Vector3.new(300, 500, 0), Color = Color3.fromRGB(255, 140, 40), Material = Enum.Material.Neon, CanCollide = false, CanQuery = false })
	local fire = Instance.new("Fire")
	fire.Size = 20
	fire.Heat = 20
	fire.Parent = ball
	pcall(function()
		TweenService:Create(ball, TweenInfo.new(4, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Position = top + Vector3.new(0, 4, 0) }):Play()
	end)
	task.wait(4)
	ball:Destroy()

	-- any of the three crashed-ship models, at random (Ryan, Dec 16)
	local crashArt = ({ "POI_Wreck_Fighter", "POI_Wreck_Freighter", "POI_Wreck_Frozen" })[rng:NextInteger(1, 3)]
	local spots = wreck(site, CFrame.new(top) * CFrame.Angles(0, rng:NextNumber(0, 6), 0), 0.9, true, crashArt)
	local finished = false
	local legendary: Model? = nil
	local function finish(winner: Player?)
		if finished then
			return
		end
		finished = true
		if winner then
			announce(winner.DisplayName .. " grabbed the crash site cache!", "info")
		else
			announce("The crash site burned out.", "info")
		end
		siteMarker:Destroy()
		task.delay(if winner then 60 else 0, function()
			if legendary and legendary.Parent then
				S.Loot.remove(legendary)
			end
			site:Destroy()
			crashActive = false
		end)
	end
	legendary = S.Loot.spawnCrate(groundSpot(spots[4], site), S.Loot.roll("crash", top), nil, {
		label = "Legendary Cache",
		hold = Game.Events.cacheHold,
		legendary = true,
		onTaken = function(player: Player)
			finish(player)
		end,
	})
	-- the gold cache plus lots of common crates (Ryan: events keep the gold, more common chests)
	local common = { spots[1], spots[2], spots[3] }
	local extra = Game.Loot.crashCommonCrates - #common
	local ring = rng:NextNumber(0, math.pi * 2)
	for k = 1, extra do
		local a = ring + k * math.pi * 2 / extra
		table.insert(common, top + Vector3.new(math.cos(a) * 31, 0, math.sin(a) * 31))
	end
	for _, p in common do
		local model = S.Loot.spawnCrate(groundSpot(p, site), S.Loot.roll("wreck", top), nil, { label = "Crash Crate" })
		model.Parent = site
	end
	-- elite drones guard the wreck until it burns out
	if S.Drones then
		pcall(S.Drones.guard, top, 3, 2, Game.Events.crashLifetime)
	end
	task.delay(Game.Events.crashLifetime, function()
		finish(nil)
	end)
	return site
end

----------------------------------------------------------------------------------------
function POIService.init(services: any)
	S = services
	folder = Instance.new("Folder")
	folder.Name = "Places"
	folder.Parent = workspace:FindFirstChild("World") or workspace
	markers = Instance.new("Folder")
	markers.Name = "Markers"
	markers.Parent = workspace
	local function try(name: string, fn: () -> ())
		Util.breathe()
		local ok, err = pcall(fn)
		if not ok then
			warn("[Places] " .. name .. " failed: " .. tostring(err))
		end
	end
	try("flat tops", buildFlatTops)
	try("belt wrecks", buildBeltWrecks)
	try("outpost", buildOutpost)
	try("cave", buildCaveMoon)
	try("ruins", buildRuins)
	try("ember", buildEmber)
	try("frostara", buildFrostara)
	try("verdan", buildVerdan)
	try("crystalis", buildCrystalis)
	try("jovia", buildJovia)
	try("ice moon", buildIceMoon)
	try("mars", buildMars)
	try("cities", buildCities)
	try("big cities", buildMegaCities)
	try("drone counts", trimGuards)

	-- crash-site timer (Heartbeat-driven, no endless loop)
	pcall(function()
		-- in Studio the first crash comes quickly so it's easy to try
		local nextCrash = if game:GetService("RunService"):IsStudio() then 45 else Game.Events.crashFirst
		game:GetService("RunService").Heartbeat:Connect(function(dt: number)
			nextCrash -= dt
			if nextCrash > 0 then
				return
			end
			nextCrash = rng:NextNumber(Game.Events.crashEveryMin, Game.Events.crashEveryMax)
			if #Players:GetPlayers() > 0 and not crashActive then
				task.spawn(function()
					local ok, err = pcall(POIService.startCrash)
					if not ok then
						warn("[Places] crash event failed: " .. tostring(err))
						crashActive = false
					end
				end)
			end
		end)
	end)
end

return POIService
