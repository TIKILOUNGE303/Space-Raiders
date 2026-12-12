--!strict
-- Pick your station's colors. Basic paints are free; rarer paints come later from loot.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local StationConfig = require(Shared:WaitForChild("Config"):WaitForChild("Station"))
local Paints = require(Shared:WaitForChild("Config"):WaitForChild("Paints"))
local Util = require(Shared:WaitForChild("Util"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local Kit = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("Kit"))
local State = require(script.Parent:WaitForChild("State"))
local Toast = require(script.Parent:WaitForChild("Toast"))

local PaintUI = {}
local win: Frame
local rows: { [string]: Frame } = {}
local T = Kit.Theme

local function paintButton(slot: string, hex: string, row: Frame)
	local fx = Paints.byId[hex]
	local b = Kit.button(if fx then fx.name else "", { Size = UDim2.new(0, if fx then 96 else 52, 0, 40), BackgroundColor3 = Util.color(hex), TextSize = 12, TextWrapped = true, Parent = row }, function()
		local ok, msg = Remotes.func("SetStationPaint"):InvokeServer(slot, hex)
		Toast.show(msg, if ok then "good" else "bad")
	end)
	b:SetAttribute("Hex", hex)
end

local function refresh()
	local d = State.data()
	if not d then
		return
	end
	-- paints found in loot (paint cans) join every row
	for slot, row in rows do
		for _, hex in (d.paints or {}) :: { string } do
			-- rainbow is for lights only; the other special paints for main and accent
			local fx = Paints.byId[hex]
			local fits = not fx or ((fx.kind == "rainbow") == (slot == "light"))
			local have = not fits
			for _, b in row:GetChildren() do
				if b:GetAttribute("Hex") == hex then
					have = true
				end
			end
			if not have then
				paintButton(slot, hex, row)
			end
		end
	end
	for slot, row in rows do
		for _, b in row:GetChildren() do
			if b:IsA("TextButton") then
				local stroke = b:FindFirstChildOfClass("UIStroke")
				if stroke then
					local current = b:GetAttribute("Hex") == d.station[slot]
					stroke.Color = if current then Color3.new(1, 1, 1) else T.edge
					stroke.Thickness = if current then 3 else 1
				end
			end
		end
	end
end

-- Where the window was opened (it closes when you walk away from the console).
local openedAt: Vector3? = nil

local function hrpPos(): Vector3?
	local char = game:GetService("Players").LocalPlayer.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	return if hrp then hrp.Position else nil
end

-- Opened from the Paint Station button in the upgrade window (works at the UPGRADES console, workshop or a yellow pad).
function PaintUI.open()
	win.Visible = true
	openedAt = hrpPos()
	refresh()
end

function PaintUI.toggle()
	if win.Visible then
		win.Visible = false
	else
		PaintUI.open()
	end
end

local function watchDistance()
	local acc = 0
	game:GetService("RunService").Heartbeat:Connect(function(dt: number)
		acc += dt
		if acc < 0.5 then
			return
		end
		acc = 0
		local here = hrpPos()
		if win.Visible and openedAt and here and (here - (openedAt :: Vector3)).Magnitude > 22 then
			win.Visible = false
		end
	end)
end

function PaintUI.init()
	pcall(watchDistance)
	local gui = Kit.screen("Paint", 10)
	local content
	win, content = Kit.window(gui, "Paint Your Station", UDim2.new(0, 440, 0, 330))
	Kit.list(Enum.FillDirection.Vertical, 6).Parent = content
	local titles = { main = "Main color", accent = "Accent color", light = "Lights" }
	for i, slot in { "main", "accent", "light" } do
		Kit.label(titles[slot], { Font = T.bold, TextColor3 = T.dim, LayoutOrder = i * 2 - 1, Parent = content })
		local row = Kit.new("ScrollingFrame", {
			Size = UDim2.new(1, 0, 0, 52),
			BackgroundTransparency = 1,
			BorderSizePixel = 0,
			ScrollBarThickness = 4,
			AutomaticCanvasSize = Enum.AutomaticSize.X,
			CanvasSize = UDim2.new(0, 0, 0, 0),
			ScrollingDirection = Enum.ScrollingDirection.X,
			LayoutOrder = i * 2,
			Parent = content,
		}, {
			Kit.list(Enum.FillDirection.Horizontal, 8),
		}) :: any
		rows[slot] = row
		for _, hex in StationConfig.PAINTS[slot] do
			paintButton(slot, hex, row)
		end
	end
	State.changed:Connect(refresh)
end

return PaintUI
