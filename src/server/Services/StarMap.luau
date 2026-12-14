--!strict
-- Star map table (Ryan, Dec 14): a holo table on the centre deck showing all 6 planets.
-- Planets you've unlocked (by level) glow in full colour; locked ones are dim with a
-- "LOCKED Lvl N" tag. Uses Ryan's model "StarMap_Table" when it's imported (its planet pieces
-- are named StarMap_Table_<Planet>_Tone1..4), otherwise a built-in table.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Game = require(Shared:WaitForChild("Config"):WaitForChild("Game"))
local WorldArt = require(Shared:WaitForChild("WorldArt"))

local StarMap = {}

local SIZE = Vector3.new(8.6, 4.6, 8.6) -- studs, the whole table
local SCALE = SIZE.X / 6.72 -- Ryan's model is 6.72 wide

local function srgb(r: number, g: number, b: number): Color3
	return Color3.new(r ^ (1 / 2.2), g ^ (1 / 2.2), b ^ (1 / 2.2))
end

-- planet tones from Ryan's Blender file (linear colours), and where each planet floats
-- (Blender x, y, height above the table's centre) with its radius
local PLANETS = {
	{ key = "mars", name = "Mars", level = 1, at = { 0, 0, 1.28 }, r = 0.5, tones = { srgb(0.839, 0.095, 0.047), srgb(0.565, 0.051, 0.031), srgb(0.22, 0.025, 0.03), srgb(0.947, 0.314, 0.136) } },
	{ key = "ember", name = "Ember", level = 5, at = { -1.85, 0.75, 1.22 }, r = 0.3, tones = { srgb(0.095, 0.061, 0.068), srgb(0.047, 0.034, 0.048), srgb(0.491, 0.117, 0.06), srgb(1, 0.25, 0.053) } },
	{ key = "frostara", name = "Frostara", level = 10, at = { 1.48, 1.03, 1.27 }, r = 0.34, tones = { srgb(0.117, 0.25, 0.376), srgb(0.188, 0.347, 0.479), srgb(0.418, 0.558, 0.687), srgb(0.08, 0.195, 0.328) } },
	{ key = "verdan", name = "Verdan", level = 15, at = { -2.15, -0.83, 1.21 }, r = 0.36, tones = { srgb(0.089, 0.184, 0.178), srgb(0.087, 0.138, 0.109), srgb(0.22, 0.301, 0.171), srgb(0.04, 0.1, 0.144) } },
	{ key = "crystalis", name = "Crystalis", level = 20, at = { 1.96, -0.55, 1.25 }, r = 0.36, tones = { srgb(0.153, 0.1, 0.266), srgb(0.084, 0.06, 0.153), srgb(0.352, 0.205, 0.474), srgb(0.188, 0.159, 0.323) } },
	{ key = "jovia", name = "Jovia", level = 25, at = { 0.07, -2.13, 1.18 }, r = 0.45, tones = { srgb(0.301, 0.231, 0.181), srgb(0.184, 0.156, 0.181), srgb(0.44, 0.352, 0.275), srgb(0.254, 0.159, 0.127) } },
}
-- the unlock levels match Game.Planets
for _, p in PLANETS do
	for _, g in Game.Planets do
		if g.key == p.key then
			p.level = g.level
		end
	end
end

local CYAN = Color3.fromRGB(40, 215, 255)

type Planet = { key: string, parts: { BasePart }, tones: { Color3 }, tag: TextLabel, centre: Vector3, light: PointLight }
type Map = { model: Model, owner: Player, level: number, planets: { Planet } }
local maps: { Map } = {}

-- Blender (x, y, up) around the table's centre -> a world position
local function place(cf: CFrame, at: { number }): Vector3
	return (cf * CFrame.new(at[1] * SCALE, at[3] * SCALE, -at[2] * SCALE)).Position
end

local function part(parent: Instance, size: Vector3, cf: CFrame, color: Color3, mat: Enum.Material?, shape: Enum.PartType?): BasePart
	local p = Instance.new("Part")
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = mat or Enum.Material.SmoothPlastic
	if shape then
		p.Shape = shape
	end
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

-- The built-in table when Ryan's model isn't imported: pedestal, projector glass, glow ring,
-- orbit rings and a sphere per planet.
local function builtTable(cf: CFrame): (Model, { [string]: { BasePart } })
	local m = Instance.new("Model")
	m.Name = "StarMap"
	local main = Color3.fromRGB(150, 168, 186)
	local trim = Color3.fromRGB(38, 52, 70)
	local base = part(m, Vector3.new(0.6, 6.6, 6.6), cf * CFrame.new(0, 0.3, 0) * CFrame.Angles(0, 0, math.rad(90)), main, Enum.Material.Metal, Enum.PartType.Cylinder)
	base.CanCollide = true
	local neck = part(m, Vector3.new(1.6, 5.4, 5.4), cf * CFrame.new(0, 1.4, 0) * CFrame.Angles(0, 0, math.rad(90)), main, Enum.Material.Metal, Enum.PartType.Cylinder)
	neck.CanCollide = true
	part(m, Vector3.new(0.3, 7.2, 7.2), cf * CFrame.new(0, 2.3, 0) * CFrame.Angles(0, 0, math.rad(90)), trim, Enum.Material.Metal, Enum.PartType.Cylinder)
	part(m, Vector3.new(0.12, 7.8, 7.8), cf * CFrame.new(0, 2.5, 0) * CFrame.Angles(0, 0, math.rad(90)), CYAN, Enum.Material.Neon, Enum.PartType.Cylinder)
	part(m, Vector3.new(0.14, 7.4, 7.4), cf * CFrame.new(0, 2.52, 0) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(6, 22, 48), Enum.Material.Glass, Enum.PartType.Cylinder)
	-- orbit rings (thin flat neon tori made of short segments)
	for _, r in { 1.04, 1.63, 2.22, 2.77 } do
		local n = 28
		for i = 0, n - 1 do
			local a = i / n * math.pi * 2
			local len = 2 * math.pi * r * SCALE / n
			local seg = part(m, Vector3.new(len, 0.05, 0.08), cf * CFrame.new(0, 2.62, 0) * CFrame.Angles(0, -a, 0) * CFrame.new(0, 0, -r * SCALE) , CYAN, Enum.Material.Neon)
			seg.Transparency = 0.45
		end
	end
	local pieces: { [string]: { BasePart } } = {}
	local top = cf * CFrame.new(0, SIZE.Y / 2, 0)
	for _, p in PLANETS do
		local pos = place(top, p.at)
		local ball = part(m, Vector3.one * p.r * 2 * SCALE, CFrame.new(pos), p.tones[1], Enum.Material.SmoothPlastic, Enum.PartType.Ball)
		local band = part(m, Vector3.new(p.r * 2.05 * SCALE, p.r * 0.5 * SCALE, p.r * 2.05 * SCALE), CFrame.new(pos), p.tones[3], Enum.Material.SmoothPlastic, Enum.PartType.Cylinder)
		band.CFrame = CFrame.new(pos) * CFrame.Angles(0, 0, math.rad(90))
		band.Size = Vector3.new(p.r * 0.45 * SCALE, p.r * 2.02 * SCALE, p.r * 2.02 * SCALE)
		pieces[p.key] = { ball, band }
	end
	return m, pieces
end

-- Imported model: colours for its slots, and its planet pieces by name.
local function artTable(cf: CFrame): (Model?, { [string]: { BasePart } })
	local art = WorldArt.clone("StarMap_Table", { size = SIZE })
	local pieces: { [string]: { BasePart } } = {}
	if not art then
		return nil, pieces
	end
	art.Name = "StarMap"
	-- the imported table lands turned round compared with the Blender layout: turn it back so
	-- each planet sits under its own tag
	art:PivotTo(cf * CFrame.new(0, SIZE.Y / 2, 0) * CFrame.Angles(0, math.pi, 0))
	for _, d in art:GetDescendants() do
		if d:IsA("BasePart") then
			local n = d.Name
			d.CanCollide = false
			if n:find("_Main") then
				d.Color = Color3.fromRGB(150, 168, 186)
				d.Material = Enum.Material.Metal
				d.CanCollide = true
			elseif n:find("_Trim") then
				d.Color = Color3.fromRGB(38, 52, 70)
			elseif n:find("_Light") then
				d.Color = CYAN
				d.Material = Enum.Material.Neon
			elseif n:find("_Glass") then
				d.Color = Color3.fromRGB(6, 22, 48)
				d.Material = Enum.Material.Glass
				d.Transparency = 0.15
			elseif n:find("_Holo") then
				d.Color = CYAN
				d.Material = Enum.Material.Neon
				d.Transparency = 0.4
			else
				for _, p in PLANETS do
					local tone = string.match(n, "_" .. p.name .. "_Tone(%d)")
					if tone then
						d:SetAttribute("Tone", tonumber(tone))
						pieces[p.key] = pieces[p.key] or {}
						table.insert(pieces[p.key], d)
					end
				end
			end
		end
	end
	return art, pieces
end

-- Show unlocked planets bright and glowing, locked ones dim with a padlock tag.
local function apply(map: Map)
	for _, pl in map.planets do
		local def = nil
		for _, p in PLANETS do
			if p.key == pl.key then
				def = p
			end
		end
		local need = if def then def.level else 1
		local open = map.level >= need
		for i, d in pl.parts do
			local tone = (d:GetAttribute("Tone") :: number?) or (if i == 1 then 1 else 3)
			local c = pl.tones[tone] or pl.tones[1]
			if open then
				d.Color = c:Lerp(Color3.new(1, 1, 1), 0.08)
				d.Transparency = 0
				d.Material = Enum.Material.SmoothPlastic
			else
				d.Color = c:Lerp(Color3.fromRGB(70, 80, 95), 0.75)
				d.Transparency = 0.55
				d.Material = Enum.Material.Glass
			end
		end
		pl.light.Enabled = open
		local name = (def and def.name or pl.key):upper()
		if pl.key == "mars" then
			pl.tag.Text = name .. "\nHOME"
			pl.tag.TextColor3 = Color3.fromRGB(255, 215, 120)
		elseif open then
			pl.tag.Text = name .. "\nOPEN"
			pl.tag.TextColor3 = Color3.fromRGB(120, 255, 160)
		else
			pl.tag.Text = name .. "\nLOCKED  Lvl " .. need
			pl.tag.TextColor3 = Color3.fromRGB(170, 185, 205)
		end
	end
end

-- Build the table at `cf` (on the deck) for `owner`'s station.
function StarMap.build(parent: Instance, cf: CFrame, owner: Player, level: number): Model
	local model, pieces = artTable(cf)
	if not model then
		model, pieces = builtTable(cf)
	end
	local m = model :: Model
	m.Parent = parent
	local map: Map = { model = m, owner = owner, level = level, planets = {} }
	local top = cf * CFrame.new(0, SIZE.Y / 2, 0)
	for _, p in PLANETS do
		local parts = pieces[p.key] or {}
		local centre = place(top, p.at)
		local anchor = part(m, Vector3.new(0.2, 0.2, 0.2), CFrame.new(centre), Color3.new(1, 1, 1))
		anchor.Transparency = 1
		anchor.Name = "Planet_" .. p.name
		local light = Instance.new("PointLight")
		light.Color = p.tones[4]:Lerp(Color3.new(1, 1, 1), 0.3)
		light.Range = 5
		light.Brightness = 1.2
		light.Parent = anchor
		local gui = Instance.new("BillboardGui")
		-- sized in studs so the tags shrink with distance instead of piling up
		gui.Size = UDim2.new(2.4, 0, 0.8, 0)
		gui.StudsOffsetWorldSpace = Vector3.new(0, p.r * SCALE + 0.6, 0)
		gui.MaxDistance = 30
		gui.LightInfluence = 0
		gui.Adornee = anchor
		local t = Instance.new("TextLabel")
		t.Size = UDim2.fromScale(1, 1)
		t.BackgroundTransparency = 1
		t.Font = Enum.Font.GothamBold
		t.TextScaled = true
		t.TextStrokeTransparency = 0.3
		t.Parent = gui
		gui.Parent = anchor
		table.insert(map.planets, { key = p.key, parts = parts, tones = p.tones, tag = t, centre = centre, light = light })
	end
	apply(map)
	table.insert(maps, map)
	return m
end

-- Keep every table up to date with its owner's level (and forget removed ones).
function StarMap.start(getLevel: (Player) -> number?)
	task.spawn(function()
		while true do
			task.wait(3)
			for i = #maps, 1, -1 do
				local map = maps[i]
				if not map.model.Parent or not map.owner.Parent then
					table.remove(maps, i)
				else
					local lv = getLevel(map.owner)
					if lv and lv ~= map.level then
						map.level = lv
						pcall(apply, map)
					end
				end
			end
		end
	end)
end

StarMap._maps = maps

return StarMap
