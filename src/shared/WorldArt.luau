--!strict
-- Optional imported art for world things (drones, blasters, crates, station props).
-- If Ryan has imported a model with that name into ReplicatedStorage.PartModels, we use it;
-- otherwise callers fall back to their built-in look. Same rules as ship parts:
-- pivot = centre of the _Bounds box (no extra turn), _Light/_Glass slots recolored.
local PartVisuals = require(script.Parent:WaitForChild("PartVisuals"))

local WorldArt = {}

-- Per-model turn (degrees) for models that came in facing the other way. Prefer
-- WorldArt.face (checks where a part really is) for models with a clear front.
local YAW_BY_NAME: { [string]: number } = {}

local function slotOf(name: string): string?
	local n = string.lower(name):gsub("%.%d+$", "")
	if n == "bounds" then
		return "bounds" -- some kits name it just "Bounds"
	end
	for _, slot in { "main", "accent", "trim", "light", "glass", "bounds" } do
		if n:sub(-#slot - 1) == "_" .. slot then
			return slot
		end
	end
	return nil
end

export type Options = {
	size: Vector3?, -- scale to fit this box
	light: Color3?, -- recolor the _Light pieces
	main: Color3?, -- recolor the _Main pieces (rocks take the planet's colour)
	anchored: boolean?, -- default true
	collide: boolean?, -- default false
}

-- A copy of the imported model `name`, or nil. The returned Model's pivot is the centre
-- of its box, facing -Z, and it has an invisible PrimaryPart "Root" the size of the box.
function WorldArt.clone(name: string, opts: Options?): Model?
	local template = PartVisuals.findModel(name)
	if not template then
		return nil
	end
	local o: Options = opts or {} :: Options
	local ok, result = pcall(function(): Model
		local src: Model
		if template:IsA("Model") then
			src = template:Clone()
		else
			src = Instance.new("Model")
			template:Clone().Parent = src
		end
		local bounds: BasePart? = nil
		for _, d in src:GetDescendants() do
			if d:IsA("BasePart") and slotOf(d.Name) == "bounds" then
				bounds = d
			end
		end
		local boxCF, boxSize
		if bounds and bounds.Size.Magnitude > 0.01 then
			boxCF, boxSize = bounds.CFrame, bounds.Size
		else
			boxCF, boxSize = src:GetBoundingBox()
		end
		if o.size then
			local want = o.size :: Vector3
			local fit = math.min(want.X / boxSize.X, want.Y / boxSize.Y, want.Z / boxSize.Z)
			if math.abs(fit - 1) > 0.02 then
				local scaled = pcall(function()
					src:ScaleTo(src:GetScale() * fit)
				end)
				if scaled then
					boxSize *= fit
					boxCF = if bounds then bounds.CFrame else src:GetBoundingBox()
				end
			end
		end
		local out = Instance.new("Model")
		out.Name = template.Name
		local root = Instance.new("Part")
		root.Name = "Root"
		root.Size = boxSize
		root.CFrame = boxCF
		root.Transparency = 1
		root.Anchored = o.anchored ~= false
		root.CanCollide = false
		root.CanTouch = false
		root.Parent = out
		out.PrimaryPart = root
		for _, d in src:GetDescendants() do
			if d:IsA("BasePart") then
				local slot = slotOf(d.Name)
				d.Anchored = o.anchored ~= false
				d.CanCollide = o.collide == true and slot ~= "bounds"
				d.CanTouch = false
				if slot == "bounds" then
					d.Transparency = 1
					d.CanQuery = false
				elseif slot == "main" and o.main then
					d.Color = o.main :: Color3
				elseif slot == "light" then
					d.Material = Enum.Material.Neon
					if o.light then
						d.Color = o.light :: Color3
					end
				elseif slot == "glass" then
					d.Material = Enum.Material.Glass
					d.Transparency = math.max(d.Transparency, 0.4)
				end
				if o.anchored == false then
					d.Massless = true
					local w = Instance.new("WeldConstraint")
					w.Part0 = root
					w.Part1 = d
					w.Parent = d
				end
			elseif d:IsA("Script") or d:IsA("LocalScript") then
				d:Destroy()
			end
		end
		for _, c in src:GetChildren() do
			c.Parent = out
		end
		src:Destroy()
		-- World models import already facing the built-in way (front = -Z), unlike ship parts
		-- (PartVisuals turns those 180 degrees). Ryan saw drones and pad rails backwards with
		-- the old extra turn (Dec 12).
		local yaw = YAW_BY_NAME[string.lower(template.Name)] or 0
		out.WorldPivot = root.CFrame * CFrame.Angles(0, math.rad(yaw), 0)
		return out
	end)
	if not ok then
		warn("[WorldArt] " .. name .. ": " .. tostring(result))
		return nil
	end
	return result
end

-- Turns placed art (in quarter turns around `cf`, where it was placed) so the centre of its
-- `slot` parts (like "glass" for a rail, "light" for a cave mouth) lies toward `dir`, given
-- in cf's own space. Works whichever way the importer turned the model. Returns the turn.
function WorldArt.face(art: Model, slot: string, cf: CFrame, dir: Vector3): number
	local sum, n = Vector3.zero, 0
	for _, d in art:GetDescendants() do
		if d:IsA("BasePart") and slotOf(d.Name) == slot then
			sum += cf:PointToObjectSpace(d.CFrame.Position)
			n += 1
		end
	end
	if n == 0 then
		return 0
	end
	local at = sum / n
	local flat = Vector3.new(at.X, 0, at.Z)
	if flat.Magnitude < 0.05 then
		return 0
	end
	local best, bestDot = 0, -math.huge
	for k = 0, 3 do
		local turned = CFrame.Angles(0, k * math.pi / 2, 0):VectorToWorldSpace(flat)
		local dot = turned:Dot(dir)
		if dot > bestDot + 1e-6 then
			best, bestDot = k, dot
		end
	end
	if best ~= 0 then
		local turn = cf * CFrame.Angles(0, best * math.pi / 2, 0) * cf:Inverse()
		art:PivotTo(turn * art:GetPivot())
	end
	return best * 90
end

-- The first of `names` that Ryan has imported, or nil.
function WorldArt.pick(names: { string }): string?
	for _, n in names do
		if PartVisuals.findModel(n) then
			return n
		end
	end
	return nil
end

-- Like skin, but the art becomes the solid thing (rocks): the built-in `hide` parts lose
-- their collisions too. Use only where the exact shape doesn't matter for gameplay.
function WorldArt.replace(parent: Instance, name: string, cf: CFrame, size: Vector3?, hide: { BasePart }, main: Color3?): Model?
	local art = WorldArt.clone(name, { size = size, main = main, collide = true })
	if not art then
		return nil
	end
	art:PivotTo(cf)
	art.Parent = parent
	for _, p in hide do
		p.Transparency = 1
		p.CanCollide = false
		p.CanQuery = false
	end
	return art
end

-- Swap a built-in look for the imported model `name` if Ryan has imported it.
-- Places the art at `cf` (box centre), hides the `hide` parts (they keep collisions and
-- prompts), and welds the art to `weldTo` when that part moves (turret heads, characters).
-- Returns the art, or nil when there's no imported model (built-in look stays).
-- Recolor an art copy's slots: { main, accent, trim } (any can be left out). For gear art,
-- which comes in plain gray (Ryan, Dec 13).
function WorldArt.paint(art: Instance, colors: { main: Color3?, accent: Color3?, trim: Color3? })
	for _, d in art:GetDescendants() do
		if d:IsA("BasePart") then
			local slot = slotOf(d.Name)
			local c = if slot == "main" then colors.main elseif slot == "accent" then colors.accent elseif slot == "trim" then colors.trim else nil
			if c then
				d.Color = c
			end
		end
	end
end

function WorldArt.skin(parent: Instance, name: string, cf: CFrame, size: Vector3?, hide: { BasePart }, light: Color3?, weldTo: BasePart?, main: Color3?): Model?
	local art = WorldArt.clone(name, { size = size, light = light, anchored = weldTo == nil, main = main })
	if not art then
		return nil
	end
	art:PivotTo(cf)
	if weldTo then
		local w = Instance.new("WeldConstraint")
		w.Part0 = weldTo
		w.Part1 = art.PrimaryPart :: BasePart
		w.Parent = art.PrimaryPart :: BasePart
		for _, d in art:GetDescendants() do
			if d:IsA("BasePart") then
				d.CanCollide = false
				d.CanQuery = false
				d.Massless = true
			end
		end
	end
	art.Parent = parent
	for _, p in hide do
		p.Transparency = 1
		for _, d in p:GetChildren() do
			if d:IsA("Decal") then
				(d :: Decal).Transparency = 1
			end
		end
	end
	return art
end

return WorldArt
