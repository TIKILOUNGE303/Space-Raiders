--!strict
-- Builds the shared space world at server start: lighting, the home planet, moons
-- and the asteroid belt where loot crates spawn.
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Game = require(Shared:WaitForChild("Config"):WaitForChild("Game"))
local WorldArt = require(Shared:WaitForChild("WorldArt"))
local Util = require(Shared:WaitForChild("Util"))

local WorldService = {}

WorldService.lootSpots = {} :: { CFrame }
-- which field each loot spot is in ("belt" or "far"), same index as lootSpots
WorldService.lootField = {} :: { string }
-- where a loot spot's crate rolls its loot from (halo asteroids roll one planet lower), or nil
WorldService.lootRollPos = {} :: { [number]: Vector3 }
WorldService.folder = nil :: Folder?

local W = Game.World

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

local function setupLighting()
	Lighting.ClockTime = 0
	Lighting.Brightness = 2
	Lighting.Ambient = Color3.fromRGB(70, 78, 105)
	Lighting.OutdoorAmbient = Color3.fromRGB(95, 105, 140)
	Lighting.EnvironmentDiffuseScale = 0.4
	Lighting.EnvironmentSpecularScale = 0.6
	Lighting.GlobalShadows = true
	Lighting.FogEnd = 100000
	local bloom = Lighting:FindFirstChildOfClass("BloomEffect") or Instance.new("BloomEffect")
	bloom.Intensity = 0.8
	bloom.Size = 28
	bloom.Threshold = 1.6
	bloom.Parent = Lighting
	local cc = Lighting:FindFirstChildOfClass("ColorCorrectionEffect") or Instance.new("ColorCorrectionEffect")
	cc.Saturation = 0.12
	cc.Contrast = 0.08
	cc.Parent = Lighting
	local sky = Lighting:FindFirstChildOfClass("Sky") or Instance.new("Sky")
	sky.StarCount = 5000
	sky.CelestialBodiesShown = false
	-- Custom space skybox: put 6 Decals named Sky_Bk, Sky_Dn, Sky_Ft, Sky_Lf, Sky_Rt, Sky_Up in
	-- a Folder called SkyImages in ReplicatedStorage (or just set them on the Sky in Lighting).
	local imgs = game:GetService("ReplicatedStorage"):FindFirstChild("SkyImages")
	if imgs then
		for _, face in { "Bk", "Dn", "Ft", "Lf", "Rt", "Up" } do
			local d = imgs:FindFirstChild("Sky_" .. face) or imgs:FindFirstChild(face)
			if d and d:IsA("Decal") and d.Texture ~= "" then
				(sky :: any)["Skybox" .. face] = d.Texture
			end
		end
	end
	sky.Parent = Lighting
	local atmosphere = Lighting:FindFirstChildOfClass("Atmosphere")
	if atmosphere then
		atmosphere:Destroy()
	end
end

