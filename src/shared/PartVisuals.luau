--!strict
-- Builds the look of every ship part out of Roblox parts: stylized low-poly sci-fi with
-- real materials, colors and neon. No gray boxes.
--
-- If an imported Blender model exists in ReplicatedStorage.PartModels with the part's
-- `mesh` name (for example "Engine_SM_T3"), it is used instead. Imported models use the
-- 4 color slots from the art pipeline: _Main, _Accent, _Trim, _Light (+ invisible _Bounds).
--
-- Every part model has an invisible "Root" box the size of its grid cells. Visual pieces
-- are welded to the Root, so the model can be anchored (builder preview) or flown (ship).
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = script.Parent:WaitForChild("Config")
local Parts = require(Config:WaitForChild("Parts"))
local Tiers = require(Config:WaitForChild("Tiers"))
local Game = require(Config:WaitForChild("Game"))
local Util = require(script.Parent:WaitForChild("Util"))

local PartVisuals = {}

local TRIM = Color3.fromRGB(28, 29, 32)
local GLASS = Color3.fromRGB(120, 210, 255)
-- The Blender models come into Studio facing backwards (Ryan saw cockpits flipped), so every
-- imported model is turned 180 degrees around the vertical axis to face the ship's front (-Z).
-- All 5 design lines share one exporter. A per-model fix can go in MESH_YAW_BY_NAME.
local MESH_YAW = 180
local MESH_YAW_BY_NAME: { [string]: number } = {}
local CYL_Z = CFrame.Angles(0, math.rad(90), 0) -- cylinder axis X -> Z
local CYL_Y = CFrame.Angles(0, 0, math.rad(90)) -- cylinder axis X -> Y

export type Colors = { main: string?, accent: string?, light: string?, glass: string? } -- glass = optional canopy tint
export type Options = { ghost: boolean?, noSeat: boolean? }

type Kit = {
	model: Model,
	root: BasePart,
	S: Vector3,
	main: Color3,
	accent: Color3,
	glow: Color3,
	glass: Color3,
	ghost: boolean,
	add: (className: string, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material, props: { [string]: any }?) -> BasePart,
}

local function makeKit(model: Model, root: BasePart, S: Vector3, colors: Colors, def: Parts.PartDef, ghost: boolean): Kit
	local kit = {} :: Kit
	kit.model = model
	kit.root = root
	kit.S = S
	kit.main = Util.color(colors.main, "#3B4654")
	kit.accent = Util.color(colors.accent, "#E3E8EE")
	kit.glass = if colors.glass then Util.color(colors.glass, "#78D2FF") else GLASS
	kit.glow = if def.tier == 0 then Util.color(colors.light, "#3DE0FF") else Util.color(Tiers.get(def.tier).glow)
	kit.ghost = ghost
	kit.add = function(className, size, cf, color, material, props)
		local p = Instance.new(className) :: BasePart
		p.Size = size
		p.CFrame = cf
		p.Color = color
		p.Material = material
		p.Anchored = false
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.Massless = true
		p.CastShadow = not ghost
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		if props then
			for k, v in props do
				(p :: any)[k] = v
			end
		end
		if ghost then
			p.Transparency = math.max(p.Transparency, 0.45)
		end
		local w = Instance.new("WeldConstraint")
		w.Part0 = root
		w.Part1 = p
		w.Parent = p
		p.Parent = model
		return p
	end
	return kit
end

local function cyl(k: Kit, axis: CFrame, length: number, diameter: number, pos: Vector3, color: Color3, material: Enum.Material, props: { [string]: any }?)
	local p = k.add("Part", Vector3.new(length, diameter, diameter), CFrame.new(pos) * axis, color, material, props)
	;(p :: Part).Shape = Enum.PartType.Cylinder
	return p
end

local NEON = Enum.Material.Neon
local METAL = Enum.Material.Metal
local SMOOTH = Enum.Material.SmoothPlastic
local DIAMOND = Enum.Material.DiamondPlate

----------------------------------------------------------------------------------------
-- Procedural builders (sizes are fractions of the cell box S so tiers/sizes scale)
----------------------------------------------------------------------------------------
local builders: { [string]: (Kit, Parts.PartDef, Options) -> () } = {}

