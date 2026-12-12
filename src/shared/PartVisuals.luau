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

	if not opts.noSeat and not k.ghost then
		-- pilot first, then passenger seats (crew cockpits seat up to 4)
		local count = math.clamp(def.seats or 1, 1, 4)
		local spots: { Vector3 } = { Vector3.new(0, 0, S.Z * 0.25) }
		if count == 2 then
			spots = { Vector3.new(-S.X * 0.22, 0, S.Z * 0.2), Vector3.new(S.X * 0.22, 0, S.Z * 0.2) }
		elseif count >= 3 then
			spots = {
				Vector3.new(-S.X * 0.22, 0, S.Z * 0.02),
				Vector3.new(S.X * 0.22, 0, S.Z * 0.02),
				Vector3.new(-S.X * 0.22, 0, S.Z * 0.32),
				Vector3.new(S.X * 0.22, 0, S.Z * 0.32),
			}
		end
		for i = 1, count do
			local seat = Instance.new("Seat")
			seat.Name = if i == 1 then "PilotSeat" else "PassengerSeat"
			seat.Size = Vector3.new(2, 0.4, 2)
			seat.CFrame = CFrame.new(spots[i].X, topY + 0.5, spots[i].Z)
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
local function findMesh(def: Parts.PartDef): Model?
	if not def.mesh then
		return nil
	end
	local folder = ReplicatedStorage:FindFirstChild("PartModels")
	local m = folder and folder:FindFirstChild(def.mesh :: string, true)
	if m and m:IsA("Model") then
		return m
	end
	return nil
end

local function useMesh(k: Kit, template: Model)
	local m = template:Clone()
	-- line the imported model up with the cell box (pivot = center of _Bounds if present)
	local bounds: BasePart? = nil
	for _, d in m:GetDescendants() do
		if d:IsA("BasePart") and d.Name:match("_Bounds$") then
			bounds = d
		end
	end
	local boxCF, boxSize
	if bounds then
		boxCF, boxSize = bounds.CFrame, bounds.Size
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
	end
	local offset = boxCF:ToObjectSpace(m:GetPivot())
	m:PivotTo(CFrame.new() * offset)
	for _, d in m:GetDescendants() do
		if d:IsA("BasePart") then
			local name = d.Name
			d.Anchored = false
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
			d.Massless = true
			if name:match("_Main$") then
				d.Color = k.main
			elseif name:match("_Accent$") then
				d.Color = k.accent
			elseif name:match("_Trim$") then
				d.Color = TRIM
			elseif name:match("_Light$") then
				d.Color = k.glow
				d.Material = NEON
			elseif name:match("_Glass$") then
				-- cockpit canopies: see-through, tintable
				d.Color = k.glass
				d.Material = Enum.Material.Glass
				d.Transparency = math.max(d.Transparency, 0.5)
				d.CastShadow = false
			elseif name:match("_Bounds$") then
				d.Transparency = 1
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
		useMesh(kit, mesh)
	else
		local build = builders[def.kind] or (def.look and builders[def.look :: string]) or builders[def.type] or builders.hull
		build(kit, def, o)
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