local function buildPlanet(folder: Folder)
	local planet = Instance.new("Model")
	planet.Name = "HomePlanet"
	local center = Vector3.new(0, W.planetCenterY, 0)
	local p = part(planet, {
		Name = "Surface",
		Shape = Enum.PartType.Ball,
		Size = Vector3.one * W.planetSize,
		Position = center,
		Color = Color3.fromRGB(176, 88, 52),
		Material = Enum.Material.Sand,
	})
	;(p :: Part).Shape = Enum.PartType.Ball
	-- Mars look: dusty red ground, darker plains, craters with raised rims.
	-- No water. The top (around the outpost) is kept clear for loot places.
	local R = W.planetSize / 2
	local function onSurface(dir: Vector3, lift: number): CFrame
		local pos = center + dir * (R + lift)
		-- cylinder axis is X, so point X along the surface normal
		return CFrame.lookAt(pos, pos + dir) * CFrame.Angles(0, math.rad(90), 0)
	end
	local rng = Random.new(7)
	-- the top is the city (Neo Harbor) with its places round it: no plains or craters there
	-- (Ryan, Dec 13: buildings clipped into craters)
	local CITY_CLEAR = 980 -- the flattened top (POIService.FLAT.r1) plus a little
	local i = 0
	local plainTries = 0
	while i < 8 and plainTries < 100 do -- darker basalt plains
		plainTries += 1
		local dir = Vector3.new(rng:NextNumber(-1, 1), rng:NextNumber(0.1, 0.8), rng:NextNumber(-1, 1)).Unit
		local s = rng:NextNumber(300, 520)
		local at = dir * R
		if Vector2.new(at.X, at.Z).Magnitude < CITY_CLEAR + s / 2 and dir.Y > 0 then
			continue
		end
		i += 1
		local plain = part(planet, {
			Name = "Plain",
			Size = Vector3.new(30, s, s * rng:NextNumber(0.7, 1)),
			CFrame = onSurface(dir, -12),
			Color = if i % 2 == 0 then Color3.fromRGB(138, 66, 42) else Color3.fromRGB(196, 118, 70),
			Material = Enum.Material.Ground,
		})
		;(plain :: Part).Shape = Enum.PartType.Cylinder
	end
	local made = 0
	local tries = 0
	while made < 26 and tries < 200 do
		tries += 1
		local dir = Vector3.new(rng:NextNumber(-1, 1), rng:NextNumber(0.05, 1), rng:NextNumber(-1, 1)).Unit
		local d = rng:NextNumber(40, 170)
		local spot = center + dir * R
		local clear = not (dir.Y > 0 and Vector2.new(spot.X, spot.Z).Magnitude < CITY_CLEAR + d * 0.7)
		for _, site in W.marsSites do -- keep the outpost, wreck and canyon plateaus clear
			if Vector2.new(spot.X - site[1], spot.Z - site[2]).Magnitude < site[3] / 2 + d * 0.7 + 20 then
				clear = false
			end
		end
		if clear then
			made += 1
			local rim = part(planet, {
				Name = "CraterRim",
				Size = Vector3.new(10 + d * 0.08, d * 1.25, d * 1.25),
				CFrame = onSurface(dir, 0),
				Color = Color3.fromRGB(190, 104, 62),
				Material = Enum.Material.Ground,
			})
			;(rim :: Part).Shape = Enum.PartType.Cylinder
			local floor = part(planet, {
				Name = "CraterFloor",
				Size = Vector3.new(6 + d * 0.06, d, d),
				CFrame = onSurface(dir, 0),
				Color = Color3.fromRGB(112, 52, 34),
				Material = Enum.Material.Basalt,
			})
			;(floor :: Part).Shape = Enum.PartType.Cylinder
		end
	end
	-- white polar cap at the bottom (dry ice, not water)
	local cap = part(planet, {
		Name = "PolarCap",
		Size = Vector3.new(30, 520, 520),
		CFrame = onSurface(Vector3.new(0, -1, 0), -12),
		Color = Color3.fromRGB(236, 226, 220),
		Material = Enum.Material.Snow,
	})
	;(cap :: Part).Shape = Enum.PartType.Cylinder
	planet.Parent = folder

	-- moons, the second planet and the places on them are built by POIService
end