builders.cockpit = function(k, def, opts)
	local S = k.S
	local bodyH = S.Y * 0.4
	local bodyY = -S.Y / 2 + bodyH / 2
	-- hull body with a sloped nose
	k.add("Part", Vector3.new(S.X * 0.94, bodyH, S.Z * 0.62), CFrame.new(0, bodyY, S.Z * 0.17), k.main, METAL)
	k.add("WedgePart", Vector3.new(S.X * 0.94, bodyH, S.Z * 0.36), CFrame.new(0, bodyY, -S.Z * 0.32), k.main, METAL)
	-- side intakes and belly trim
	for _, sx in { -1, 1 } do
		k.add("Part", Vector3.new(0.3, bodyH * 0.6, S.Z * 0.4), CFrame.new(sx * S.X * 0.48, bodyY, S.Z * 0.2), TRIM, METAL)
		k.add("Part", Vector3.new(0.12, 0.18, S.Z * 0.55), CFrame.new(sx * S.X * 0.5, bodyY + bodyH * 0.38, S.Z * 0.12), k.glow, NEON)
	end
	k.add("Part", Vector3.new(S.X * 0.7, 0.3, S.Z * 0.8), CFrame.new(0, -S.Y / 2 + 0.15, 0), TRIM, DIAMOND)
	-- canopy frame + glass
	local topY = -S.Y / 2 + bodyH
	k.add("Part", Vector3.new(S.X * 0.98, 0.3, S.Z * 0.6), CFrame.new(0, topY + 0.15, S.Z * 0.12), k.accent, SMOOTH)
	local glassH = S.Y * 0.5
	k.add("Part", Vector3.new(S.X * 0.84, glassH, S.Z * 0.4), CFrame.new(0, topY + glassH / 2 + 0.3, S.Z * 0.2), k.glass, Enum.Material.Glass, { Transparency = 0.55 })
	k.add("WedgePart", Vector3.new(S.X * 0.84, glassH, S.Z * 0.22), CFrame.new(0, topY + glassH / 2 + 0.3, -S.Z * 0.11), k.glass, Enum.Material.Glass, { Transparency = 0.55 })
	k.add("Part", Vector3.new(S.X * 0.86, 0.25, S.Z * 0.42), CFrame.new(0, topY + glassH + 0.4, S.Z * 0.2), k.accent, SMOOTH)
	-- headlight
	k.add("Part", Vector3.new(S.X * 0.4, 0.2, 0.2), CFrame.new(0, bodyY - bodyH * 0.2, -S.Z * 0.5 + 0.1), k.glow, NEON)

end

builders.hull = function(k, def, opts)
	local S = k.S
	k.add("Part", S * 0.98, CFrame.new(), k.main, METAL)
	k.add("Part", Vector3.new(S.X * 0.7, 0.12, S.Z * 0.7), CFrame.new(0, S.Y / 2, 0), k.accent, SMOOTH)
	for _, sx in { -1, 1 } do
		k.add("Part", Vector3.new(0.1, S.Y * 0.18, S.Z * 0.9), CFrame.new(sx * S.X * 0.5, S.Y * 0.15, 0), TRIM, METAL)
		k.add("Part", Vector3.new(0.12, 0.12, S.Z * 0.5), CFrame.new(sx * S.X * 0.5, -S.Y * 0.15, 0), k.glow, NEON)
	end
end

builders.reactor = function(k, def, opts)
	local S = k.S
	k.add("Part", Vector3.new(S.X, S.Y * 0.25, S.Z), CFrame.new(0, -S.Y * 0.375, 0), TRIM, DIAMOND)
	k.add("Part", Vector3.new(S.X * 0.9, S.Y * 0.18, S.Z * 0.9), CFrame.new(0, S.Y * 0.41, 0), k.main, METAL)
	cyl(k, CYL_Y, S.Y * 0.62, S.X * 0.45, Vector3.new(0, S.Y * 0.0, 0), k.glow, NEON)
	cyl(k, CYL_Y, S.Y * 0.1, S.X * 0.72, Vector3.new(0, -S.Y * 0.15, 0), k.accent, METAL)
	cyl(k, CYL_Y, S.Y * 0.1, S.X * 0.72, Vector3.new(0, S.Y * 0.2, 0), k.accent, METAL)
	for _, c in { { 1, 1 }, { -1, 1 }, { 1, -1 }, { -1, -1 } } do
		k.add("Part", Vector3.new(S.X * 0.12, S.Y * 0.6, S.Z * 0.12), CFrame.new(c[1] * S.X * 0.4, S.Y * 0.0, c[2] * S.Z * 0.4), k.main, METAL)
	end
end

