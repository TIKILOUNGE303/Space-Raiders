--!strict
-- Booster pack every player has. Jump, then HOLD Space to fly. Fuel refills when you land.
-- Lets you get from your station or an asteroid back to your parked ship.
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Game = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"):WaitForChild("Game"))
local Gear = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"):WaitForChild("Gear"))
local Kit = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("Kit"))
local State = require(script.Parent:WaitForChild("State"))

local Jetpack = {}
local player = Players.LocalPlayer
local J = Game.Jetpack
local T = Kit.Theme

local fuel = J.fuel

-- Your booster pack's numbers for its tier (upgraded at the workshop's Gear Locker).
local function packStats(): (number, number, number, number)
	local ok, d = pcall(State.data)
	local tier = if ok and d and d.gear and d.gear.tiers then math.clamp(d.gear.tiers.jetpack or 1, 1, 6) else 1
	local st = Gear.STATS.jetpack
	return st.fuel[tier], st.lift[tier], st.air[tier], st.regen[tier]
end
local boosting = false
local touchHeld = false
local bar: Kit.Bar
local barFrame: Frame

local function setFlames(character: Model, on: boolean)
	local pack = character:FindFirstChild("BoosterPack")
	if not pack then
		return
	end
	for _, d in pack:GetDescendants() do
		if d:IsA("BasePart") and d.Name == "Flame" then
			d.LocalTransparencyModifier = if on then 0 else 1
			d.Transparency = if on then 0.15 else 1
		end
	end
end

local function step(dt: number)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local hrp = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not character or not humanoid or not hrp or humanoid.Health <= 0 or humanoid.Sit then
		if boosting and character then
			setFlames(character, false)
		end
		boosting = false
		barFrame.Visible = false
		return
	end
	local h = humanoid :: Humanoid
	local root = hrp :: BasePart
	local grounded = h.FloorMaterial ~= Enum.Material.Air
	local wantBoost = (UserInputService:IsKeyDown(Enum.KeyCode.Space) or touchHeld) and not UserInputService:GetFocusedTextBox()
	local nowBoosting = wantBoost and not grounded and fuel > 0
	local maxFuel, lift, air, regen = packStats()

	if nowBoosting then
		fuel = math.max(0, fuel - J.burn * dt)
		local move = h.MoveDirection * air
		local v = root.AssemblyLinearVelocity
		local horizontal = Vector3.new(v.X, 0, v.Z):Lerp(Vector3.new(move.X, 0, move.Z), math.min(1, dt * 4))
		local vy = v.Y
		if vy < lift then
			vy = math.min(lift, vy + (workspace.Gravity + 70) * dt)
		end
		root.AssemblyLinearVelocity = Vector3.new(horizontal.X, vy, horizontal.Z)
	elseif grounded then
		fuel = math.min(maxFuel, fuel + regen * dt)
	end
	if nowBoosting ~= boosting then
		boosting = nowBoosting
		setFlames(character, boosting)
	end

	barFrame.Visible = fuel < maxFuel - 0.5 or boosting
	local f = fuel / maxFuel
	bar.set(f, if f > 0.5 then T.edge elseif f > 0.2 then T.warn else T.bad, if boosting then "Boosting" else "Recharging")
end

function Jetpack.init()
	local gui = Kit.screen("JetpackHUD", 2)
	barFrame = Kit.new("Frame", {
		Size = UDim2.new(0, 220, 0, 46),
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -84),
		BackgroundTransparency = 1,
		Visible = false,
		Parent = gui,
	})
	bar = Kit.bar("Booster", barFrame)
	if UserInputService.TouchEnabled then
		-- touch screens: jump with the normal jump button, then hold BOOST
		local cam = workspace.CurrentCamera
		local small = cam ~= nil and cam.ViewportSize.Y < 500
		local boostBtn = Kit.button("BOOST", {
			Size = if small then UDim2.new(0, 82, 0, 82) else UDim2.new(0, 96, 0, 96), -- 15% smaller on phones (Ryan)
			AnchorPoint = Vector2.new(1, 1),
			Position = UDim2.new(1, -190, 1, -12), -- bottom row, left of the jump button (Ryan, Dec 16)
			TextSize = 20,
			BackgroundColor3 = Color3.fromRGB(20, 60, 90),
			Parent = gui,
		})
		boostBtn.InputBegan:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
				touchHeld = true
				-- give a little hop if you're standing, so one button is enough
				local character = player.Character
				local humanoid = character and character:FindFirstChildOfClass("Humanoid")
				if humanoid and humanoid.FloorMaterial ~= Enum.Material.Air and not humanoid.Sit then
					humanoid.Jump = true
				end
			end
		end)
		boostBtn.InputEnded:Connect(function()
			touchHeld = false
		end)
		RunService.Heartbeat:Connect(function()
			local character = player.Character
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")
			boostBtn.Visible = humanoid ~= nil and not humanoid.Sit and not Kit.anyWindowOpen()
		end)
	end
	RunService.Heartbeat:Connect(step)
end

-- Is your booster pack firing right now? (for its sound)
function Jetpack.isBoosting(): boolean
	return boosting
end

return Jetpack
