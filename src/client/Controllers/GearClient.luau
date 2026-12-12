--!strict
-- On-foot gear in your hand: tap (phone/tablet) or click (PC) to use it.
-- Weapons send the aim point to the server. Dash Boots push you forward right here on your
-- screen (so it feels instant); Scanner Pulse highlights loot, players and drones nearby.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Debris = game:GetService("Debris")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Gear = require(Shared:WaitForChild("Config"):WaitForChild("Gear"))
local Util = require(Shared:WaitForChild("Util"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local Toast = require(script.Parent:WaitForChild("Toast"))

local GearClient = {}
local player = Players.LocalPlayer
local lastUse: { [string]: number } = {}

local function aimPoint(): Vector3
	local mouse = player:GetMouse()
	local ok, hit = pcall(function()
		return mouse.Hit.Position
	end)
	if ok and typeof(hit) == "Vector3" then
		return hit
	end
	local cam = workspace.CurrentCamera
	return cam.CFrame.Position + cam.CFrame.LookVector * 100
end

-- Gadget cooldown check on this side (the server checks too). Returns seconds left.
local function cooldownLeft(id: string, tier: number): number
	local st = (Gear.STATS :: any)[id]
	local cd = if type(st.cooldown) == "table" then st.cooldown[tier] else st.cooldown
	return math.max(0, (lastUse[id] or -1e9) + cd - os.clock())
end

local function dash(tier: number)
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not hrp or not hum then
		return
	end
	local dir = if hum.MoveDirection.Magnitude > 0.1 then hum.MoveDirection else hrp.CFrame.LookVector
	local v = Vector3.new(dir.X, 0, dir.Z).Unit * Gear.STATS.dash.speed[tier]
	hrp.AssemblyLinearVelocity = Vector3.new(v.X, math.max(hrp.AssemblyLinearVelocity.Y, 12), v.Z)
end

local function scan(tier: number)
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not hrp then
		return
	end
	local here = hrp.Position
	local radius = Gear.STATS.scanner.radius[tier]
	local seconds = Gear.STATS.scanner.seconds
	local found = 0
	local function mark(m: Instance, pos: Vector3, color: Color3)
		if (pos - here).Magnitude > radius then
			return
		end
		local h = Instance.new("Highlight")
		h.FillColor = color
		h.OutlineColor = color
		h.FillTransparency = 0.6
		h.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
		h.Adornee = m
		h.Parent = m
		Debris:AddItem(h, seconds)
		found += 1
	end
	local loot = workspace:FindFirstChild("Loot")
	for _, m in (if loot then loot:GetChildren() else {}) do
		if m:IsA("Model") then
			mark(m, m:GetPivot().Position, Color3.fromRGB(255, 205, 60))
		end
	end
	local drones = workspace:FindFirstChild("Drones")
	for _, m in (if drones then drones:GetChildren() else {}) do
		if m:IsA("Model") then
			mark(m, m:GetPivot().Position, Color3.fromRGB(255, 70, 70))
		end
	end
	for _, other in Players:GetPlayers() do
		local oc = other.Character
		if other ~= player and oc then
			mark(oc, oc:GetPivot().Position, Color3.fromRGB(110, 220, 255))
		end
	end
	-- a quick ring so you can see the pulse
	local ring = Instance.new("Part")
	ring.Anchored = true
	ring.CanCollide = false
	ring.CanQuery = false
	ring.Shape = Enum.PartType.Cylinder
	ring.Material = Enum.Material.Neon
	ring.Color = Color3.fromRGB(110, 220, 255)
	ring.Transparency = 0.5
	ring.Size = Vector3.new(0.2, 10, 10)
	ring.CFrame = CFrame.new(here) * CFrame.Angles(0, 0, math.rad(90))
	ring.Parent = workspace
	pcall(function()
		game:GetService("TweenService"):Create(ring, TweenInfo.new(0.6), { Size = Vector3.new(0.2, radius * 2, radius * 2), Transparency = 1 }):Play()
	end)
	Debris:AddItem(ring, 0.7)
	Toast.show("Scanner: " .. found .. " things found nearby.", "info")
end

local function onUse(tool: Tool)
	local id = tool:GetAttribute("GearId")
	local tier = (tool:GetAttribute("Tier") :: number?) or 1
	if type(id) ~= "string" then
		return
	end
	local def = Gear.byId[id]
	if def and def.kind == "gadget" then
		local left = cooldownLeft(id, tier)
		if left > 0 then
			Toast.show(def.name .. " ready in " .. math.ceil(left) .. " s", "info")
			return
		end
		lastUse[id] = os.clock()
		if id == "dash" then
			dash(tier)
		elseif id == "scanner" then
			scan(tier)
		end
	end
	Remotes.event("UseGear"):FireServer(id, aimPoint())
end

local function hook(tool: Instance)
	if not tool:IsA("Tool") or not tool:GetAttribute("GearId") or tool:GetAttribute("Hooked") then
		return
	end
	tool:SetAttribute("Hooked", true)
	tool.Activated:Connect(function()
		onUse(tool)
	end)
end

local function watch(container: Instance)
	for _, c in container:GetChildren() do
		hook(c)
	end
	container.ChildAdded:Connect(hook)
end

function GearClient.init()
	player.CharacterAdded:Connect(watch)
	if player.Character then
		watch(player.Character)
	end
	local bp = player:FindFirstChildOfClass("Backpack")
	if bp then
		watch(bp)
	end
	player.ChildAdded:Connect(function(c)
		if c:IsA("Backpack") then
			watch(c)
		end
	end)
end

GearClient._aimPoint = aimPoint
GearClient._glow = function(tier: number): Color3
	return Util.color(Gear.TIER_GLOW[tier])
end

return GearClient