-- Low-poly asteroids: a few overlapping rotated blocks plus glowing crystals.
-- `field`: the asteroid belt, or the far field out past the moons (Ryan, Dec 13: nothing
-- spawned 3-4k studs out; far loot is the best loot, so there has to be some out there).
-- Halo: `halo` = { key, centre, radius (planet), inner, outer, rollPos, avoid } puts rocks
-- in every direction round that planet (not over its top, where the cities are).
local function buildAsteroids(folder: Folder, field: string?, halo: any?)
	local far = field == "far"
	local belt = Instance.new("Folder")
	belt.Name = if halo then "Halo_" .. halo.key elseif far then "FarField" else "AsteroidBelt"
	belt.Parent = folder
	local rng = Random.new(if far or halo then Random.new():NextInteger(1, 2 ^ 30) else 42)
	local inner = if far then W.farInner else W.asteroidInner
	local outer = if far then W.farOuter else W.asteroidOuter
	local count = if halo then W.haloCount elseif far then W.farCount else W.asteroidCount
	-- keep clear of the moons and Ember (their places are built by POIService)
	local bodies = {}
	if far then
		local ok, POI = pcall(require, script.Parent:WaitForChild("POIService"))
		if ok and POI and POI.BODIES then
			for _, b in POI.BODIES do
				table.insert(bodies, b)
			end
		end
	end
	local rockColors = {
		Color3.fromRGB(92, 84, 80),
		Color3.fromRGB(112, 100, 92),
		Color3.fromRGB(70, 68, 74),
		Color3.fromRGB(128, 106, 84),
	}
	local crystalColors = { Color3.fromRGB(212, 107, 255), Color3.fromRGB(80, 230, 255), Color3.fromRGB(255, 120, 200) }
	for i = 1, count do
		Util.breathe()
		local angle = (i / count) * math.pi * 2 + rng:NextNumber(-0.05, 0.05)
		local radius = rng:NextNumber(inner, outer)
		local height = W.orbitHeight + (if far then rng:NextNumber(-250, 450) else rng:NextNumber(-120, 160))
		local center = Vector3.new(math.cos(angle) * radius, height, math.sin(angle) * radius)
		local blocked = false
		if halo then
			-- a random direction (any height, but not over the top) at a random distance
			local dir
			repeat
				dir = Vector3.new(rng:NextNumber(-1, 1), rng:NextNumber(-1, 1), rng:NextNumber(-1, 1))
			until dir.Magnitude > 0.2 and dir.Magnitude <= 1 and dir.Unit.Y < 0.55
			center = halo.centre + dir.Unit * rng:NextNumber(halo.inner, halo.outer)
			for _, a in halo.avoid do
				if (center - a).Magnitude < 160 then
					blocked = true
				end
			end
		end
		for _, b in bodies do
			if (center - b.pos).Magnitude < b.size / 2 + 90 then
				blocked = true
			end
		end
		if blocked then
			continue
		end
		local size = rng:NextNumber(18, 46)
		local rock = Instance.new("Model")
		rock.Name = "Asteroid" .. i
		local color = rockColors[rng:NextInteger(1, #rockColors)]
		local blocks: { BasePart } = {}
		for b = 1, 3 do
			table.insert(blocks, part(rock, {
				Name = "Rock",
				Size = Vector3.new(size * rng:NextNumber(0.7, 1.1), size * rng:NextNumber(0.45, 0.7), size * rng:NextNumber(0.7, 1.1)),
				CFrame = CFrame.new(center + Vector3.new(rng:NextNumber(-3, 3), (b - 2) * size * 0.12, rng:NextNumber(-3, 3)))
					* CFrame.Angles(rng:NextNumber(-0.35, 0.35), rng:NextNumber(0, math.pi), rng:NextNumber(-0.35, 0.35)),
				Color = color,
				Material = if b == 2 then Enum.Material.Rock else Enum.Material.Slate,
			}))
		end
		-- flat-ish landing top where crates sit
		local top = part(rock, {
			Name = "Top",
			Size = Vector3.new(size * 0.6, 2, size * 0.6),
			CFrame = CFrame.new(center + Vector3.new(0, size * 0.36, 0)) * CFrame.Angles(0, rng:NextNumber(0, math.pi), 0),
			Color = color,
			Material = Enum.Material.Basalt,
		})
		-- imported rock (Rock_Asteroid_1-4) becomes the solid asteroid; flat top at the same height
		local artName = WorldArt.pick({ "Rock_Asteroid_" .. ((i - 1) % 4 + 1), "Rock_Asteroid_1" })
		if artName then
			local h = size * 0.95
			local topY = size * 0.37
			table.insert(blocks, top)
			pcall(WorldArt.replace, rock, artName, CFrame.new(center + Vector3.new(0, topY - h / 2, 0)) * CFrame.Angles(0, rng:NextNumber(0, math.pi * 2), 0), Vector3.new(size * 1.1, h, size * 1.1), blocks, color)
		end
		local crystals = rng:NextInteger(1, 3)
		for c = 1, crystals do
			local cc = crystalColors[rng:NextInteger(1, #crystalColors)]
			part(rock, {
				ClassName = "WedgePart",
				Name = "Crystal",
				Size = Vector3.new(1.6, rng:NextNumber(4, 8), 2),
				CFrame = top.CFrame * CFrame.new(rng:NextNumber(-size * 0.25, size * 0.25), 2, rng:NextNumber(-size * 0.25, size * 0.25))
					* CFrame.Angles(rng:NextNumber(-0.4, 0.4), rng:NextNumber(0, math.pi * 2), rng:NextNumber(-0.4, 0.4)),
				Color = cc,
				Material = Enum.Material.Neon,
				CanCollide = false,
				CanQuery = false,
			})
		end
		rock.Parent = belt
		-- drop loot spots onto the real rock surface (raycast down) so crates never end up inside
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Include
		params.FilterDescendantsInstances = { rock }
		local offsets = { Vector3.zero }
		if size > 32 then
			table.insert(offsets, Vector3.new(size * 0.18, 0, size * 0.12))
		end
		for _, off in offsets do
			local from = center + off + Vector3.new(0, size * 2, 0)
			local hit = workspace:Raycast(from, Vector3.new(0, -size * 4, 0), params)
			if hit then
				table.insert(WorldService.lootSpots, CFrame.new(hit.Position + Vector3.new(0, 1.3, 0)))
				table.insert(WorldService.lootField, if halo then "halo_" .. halo.key elseif far then "far" else "belt")
				if halo and halo.rollPos then
					WorldService.lootRollPos[#WorldService.lootSpots] = halo.rollPos
				end
			end
		end
	end
end

function WorldService.init()
	local folder = Instance.new("Folder")
	folder.Name = "World"
	folder.Parent = workspace
	WorldService.folder = folder

	local ships = Instance.new("Folder")
	ships.Name = "Ships"
	ships.Parent = workspace
	local stations = Instance.new("Folder")
	stations.Name = "Stations"
	stations.Parent = workspace
	local loot = Instance.new("Folder")
	loot.Name = "Loot"
	loot.Parent = workspace

	local function try(name: string, fn: () -> ())
		Util.breathe()
		local ok, err = pcall(fn)
		if not ok then
			warn("[World] " .. name .. " failed: " .. tostring(err))
		end
	end
	try("cleanup", function()
		-- remove leftovers from Studio's Baseplate template
		for _, name in { "Baseplate", "SpawnLocation" } do
			local leftover = workspace:FindFirstChild(name)
			if leftover then
				leftover:Destroy()
			end
		end
		for _, d in workspace:GetChildren() do
			if d:IsA("SpawnLocation") then
				d:Destroy()
			end
		end
	end)
	try("lighting", setupLighting)
	try("gravity", function()
		workspace.Gravity = 90 -- floaty low-gravity jumps
	end)
	-- FallenPartsDestroyHeight can't be set from scripts; it is set in default.project.json.
	try("planet", function()
		buildPlanet(folder)
	end)
	try("asteroids", function()
		buildAsteroids(folder)
	end)
	try("far field", function()
		buildAsteroids(folder, "far")
	end)
	try("planet halos", function()
		-- station spots, so no rock lands in a base
		local avoid: { Vector3 } = {}
		local centres: { [string]: Vector3 } = { mars = Vector3.new(0, W.planetCenterY, 0) }
		local sizes: { [string]: number } = { mars = W.planetSize }
		local levels: { any } = {}
		for _, p in Game.Planets do
			centres[p.key] = Game.planetPos(p)
			sizes[p.key] = p.size
			table.insert(levels, p)
		end
		table.sort(levels, function(a, b)
			return a.level < b.level
		end)
		local done: { [string]: boolean } = {}
		for _, ring in Game.StationRings do
			local c = if ring.around == "mars" then Vector3.zero else centres[ring.around]
			for i = 1, ring.count do
				local a = (i - 1) / ring.count * math.pi * 2
				for _, y in ring.ys do
					table.insert(avoid, Vector3.new(c.X + math.cos(a) * ring.radius, y + (if ring.around == "mars" then 0 else c.Y), c.Z + math.sin(a) * ring.radius))
				end
			end
		end
		for _, ring in Game.StationRings do
			local key = ring.around
			if not done[key] and centres[key] then
				done[key] = true
				local R = sizes[key] / 2
				-- loot one planet lower: Mars and Ember halos roll like Mars (open space at home)
				local rollPos = Vector3.new(0, 0, 0)
				for idx, p in levels do
					if p.key == key and idx > 1 then
						rollPos = Game.planetPos(levels[idx - 1])
					end
				end
				buildAsteroids(folder, "halo", {
					key = key,
					centre = centres[key],
					inner = R + 220,
					outer = R + (if key == "mars" then 1350 else 1000),
					rollPos = rollPos,
					avoid = avoid,
				})
			end
		end
	end)
end

return WorldService