builders.engine = function(k, def, opts)
	local S = k.S
	local nozzles: { Vector2 } = {}
	local dia: number
	if def.kind == "dual" then
		nozzles = { Vector2.new(-S.X * 0.25, 0), Vector2.new(S.X * 0.25, 0) }
		dia = math.min(S.X * 0.45, S.Y * 0.8)
	elseif def.kind == "quad" then
		nozzles = {
			Vector2.new(-S.X * 0.25, -S.Y * 0.22),
			Vector2.new(S.X * 0.25, -S.Y * 0.22),
			Vector2.new(-S.X * 0.25, S.Y * 0.22),
			Vector2.new(S.X * 0.25, S.Y * 0.22),
		}
		dia = math.min(S.X * 0.45, S.Y * 0.42)
	else
		nozzles = { Vector2.new(0, -S.Y * 0.05) }
		dia = math.min(S.X, S.Y) * 0.8
	end
	local len = S.Z
	for _, n in nozzles do
		local x, y = n.X, n.Y
		cyl(k, CYL_Z, len * 0.7, dia, Vector3.new(x, y, -len * 0.05), k.main, METAL)
		cyl(k, CYL_Z, len * 0.12, dia * 1.06, Vector3.new(x, y, -len * 0.3), k.accent, METAL)
		cyl(k, CYL_Z, len * 0.06, dia * 0.8, Vector3.new(x, y, -len * 0.47), TRIM, METAL) -- intake
		cyl(k, CYL_Z, len * 0.2, dia * 0.92, Vector3.new(x, y, len * 0.38), TRIM, METAL) -- nozzle
		cyl(k, CYL_Z, 0.1, dia * 0.66, Vector3.new(x, y, len * 0.49), k.glow, NEON) -- exhaust glow
		k.add("Part", Vector3.new(0.1, dia * 0.12, len * 0.4), CFrame.new(x + dia * 0.5, y, 0), k.glow, NEON)
	end
	-- mount pad on top (same on every tier, like the Blender models)
	k.add("Part", Vector3.new(S.X * 0.5, S.Y * 0.12, S.Z * 0.35), CFrame.new(0, S.Y * 0.44, -S.Z * 0.05), k.accent, SMOOTH)
	if #nozzles > 1 then
		k.add("Part", Vector3.new(S.X * 0.5, S.Y * 0.5, S.Z * 0.5), CFrame.new(0, 0, -S.Z * 0.05), k.main, METAL)
	end
end

builders.cargo = function(k, def, opts)
	local S = k.S
	k.add("Part", S * 0.96, CFrame.new(), k.accent, SMOOTH)
	for i = 0, 3 do
		local z = -S.Z * 0.42 + i * S.Z * 0.28
		k.add("Part", Vector3.new(S.X, S.Y, 0.25), CFrame.new(0, 0, z), TRIM, METAL)
	end
	k.add("Part", Vector3.new(S.X * 0.3, 0.12, S.Z * 0.7), CFrame.new(0, S.Y * 0.49, 0), k.glow, NEON)
	k.add("Part", Vector3.new(S.X * 0.8, S.Y * 0.3, 0.12), CFrame.new(0, -S.Y * 0.1, -S.Z * 0.49), k.main, METAL)
end

builders.armor = function(k, def, opts)
	local S = k.S
	k.add("Part", Vector3.new(S.X, S.Y * 0.6, S.Z), CFrame.new(0, -S.Y * 0.2, 0), TRIM, DIAMOND)
	k.add("Part", Vector3.new(S.X * 0.9, S.Y * 0.4, S.Z * 0.9), CFrame.new(0, S.Y * 0.28, 0), k.main, METAL)
	k.add("Part", Vector3.new(S.X * 0.12, 0.08, S.Z * 0.6), CFrame.new(0, S.Y * 0.5, 0) * CFrame.Angles(0, math.rad(35), 0), k.accent, SMOOTH)
	k.add("Part", Vector3.new(S.X * 0.12, 0.08, S.Z * 0.6), CFrame.new(0, S.Y * 0.5, 0) * CFrame.Angles(0, math.rad(-35), 0), k.accent, SMOOTH)
end

builders.shield = function(k, def, opts)
	local S = k.S
	k.add("Part", Vector3.new(S.X, S.Y * 0.3, S.Z), CFrame.new(0, -S.Y * 0.35, 0), TRIM, DIAMOND)
	cyl(k, CYL_Y, S.Y * 0.12, S.X * 0.8, Vector3.new(0, -S.Y * 0.14, 0), k.accent, METAL)
	local ball = k.add("Part", Vector3.one * S.X * 0.6, CFrame.new(0, S.Y * 0.15, 0), Color3.fromRGB(89, 200, 255), Enum.Material.ForceField)
	;(ball :: Part).Shape = Enum.PartType.Ball
	local core = k.add("Part", Vector3.one * S.X * 0.28, CFrame.new(0, S.Y * 0.15, 0), k.glow, NEON)
	;(core :: Part).Shape = Enum.PartType.Ball
end

builders.laser = function(k, def, opts)
	local S = k.S
	k.add("Part", Vector3.new(S.X * 0.9, S.Y * 0.4, S.Z * 0.4), CFrame.new(0, -S.Y * 0.3, S.Z * 0.25), TRIM, DIAMOND)
	k.add("Part", Vector3.new(S.X * 0.8, S.Y * 0.55, S.Z * 0.45), CFrame.new(0, S.Y * 0.1, S.Z * 0.2), k.main, METAL)
	cyl(k, CYL_Z, S.Z * 0.55, S.X * 0.32, Vector3.new(0, S.Y * 0.1, -S.Z * 0.22), TRIM, METAL)
	cyl(k, CYL_Z, S.Z * 0.08, S.X * 0.42, Vector3.new(0, S.Y * 0.1, -S.Z * 0.1), k.accent, METAL)
	cyl(k, CYL_Z, 0.15, S.X * 0.22, Vector3.new(0, S.Y * 0.1, -S.Z * 0.5 + 0.08), k.glow, NEON)
	k.add("Part", Vector3.new(0.08, S.Y * 0.1, S.Z * 0.3), CFrame.new(S.X * 0.41, S.Y * 0.1, S.Z * 0.2), k.glow, NEON)
