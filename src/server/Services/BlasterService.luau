--!strict
-- On-foot hand blaster. Everyone carries one (it's in the tool bar: tap it on phones,
-- press 1 on PC). Tap/click to shoot. Hurts guardian drones and other players (not party
-- partners or new players). Upgrade it at the workshop for more damage.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")
local Debris = game:GetService("Debris")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")
local Game = require(Config:WaitForChild("Game"))
local WorldArt = require(Shared:WaitForChild("WorldArt"))
local Remotes = require(Shared:WaitForChild("Remotes"))

local BlasterService = {}
local S: any
local B = Game.Blaster
local lastShot: { [Player]: number } = {}

local TIER_GLOW = {
	Color3.fromRGB(230, 230, 230),
	Color3.fromRGB(90, 230, 110),
	Color3.fromRGB(80, 160, 255),
	Color3.fromRGB(190, 110, 255),
	Color3.fromRGB(255, 200, 60),
	Color3.fromRGB(255, 70, 70),
}

local function tierOf(player: Player): number
	local data = S and S.Data.get(player)
	return math.clamp((data and data.blasterTier) or 1, 1, 6)
end
BlasterService.tierOf = tierOf

local function weld(a: BasePart, b: BasePart)
	local w = Instance.new("WeldConstraint")
	w.Part0 = a
	w.Part1 = b
	w.Parent = b
end

-- The tool: an imported Blaster_T# model if there is one, otherwise a built-in pistol.
function BlasterService.makeTool(tier: number): Tool
	local tool = Instance.new("Tool")
	tool.Name = "Blaster"
	tool.ToolTip = "Blaster T" .. tier .. " (tap to shoot)"
	tool.CanBeDropped = false
	tool.RequiresHandle = true
	tool:SetAttribute("Tier", tier)
	local glow = TIER_GLOW[tier]
	local handle = Instance.new("Part")
	handle.Name = "Handle"
	handle.Size = Vector3.new(0.5, 1.1, 0.7)
	handle.Color = Color3.fromRGB(46, 50, 60)
	handle.Material = Enum.Material.Metal
	handle.CanCollide = false
	handle.Massless = true
	handle.Parent = tool
	local art = WorldArt.clone("Blaster_T" .. tier, { size = Vector3.new(1.05, 1.65, 4.4) * 0.6, light = glow, anchored = false })
	if art and art.PrimaryPart then
		handle.Transparency = 1
		-- grip sits under the rear of the model
		art:PivotTo(handle.CFrame * CFrame.new(0, 0.35, -0.9))
		weld(handle, art.PrimaryPart)
		art.Name = "Model"
		art.Parent = tool
	else
		local function piece(name: string, size: Vector3, off: CFrame, color: Color3, mat: Enum.Material)
			local p = Instance.new("Part")
			p.Name = name
			p.Size = size
			p.Color = color
			p.Material = mat
			p.CanCollide = false
			p.Massless = true
			p.CFrame = handle.CFrame * off
			p.Parent = tool
			weld(handle, p)
			return p
		end
		piece("Body", Vector3.new(0.6, 0.6, 1.9), CFrame.new(0, 0.75, -0.55), Color3.fromRGB(225, 230, 238), Enum.Material.SmoothPlastic)
		piece("Barrel", Vector3.new(0.3, 0.3, 0.8), CFrame.new(0, 0.8, -1.85), Color3.fromRGB(40, 44, 52), Enum.Material.Metal)
		piece("Glow", Vector3.new(0.62, 0.15, 1.2), CFrame.new(0, 1.02, -0.5), glow, Enum.Material.Neon)
		piece("Tip", Vector3.new(0.34, 0.34, 0.1), CFrame.new(0, 0.8, -2.28), glow, Enum.Material.Neon)
	end
	tool.Grip = CFrame.new(0, -0.1, 0.1)
	return tool
end

-- Give (or refresh) the player's blaster in their tool bar.
function BlasterService.give(player: Player)
	local backpack = player:FindFirstChildOfClass("Backpack") or player:WaitForChild("Backpack", 10)
	if not backpack then
		return
	end
	local holders: { Instance } = { backpack }
	if player.Character then
		table.insert(holders, player.Character)
	end
	for _, holder in holders do
		local old = holder:FindFirstChild("Blaster")
		if old then
			old:Destroy()
		end
	end
	BlasterService.makeTool(tierOf(player)).Parent = backpack
end

