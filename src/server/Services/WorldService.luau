--!strict
-- Builds the shared space world at server start: lighting, the home planet, moons
-- and the asteroid belt where loot crates spawn.
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Game = require(Shared:WaitForChild("Config"):WaitForChild("Game"))

local WorldService = {}

WorldService.lootSpots = {} :: { CFrame }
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
		Color = Color3.fromRGB(38, 92, 150),
		Material = Enum.Material.Sand,
	})
	;(p :: Part).Shape = Enum.PartType.Ball
	-- continents: flat low-poly discs hugging the surface
	local rng = Random.new(7)
	for i = 1, 10 do
		local dir = Vector3.new(rng:NextNumber(-1, 1), rng:NextNumber(0.35, 1), rng:NextNumber(-1, 1)).Unit
		local s = rng:NextNumber(260, 480)
		local pos = center + dir * (W.planetSize / 2 - 12)
		local cont = part(planet, {
			Name = "Land",
			Size = Vector3.new(30, s, s),
			CFrame = CFrame.lookAt(pos, pos + dir) * CFrame.Angles(0, math.rad(90), 0),
			Color = if i % 3 == 0 then Color3.fromRGB(196, 140, 84) else Color3.fromRGB(70, 150, 92),
			Material = Enum.Material.Grass,
		})
		;(cont :: Part).Shape = Enum.PartType.Cylinder
	end
	planet.Parent = folder

	-- moons far out (POIs come later)
	local moons = {
		{ pos = Vector3.new(1900, 700, -400), size = 300, color = Color3.fromRGB(170, 170, 185) },
		{ pos = Vector3.new(-1700, 520, 1300), size = 220, color = Color3.fromRGB(190, 120, 90) },
		{ pos = Vector3.new(-500, 950, -2000), size = 260, color = Color3.fromRGB(120, 140, 200) },
	}
	for i, m in moons do
		local moon = part(folder, {
			Name = "Moon" .. i,
			Size = Vector3.one * m.size,
			Position = m.pos,
			Color = m.color,
			Material = Enum.Material.Slate,
		})
		;(moon :: Part).Shape = Enum.PartType.Ball
	end
end

-- Low-poly asteroids: a few overlapping rotated blocks plus glowing crystals.
local function buildAsteroids(folder: Folder)
	local belt = Instance.new("Folder")
	belt.Name = "AsteroidBelt"
	belt.Parent = folder
	local rng = Random.new(42)
	local rockColors = {
		Color3.fromRGB(92, 84, 80),
		Color3.fromRGB(112, 100, 92),
		Color3.fromRGB(70, 68, 74),
		Color3.fromRGB(128, 106, 84),
	}
	local crystalColors = { Color3.fromRGB(212, 107, 255), Color3.fromRGB(80, 230, 255), Color3.fromRGB(255, 120, 200) }
	for i = 1, W.asteroidCount do
		local angle = (i / W.asteroidCount) * math.pi * 2 + rng:NextNumber(-0.05, 0.05)
		local radius = rng:NextNumber(W.asteroidInner, W.asteroidOuter)
		local height = W.orbitHeight + rng:NextNumber(-120, 160)
		local center = Vector3.new(math.cos(angle) * radius, height, math.sin(angle) * radius)
		local size = rng:NextNumber(18, 46)
		local rock = Instance.new("Model")
		rock.Name = "Asteroid" .. i
		local color = rockColors[rng:NextInteger(1, #rockColors)]
		for b = 1, 3 do
			part(rock, {
				Name = "Rock",
				Size = Vector3.new(size * rng:NextNumber(0.7, 1.1), size * rng:NextNumber(0.45, 0.7), size * rng:NextNumber(0.7, 1.1)),
				CFrame = CFrame.new(center + Vector3.new(rng:NextNumber(-3, 3), (b - 2) * size * 0.12, rng:NextNumber(-3, 3)))
					* CFrame.Angles(rng:NextNumber(-0.35, 0.35), rng:NextNumber(0, math.pi), rng:NextNumber(-0.35, 0.35)),
				Color = color,
				Material = if b == 2 then Enum.Material.Rock else Enum.Material.Slate,
			})
		end
		-- flat-ish landing top where crates sit
		local top = part(rock, {
			Name = "Top",
			Size = Vector3.new(size * 0.6, 2, size * 0.6),
			CFrame = CFrame.new(center + Vector3.new(0, size * 0.36, 0)) * CFrame.Angles(0, rng:NextNumber(0, math.pi), 0),
			Color = color,
			Material = Enum.Material.Basalt,
		})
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
end

return WorldService
