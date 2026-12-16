--!strict
-- Sprint (Ryan, Dec 14): hold Shift, or tap SPRINT on touch screens, to run faster.
-- How much faster comes from your Sprint Boots tier (upgraded at the Armory).
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Gear = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"):WaitForChild("Gear"))
local Kit = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("Kit"))
local State = require(script.Parent:WaitForChild("State"))

local Sprint = {}
local player = Players.LocalPlayer
local WALK = 16
local touchOn = false

local function mult(): number
	local ok, d = pcall(State.data)
	local tier = if ok and d and d.gear and d.gear.tiers then math.clamp(d.gear.tiers.boots or 1, 1, 6) else 1
	return Gear.STATS.boots.sprint[tier]
end

-- Glowing boots (Ryan, Dec 16): anyone running faster than a walk gets glowing soles,
-- colored by how fast they go (= their boot tier: white, green, blue, purple, gold, red).
-- Worked out from speed on every screen, so you see other players' boots too. Two small
-- neon parts per runner, made when they start and removed when they stop (phone-light).
local TIER_GLOW = {
	Color3.fromRGB(235, 245, 255),
	Color3.fromRGB(80, 255, 120),
	Color3.fromRGB(70, 170, 255),
	Color3.fromRGB(190, 90, 255),
	Color3.fromRGB(255, 205, 60),
	Color3.fromRGB(255, 70, 70),
}
local glows: { [Model]: { parts: { BasePart }, tier: number } } = {}

local function clearGlow(char: Model)
	local g = glows[char]
	if g then
		for _, p in g.parts do
			p:Destroy()
		end
		glows[char] = nil
	end
end

local function setGlow(char: Model, tier: number)
	local g = glows[char]
	if g and g.tier == tier then
		return
	end
	clearGlow(char)
	local parts: { BasePart } = {}
	for _, name in { "LeftFoot", "RightFoot", "Left Leg", "Right Leg" } do
		local foot = char:FindFirstChild(name)
		if foot and foot:IsA("BasePart") then
			local sole = Instance.new("Part")
			sole.Name = "SprintGlow"
			sole.Material = Enum.Material.Neon
			sole.Color = TIER_GLOW[tier]
			sole.Transparency = 0.15
			sole.CanCollide = false
			sole.CanQuery = false
			sole.CanTouch = false
			sole.Massless = true
			sole.CastShadow = false
			sole.Size = Vector3.new(foot.Size.X + 0.1, 0.18, foot.Size.Z + 0.1)
			sole.CFrame = foot.CFrame * CFrame.new(0, -foot.Size.Y / 2 + 0.05, 0)
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = foot
			weld.Part1 = sole
			weld.Parent = sole
			if tier >= 4 then -- sparks at the top tiers
				local fx = Instance.new("ParticleEmitter")
				fx.Color = ColorSequence.new(TIER_GLOW[tier])
				fx.LightEmission = 1
				fx.Size = NumberSequence.new(0.25, 0)
				fx.Lifetime = NumberRange.new(0.2, 0.35)
				fx.Rate = 8 + (tier - 4) * 6
				fx.Speed = NumberRange.new(1, 3)
				fx.SpreadAngle = Vector2.new(40, 40)
				fx.Parent = sole
			end
			sole.Parent = char
			table.insert(parts, sole)
		end
	end
	glows[char] = { parts = parts, tier = tier }
end

local function watchGlows()
	local acc = 0
	RunService.Heartbeat:Connect(function(dt: number)
		acc += dt
		if acc < 0.15 then
			return
		end
		acc = 0
		local alive: { [Model]: boolean } = {}
		for _, plr in Players:GetPlayers() do
			local char = plr.Character
			local hum = char and char:FindFirstChildOfClass("Humanoid")
			local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
			if char and hum and hrp then
				alive[char] = true
				local v = hrp.AssemblyLinearVelocity
				local flat = Vector3.new(v.X, 0, v.Z).Magnitude
				local ratio = flat / WALK
				if ratio > 1.3 and not hum.Sit and hum.FloorMaterial ~= Enum.Material.Air then
					setGlow(char, math.clamp(math.floor((ratio - 1.5) / 0.3 + 0.5) + 1, 1, 6))
				elseif glows[char] then
					clearGlow(char)
				end
			end
		end
		for char in glows do
			if not alive[char] then
				clearGlow(char)
			end
		end
	end)
end

function Sprint.init()
	pcall(watchGlows)
	local sprintGui: ScreenGui? = nil
	if UserInputService.TouchEnabled then
		-- same scaled screen as BOOST so the two line up on every phone
		local gui = Kit.screen("SprintGui", 2)
		sprintGui = gui
		local cam = workspace.CurrentCamera
		local small = cam ~= nil and cam.ViewportSize.Y < 500
		local btn: TextButton
		btn = Kit.button("SPRINT", {
			Size = if small then UDim2.new(0, 82, 0, 48) else UDim2.new(0, 96, 0, 56), -- 25% smaller on phones (Ryan)
			AnchorPoint = Vector2.new(1, 1),
			-- stacked right above BOOST, same width and lined up with it (Ryan's iPhone check, Dec 16)
			Position = if small then UDim2.new(1, -190, 1, -100) else UDim2.new(1, -190, 1, -116),
			TextSize = if small then 20 else 18,
			BackgroundColor3 = Color3.fromRGB(30, 70, 40),
			Parent = gui,
		}, function()
			touchOn = not touchOn
			btn.BackgroundColor3 = if touchOn then Color3.fromRGB(60, 200, 90) else Color3.fromRGB(30, 70, 40)
			btn.Text = if touchOn then "SPRINT ON" else "SPRINT"
			local st = btn:FindFirstChildOfClass("UIStroke")
			if st then -- bright rim while on, so you can tell at a glance
				st.Color = if touchOn then Color3.fromRGB(180, 255, 190) else Kit.Theme.edge
				st.Thickness = if touchOn then 3 else 1
				st.Transparency = if touchOn then 0 else 0.6
			end
		end)
	end
	RunService.Heartbeat:Connect(function()
		local character = player.Character
		local hum = character and character:FindFirstChildOfClass("Humanoid")
		if sprintGui then
			sprintGui.Enabled = hum ~= nil and not hum.Sit and not Kit.anyWindowOpen() -- hidden while flying or a window is open
		end
		if not hum or hum.Sit then
			return
		end
		local held = (UserInputService:IsKeyDown(Enum.KeyCode.LeftShift) or UserInputService:IsKeyDown(Enum.KeyCode.RightShift))
			and not UserInputService:GetFocusedTextBox()
		local want = if held or touchOn then WALK * mult() else WALK
		if math.abs(hum.WalkSpeed - want) > 0.01 then
			hum.WalkSpeed = want
		end
	end)
end

return Sprint