local function bolt(from: Vector3, to: Vector3, color: Color3)
	local len = (to - from).Magnitude
	if len < 0.5 then
		return
	end
	local p = Instance.new("Part")
	p.Name = "BlasterBolt"
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Material = Enum.Material.Neon
	p.Color = color
	p.Size = Vector3.new(0.22, 0.22, len)
	p.CFrame = CFrame.lookAt(from, to) * CFrame.new(0, 0, -len / 2)
	p.Parent = workspace
	Debris:AddItem(p, 0.08)
end

local function targetOf(inst: Instance): (Model?, Humanoid?)
	local node: Instance? = inst
	while node and node ~= workspace do
		if node:IsA("Model") then
			if node:HasTag("ShipTarget") then
				return node, nil
			end
			local hum = node:FindFirstChildOfClass("Humanoid")
			if hum then
				return nil, hum
			end
		end
		node = node.Parent
	end
	return nil, nil
end

-- Soft aim assist: the nearest drone or fair-game player close to where you aimed.
local function assist(player: Player, from: Vector3, dir: Vector3): Vector3?
	local best, bestScore = nil, math.huge
	local cosMax = math.cos(math.rad(9))
	local function consider(pos: Vector3)
		local to = pos - from
		local dist = to.Magnitude
		if dist > 1 and dist < B.range then
			local dot = to.Unit:Dot(dir)
			if dot > cosMax then
				local score = dist * (2 - dot)
				if score < bestScore then
					best, bestScore = pos, score
				end
			end
		end
	end
	for _, t in CollectionService:GetTagged("ShipTarget") do
		if t:IsA("Model") and t.PrimaryPart and t:GetAttribute("DroneTier") then
			consider(t.PrimaryPart.CFrame.Position)
		end
	end
	for _, other in Players:GetPlayers() do
		local hrp = other.Character and other.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if other ~= player and hrp and S.Raid.canFight(player, other) then
			consider(hrp.CFrame.Position)
		end
	end
	return best
end

function BlasterService.fire(player: Player, aim: any): (boolean, string?)
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local tool = char and char:FindFirstChild("Blaster")
	local head = char and char:FindFirstChild("Head") :: BasePart?
	if not char or not hum or hum.Health <= 0 or hum.SeatPart or not tool or not head then
		return false, "not ready"
	end
	if typeof(aim) ~= "Vector3" then
		return false, "bad aim"
	end
	local now = os.clock()
	if now - (lastShot[player] or 0) < B.cooldown then
		return false, "cooldown"
	end
	lastShot[player] = now
	local tier = tierOf(player)
	local from = head.CFrame.Position + Vector3.new(0, -0.3, 0)
	local h = tool:FindFirstChild("Handle") :: BasePart?
	if h then
		from = (h.CFrame * CFrame.new(0, 0.8, -2.4)).Position
	end
	local dir = (aim :: Vector3) - from
	if dir.Magnitude < 0.1 then
		return false, "bad aim"
	end
	dir = dir.Unit
	local snap = assist(player, from, dir)
	if snap then
		dir = (snap - from).Unit
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { char }
	local hit = workspace:Raycast(from, dir * B.range, params)
	bolt(from, if hit then hit.Position else from + dir * B.range, TIER_GLOW[tier])
	if not hit then
		return true, "miss"
	end
	return true, BlasterService.applyHit(player, hit.Instance, tier)
end

-- Damage whatever the shot hit. Returns "drone", "player" or "wall".
function BlasterService.applyHit(player: Player, inst: Instance?, tier: number): string
	if not inst then
		return "wall"
	end
	local target, victim = targetOf(inst :: Instance)
	local dmg = B.damage[tier]
	if target and target:GetAttribute("Health") ~= nil and target:GetAttribute("DroneTier") then
		target:SetAttribute("LastHitBy", player.UserId)
		target:SetAttribute("Health", math.max(0, ((target:GetAttribute("Health") :: number?) or 0) - dmg))
		return "drone"
	elseif victim and victim.Health > 0 then
		local other = Players:GetPlayerFromCharacter(victim.Parent)
		if other and S.Raid.canFight(player, other) then
			victim:TakeDamage(dmg)
			return "player"
		end
	end
	return "wall"
end

function BlasterService.init(services: any)
	S = services
	Remotes.event("FireBlaster").OnServerEvent:Connect(function(player: Player, aim: any)
		local ok, err: any = pcall(function()
			BlasterService.fire(player, aim)
		end)
		if not ok then
			warn("[Blaster] " .. tostring(err))
		end
	end)
	Players.PlayerRemoving:Connect(function(p)
		lastShot[p] = nil
	end)
end

return BlasterService
