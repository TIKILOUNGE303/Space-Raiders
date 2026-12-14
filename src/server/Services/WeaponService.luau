--!strict
-- Ship weapons are fired by the pilot (click on PC, big FIRE button on phones/tablets).
-- Aim assist: if something shootable is roughly in front of you, the shots bend toward it.
-- Base defenses (turrets) will be automatic; that's a separate system for later.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")
local Debris = game:GetService("Debris")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")
local Parts = require(Config:WaitForChild("Parts"))
local Game = require(Config:WaitForChild("Game"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local Sfx = require(Shared:WaitForChild("Sfx"))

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
local function assistTarget(own: Model, from: Vector3, forward: Vector3, range: number): Model?
	local best, bestScore = nil, math.huge
	local cosMax = math.cos(math.rad(W.assistAngle))
	for _, m in targets(own) do
		local to = (m.PrimaryPart :: BasePart).Position - from
		local dist = to.Magnitude
		if dist > 1 and dist <= range and to.Unit:Dot(forward) >= cosMax then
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

local function boom(at: Vector3)
	pcall(Sfx.playAt, "Explosion", at)
	local p = Instance.new("Part")
	p.Name = "Boom"
	p.Shape = Enum.PartType.Ball
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Material = Enum.Material.Neon
	p.Color = Color3.fromRGB(255, 200, 60)
	p.Size = Vector3.one * 2.5
	p.Position = at
	p.Parent = workspace
	local ok = pcall(function()
		game:GetService("TweenService"):Create(p, TweenInfo.new(0.25), { Size = Vector3.one * 7, Transparency = 1 }):Play()
	end)
	Debris:AddItem(p, if ok then 0.3 else 0.15)
end

local shipOf: (Instance) -> Model?

-- One small yellow rocket with a smoke trail. Flies fast, steers toward its target (aim
-- assist), and pops in a little explosion where it hits.
local function rocket(owner: Player, from: Vector3, dir: Vector3, target: Model?, damage: number, params: RaycastParams, range: number)
	local body = Instance.new("Part")
	body.Name = "Rocket"
	body.Anchored = true
	body.CanCollide = false
	body.CanQuery = false
	body.CanTouch = false
	body.CastShadow = false
	body.Material = Enum.Material.Neon
	body.Color = Color3.fromRGB(255, 215, 70)
	body.Size = Vector3.new(0.45, 0.45, 1.6)
	body.CFrame = CFrame.lookAt(from, from + dir)
	local a0 = Instance.new("Attachment")
	a0.Position = Vector3.new(0, 0.2, 0.8)
	a0.Parent = body
	local a1 = Instance.new("Attachment")
	a1.Position = Vector3.new(0, -0.2, 0.8)
	a1.Parent = body
	local trail = Instance.new("Trail")
	trail.Attachment0 = a0
	trail.Attachment1 = a1
	trail.Lifetime = 0.35
	trail.Color = ColorSequence.new(Color3.fromRGB(255, 220, 120), Color3.fromRGB(150, 150, 150))
	trail.Transparency = NumberSequence.new(0.2, 1)
	trail.Parent = body
	body.Parent = workspace
	local pos, vel = from, dir.Unit * W.missileSpeed
	local travelled = 0
	local conn: RBXScriptConnection? = nil
	conn = RunService.Heartbeat:Connect(function(dt: number)
		if target and target.Parent and target.PrimaryPart then
			local want = ((target.PrimaryPart :: BasePart).Position - pos).Unit * W.missileSpeed
			vel = vel:Lerp(want, math.min(1, dt * W.missileTurn))
		end
		local step = vel * dt
		local hit = workspace:Raycast(pos, step, params)
		travelled += step.Magnitude
		if hit or travelled > range then
			if conn then
				conn:Disconnect()
			end
			local at = if hit then hit.Position else pos
			body:Destroy()
			boom(at)
			if hit then
				local victim = shipOf(hit.Instance)
				if victim then
					local hp = (victim:GetAttribute("Health") :: number?) or 0
					victim:SetAttribute("Health", math.max(0, hp - damage))
					victim:SetAttribute("LastHitBy", owner.UserId)
				end
			end
			return
		end
		pos += step
		body.CFrame = CFrame.lookAt(pos, pos + vel)
	end)
	Debris:AddItem(body, range / W.missileSpeed + 1)
end

function shipOf(inst: Instance): Model?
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
	local best = 1
	for _, pm in (info.model :: Model):GetChildren() do
		local pid = pm:GetAttribute("PartId")
		local pdef = if type(pid) == "string" then Parts.byId[pid] else nil
		if pdef and pdef.type == "weapon" then
			best = math.max(best, pdef.tier)
		end
	end
	local cooldown = if W.cooldownByTier then W.cooldownByTier[math.clamp(best, 1, 6)] else W.cooldown
	if now - (lastShot[player] or 0) < cooldown then
		return
	end
	lastShot[player] = now
	local model = info.model :: Model
	local forward = info.root.CFrame.LookVector
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { model, player.Character :: Model }
	-- PC: the client sends the world spot under the mouse; every gun shoots at that spot
	-- (as long as it's roughly ahead). Phones get aim assist instead.
	local aimPoint: Vector3? = nil
	local wanted = forward
	if typeof(aim) == "Vector3" then
		local p = aim :: Vector3
		local fromShip = p - info.root.Position
		if fromShip.Magnitude > 5 and fromShip.Unit:Dot(forward) > math.cos(math.rad(W.freeAimAngle)) then
			aimPoint = p
			wanted = fromShip.Unit
		end
	end
	-- guns stack with less each time (Game.GunStack): rank every gun by its damage
	local gunDamage: { [Instance]: number } = {}
	do
		local list = {}
		for _, pm in model:GetChildren() do
			local id = pm:GetAttribute("PartId")
			local def = if type(id) == "string" then Parts.byId[id] else nil
			if def and def.type == "weapon" then
				table.insert(list, { m = pm, d = def.damage })
			end
		end
		table.sort(list, function(a, b)
			return a.d > b.d
		end)
		for i, g in list do
			gunDamage[g.m] = g.d * ((Game.GunStack :: { number })[i] or 0)
		end
	end
	local fired = 0
	for _, partModel in model:GetChildren() do
		local id = partModel:GetAttribute("PartId")
		local def = if type(id) == "string" then Parts.byId[id] else nil
		if def and def.type == "weapon" and partModel:IsA("Model") and partModel.PrimaryPart then
			local pr = partModel.PrimaryPart :: BasePart
			local muzzle = (pr.CFrame * CFrame.new(0, 0, -pr.Size.Z / 2 - 0.5)).Position
			local range = def.range or W.range -- higher tier weapons reach further
			local target = if aimPoint then nil else assistTarget(model, muzzle, wanted, range)
			local dir = if target then ((target.PrimaryPart :: BasePart).Position - muzzle).Unit elseif aimPoint then ((aimPoint :: Vector3) - muzzle).Unit else wanted
			fired += 1
			if def.kind == "missile" then
				-- a quick burst of rockets instead of a beam (damage split between them)
				local n = W.missileBurst
				for i = 1, n do
					local spread = CFrame.Angles((math.random() - 0.5) * 0.08, (math.random() - 0.5) * 0.08, 0)
					local d2 = (CFrame.lookAt(Vector3.zero, dir) * spread).LookVector
					task.delay((i - 1) * W.missileGap, function()
						if pr.Parent then
							local m2 = (pr.CFrame * CFrame.new((i % 2 - 0.5) * 0.8, 0, -pr.Size.Z / 2 - 0.5)).Position
							pcall(Sfx.playAt, "Ship_Missile", m2)
							rocket(player, m2, d2, target, (gunDamage[partModel] or 0) / n, params, range)
						end
					end)
				end
				continue
			end
			pcall(Sfx.playAt, "Ship_Laser", muzzle, 1.05 - def.tier * 0.04)
			local hit = workspace:Raycast(muzzle, dir * range, params)
			local endPos = if hit then hit.Position else muzzle + dir * range
			bolt(muzzle, endPos, Color3.fromRGB(255, 70, 90), 0.35)
			if hit then
				local victim = shipOf(hit.Instance)
				if victim then
					local hp = (victim:GetAttribute("Health") :: number?) or 0
					victim:SetAttribute("Health", math.max(0, hp - (gunDamage[partModel] or 0)))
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
