--!strict
-- Turns a design into a real ship model. The client builder uses cellCFrame() for its
-- preview; the server uses assemble() so the launched ship matches the preview exactly.
local Config = script.Parent:WaitForChild("Config")
local Parts = require(Config:WaitForChild("Parts"))
local Game = require(Config:WaitForChild("Game"))
local GridMath = require(script.Parent:WaitForChild("GridMath"))
local PartVisuals = require(script.Parent:WaitForChild("PartVisuals"))
local PaintFx = require(script.Parent:WaitForChild("PaintFx"))

local ShipAssembler = {}

local CELL = Game.CELL

-- World CFrame of grid cell (0,0,0)'s min corner, given the hangar build plate.
-- The plate's -Z side is where the ship's nose points.
function ShipAssembler.gridOrigin(plate: BasePart): CFrame
	local g = Game.GRID
	return plate.CFrame * CFrame.new(-g.x * CELL / 2, plate.Size.Y / 2, -g.z * CELL / 2)
end

-- Center of the whole grid volume (where the ship's flight root sits).
function ShipAssembler.gridCenter(origin: CFrame): CFrame
	local g = Game.GRID
	return origin * CFrame.new(g.x * CELL / 2, g.y * CELL / 2, g.z * CELL / 2)
end

function ShipAssembler.cellCFrame(origin: CFrame, def: Parts.PartDef, p: { x: number, y: number, z: number, r: number }): CFrame
	local sx, sy, sz = GridMath.rotatedSize(def.size, p.r)
	local center = Vector3.new((p.x + sx / 2) * CELL, (p.y + sy / 2) * CELL, (p.z + sz / 2) * CELL)
	return origin * CFrame.new(center) * CFrame.Angles(0, p.r * math.pi / 2, 0)
end

-- Grid cell containing a world position (may be outside the grid).
function ShipAssembler.worldToCell(origin: CFrame, pos: Vector3): (number, number, number)
	local l = origin:PointToObjectSpace(pos)
	return math.floor(l.X / CELL), math.floor(l.Y / CELL), math.floor(l.Z / CELL)
end

-- Joint collars (Ryan, Dec 13: parts looked like separate blocks): wherever two parts touch,
-- a dark metal collar covers the seam so the ship reads as one connected body. One collar per
-- touching face, about 70% of the shared area, straddling the seam.
-- Which touching pairs get a collar (Ryan, Dec 13: "not all parts need to connect on all
-- sides"; reactor-to-cockpit killed the vibe, reactor-bottom-to-hull makes sense).
-- Only a feature part meeting the body (hull/cargo/armor/plain structure) on its mounting
-- side: cockpits and engines front/back or above/below, wings on their inner side, everything
-- else (reactor, guns, shields, gadgets) sitting on top, guns also on the sides.
-- `low` is the part on the lower-coordinate side of the seam, `high` the other; axis 1 = x,
-- 2 = y (up), 3 = z (nose to tail).
local BODY = { hull = true, cargo = true, armor = true }
local function isBody(def: any): boolean
	return BODY[def.type] == true or (def.type == "structure" and not string.find(def.kind, "wing") and def.kind ~= "fin" and def.kind ~= "nose")
end
function ShipAssembler.wantsJoint(low: any, high: any, axis: number): boolean
	local lowBody, highBody = isBody(low), isBody(high)
	if lowBody == highBody then
		return false -- body-body meets flush; feature-feature never gets a collar
	end
	local feature = if lowBody then high else low
	local featureAbove = lowBody -- on axis 2, the feature is the upper one
	local t = feature.type
	local wing = t == "structure" and string.find(feature.kind, "wing") ~= nil
	if wing then
		return axis == 1
	elseif t == "cockpit" or t == "engine" then
		return axis == 3 or axis == 2
	elseif t == "weapon" then
		return (axis == 2 and featureAbove) or axis == 1
	elseif t == "reactor" or t == "utility" or t == "shield" then
		return axis == 2 and featureAbove
	end
	return false
end

-- Keel (Ryan, Dec 13: parts mostly stack top/bottom, so give the ship a front-to-back flow):
-- a slim trim-coloured beam along the underside of the centre line, from nose to tail,
-- with a thin glow line under it. Only where parts sit over the centre line (no beams over gaps).
function ShipAssembler.addKeel(ship: Model, shipRoot: BasePart, design: any, origin: CFrame)
	-- centre line: the cockpit's middle, else the middle of everything
	local cx: number? = nil
	local sumX, n = 0, 0
	local cells: { { number } } = {}
	for _, p in design.parts do
		local def = Parts.byId[p.id]
		if def and def.type ~= "weapon" and not (def.type == "structure" and string.find(def.kind, "wing")) then
			local sx = GridMath.rotatedSize(def.size, p.r)
			if def.type == "cockpit" and not cx then
				cx = p.x + sx / 2
			end
			sumX += p.x + sx / 2
			n += 1
			GridMath.eachCell(def.size, p, function(x, y, z)
				table.insert(cells, { x, y, z })
			end)
		end
	end
	if n == 0 then
		return
	end
	local centre = cx or sumX / n
	-- lowest occupied cell per z along the centre line
	local low: { [number]: number } = {}
	for _, c in cells do
		if math.abs(c[1] + 0.5 - centre) <= 1 then
			low[c[3]] = math.min(low[c[3]] or math.huge, c[2])
		end
	end
	local zs = {}
	for z in low do
		table.insert(zs, z)
	end
	table.sort(zs)
	if #zs < 2 then
		return
	end
	local colors = design.colors or {}
	local trim = Color3.fromRGB(40, 44, 52)
	local glow = Color3.fromRGB(61, 224, 255)
	pcall(function()
		if type(colors.trim) == "string" then
			trim = Color3.fromHex(colors.trim)
		end
		if type(colors.accent) == "string" then
			glow = Color3.fromHex(colors.accent)
		end
	end)
	local folder: Instance = ship:FindFirstChild("Joints") or Instance.new("Folder")
	folder.Name = "Joints"
	folder.Parent = ship
	local function beam(z0: number, z1: number, y: number)
		local len = (z1 - z0 + 1) * CELL - 0.6
		local cz = (z0 + z1 + 1) / 2 * CELL
		type Piece = { size: Vector3, pos: Vector3, color: Color3, mat: Enum.Material }
		local pieces: { Piece } = {
			{ size = Vector3.new(1.4, 0.7, len), pos = Vector3.new(centre * CELL, y * CELL + 0.15, cz), color = trim, mat = Enum.Material.Metal },
			{ size = Vector3.new(0.3, 0.12, len - 0.8), pos = Vector3.new(centre * CELL, y * CELL - 0.24, cz), color = glow, mat = Enum.Material.Neon },
		}
		for _, pc in pieces do
			local b = Instance.new("Part")
			b.Name = "Keel"
			b.Size = pc.size
			b.CFrame = origin * CFrame.new(pc.pos)
			b.Color = pc.color
			b.Material = pc.mat
			b.CanCollide = false
			b.CanQuery = false
			b.CanTouch = false
			b.Massless = true
			b.CastShadow = false
			b.TopSurface = Enum.SurfaceType.Smooth
			b.BottomSurface = Enum.SurfaceType.Smooth
			local w = Instance.new("WeldConstraint")
			w.Part0 = shipRoot
			w.Part1 = b
			w.Parent = b
			b.Parent = folder
		end
	end
	-- runs of neighbouring z cells at the same bottom height
	local start, prev = zs[1], zs[1]
	for i = 2, #zs + 1 do
		local z = zs[i]
		if z == nil or z ~= prev + 1 or low[z] ~= low[start] then
			if prev > start then
				beam(start, prev, low[start])
			end
			start = z
		end
		if z then
			prev = z
		end
	end
end

-- A part model's visible box in grid space (min, max), from its mesh pieces (not the
-- invisible bounds), so collars only cover where the models really meet.
local function visibleBox(m: Model, origin: CFrame): (Vector3?, Vector3?)
	local lo, hi = nil :: Vector3?, nil :: Vector3?
	for _, d in m:GetDescendants() do
		if d:IsA("BasePart") and d.Transparency < 0.95 and d.Name ~= "PilotSeat" then
			local cf = origin:ToObjectSpace(d.CFrame)
			local h = d.Size / 2
			for _, sx in { -1, 1 } do
				for _, sy in { -1, 1 } do
					for _, sz in { -1, 1 } do
						local c = cf * Vector3.new(sx * h.X, sy * h.Y, sz * h.Z)
						lo = if lo then lo:Min(c) else c
						hi = if hi then hi:Max(c) else c
					end
				end
			end
		end
	end
	return lo, hi
end

function ShipAssembler.addJoints(ship: Model, shipRoot: BasePart, design: any, origin: CFrame, models: { [number]: Model }?)
	local owner: { [number]: number } = {}
	for i, p in design.parts do
		local def = Parts.byId[p.id]
		if def then
			GridMath.eachCell(def.size, p, function(x, y, z)
				owner[GridMath.key(x, y, z)] = i
			end)
		end
	end
	-- contacts[key] = { a, b, axis, plane, min/max of the two other axes }
	local contacts: { [string]: any } = {}
	for i, p in design.parts do
		local def = Parts.byId[p.id]
		if def then
			GridMath.eachCell(def.size, p, function(x, y, z)
				for axis, d in { { 1, 0, 0 }, { 0, 1, 0 }, { 0, 0, 1 } } do
					local j = owner[GridMath.key(x + d[1], y + d[2], z + d[3])]
					local dj = j and Parts.byId[design.parts[j].id]
					if j and j ~= i and dj and ShipAssembler.wantsJoint(def, dj, axis) then
						local plane = if axis == 1 then x + 1 elseif axis == 2 then y + 1 else z + 1
						local u = if axis == 1 then y else x
						local v = if axis == 3 then y else z
						local k = math.min(i, j) .. ":" .. math.max(i, j) .. ":" .. axis .. ":" .. plane
						local c = contacts[k]
						if not c then
							c = { a = i, b = j, axis = axis, plane = plane, u0 = u, u1 = u, v0 = v, v1 = v }
							contacts[k] = c
						end
						c.u0, c.u1 = math.min(c.u0, u), math.max(c.u1, u)
						c.v0, c.v1 = math.min(c.v0, v), math.max(c.v1, v)
					end
				end
			end)
		end
	end
	local colors = design.colors or {}
	local trim = Color3.fromRGB(40, 44, 52)
	pcall(function()
		if type(colors.trim) == "string" then
			trim = Color3.fromHex(colors.trim)
		end
	end)
	local folder = Instance.new("Folder")
	folder.Name = "Joints"
	folder.Parent = ship
	local boxes: { [number]: { Vector3 } } = {}
	local function boxOf(i: number): { Vector3 }?
		if boxes[i] then
			return boxes[i]
		end
		local m = models and models[i]
		if not m then
			return nil
		end
		local lo, hi = visibleBox(m, origin)
		if not lo or not hi then
			return nil
		end
		boxes[i] = { lo, hi }
		return boxes[i]
	end
	-- the two in-plane axes of a contact, as vector components
	local function comps(axis: number, v: Vector3): (number, number)
		if axis == 1 then
			return v.Y, v.Z
		elseif axis == 2 then
			return v.X, v.Z
		end
		return v.X, v.Y
	end
	for _, c in contacts do
		-- start from the shared cells, then shrink to where both models really are (Ryan:
		-- collars spanned more than needed), and inset a little more
		local u0, u1 = c.u0 * CELL, (c.u1 + 1) * CELL
		local v0, v1 = c.v0 * CELL, (c.v1 + 1) * CELL
		for _, idx in { c.a, c.b } do
			local bx = boxOf(idx)
			if bx then
				local lu, lv = comps(c.axis, bx[1])
				local hu, hv = comps(c.axis, bx[2])
				u0, u1 = math.max(u0, lu), math.min(u1, hu)
				v0, v1 = math.max(v0, lv), math.min(v1, hv)
			end
		end
		if u1 - u0 < 0.6 or v1 - v0 < 0.6 then
			continue -- the models barely meet here: no collar
		end
		local du = (u1 - u0) * 0.8
		local dv = (v1 - v0) * 0.8
		local cu = (u0 + u1) / 2
		local cv = (v0 + v1) / 2
		local pl = c.plane * CELL
		local pos, size
		if c.axis == 1 then
			pos, size = Vector3.new(pl, cu, cv), Vector3.new(1, du, dv)
		elseif c.axis == 2 then
			pos, size = Vector3.new(cu, pl, cv), Vector3.new(du, 1, dv)
		else
			pos, size = Vector3.new(cu, cv, pl), Vector3.new(du, dv, 1)
		end
		local j = Instance.new("Part")
		j.Name = "Joint"
		j.Size = size
		j.CFrame = origin * CFrame.new(pos)
		j.Color = trim
		j.Material = Enum.Material.DiamondPlate
		j.CanCollide = false
		j.CanQuery = false
		j.CanTouch = false
		j.Massless = true
		j.Anchored = false
		j.TopSurface = Enum.SurfaceType.Smooth
		j.BottomSurface = Enum.SurfaceType.Smooth
		local w = Instance.new("WeldConstraint")
		w.Part0 = shipRoot
		w.Part1 = j
		w.Parent = j
		j.Parent = folder
	end
end

-- Builds the full ship: a Model with an invisible "ShipRoot" at the grid center
-- (identity orientation, nose = -Z) and every part welded to it.
function ShipAssembler.assemble(design: any, origin: CFrame): (Model, Seat?)
	local ship = Instance.new("Model")
	ship.Name = "Ship"
	local rootCF = ShipAssembler.gridCenter(origin)

	local shipRoot = Instance.new("Part")
	shipRoot.Name = "ShipRoot"
	shipRoot.Size = Vector3.new(1, 1, 1)
	shipRoot.CFrame = rootCF
	shipRoot.Transparency = 1
	shipRoot.CanCollide = false
	shipRoot.CanQuery = false
	shipRoot.CanTouch = false
	shipRoot.Anchored = true
	shipRoot.Parent = ship
	ship.PrimaryPart = shipRoot

	local seat: Seat? = nil
	local colors = design.colors or {}
	local models: { [number]: Model } = {}
	for i, p in design.parts do
		local def = Parts.byId[p.id]
		if def then
			local m = PartVisuals.create(def, colors)
			m.Name = string.format("%03d_%s", i, def.id)
			m:PivotTo(ShipAssembler.cellCFrame(origin, def, p))
			local root = m.PrimaryPart :: BasePart
			local w = Instance.new("WeldConstraint")
			w.Part0 = shipRoot
			w.Part1 = root
			w.Parent = root
			m.Parent = ship
			models[i] = m
			local s = m:FindFirstChild("PilotSeat")
			if s and s:IsA("Seat") then
				seat = s
			end
		end
	end

	pcall(ShipAssembler.addJoints, ship, shipRoot, design, origin, models)
	pcall(ShipAssembler.addKeel, ship, shipRoot, design, origin)

	-- Flight controllers live on the root. The pilot's client drives them.
	local att = Instance.new("Attachment")
	att.Name = "FlightAttachment"
	att.Parent = shipRoot

	local lv = Instance.new("LinearVelocity")
	lv.Name = "FlightVelocity"
	lv.Attachment0 = att
	lv.RelativeTo = Enum.ActuatorRelativeTo.World
	lv.VelocityConstraintMode = Enum.VelocityConstraintMode.Vector
	lv.MaxForce = math.huge -- never sags, whatever the ship and its pilot weigh
	lv.VectorVelocity = Vector3.zero
	lv.Enabled = false
	lv.Parent = shipRoot

	local ao = Instance.new("AlignOrientation")
	ao.Name = "FlightGyro"
	ao.Mode = Enum.OrientationAlignmentMode.OneAttachment
	ao.Attachment0 = att
	ao.MaxTorque = math.huge
	-- rigid: the ship always holds the angle the pilot gives it and can't tip over (Ryan's
	-- live test: a ship nose-dived into the pad as soon as he sat down)
	ao.RigidityEnabled = true
	ao.Responsiveness = 18
	ao.CFrame = rootCF.Rotation
	ao.Enabled = false
	ao.Parent = shipRoot

	-- special paints (gradients, prints, rainbow hull shimmer)
	pcall(PaintFx.apply, ship, { main = colors.main, accent = colors.accent }, "ship")
	-- pattern overlay shading over the Main color (Ryan, Dec 14)
	if colors.pattern then
		pcall(PaintFx.pattern, ship, colors.main, colors.pattern)
	end

	return ship, seat
end

return ShipAssembler
