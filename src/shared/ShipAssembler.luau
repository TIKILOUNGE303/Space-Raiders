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
			local s = m:FindFirstChild("PilotSeat")
			if s and s:IsA("Seat") then
				seat = s
			end
		end
	end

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

	return ship, seat
end

return ShipAssembler
