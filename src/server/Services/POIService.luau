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
POIService.guards = {} :: { { pos: Vector3, tier: number, count: number } }
local function guards(pos: Vector3, tier: number, count: number)
	table.insert(POIService.guards, { pos = pos, tier = tier, count = count })
end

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
	local start = r:NextNumber(0, math.pi * 2)
	local sites = {}
	for i, s in W.marsSitesBase do
		local a = start + (i - 1) * math.pi * 2 / 3 + r:NextNumber(-0.35, 0.35)
		local d = r:NextNumber(170, 270)
		sites[i] = { math.floor(math.cos(a) * d), math.floor(math.sin(a) * d), s[3] }
	end
	W.marsSites = sites
	-- Mars cities sit between the places, farther out
	POIService.marsCityAngles = { start + math.pi / 3 + r:NextNumber(-0.2, 0.2), start + math.pi + r:NextNumber(-0.2, 0.2) }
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
	params.FilterDescendantsInstances = { within }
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
local function pad(parent: Instance, body: any, diameter: number, color: Color3): Vector3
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
	local colors = { Color3.fromRGB(212, 107, 255), Color3.fromRGB(80, 230, 255) }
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
	pp.ObjectText = "Crystal Deposit"
	local A = Game.Areas
	pp.HoldDuration = A.depositHold
	pp.MaxActivationDistance = 12
	pp.RequiresLineOfSight = false
	pp.Parent = base
	local hits, lastHit = 0, 0
	local function setText()
		pp.ObjectText = if hits > 0 then "Crystal Deposit (" .. (A.depositHits - hits) .. " more)" else "Crystal Deposit"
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
		if Gear.tier(data.gear, "blaster") < A.depositMinBlaster then
			Remotes.event("Notify"):FireClient(player, "Too hard! You need a Tier " .. A.depositMinBlaster .. " Blaster. Upgrade it at your Workshop.", "bad")
			return
		end
		if os.clock() - lastHit > A.depositForget then
			hits = 0
		end
		hits += 1
		lastHit = os.clock()
		if hits < A.depositHits then
			setText()
			Remotes.event("Notify"):FireClient(player, "Crack! Mine it " .. (A.depositHits - hits) .. " more time" .. (if A.depositHits - hits == 1 then "" else "s") .. ".", "info")
			return
		end
		hits = 0
		setText()
		local n = if rng:NextNumber() < A.depositBonusChance then 2 else 1
		local added = CargoGrid.add(data.backpack, S.Data.backpackRows(data), "crystal_shard", n)
		if added == 0 then
			Remotes.event("Notify"):FireClient(player, "Your bag is full!", "bad")
			return
		end
		Remotes.event("Notify"):FireClient(player, "+" .. added .. " Crystal Shard", "good")
		S.Data.addXP(player, 15)
		S.Data.push(player)
		pp.Enabled = false
		light.Enabled = false
		for _, c in crystals do
			c.Transparency = 1
		end
		for _, c in artGlow do
			c.Transparency = 1
		end
		task.delay(A.depositRespawn, function()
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
	rockArt(m, { art or "POI_Wreck_Fighter", "POI_Wreck_Fighter" }, cf * CFrame.new(1 * scale, 6 * scale, -1.5 * scale), Vector3.new(44, 12, 48) * scale, hullParts)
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
	skin(parent, { "POI_Hut_" .. v, "POI_Hut_1" }, cf * CFrame.new(0, 5.25, 0), Vector3.new(w + 2, 10.5, d + 2), parts, color)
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
local function cave(parent: Instance, cf: CFrame, mars: boolean?): ({ Vector3 }, { CFrame })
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


-- Height of the home planet (Mars) surface straight below horizontal spot (x, z).
local function marsY(x: number, z: number): number
	local W = Game.World
	local R = W.planetSize / 2
	local r2 = math.min(x * x + z * z, (R - 1) * (R - 1))
	return W.planetCenterY + math.sqrt(R * R - r2)
end
POIService.marsY = marsY

-- Height of a round body's surface straight below (x, z) (its top half).
local function surfaceY(body: any, x: number, z: number): number
	local R = body.size / 2
	local dx, dz = x - body.pos.X, z - body.pos.Z
	local r2 = math.min(dx * dx + dz * dz, (R - 1) * (R - 1))
	return body.pos.Y + math.sqrt(R * R - r2)
end

-- Flat-topped rock plateau on a round body (Mars or another planet) so places sit level,
-- with a sloped rock skirt all the way round down into the ground (Ryan, Dec 12: not a flat
-- hat brim). Returns the top center (ground level).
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

local MARS_BODY = { pos = Vector3.new(0, Game.World.planetCenterY, 0), size = Game.World.planetSize }
local function mesa(parent: Instance, x: number, z: number, diameter: number, color: Color3): Vector3
	return plateau(parent, MARS_BODY, x, z, diameter, color)
end

----------------------------------------------------------------------------------------
-- The places
----------------------------------------------------------------------------------------
local function areaLoot(spots: { Vector3 }, within: Instance, tableName: string, respawn: number, label: string, from: number?)
	local cfs = {}
	for _, p in spots do
		table.insert(cfs, groundSpot(p, within, from))
	end
	S.Loot.addArea(cfs, tableName, respawn, label)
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
	local base = CFrame.new(top) * CFrame.Angles(0, rng:NextNumber(0, 6), 0)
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
		local d = 2 * math.sqrt(math.max(0, R * R - y * y)) + 3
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
		guards(top, 3, 2)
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
	local crates, deposits = cave(m, CFrame.new(ctop) * CFrame.Angles(0, POIService.yaw.marsCave, 0) * CFrame.new(0, 0, -40), true)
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
local CITY_STORY = 10
local CITY_SEG = 4

-- One wall piece (4 wide, 10 tall, 1 thick) at `cf` (its -Z faces outside). kind = "wall",
-- "window" or "door". Built-in parts stay as the solid wall; imported art covers them.
local function wallPiece(parent: Instance, cf: CFrame, kind: string, style: string, st: any)
	local pieces: { BasePart } = {}
	local function block(y0: number, y1: number)
		table.insert(pieces, part(parent, { Name = "Wall", Size = Vector3.new(CITY_SEG, y1 - y0, 1), CFrame = cf * CFrame.new(0, (y0 + y1) / 2, 0), Color = st.wall, Material = st.mat }))
	end
	if kind == "door" then
		block(8, CITY_STORY)
	elseif kind == "window" then
		block(0, 3)
		block(7, CITY_STORY)
	else
		block(0, CITY_STORY)
	end
	local names = { door = "WallDoor", window = "WallWindow", wall = "Wall" }
	skin(parent, { "City_" .. style .. "_" .. names[kind] }, cf * CFrame.new(0, CITY_STORY / 2, 0), Vector3.new(CITY_SEG, CITY_STORY, 1), pieces, st.wall)
end

-- A building: `w` x `d` studs (multiples of 4), `stories` tall, front door facing -Z.
-- Returns one chest spot per floor (on the floor, away from the ramp).
local function cityBuilding(parent: Instance, bcf: CFrame, w: number, d: number, stories: number, style: string): { Vector3 }
	local st = CITY_STYLES[style]
	local m = Instance.new("Model")
	m.Name = "Building"
	local spots = {}
	local wallArt = WorldArt.pick({ "City_" .. style .. "_Wall" }) ~= nil
	-- walls: each side made of 4-stud pieces; the front gets a door in the middle on floor 1
	local sides = {
		{ len = w, cf = CFrame.new(0, 0, -d / 2), front = true },
		{ len = w, cf = CFrame.new(0, 0, d / 2) * CFrame.Angles(0, math.pi, 0), front = false },
		{ len = d, cf = CFrame.new(w / 2, 0, 0) * CFrame.Angles(0, -math.pi / 2, 0), front = false },
		{ len = d, cf = CFrame.new(-w / 2, 0, 0) * CFrame.Angles(0, math.pi / 2, 0), front = false },
	}
	for s = 0, stories - 1 do
		local y = s * CITY_STORY
		for _, side in sides do
			local n = side.len // CITY_SEG
			local doorAt = n // 2
			local run = 0 -- plain wall pieces waiting to be joined into one block (fewer parts)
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
				local kind = if side.front and s == 0 and k == doorAt then "door" elseif k % 2 == 1 and k ~= 0 and k ~= n - 1 then "window" else "wall"
				if kind == "wall" and not wallArt then
					run += 1
				else
					flush(k)
					wallPiece(m, bcf * side.cf * CFrame.new(x, y, 0), kind, style, st)
				end
			end
			flush(n)
		end
		-- floor (upper floors leave a hole over the ramp at the back right)
		if s == 0 then
			part(m, { Name = "Floor", Size = Vector3.new(w - 1, 0.4, d - 1), CFrame = bcf * CFrame.new(0, 0.2, 0), Color = st.floor, Material = Enum.Material.Concrete })
		else
			local hx = w / 2 - 5.5 -- hole from here to the right wall
			local hz = d / 2 - 15.5 -- hole from here to the back wall
			part(m, { Name = "Floor", Size = Vector3.new(hx + w / 2, 1, d), CFrame = bcf * CFrame.new((hx - w / 2) / 2, y - 0.5, 0), Color = st.floor, Material = Enum.Material.Concrete })
			part(m, { Name = "Floor", Size = Vector3.new(w / 2 - hx, 1, hz + d / 2), CFrame = bcf * CFrame.new((hx + w / 2) / 2, y - 0.5, (hz - d / 2) / 2), Color = st.floor, Material = Enum.Material.Concrete })
		end
		-- ramp up to the next floor along the right wall, low end at the back
		if s < stories - 1 then
			local rcf = bcf * CFrame.new(w / 2 - 3, y + CITY_STORY / 2, d / 2 - 8) * CFrame.Angles(0, math.pi, 0)
			local ramp = part(m, { ClassName = "WedgePart", Name = "Ramp", Size = Vector3.new(4, CITY_STORY, 14), CFrame = rcf, Color = st.trim, Material = Enum.Material.DiamondPlate })
			-- the kit's stairs climb toward their own back, the ramp toward its front: turn the art
			skin(m, { "City_" .. style .. "_Stairs" }, rcf * CFrame.Angles(0, math.pi, 0), Vector3.new(4, CITY_STORY, 14), { ramp }, st.trim)
		end
		-- a chest spot on this floor (left half, clear of the ramp)
		local cx = rng:NextNumber(-w / 2 + 2.5, w / 2 - 9)
		local cz = rng:NextNumber(-d / 2 + 3, d / 2 - 3)
		table.insert(spots, (bcf * CFrame.new(cx, y + 0.4, cz)).Position)
	end
	-- roof with a glowing trim line, corner posts
	local top = stories * CITY_STORY
	part(m, { Name = "Roof", Size = Vector3.new(w + 1, 1, d + 1), CFrame = bcf * CFrame.new(0, top + 0.5, 0), Color = st.trim, Material = Enum.Material.Metal })
	part(m, { Name = "RoofLight", Size = Vector3.new(w + 1.2, 0.3, d + 1.2), CFrame = bcf * CFrame.new(0, top + 0.1, 0), Color = st.light, Material = Enum.Material.Neon, CanCollide = false })
	-- corner posts: one tall post, or one per floor when there's imported Corner art (10 tall)
	local cornerArt = WorldArt.pick({ "City_" .. style .. "_Corner" }) ~= nil
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			for s = 0, if cornerArt then stories - 1 else 0 do
				local h = if cornerArt then CITY_STORY else top
				local post = part(m, { Name = "Corner", Size = Vector3.new(1.4, h, 1.4), CFrame = bcf * CFrame.new(sx * w / 2, s * CITY_STORY + h / 2, sz * d / 2), Color = st.trim, Material = Enum.Material.Metal })
				skin(m, { "City_" .. style .. "_Corner" }, post.CFrame, post.Size, { post }, st.trim)
			end
		end
	end
	-- a light inside the ground floor
	local lamp = part(m, { Name = "Lamp", Size = Vector3.new(2, 0.3, 2), CFrame = bcf * CFrame.new(-w / 4, CITY_STORY - 1.2, 0), Color = st.light, Material = Enum.Material.Neon, CanCollide = false })
	local pl = Instance.new("PointLight")
	pl.Color = st.light
	pl.Range = 18
	pl.Brightness = 1.2
	pl.Parent = lamp
	m.Parent = parent
	return spots
end

-- Every city in this server: { name, pos (plaza centre), body (nil = floating), planet }.
POIService.cities = {} :: { { name: string, pos: Vector3, body: any?, planet: string } }

-- A city on the ground at `top` (plaza centre). Buildings ring the plaza with doors facing in.
local function city(parent: Instance, top: Vector3, name: string, style: string, planetKey: string, body: any?, guardTier: number)
	local m = Instance.new("Model")
	m.Name = "City_" .. name
	m.Parent = parent
	local st = CITY_STYLES[style]
	local base = CFrame.new(top) * CFrame.Angles(0, rng:NextNumber(0, math.pi * 2), 0)
	-- plaza: glowing ring and a landing circle for ships
	part(m, { Name = "Plaza", Size = Vector3.new(0.3, 46, 46), CFrame = base * CFrame.new(0, 0.1, 0) * CFrame.Angles(0, 0, math.rad(90)), Color = st.floor, Material = Enum.Material.Concrete, Shape = Enum.PartType.Cylinder })
	part(m, { Name = "PlazaRing", Size = Vector3.new(0.35, 47, 47), CFrame = base * CFrame.new(0, 0.05, 0) * CFrame.Angles(0, 0, math.rad(90)), Color = st.light, Material = Enum.Material.Neon, Shape = Enum.PartType.Cylinder, CanCollide = false })
	local n = rng:NextInteger(5, 7)
	local allSpots: { Vector3 } = {}
	for i = 1, n do
		local a = (i - 1) / n * math.pi * 2 + rng:NextNumber(-0.12, 0.12)
		local w = 4 * rng:NextInteger(4, 6) -- 16-24
		local d = 4 * rng:NextInteger(5, 6) -- 20-24
		local stories = rng:NextInteger(1, 3)
		local bcf = base * CFrame.Angles(0, a, 0) * CFrame.new(0, 0, -(30 + d / 2)) * CFrame.Angles(0, math.pi, 0)
		for _, sp in cityBuilding(m, bcf, w, d, stories, style) do
			table.insert(allSpots, sp)
		end
	end
	-- 4-5 chests in random buildings and floors
	local chosen = {}
	for _ = 1, math.min(#allSpots, rng:NextInteger(4, 5)) do
		table.insert(chosen, table.remove(allSpots, rng:NextInteger(1, #allSpots)) :: Vector3)
	end
	areaLoot(chosen, m, "city", Game.Areas.cityRespawn, name .. " Chest", 3)
	marker(top + Vector3.new(0, 4, 0), name, st.light, "poi")
	guards(top + Vector3.new(0, 10, 0), guardTier, 2)
	table.insert(POIService.cities, { name = name, pos = top, body = body, planet = planetKey })
end

local CITY_DIAMETER = 128

-- Cities on a round planet, spread around its top (clear of its landing pad).
local function planetCities(key: string, names: { string }, style: string, padDiameter: number, guardTier: number, color: Color3)
	local b = POIService.BODIES[key]
	local R = b.size / 2
	local horiz = math.min(padDiameter / 2 + CITY_DIAMETER / 2 + 30, R * 0.55)
	local a0 = rng:NextNumber(0, math.pi * 2)
	for i, name in names do
		local a = a0 + (i - 1) / #names * math.pi * 2
		local x, z = b.pos.X + math.cos(a) * horiz, b.pos.Z + math.sin(a) * horiz
		local top = plateau(folder, b, x, z, CITY_DIAMETER, color, color:Lerp(Color3.new(0, 0, 0), 0.25))
		city(folder, top, name, style, key, b, guardTier)
	end
end

local function buildCities()
	-- Mars: two towns farther out than its other places
	for i, name in { "Red Rock City", "Dusty Port" } do
		local a = (POIService.marsCityAngles or { 1, 4 })[i]
		local x, z = math.cos(a) * 520, math.sin(a) * 520
		local top = mesa(folder, x, z, CITY_DIAMETER, Color3.fromRGB(176, 92, 56))
		city(folder, top, name, "MARS", "mars", MARS_BODY, 1)
	end
	planetCities("ember", { "Cinder Town", "Lava Gate" }, "EMBER", 170, 2, Color3.fromRGB(110, 60, 40))
	planetCities("frostara", { "Snowcap", "Icehold" }, "FROST", 150, 2, Color3.fromRGB(215, 235, 250))
	planetCities("verdan", { "Vine Town", "Leafport", "Mossville" }, "VERDAN", 170, 3, Color3.fromRGB(70, 120, 60))
	planetCities("crystalis", { "Prism City", "Shardhaven" }, "CRYSTAL", 140, 3, Color3.fromRGB(70, 50, 110))
	-- Jovia: floating sky towns above the clouds
	local b = POIService.BODIES.jovia
	local R = b.size / 2
	local a0 = rng:NextNumber(0, math.pi * 2)
	for i, name in { "Sky Harbor", "Stormview" } do
		local a = a0 + (i - 1) * math.pi + math.pi / 3
		local dir = Vector3.new(math.cos(a) * 0.77, 0.64, math.sin(a) * 0.77).Unit
		local center = b.pos + dir * (R + 120)
		local disc = part(folder, { Name = "SkyDisc", Size = Vector3.new(6, CITY_DIAMETER, CITY_DIAMETER), CFrame = CFrame.new(center - Vector3.new(0, 3, 0)) * CFrame.Angles(0, 0, math.rad(90)), Color = Color3.fromRGB(225, 220, 210), Material = Enum.Material.Metal, Shape = Enum.PartType.Cylinder })
		part(folder, { Name = "SkyRim", Size = Vector3.new(1, CITY_DIAMETER + 1, CITY_DIAMETER + 1), CFrame = disc.CFrame * CFrame.new(-2.6, 0, 0), Color = Color3.fromRGB(255, 200, 90), Material = Enum.Material.Neon, Shape = Enum.PartType.Cylinder, CanCollide = false })
		local under = part(folder, { Name = "SkyHull", Size = Vector3.new(30, CITY_DIAMETER * 0.75, CITY_DIAMETER * 0.75), CFrame = CFrame.new(center - Vector3.new(0, 20, 0)) * CFrame.Angles(0, 0, math.rad(90)), Color = Color3.fromRGB(160, 150, 140), Material = Enum.Material.Metal, Shape = Enum.PartType.Cylinder })
		local _ = under
		city(folder, center, name, "SKY", "jovia", nil, 3)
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
	local nearCity = if at == nil and not onMars and #POIService.cities > 0 and roll < Game.Events.crashMarsChance + Game.Events.crashCityChance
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
		top = mesa(site, x, z, 80, Color3.fromRGB(120, 56, 36))
	elseif nearCity then
		local c = nearCity :: any
		local a = rng:NextNumber(0, math.pi * 2)
		local spot = c.pos + Vector3.new(math.cos(a) * 125, 0, math.sin(a) * 125)
		if c.body then
			top = plateau(site, c.body, spot.X, spot.Z, 80, Color3.fromRGB(120, 56, 36))
		else
			top = slab(site, spot + Vector3.new(0, -8, 0), 70)
		end
	else
		top = slab(site, center, 70)
	end
	local siteMarker = marker(top, "CRASH SITE", Color3.fromRGB(255, 80, 60), "event")
	announce(if onMars
		then "A ship is crashing on Mars! Fly down to the crash site (red on your compass) for its legendary cache!"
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

	local spots = wreck(site, CFrame.new(top) * CFrame.Angles(0, rng:NextNumber(0, 6), 0), 0.9, true)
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
		local ok, err = pcall(fn)
		if not ok then
			warn("[Places] " .. name .. " failed: " .. tostring(err))
		end
	end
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