end

-- Delta wing. Left wings have their root edge on +X (they attach to the left side of the
-- ship); right wings are the mirror image, root edge on -X.
builders.wing = function(k, def, opts)
	local S = k.S
	local m = if def.mirror then -1 else 1
	local t = math.min(0.6, S.Y * 0.4)
	k.add("WedgePart", Vector3.new(t, S.X, S.Z), CFrame.new(0, -S.Y * 0.2, 0) * CFrame.Angles(0, 0, math.rad(90 * m)), k.main, METAL)
	k.add("Part", Vector3.new(S.X, t * 1.1, S.Z * 0.12), CFrame.new(0, -S.Y * 0.2, S.Z * 0.44), k.accent, SMOOTH)
	k.add("Part", Vector3.new(S.X * 0.12, t * 1.2, S.Z * 0.14), CFrame.new(-S.X * 0.44 * m, -S.Y * 0.2, S.Z * 0.44), k.glow, NEON)
end

-- Tall armor plate for the sides of a ship (thin along X).
builders.armor_side = function(k, def, opts)
	local S = k.S
	k.add("Part", Vector3.new(S.X * 0.6, S.Y, S.Z), CFrame.new(0, 0, 0), TRIM, DIAMOND)
	k.add("Part", Vector3.new(S.X * 0.4, S.Y * 0.9, S.Z * 0.9), CFrame.new(-S.X * 0.28, 0, 0), k.main, METAL)
	k.add("Part", Vector3.new(0.08, S.Y * 0.12, S.Z * 0.6), CFrame.new(-S.X * 0.5, S.Y * 0.25, 0), k.accent, SMOOTH)
	k.add("Part", Vector3.new(0.08, S.Y * 0.08, S.Z * 0.4), CFrame.new(-S.X * 0.5, -S.Y * 0.25, 0), k.glow, NEON)
end

-- Two barrels side by side.
builders.laser_twin = function(k, def, opts)
	local S = k.S
	k.add("Part", Vector3.new(S.X * 0.9, S.Y * 0.4, S.Z * 0.4), CFrame.new(0, -S.Y * 0.3, S.Z * 0.25), TRIM, DIAMOND)
	k.add("Part", Vector3.new(S.X * 0.85, S.Y * 0.55, S.Z * 0.45), CFrame.new(0, S.Y * 0.1, S.Z * 0.2), k.main, METAL)
	for _, sx in { -1, 1 } do
		local x = sx * S.X * 0.22
		cyl(k, CYL_Z, S.Z * 0.55, S.X * 0.16, Vector3.new(x, S.Y * 0.1, -S.Z * 0.22), TRIM, METAL)
		cyl(k, CYL_Z, S.Z * 0.08, S.X * 0.22, Vector3.new(x, S.Y * 0.1, -S.Z * 0.1), k.accent, METAL)
		cyl(k, CYL_Z, 0.15, S.X * 0.11, Vector3.new(x, S.Y * 0.1, -S.Z * 0.5 + 0.08), k.glow, NEON)
	end
end

-- Box launcher with a grid of glowing tubes on the front.
builders.missile = function(k, def, opts)
	local S = k.S
	k.add("Part", Vector3.new(S.X * 0.96, S.Y * 0.2, S.Z * 0.96), CFrame.new(0, -S.Y * 0.4, 0), TRIM, DIAMOND)
	k.add("Part", Vector3.new(S.X * 0.9, S.Y * 0.7, S.Z * 0.85), CFrame.new(0, S.Y * 0.05, S.Z * 0.05), k.main, METAL)
	k.add("Part", Vector3.new(S.X * 0.92, 0.12, S.Z * 0.6), CFrame.new(0, S.Y * 0.41, S.Z * 0.1), k.accent, SMOOTH)
	for ix = -1, 1, 2 do
		for iy = -1, 1, 2 do
			cyl(k, CYL_Z, 0.2, S.X * 0.22, Vector3.new(ix * S.X * 0.22, S.Y * 0.05 + iy * S.Y * 0.17, -S.Z * 0.39), k.glow, NEON)
		end
	end
end

builders.nose = function(k, def, opts)
	local S = k.S
	k.add("WedgePart", Vector3.new(S.X * 0.94, S.Y * 0.98, S.Z), CFrame.new(), k.main, METAL)
	k.add("WedgePart", Vector3.new(S.X * 0.5, S.Y * 0.2, S.Z * 0.98), CFrame.new(0, S.Y * 0.0, 0), k.accent, SMOOTH)
	k.add("Part", Vector3.new(S.X * 0.6, 0.15, 0.15), CFrame.new(0, -S.Y * 0.4, -S.Z * 0.48), k.glow, NEON)
end

