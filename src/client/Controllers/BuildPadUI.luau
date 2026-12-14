--!strict
-- "What do you want to build here?" window, opened by stepping on a green build pad.
-- The Hangar comes first, then the Storage Bay; after that any module fits on any free pad.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local StationConfig = require(Shared:WaitForChild("Config"):WaitForChild("Station"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local Kit = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("Kit"))
local Picture = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("Picture"))
local State = require(script.Parent:WaitForChild("State"))
local Toast = require(script.Parent:WaitForChild("Toast"))

local BuildPadUI = {}
local T = Kit.Theme
local win: Frame
local list: ScrollingFrame
local currentPad = 0
local openedAt: Vector3? = nil

local function hrpPos(): Vector3?
	local char = Players.LocalPlayer.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	return if hrp then hrp.Position else nil
end

local function refresh()
	for _, c in list:GetChildren() do
		if c:IsA("Frame") then
			c:Destroy()
		end
	end
	local d = State.data()
	if not d or not d.station then
		return
	end
	local choices = StationConfig.padChoices(d.station, d.level or 1)
	if #choices == 0 then
		Kit.label("Everything is built! Move modules from their yellow upgrade pads.", {
			Size = UDim2.new(1, 0, 0, 40),
			TextWrapped = true,
			TextColor3 = T.dim,
			Parent = Kit.new("Frame", { Size = UDim2.new(1, -8, 0, 44), BackgroundTransparency = 1, Parent = list }),
		})
		return
	end
	for i, c in choices do
		local def = StationConfig.MODULES[c.id]
		local row = Kit.new("Frame", {
			Size = UDim2.new(1, -8, 0, 74),
			BackgroundColor3 = if c.ok then Color3.fromRGB(20, 52, 32) else T.panel,
			BackgroundTransparency = 0.2,
			BorderSizePixel = 0,
			LayoutOrder = if c.ok then i else 100 + i,
			Parent = list,
		}, { Kit.corner(8) })
		Picture.tile(Picture.moduleNames(c.id, "SP", 1), row, { size = 62, position = UDim2.new(0, 6, 0, 6), glow = if c.ok then Color3.fromRGB(120, 230, 140) else T.dim, label = def.name })
		Kit.label(def.name, { Position = UDim2.new(0, 78, 0, 6), Size = UDim2.new(0.6, -70, 0, 24), Font = T.bold, TextSize = 18, TextColor3 = if c.ok then T.text else T.dim, Parent = row })
		Kit.label(def.desc[1], { Position = UDim2.new(0, 78, 0, 32), Size = UDim2.new(0.6, -70, 0, 18), TextSize = 13, TextColor3 = T.dim, Parent = row })
		Kit.label(if c.ok then (if c.cost > 0 then c.cost .. " coins" else "Free") else c.reason, {
			Position = UDim2.new(0, 78, 0, 52),
			Size = UDim2.new(0.6, -70, 0, 18),
			TextSize = 13,
			TextColor3 = if c.ok then T.gold else Color3.fromRGB(255, 140, 140),
			Parent = row,
		})
		local b = Kit.button(if c.ok then "Build" else "Locked", {
			Size = UDim2.new(0.34, 0, 0, 52),
			Position = UDim2.new(0.64, 0, 0, 11),
			TextSize = 18,
			BackgroundColor3 = if c.ok then Color3.fromRGB(40, 150, 70) else Color3.fromRGB(50, 52, 60),
			Parent = row,
		}, function()
			if not c.ok then
				Toast.show(c.reason, "bad")
				return
			end
			local ok, msg = Remotes.func("StationAction"):InvokeServer("build", c.id, currentPad)
			Toast.show(msg, if ok then "good" else "bad")
			if ok then
				win.Visible = false
			end
		end)
		b.AutoButtonColor = c.ok
	end
end

function BuildPadUI.open(pad: number)
	currentPad = pad
	openedAt = hrpPos()
	win.Visible = true
	refresh()
end

function BuildPadUI.isOpen(): boolean
	return (win :: Frame?) ~= nil and win.Visible
end

function BuildPadUI.init()
	local gui = Kit.screen("BuildPad", 10)
	local content
	win, content = Kit.window(gui, "Build Here", UDim2.new(0, 420, 0, 400))
	-- fit small phone screens
	Kit.new("UISizeConstraint", { MaxSize = Vector2.new(420, 400) }).Parent = win
	win.Size = UDim2.new(0.92, 0, 0.8, 0)
	Kit.label("Pick what to build on this pad.", { Size = UDim2.new(1, 0, 0, 20), TextColor3 = T.dim, TextSize = 14, Parent = content })
	list = Kit.new("ScrollingFrame", {
		Position = UDim2.new(0, 0, 0, 26),
		Size = UDim2.new(1, 0, 1, -26),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 6,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(0, 0, 0, 0),
		Parent = content,
	}, { Kit.list(Enum.FillDirection.Vertical, 8) }) :: any
	State.changed:Connect(function()
		if win.Visible then
			refresh()
		end
	end)
	-- closes when you walk away from the pad
	local acc = 0
	game:GetService("RunService").Heartbeat:Connect(function(dt: number)
		acc += dt
		if acc < 0.5 then
			return
		end
		acc = 0
		local here = hrpPos()
		if win.Visible and openedAt and here and (here - (openedAt :: Vector3)).Magnitude > 24 then
			win.Visible = false
		end
	end)
end

-- For tests.
BuildPadUI._refresh = function()
	refresh()
end
BuildPadUI._list = function(): ScrollingFrame
	return list
end

return BuildPadUI
