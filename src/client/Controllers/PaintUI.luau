--!strict
-- Pick your station's colors. Basic paints are free; rarer paints come later from loot.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local StationConfig = require(Shared:WaitForChild("Config"):WaitForChild("Station"))
local Paints = require(Shared:WaitForChild("Config"):WaitForChild("Paints"))
local Items = require(Shared:WaitForChild("Config"):WaitForChild("Items"))
local Patterns = require(Shared:WaitForChild("Config"):WaitForChild("Patterns"))
local PaintFx = require(Shared:WaitForChild("PaintFx"))
local Util = require(Shared:WaitForChild("Util"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local Kit = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("Kit"))
local State = require(script.Parent:WaitForChild("State"))
local Toast = require(script.Parent:WaitForChild("Toast"))

local PaintUI = {}
local win: Frame
local titleLabel: TextLabel? = nil
local target: string = "command" -- the module being painted ("command" = the centre deck)
local rows: { [string]: Frame } = {}
local patternRow: Frame
local T = Kit.Theme

local function paintButton(slot: string, hex: string, row: Frame)
	local fx = Paints.byId[hex]
	local b = Kit.button("", { Size = UDim2.new(0, 92, 0, 64), BackgroundColor3 = Util.color(hex), Parent = row }, function()
		local ok, msg = Remotes.func("SetStationPaint"):InvokeServer(slot, hex, target)
		Toast.show(msg, if ok then "good" else "bad")
	end)
	b:SetAttribute("Hex", hex)
	PaintFx.swatch(b, hex)
	-- every color shows its name (Ryan, Dec 14)
	Kit.label(if fx then fx.name else Items.paintName(hex), { Size = UDim2.new(1, -2, 0, 28), Position = UDim2.new(0, 1, 1, -29), TextSize = 12, Font = T.bold, TextWrapped = true, BackgroundTransparency = 0.3, BackgroundColor3 = Color3.new(0, 0, 0), ZIndex = 5, Parent = b })
	return b
end

-- Pattern overlays (Ryan, Dec 14): your patterns, shown over the Main color being worn.
local function drawPatterns(d: any, own: any)
	for _, c in patternRow:GetChildren() do
		if c:IsA("GuiObject") then
			c:Destroy()
		end
	end
	local mainHex = (own and own.main) or d.station.main or "#3B4654"
	local base = Util.color(Paints.baseHex(mainHex))
	local wearing = (own and own.pattern) or d.station.pattern
	local function tile(order: number, key: string?, name: string)
		local b = Kit.button("", { Size = UDim2.new(0, 96, 0, 76), BackgroundColor3 = base, LayoutOrder = order, Parent = patternRow }, function()
			local ok, msg = Remotes.func("SetStationPaint"):InvokeServer("pattern", key or "none", target)
			Toast.show(msg, if ok then "good" else "bad")
		end)
		if key then
			PaintFx.patternPreview(b, key, base)
		end
		Kit.label(name, { Size = UDim2.new(1, -4, 0, 20), Position = UDim2.new(0, 2, 1, -21), TextSize = 12, Font = T.bold, BackgroundTransparency = 0.3, BackgroundColor3 = Color3.new(0, 0, 0), TextColor3 = if wearing == key then T.gold else T.text, Parent = b })
	end
	tile(0, nil, "None")
	for i, p in Patterns.LIST do
		if Patterns.owns(d.patterns, p.key) then
			tile(i, p.key, p.name)
		end
	end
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
				-- found paints go first with a gold border so they're easy to spot
				local b = paintButton(slot, hex, row)
				b.LayoutOrder = -100
				b:SetAttribute("Found", true)
			end
		end
	end
	-- what the target module wears now (its own paint, or the station's)
	local own = nil
	for _, m in (d.station.modules or {}) :: { any } do
		if m.id == target and type(m.paint) == "table" then
			own = m.paint
		end
	end
	if patternRow then
		drawPatterns(d, own)
	end
	for slot, row in rows do
		for _, b in row:GetChildren() do
			if b:IsA("TextButton") then
				local stroke = b:FindFirstChildOfClass("UIStroke")
				if stroke then
					local wearing = (own and own[slot]) or d.station[slot]
					local current = b:GetAttribute("Hex") == wearing
					local found = b:GetAttribute("Found") == true
					stroke.Color = if current then Color3.new(1, 1, 1) elseif found then T.gold else T.edge
					stroke.Thickness = if current or found then 3 else 1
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
function PaintUI.open(moduleId: string?)
	target = moduleId or "command"
	local def = StationConfig.MODULES[target]
	if titleLabel then
		titleLabel.Text = if target == "command" then "Paint Centre Deck" else "Paint " .. (if def then def.name else "Module")
	end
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
	-- same window as "Paint Your Ship" in the Ship Builder (Ryan, Dec 16: paint should match
	-- everywhere): docked right, see-through, named swatches in wrapping rows
	win, content = Kit.window(gui, "Paint Your Station", UDim2.new(0, 340, 0, 560))
	win.AnchorPoint = Vector2.new(1, 0)
	win.Position = UDim2.new(1, -8, 0, 8)
	win.BackgroundTransparency = 0.35
	for _, c in win:GetChildren() do
		if c:IsA("TextLabel") then
			titleLabel = c
			break
		end
	end
	local scroll = Kit.new("ScrollingFrame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 8, AutomaticCanvasSize = Enum.AutomaticSize.Y, CanvasSize = UDim2.new(), Parent = content }, {
		Kit.list(Enum.FillDirection.Vertical, 8),
	}) :: any
	local order = 0
	local function section(title: string)
		order += 1
		Kit.label(title, { Size = UDim2.new(1, -12, 0, 26), Font = T.bold, TextSize = 18, LayoutOrder = order, Parent = scroll })
	end
	local function wrapGrid(gap: number): Frame
		order += 1
		local layout = Kit.list(Enum.FillDirection.Horizontal, gap)
		pcall(function()
			(layout :: any).Wraps = true
		end)
		return Kit.new("Frame", { Size = UDim2.new(1, -12, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, LayoutOrder = order, Parent = scroll }, { layout }) :: Frame
	end
	order += 1
	Kit.label("Paints you found (gold border) come first. Use a paint can in your bag to add it.", { Size = UDim2.new(1, -12, 0, 34), TextSize = 12, TextWrapped = true, TextColor3 = T.gold, LayoutOrder = order, Parent = scroll })
	local titles = { main = "Main color", accent = "Accent color", light = "Lights" }
	for _, slot in { "main", "accent", "light" } do
		section(titles[slot])
		local row = wrapGrid(8)
		rows[slot] = row
		for _, hex in StationConfig.PAINTS[slot] do
			paintButton(slot, hex, row)
		end
	end
	section("Pattern (shades over your Main color)")
	patternRow = wrapGrid(8) :: any
	State.changed:Connect(refresh)
end

return PaintUI
