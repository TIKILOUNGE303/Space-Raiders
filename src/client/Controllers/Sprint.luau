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
