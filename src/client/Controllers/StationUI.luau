--!strict
-- Station Upgrades window: build, upgrade, move and restyle your station's modules.
-- Open it at the UPGRADES console by the command spire, or with the Station button.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local StationConfig = require(Shared:WaitForChild("Config"):WaitForChild("Station"))
local Util = require(Shared:WaitForChild("Util"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local Kit = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("Kit"))
local State = require(script.Parent:WaitForChild("State"))
local Toast = require(script.Parent:WaitForChild("Toast"))
local Picture = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("Picture"))

local StationUI = {}
StationUI.onPaint = nil :: ((moduleId: string?) -> ())?
local T = Kit.Theme
local win: Frame
local list: ScrollingFrame

local function act(action: string, id: string)
	local ok, msg = Remotes.func("StationAction"):InvokeServer(action, id)
	Toast.show(msg, if ok then "good" else "bad")
end

-- Which module this window is for (Ryan: only that module's options, upgraded at its own
-- pad). The UPGRADES console ("command") also covers modules without a pad: Defense and
-- the storage crates.
local focus = "command"
local titleLabel: TextLabel? = nil
local NO_PAD = { command = true, defense = true, crates = true }
local function showsModule(id: string): boolean
	if focus == "command" then
		return NO_PAD[id] == true
	end
	return id == focus
end