builders.fin = function(k, def, opts)
	local S = k.S
	k.add("WedgePart", Vector3.new(S.X * 0.4, S.Y, S.Z), CFrame.new(), k.main, METAL)
	k.add("Part", Vector3.new(S.X * 0.45, S.Y * 0.9, S.Z * 0.12), CFrame.new(0, 0, S.Z * 0.44), k.accent, SMOOTH)
	k.add("Part", Vector3.new(S.X * 0.46, S.Y * 0.12, S.Z * 0.14), CFrame.new(0, S.Y * 0.42, S.Z * 0.44), k.glow, NEON)
end

builders.panel = function(k, def, opts)
	local S = k.S
	k.add("Part", Vector3.new(S.X, S.Y * 0.4, S.Z), CFrame.new(0, -S.Y * 0.3, 0), k.main, DIAMOND)
	k.add("Part", Vector3.new(S.X * 0.12, 0.08, S.Z * 0.8), CFrame.new(0, -S.Y * 0.1, 0), k.accent, SMOOTH)
end

----------------------------------------------------------------------------------------
-- Imported Blender models
----------------------------------------------------------------------------------------
-- Name used to match imported models: lower case, no ".fbx", no Studio copy suffix.
local function meshKey(name: string): string
	local n = string.lower(name)
	n = n:gsub("%.fbx$", ""):gsub("%s*%(%d+%)$", ""):gsub("^%s+", ""):gsub("%s+$", "")
	return n
end

-- Every imported model we can find, by meshKey. Rebuilt when ReplicatedStorage changes.
local meshIndex: { [string]: Instance }? = nil
local meshVersion = 0
local watching = false
local watchOk = true -- false where change signals don't exist (offline test runner)
local builtAt = 0

local function indexInto(index: { [string]: Instance }, container: Instance, deep: boolean)
	local list: { Instance } = if deep then container:GetDescendants() else container:GetChildren()
	for _, d in list do
		if d:IsA("Model") or d:IsA("BasePart") then
			local key = meshKey(d.Name)
			if not index[key] then
				index[key] = d
			end
		end
	end
end

local function getIndex(): { [string]: Instance }
	if meshIndex then
		return meshIndex
	end
	local index: { [string]: Instance } = {}
	local folder = ReplicatedStorage:FindFirstChild("PartModels")
	if folder then
		indexInto(index, folder, true)
	end
	-- models dropped straight into ReplicatedStorage (no folder) still count
	indexInto(index, ReplicatedStorage, false)
	meshIndex = index
	builtAt = os.clock()
	if not watching then
		watching = true
		watchOk = pcall(function()
			local function dirty()
				meshIndex = nil
				meshVersion += 1
			end
			ReplicatedStorage.DescendantAdded:Connect(dirty)
			ReplicatedStorage.DescendantRemoving:Connect(dirty)
		end)
	end
	return index
end

local function findMesh(def: Parts.PartDef): Instance?
	local index = getIndex()
	if def.meshNew then
		local m = index[meshKey(def.meshNew :: string)]
		if m then
			return m
		end
	end
	if not def.mesh then
		return nil
	end
	return index[meshKey(def.mesh :: string)]
end

-- Any imported model by name (case-insensitive), e.g. "Drone_Guardian_T1". Nil if missing.
function PartVisuals.findModel(name: string): Instance?
	local found = getIndex()[meshKey(name)]
	if not found and not watchOk and os.clock() - builtAt > 0.5 then
		-- no change signals here: look again now and then
		meshIndex = nil
		found = getIndex()[meshKey(name)]
	end
	return found
end

-- Goes up by one every time the imported models change (lets UI caches refresh).
function PartVisuals.meshVersion(): number
	return meshVersion
end

-- True when this part has an imported 3D model ready to use.
function PartVisuals.hasMesh(def: Parts.PartDef): boolean
	return findMesh(def) ~= nil
end

export type MeshReport = {
	folder: boolean, -- ReplicatedStorage.PartModels exists
	inFolder: number, -- models inside it
	needed: number, -- different model names the parts use
	found: number, -- of those, how many were found
	missingExample: string?, -- a model name we looked for and did not find
	strayExample: string?, -- a model in the folder whose name matches no part
}

-- What the game can see of the imported models, for hints and the Output window.
function PartVisuals.meshReport(): MeshReport
	local index = getIndex()
	local folder = ReplicatedStorage:FindFirstChild("PartModels")
	local needed: { [string]: string } = {}
	local known: { [string]: boolean } = {} -- every model name any part can use
	local alt: { [string]: string } = {} -- older name -> newer name for the same part
	for _, def in Parts.list do
		if def.mesh then
			needed[meshKey(def.mesh :: string)] = def.mesh :: string
			known[meshKey(def.mesh :: string)] = true
			if def.meshNew then
				alt[meshKey(def.mesh :: string)] = meshKey(def.meshNew :: string)
			end
		elseif def.meshNew then
			needed[meshKey(def.meshNew :: string)] = def.meshNew :: string
		end
		if def.meshNew then
			known[meshKey(def.meshNew :: string)] = true
		end
	end
	local r: MeshReport = { folder = folder ~= nil, inFolder = 0, needed = 0, found = 0 }
	local firstMissing: string? = nil
	for key, name in needed do
		r.needed += 1
		if index[key] or (alt[key] and index[alt[key]]) then
			r.found += 1
		elseif firstMissing == nil or name < firstMissing then
			firstMissing = name
		end
	end
	r.missingExample = firstMissing
	if folder then
		for _, d in folder:GetChildren() do
			if d:IsA("Model") or d:IsA("BasePart") or d:IsA("Folder") then
				r.inFolder += 1
				if not d:IsA("Folder") and known[meshKey(d.Name)] == nil and r.strayExample == nil then
					r.strayExample = d.Name
				end
			end
		end
	end
	return r
