--!strict
-- Ship weapons are fired by the pilot (click on PC, big FIRE button on phones/tablets).
-- Aim assist: if something shootable is roughly in front of you, the shots bend toward it.
-- Base defenses (turrets) will be automatic; that's a separate system for later.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")
local Debris = game:GetService("Debris")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")
local Parts = require(Config:WaitForChild("Parts"))
local Game = require(Config:WaitForChild("Game"))
local Remotes = require(Shared:WaitForChild("Remotes"))

local WeaponService = {}
local S: any
local lastShot: { [Player]: number } = {}

local W = Game.Weapons

-- Things you can shoot: other players' ships, plus anything tagged "ShipTarget" (drones later).
local function targets(own: Model): { Model }
	local list = {}
	local ships = workspace:FindFirstChild("Ships")
	if ships then
		for _, m in ships:GetChildren() do
			if m:IsA("Model") and m ~= own and m.PrimaryPart then
				table.insert(list, m)
			end
		end
	end
	for _, t in CollectionService:GetTagged("ShipTarget") do
		if t:IsA("Model") and t.PrimaryPart then
			table.insert(list, t)
		end
	end
	return list
end

-- Nearest target inside the aim-assist cone in front of the ship.
local function assistTarget(own: Model, from: Vector3, forward: Vector3): Model?
	local best, bestScore = nil, math.huge
	local cosMax = math.cos(math.rad(W.assistAngle))
	for _, m in targets(own) do
		local to = (m.PrimaryPart :: BasePart).Position - from
		local dist = to.Magnitude
		if dist > 1 and dist <= W.range and to.Unit:Dot(forward) >= cosMax then
			local score = dist * (2 - to.Unit:Dot(forward))
			if score < bestScore then
				best, bestScore = m, score
			end
		end
	end
	return best
end

local function bolt(from: Vector3, to: Vector3, color: Color3, thick: number)
	local len = (to - from).Magnitude
	if len < 0.5 then
		return
	end
	local p = Instance.new("Part")
	p.Name = "Bolt"
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Material = Enum.Material.Neon
	p.Color = color
	p.Size = Vector3.new(thick, thick, len)
	p.CFrame = CFrame.lookAt(from, to) * CFrame.new(0, 0, -len / 2)
	p.Parent = workspace
	Debris:AddItem(p, 0.09)
end

local function shipOf(inst: Instance): Model?
	local node: Instance? = inst
	while node and node.Parent do
		if node:IsA("Model") and (node:GetAttribute("Health") ~= nil) and (node.Parent :: Instance).Name == "Ships" or (node:IsA("Model") and CollectionService:HasTag(node, "ShipTarget")) then
			return node :: Model
		end
		node = node.Parent
	end
	return nil
end

function WeaponService.fire(player: Player, aim: any)
	local info = S.Ship.get(player)
	local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	if not info or not info.seat or not hum or info.seat.Occupant ~= hum then
		return
	end
	local now = os.clock()
	if now - (lastShot[player] or 0) < W.cooldown then
		return
	end
	lastShot[player] = now
	local model = info.model :: Model
	local forward = info.root.CFrame.LookVector
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { model, player.Character :: Model }
	-- PC: aim where the mouse points, as long as it's roughly ahead
	local wanted = forward
	if typeof(aim) == "Vector3" and aim.Magnitude > 0.5 and (aim :: Vector3).Unit:Dot(forward) > math.cos(math.rad(W.freeAimAngle)) then
		wanted = (aim :: Vector3).Unit
	end
	local fired = 0
	for _, partModel in model:GetChildren() do
		local id = partModel:GetAttribute("PartId")
		local def = if type(id) == "string" then Parts.byId[id] else nil
		if def and def.type == "weapon" and partModel:IsA("Model") and partModel.PrimaryPart then
			local pr = partModel.PrimaryPart :: BasePart
			local muzzle = (pr.CFrame * CFrame.new(0, 0, -pr.Size.Z / 2 - 0.5)).Position
			local target = assistTarget(model, muzzle, wanted)
			local dir = if target then ((target.PrimaryPart :: BasePart).Position - muzzle).Unit else wanted
			local hit = workspace:Raycast(muzzle, dir * W.range, params)
			local endPos = if hit then hit.Position else muzzle + dir * W.range
			local isMissile = def.kind == "missile"
			bolt(muzzle, endPos, if isMissile then Color3.fromRGB(255, 150, 60) else Color3.fromRGB(255, 70, 90), if isMissile then 0.8 else 0.35)
			fired += 1
			if hit then
				local victim = shipOf(hit.Instance)
				if victim then
					local hp = (victim:GetAttribute("Health") :: number?) or 0
					victim:SetAttribute("Health", math.max(0, hp - def.damage))
					victim:SetAttribute("LastHitBy", player.UserId)
				end
			end
		end
	end
	if fired == 0 then
		Remotes.event("Notify"):FireClient(player, "This ship has no weapons. Add a Laser in the builder.", "bad")
	end
end

function WeaponService.init(services: any)
	S = services
	Remotes.event("FireWeapons").OnServerEvent:Connect(function(player: Player, aim: any)
		WeaponService.fire(player, aim)
	end)
	game:GetService("Players").PlayerRemoving:Connect(function(p)
		lastShot[p] = nil
	end)
end

return WeaponService