local function refresh()
	if not win or not win.Visible then
		return
	end
	local d = State.data()
	if not d then
		return
	end
	for _, c in list:GetChildren() do
		if c:IsA("Frame") then
			c:Destroy()
		end
	end
	for i, id in StationConfig.ORDER do
		if not showsModule(id) then
			continue
		end
		local def = StationConfig.MODULES[id]
		local tier = StationConfig.tier(d.station, id)
		local row = Kit.panel({ Size = UDim2.new(1, -8, 0, 148), LayoutOrder = i, BackgroundColor3 = T.panel2, Parent = list })
		Kit.corner(10).Parent = row
		local line = if tier > 0 then StationConfig.lineOf(StationConfig.module(d.station, id)).code else "SP"
		Picture.tile(Picture.moduleNames(id, line, tier), row, { size = 80, position = UDim2.new(0, 8, 0, 8), glow = if tier == 0 then T.dim else T.gold, label = def.name })
		Kit.label(def.name, { Position = UDim2.new(0, 100, 0, 8), Size = UDim2.new(0.5, -90, 0, 22), Font = T.bold, TextSize = 18, TextColor3 = T.edge, Parent = row })
		Kit.label(if tier == 0 then "Not built" else "Tier " .. tier .. " / " .. def.maxTier, {
			Position = UDim2.new(0.5, 0, 0, 8),
			Size = UDim2.new(0.5, -12, 0, 22),
			TextXAlignment = Enum.TextXAlignment.Right,
			TextColor3 = if tier == 0 then T.dim else T.gold,
			Font = T.bold,
			Parent = row,
		})
		local now = if tier > 0 then "Now: " .. def.desc[tier] else "Not built yet"
		local nextText = if tier < def.maxTier then "   Next: " .. def.desc[tier + 1] else "   (max)"
		-- room for long descriptions, and the buttons get their own full-width line below the
		-- picture so nothing overlaps (Ryan, Dec 14: Storage overlapped)
		Kit.label(now .. nextText, { Position = UDim2.new(0, 100, 0, 34), Size = UDim2.new(1, -112, 0, 56), TextSize = 13, TextColor3 = T.dim, TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top, Parent = row })
		local buttons = Kit.new("Frame", { Position = UDim2.new(0, 8, 0, 100), Size = UDim2.new(1, -16, 0, 40), BackgroundTransparency = 1, Parent = row }, {
			Kit.list(Enum.FillDirection.Horizontal, 8),
		})
		local ok, cost, why = StationConfig.nextStep(d.station, id, d.level)
		if tier < def.maxTier then
			local label = if ok then (if tier == 0 then "Build" else "Upgrade") .. "  " .. Util.formatNumber(cost) .. " coins" else why
			Kit.button(label, {
				-- reasons like "Upgrade the Command Center first" get a wider button
				Size = UDim2.new(0, if ok then 210 else 280, 0, 40),
				TextSize = if ok then 15 else 13,
				TextWrapped = true,
				LayoutOrder = 1,
				BackgroundColor3 = if ok and d.coins >= cost then Color3.fromRGB(20, 80, 50) else Color3.fromRGB(50, 40, 40),
				Parent = buttons,
			}, function()
				act("upgrade", id)
			end)
		end
		if tier > 0 and def.snap then
			Kit.button("Move", { Size = UDim2.new(0, 80, 0, 40), LayoutOrder = 2, Parent = buttons }, function()
				act("move", id)
			end)
		end
		if tier > 0 and def.designs > 1 then
			local m = StationConfig.module(d.station, id)
			Kit.button("Design: " .. StationConfig.lineOf(m).name, { Size = UDim2.new(0, 200, 0, 40), TextSize = 13, LayoutOrder = 3, Parent = buttons }, function()
				act("style", id)
			end)
		end
	end
	if not showsModule("crates") then
		return
	end
	-- storage crates
	local crates = d.crates or {}
	local cap = StationConfig.crateCap(d.station)
	local base = #StationConfig.ORDER
	local header = Kit.new("Frame", { Size = UDim2.new(1, -8, 0, 54), BackgroundTransparency = 1, LayoutOrder = base + 1, Parent = list })
	Kit.label(string.format("Storage Crates  %d / %d", #crates, cap), { Size = UDim2.new(1, 0, 0, 22), Font = T.bold, TextSize = 18, TextColor3 = T.edge, Parent = header })
	Kit.label("Extra storage on your deck. Raiders can break them open, so fit locks and alarms.", { Position = UDim2.new(0, 0, 0, 24), Size = UDim2.new(1, 0, 0, 28), TextSize = 13, TextWrapped = true, TextColor3 = T.dim, Parent = header })
	for ci, c in crates do
		local def = (StationConfig.CRATES :: any)[c.size]
		local row = Kit.new("Frame", { Size = UDim2.new(1, -8, 0, 40), BackgroundTransparency = 1, LayoutOrder = base + 1 + ci, Parent = list })
		Kit.label(string.format("%d. %s%s%s", ci, if def then def.name else "Crate", if c.lock then "  (locked)" else "", if c.alarm then "  (alarm)" else ""), { Size = UDim2.new(0.34, 0, 1, 0), TextSize = 14, TextWrapped = true, Parent = row })
		Kit.button("Move", { Position = UDim2.new(0.34, 0, 0, 3), Size = UDim2.new(0.15, -4, 0, 34), TextSize = 13, Parent = row }, function()
			local ok, msg = Remotes.func("CrateAction"):InvokeServer("move", ci)
			Toast.show(msg, if ok then "good" else "bad")
		end)
		if not c.lock then
			Kit.button("Lock " .. StationConfig.CRATE_LOCK_COST, { Position = UDim2.new(0.5, 0, 0, 3), Size = UDim2.new(0.24, -4, 0, 34), TextSize = 13, Parent = row }, function()
				local ok, msg = Remotes.func("CrateAction"):InvokeServer("lock", ci)
				Toast.show(msg, if ok then "good" else "bad")
			end)
		end
		if not c.alarm then
			Kit.button("Alarm " .. StationConfig.CRATE_ALARM_COST, { Position = UDim2.new(0.76, 0, 0, 3), Size = UDim2.new(0.24, -4, 0, 34), TextSize = 13, Parent = row }, function()
				local ok, msg = Remotes.func("CrateAction"):InvokeServer("alarm", ci)
				Toast.show(msg, if ok then "good" else "bad")
			end)
		end
	end
	local buyRow = Kit.new("Frame", { Size = UDim2.new(1, -8, 0, 44), BackgroundTransparency = 1, LayoutOrder = base + 20, Parent = list }, {
		Kit.list(Enum.FillDirection.Horizontal, 8),
	})
	for i, size in StationConfig.CRATE_ORDER do
		local def = (StationConfig.CRATES :: any)[size]
		Kit.button(string.format("Buy %s  %d", def.name, def.cost), {
			Size = UDim2.new(0, 168, 0, 40),
			TextSize = 13,
			LayoutOrder = i,
			BackgroundColor3 = if #crates < cap and d.coins >= def.cost then Color3.fromRGB(20, 60, 90) else Color3.fromRGB(40, 40, 46),
			Parent = buyRow,
		}, function()
			local ok, msg = Remotes.func("CrateAction"):InvokeServer("buy", size)
			Toast.show(msg, if ok then "good" else "bad")
		end)
	end
end

function StationUI.open(moduleId: string?)
	focus = moduleId or "command"
	local def = StationConfig.MODULES[focus]
	if titleLabel then
		titleLabel.Text = if def then "Upgrade " .. def.name else "Upgrades"
	end
	win.Visible = true
	refresh()
end

function StationUI.toggle()
	if win.Visible then
		win.Visible = false
	else
		StationUI.open()
	end
end

function StationUI.init()
	local gui = Kit.screen("StationUI", 10)
	local content
	win, content = Kit.window(gui, "Station Upgrades", UDim2.new(0, 560, 0, 520))
	for _, c in win:GetChildren() do
		if c:IsA("TextLabel") then
			titleLabel = c
			break
		end
	end
	Kit.label("Command Center tier is the top tier for every module.", { Size = UDim2.new(1, -60, 0, 40), TextSize = 13, TextWrapped = true, TextColor3 = T.dim, Parent = content })
	-- paints only the module you're at (the UPGRADES console paints the centre deck)
	-- the same paint bucket button as in the Ship Builder (Ryan, Dec 16)
	local _, setBucket = Kit.paintBucket({ Size = UDim2.new(0, 46, 0, 46), Position = UDim2.new(1, -50, 0, -2), Parent = content }, function()
		win.Visible = false
		if StationUI.onPaint then
			(StationUI.onPaint :: any)(focus)
		end
	end)
	pcall(function()
		local Util = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Util"))
		local Paints = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Config"):WaitForChild("Paints"))
		local function tint()
			local d = State.data()
			if d and d.station and d.station.main then
				setBucket(Util.color(Paints.baseHex(d.station.main)))
			end
		end
		tint()
		State.changed:Connect(tint)
	end)
	list = Kit.new("ScrollingFrame", {
		Position = UDim2.new(0, 0, 0, 48),
		Size = UDim2.new(1, 0, 1, -48),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 6,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(0, 0, 0, 0),
		Parent = content,
	}, { Kit.list(Enum.FillDirection.Vertical, 8) }) :: any
	State.changed:Connect(refresh)
end

return StationUI