end

-- One line of plain advice when models are missing, or nil when everything is fine.
function PartVisuals.meshHint(def: Parts.PartDef?): string?
	local r = PartVisuals.meshReport()
	if r.found == 0 then
		if not r.folder then
			return "3D models not imported yet, so parts use simple stand-in shapes. Import the FBX files, then put them in a folder named PartModels inside ReplicatedStorage. Example name: "
				.. (r.missingExample or "Cockpit_1Seat_SM_T1")
		elseif r.inFolder == 0 then
			return "The PartModels folder is empty. Drag the imported models into ReplicatedStorage > PartModels."
		elseif r.strayExample then
			return string.format("Models in PartModels have the wrong names (found \"%s\"). Keep the FBX file names, like %s.", r.strayExample, r.missingExample or "Cockpit_1Seat_SM_T1")
		end
		return "No matching 3D models found in ReplicatedStorage > PartModels."
	end
	if def and (def.mesh or def.meshNew) and not PartVisuals.hasMesh(def) then
		return "No 3D model for this part yet (showing a stand-in). Import " .. ((def.meshNew or def.mesh) :: string) .. ".fbx into ReplicatedStorage > PartModels."
	end
	return nil
end

-- Server, at startup: tidies imported models into ReplicatedStorage.PartModels so they are
-- found even if they were left in Workspace or loose in ReplicatedStorage. Prints a report.
-- World art names (drones, blasters, crates, plants, turrets...) that WorldArt can use.
local WORLD_PREFIXES = { "drone_guardian_", "drone_melee_", "poi_", "rock_", "station_", "blaster_", "scatter_", "sword_", "gadget_", "jetpack_", "crate_", "storagecrate_", "plant_", "turret_", "mod_", "market_", "wreck_", "city_", "crop_" }
local function isWorldArt(key: string): boolean
	for _, pre in WORLD_PREFIXES do
		if key:sub(1, #pre) == pre then
			return true
		end
	end
	return false
end

function PartVisuals.gatherModels()
	local needed: { [string]: boolean } = {}
	for _, def in Parts.list do
		if def.mesh then
			needed[meshKey(def.mesh :: string)] = true
		end
		if def.meshNew then
			needed[meshKey(def.meshNew :: string)] = true
		end
	end
	local folder = ReplicatedStorage:FindFirstChild("PartModels")
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = "PartModels"
		folder.Parent = ReplicatedStorage
	end
	local moved = 0
	local function sweep(container: Instance?)
		if not container then
			return
		end
		for _, child in container:GetChildren() do
			local d: any = child
			if (d:IsA("Model") or d:IsA("BasePart")) and (needed[meshKey(d.Name)] or isWorldArt(meshKey(d.Name))) then
				if d:IsA("BasePart") then
					d.Anchored = true
				end
				d.Parent = folder
				moved += 1
			end
		end
	end
	sweep(workspace)
	sweep(workspace:FindFirstChild("PartModels"))
	sweep(ReplicatedStorage)
	meshIndex = nil
	meshVersion += 1
	local r = PartVisuals.meshReport()
	if moved > 0 then
		print(string.format("[PartModels] moved %d imported models into ReplicatedStorage.PartModels", moved))
	end
	print(string.format("[PartModels] 3D models found for %d of %d part models.", r.found, r.needed))
	local world = 0
	for key in getIndex() do
		if isWorldArt(key) then
			world += 1
		end
	end
	print(string.format("[PartModels] world models (drones, crates, plants, turrets, blaster...): %d found", world))
	if r.found < r.needed then
		local hint = PartVisuals.meshHint(nil)
		print("[PartModels] " .. (hint or ("Missing for example: " .. tostring(r.missingExample))))
	end
end

local function slotOf(name: string): string?
	local n = string.lower(name):gsub("%.%d+$", "")
	for _, slot in { "main", "accent", "trim", "light", "glass", "bounds" } do
		if n:sub(-#slot - 1) == "_" .. slot then
			return slot
		end
	end
	return nil
end

-- Box-shaped parts get stretched a little to fill their grid box, so neighbours meet flush
-- (Ryan, Dec 13: "the mix"). Capped so nothing looks warped. Cockpits, engines, weapons keep
-- their true shape (joint collars cover their seams).
local STRETCH_TYPES = { hull = true, cargo = true, armor = true }
local STRETCH_MAX = 1.1 -- toned down (Ryan: reduce a bit)

local function stretchTo(m: Model, boxCF: CFrame, boxSize: Vector3, target: Vector3)
	local f = Vector3.new(
		math.clamp(target.X / boxSize.X, 1, STRETCH_MAX),
		math.clamp(target.Y / boxSize.Y, 1, STRETCH_MAX),
		math.clamp(target.Z / boxSize.Z, 1, STRETCH_MAX)
	)
	if (f - Vector3.one).Magnitude < 0.01 then
		return
	end
	for _, d in m:GetDescendants() do
		if d:IsA("BasePart") then
			local rel = boxCF:ToObjectSpace(d.CFrame)
			local pos = rel.Position * f
			-- how much each of the part's own axes lines up with the box axes
			local function along(v: Vector3): number
				return math.abs(v.X) * f.X + math.abs(v.Y) * f.Y + math.abs(v.Z) * f.Z
			end
			d.Size = Vector3.new(d.Size.X * along(rel.RightVector), d.Size.Y * along(rel.UpVector), d.Size.Z * along(-rel.LookVector))
			d.CFrame = boxCF * (CFrame.new(pos) * rel.Rotation)
		end
	end
end

local function useMesh(k: Kit, template: Instance, stretch: boolean?)
	local m: Model
	if template:IsA("Model") then
		m = template:Clone()
	else
		-- a single merged mesh ("Merge meshes" was on): wrap it so it still works
		m = Instance.new("Model")
		local p = template:Clone()
		p.Parent = m
	end
	-- line the imported model up with the cell box (pivot = center of _Bounds if present)
	local bounds: BasePart? = nil
	for _, d in m:GetDescendants() do
		if d:IsA("BasePart") and slotOf(d.Name) == "bounds" then
			bounds = d
		end
	end
	local boxCF, boxSize
	if bounds then
		boxCF, boxSize = bounds.CFrame, bounds.Size
		if boxSize.Magnitude < 0.01 then
			boxCF, boxSize = m:GetBoundingBox()
		end
	else
		boxCF, boxSize = m:GetBoundingBox()
	end
	local fit = math.min(k.S.X / boxSize.X, k.S.Y / boxSize.Y, k.S.Z / boxSize.Z)
	if math.abs(fit - 1) > 0.02 then
		m:ScaleTo(m:GetScale() * fit)
		if bounds then
			boxCF = bounds.CFrame
		else
			boxCF = m:GetBoundingBox()
		end
		boxSize = boxSize * fit
	end
	if stretch then
		pcall(stretchTo, m, boxCF, boxSize, k.S)
		if bounds then
			boxCF = bounds.CFrame
		end
	end
	local offset = boxCF:ToObjectSpace(m:GetPivot())
	local yaw = MESH_YAW_BY_NAME[template.Name] or MESH_YAW
	m:PivotTo(CFrame.Angles(0, math.rad(yaw), 0) * offset)
	for _, d in m:GetDescendants() do
		if d:IsA("BasePart") then
			local slot = slotOf(d.Name)
			d.Anchored = false
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
			d.Massless = true
			if slot == "accent" then
				d.Color = k.accent
			elseif slot == "trim" then
				d.Color = TRIM
			elseif slot == "light" then
				d.Color = k.glow
				d.Material = NEON
			elseif slot == "glass" then
				-- cockpit canopies: see-through, tintable
				d.Color = k.glass
				d.Material = Enum.Material.Glass
				d.Transparency = math.max(d.Transparency, 0.5)
				d.CastShadow = false
			elseif slot == "bounds" then
				d.Transparency = 1
			else
				-- _Main, or a piece with no slot name: use the main paint (never plain gray)
				d.Color = k.main
			end
			if k.ghost then
				d.Transparency = math.max(d.Transparency, 0.45)
			end
			local w = Instance.new("WeldConstraint")
			w.Part0 = k.root
			w.Part1 = d
			w.Parent = d
		elseif d:IsA("Script") or d:IsA("LocalScript") then
			d:Destroy()
		end
	end
	m.Name = "Mesh"
	m.Parent = k.model
end

----------------------------------------------------------------------------------------

-- Stand-in shapes only: a small touch per design line, so lines differ before the
-- Blender models are imported. Star Patrol keeps the plain look.
local lineFlair: { [string]: (Kit) -> () } = {}
lineFlair.RA = function(k) -- Rocket Age: retro bands and a round porthole
	local S = k.S
	for _, z in { -0.3, 0.3 } do
		k.add("Part", Vector3.new(S.X * 1.02, S.Y * 1.02, 0.25), CFrame.new(0, 0, S.Z * z), Color3.fromRGB(214, 64, 52), SMOOTH)
	end
	local p = k.add("Part", Vector3.new(0.2, math.min(S.X, S.Y) * 0.35, math.min(S.X, S.Y) * 0.35), CFrame.new(0, S.Y * 0.5 + 0.05, 0) * CYL_Y, k.accent, SMOOTH)
	;(p :: Part).Shape = Enum.PartType.Cylinder
end
lineFlair.NN = function(k) -- Neon Nova: glowing edges
	local S = k.S
	for _, sx in { -1, 1 } do
		for _, sy in { -1, 1 } do
			k.add("Part", Vector3.new(0.15, 0.15, S.Z * 1.01), CFrame.new(sx * S.X * 0.5, sy * S.Y * 0.5, 0), k.glow, NEON)
		end
	end
end
lineFlair.CC = function(k) -- Cosmic Critter: round bumps like spots
	local S = k.S
	local d = math.min(S.X, S.Z) * 0.3
	for i, z in { -0.25, 0.1, 0.35 } do
		local p = k.add("Part", Vector3.new(d, d, d) * (1 - i * 0.15), CFrame.new((i - 2) * S.X * 0.2, S.Y * 0.5, S.Z * z), k.accent, SMOOTH)
		;(p :: Part).Shape = Enum.PartType.Ball
	end
end
lineFlair.SS = function(k) -- Space Shark: a dorsal fin
	local S = k.S
	local h = math.max(1, S.Y * 0.45)
	k.add("WedgePart", Vector3.new(0.3, h, S.Z * 0.45), CFrame.new(0, S.Y * 0.5 + h / 2, S.Z * 0.1), k.main, METAL)
end

-- Cockpit seats (pilot first, then passengers). Works for both drawn and imported cockpits.
local function addSeats(k: Kit, def: Parts.PartDef)
	local S = k.S
	local spots: { Vector3 } = {}
	if def.seatSpots then
		for _, sp in def.seatSpots :: { { number } } do
			table.insert(spots, Vector3.new(sp[1], sp[2], sp[3]))
		end
	else
		table.insert(spots, Vector3.new(0, -S.Y / 2 + S.Y * 0.4 + 0.5, S.Z * 0.25))
	end
	local count = math.clamp(def.seats or 1, 1, math.min(4, #spots))
	for i = 1, count do
		local seat = Instance.new("Seat")
		seat.Name = if i == 1 then "PilotSeat" else "PassengerSeat"
		seat.Size = Vector3.new(2, 0.4, 2)
		seat.CFrame = CFrame.new(spots[i])
		seat.Color = if i == 1 then TRIM else k.accent
		seat.Material = Enum.Material.Fabric
		seat.Anchored = false
		seat.Massless = true
		seat.CanCollide = false
		seat.CanTouch = false
		seat.TopSurface = Enum.SurfaceType.Smooth
		local w = Instance.new("WeldConstraint")
		w.Part0 = k.root
		w.Part1 = seat
		w.Parent = seat
		seat.Parent = k.model
	end
end

-- Size of a part's cell box in studs (before rotation).
function PartVisuals.studSize(def: Parts.PartDef): Vector3
	return Vector3.new(def.size[1], def.size[2], def.size[3]) * Game.CELL
end

-- Creates the model for one part, centered on the origin, facing -Z.
function PartVisuals.create(def: Parts.PartDef, colors: Colors, opts: Options?): Model
	local o: Options = opts or {}
	local ghost = o.ghost == true
	local S = PartVisuals.studSize(def)
	local model = Instance.new("Model")
	model.Name = def.id

	local root = Instance.new("Part")
	root.Name = "Root"
	root.Size = S
	root.CFrame = CFrame.new()
	if def.type == "cockpit" then
		-- only the lower body is solid; the canopy space above stays walk-through
		local h = S.Y * 0.4
		root.Size = Vector3.new(S.X, h, S.Z)
		root.CFrame = CFrame.new(0, -S.Y / 2 + h / 2, 0)
		-- the model's pivot follows the PrimaryPart, so point it back at the cell box center
		root.PivotOffset = root.CFrame:Inverse()
	end
	root.Transparency = 1
	root.Anchored = false
	root.CanCollide = not ghost
	root.CanQuery = not ghost
	root.CanTouch = false
	root:SetAttribute("PartId", def.id)
	root.Parent = model
	model.PrimaryPart = root

	local kit = makeKit(model, root, S, colors, def, ghost)
	local mesh = findMesh(def)
	if mesh then
		useMesh(kit, mesh, STRETCH_TYPES[def.type] == true)
	else
		local build = builders[def.kind] or (def.look and builders[def.look :: string]) or builders[def.type] or builders.hull
		build(kit, def, o)
		local flair = lineFlair[def.line]
		if flair then
			flair(kit)
		end
	end
	if def.type == "cockpit" and not o.noSeat and not ghost then
		addSeats(kit, def)
	end
	model:SetAttribute("PartId", def.id)
	return model
end

-- Simple preview model for UI icons (ViewportFrames).
function PartVisuals.icon(def: Parts.PartDef, colors: Colors): Model
	local m = PartVisuals.create(def, colors, { noSeat = true })
	for _, d in m:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
		end
	end
	return m
end

return PartVisuals
