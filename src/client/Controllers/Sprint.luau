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

function Sprint.init()
	local sprintGui: ScreenGui? = nil
	if UserInputService.TouchEnabled then
		local gui = Instance.new("ScreenGui")
		gui.Name = "SprintGui"
		gui.ResetOnSpawn = false
		gui.Parent = player:WaitForChild("PlayerGui")
		sprintGui = gui
		local cam = workspace.CurrentCamera
		local small = cam ~= nil and cam.ViewportSize.Y < 500
		local btn: TextButton
		btn = Kit.button("SPRINT", {
			Size = if small then UDim2.new(0, 72, 0, 42) else UDim2.new(0, 96, 0, 56), -- 25% smaller on phones (Ryan)
			AnchorPoint = Vector2.new(1, 1),
			-- stacked above BOOST (the bottom middle is the tool bar); on small phones a bit lower
			-- and further right, between BOOST and the jump button (Ryan's iPhone check, Dec 16)
			Position = if small then UDim2.new(1, -150, 1, -104) else UDim2.new(1, -190, 1, -116),
			TextSize = if small then 15 else 18,
			BackgroundColor3 = Color3.fromRGB(30, 70, 40),
			Parent = gui,
		}, function()
			touchOn = not touchOn
			btn.BackgroundColor3 = if touchOn then Color3.fromRGB(60, 170, 80) else Color3.fromRGB(30, 70, 40)
		end)
	end
	RunService.Heartbeat:Connect(function()
		local character = player.Character
		local hum = character and character:FindFirstChildOfClass("Humanoid")
		if sprintGui then
			sprintGui.Enabled = hum ~= nil and not hum.Sit -- hidden while flying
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
