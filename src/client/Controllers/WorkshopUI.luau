--!strict
-- Workshop window (at the workshop terminal): craft materials up a tier, research found
-- parts into blueprints, scrap found parts for materials.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")
local Items = require(Config:WaitForChild("Items"))
local Parts = require(Config:WaitForChild("Parts"))
local StationConfig = require(Config:WaitForChild("Station"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local Kit = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("Kit"))
local State = require(script.Parent:WaitForChild("State"))
local Toast = require(script.Parent:WaitForChild("Toast"))
local ItemIcons = require(Shared:WaitForChild("ItemIcons"))
local Util = require(Shared:WaitForChild("Util"))

local WorkshopUI = {}
local T = Kit.Theme
local win: Frame
local craftList: ScrollingFrame
local researchList: ScrollingFrame
local researchLabels: { { label: TextLabel, r: any, btn: TextButton } } = {}

local function act(action: string, a: any, b: any)
	local ok, msg = Remotes.func("WorkshopAction"):InvokeServer(action, a, b)
	Toast.show(msg, if ok then "good" else "bad")
end

local function counts(d: any): { [string]: number }
	local c: { [string]: number } = {}
	for _, h in { d.vault, d.backpack } do
		for _, e in h.items do
			c[e.id] = (c[e.id] or 0) + e.n
		end
	end
	return c
end

local function clear(f: Instance)
	for _, c in f:GetChildren() do
		if c:IsA("GuiObject") then
			c:Destroy()
		end
	end
end

local function fmtTime(s: number): string
	s = math.max(0, math.floor(s))
	if s >= 3600 then
		return string.format("%dh %02dm", s // 3600, (s % 3600) // 60)
	elseif s >= 60 then
		return string.format("%dm %02ds", s // 60, s % 60)
	end
	return s .. "s"
end

local function refresh()
	if not win or not win.Visible then
		return
	end
	local d = State.data()
	if not d then
		return
	end
	local wt = math.max(1, StationConfig.tier(d.station, "workshop"))
	local ratio = StationConfig.EFFECTS.craftRatio[wt]
	local c = counts(d)
	clear(craftList)
	for i, key in Items.MATERIAL_KEYS do
		local row = Kit.new("Frame", { Size = UDim2.new(1, -8, 0, 60), BackgroundTransparency = 1, LayoutOrder = i, Parent = craftList })
		local base = Items.byId[key .. "_1"] :: Items.ItemDef
		Kit.label(base.name, { Size = UDim2.new(0.42, 0, 0, 16), TextSize = 13, Font = T.bold, TextXAlignment = Enum.TextXAlignment.Left, Parent = row })
		-- a picture of each tier with how many you have, like the Market (Ryan, Dec 14)
		for t = 1, 3 do
			local def = Items.byId[key .. "_" .. t]
			local color = if def then Util.color(def.color) else T.dim
			local tile = Kit.new("Frame", {
				Size = UDim2.new(0, 40, 0, 40),
				Position = UDim2.new(0, (t - 1) * 46, 0, 18),
				BackgroundColor3 = color:Lerp(Color3.new(0, 0, 0), 0.6),
				BorderSizePixel = 0,
				Parent = row,
			}, { Kit.corner(6), Kit.stroke(color, 1.5, 0) })
			local icon = ItemIcons.get(key .. "_" .. t)
			if icon then
				Kit.new("ImageLabel", { Image = icon, BackgroundTransparency = 1, ScaleType = Enum.ScaleType.Fit, Size = UDim2.new(1, -4, 1, -4), Position = UDim2.new(0, 2, 0, 2), Parent = tile })
			else
				Kit.label("T" .. t, { Size = UDim2.fromScale(1, 0.6), TextSize = 12, Font = T.bold, Parent = tile })
			end
			Kit.label("x" .. (c[key .. "_" .. t] or 0), { Size = UDim2.new(1, -3, 0, 14), Position = UDim2.new(0, 0, 1, -15), TextXAlignment = Enum.TextXAlignment.Right, TextSize = 12, Font = T.bold, Parent = tile })
		end
		for t = 1, 2 do
			local can = (c[key .. "_" .. t] or 0) >= ratio
			Kit.button(string.format("%d into 1 %s", ratio, if t == 1 then "Refined" else "Advanced"), {
				Size = UDim2.new(0.28, -6, 0, 44),
				Position = UDim2.new(0.42 + (t - 1) * 0.29, 0, 0, 14),
				TextSize = 13,
				BackgroundColor3 = if can then Color3.fromRGB(20, 60, 90) else Color3.fromRGB(40, 40, 46),
				Parent = row,
			}, function()
				act("craft", key, t)
			end)
		end
	end
	-- research slots + found parts
	clear(researchList)
	researchLabels = {}
	local slots = StationConfig.EFFECTS.researchSlots[wt]
	local order = 0
	for i = 1, slots do
		order += 1
		local r = (d.research or {})[i]
		local row = Kit.panel({ Size = UDim2.new(1, -8, 0, 50), LayoutOrder = order, BackgroundColor3 = T.panel2, Parent = researchList })
		Kit.corner(8).Parent = row
		local label = Kit.label(if r then "" else "Research slot " .. i .. ": empty", { Position = UDim2.new(0, 10, 0, 0), Size = UDim2.new(1, -130, 1, 0), TextSize = 14, TextWrapped = true, Parent = row })
		local btn = Kit.button("Collect", { Position = UDim2.new(1, -116, 0, 8), Size = UDim2.new(0, 106, 0, 34), Visible = false, BackgroundColor3 = Color3.fromRGB(20, 80, 50), Parent = row }, function()
			act("collect", i)
		end)
		if r then
			table.insert(researchLabels, { label = label, r = r, btn = btn })
		end
	end
	order += 1
	Kit.label("Found parts (bag and vault):", { Size = UDim2.new(1, 0, 0, 24), Font = T.bold, TextColor3 = T.edge, LayoutOrder = order, Parent = researchList })
	local any = false
	for _, cname in { "bag", "vault" } do
		local hold = if cname == "bag" then d.backpack else d.vault
		for index, e in hold.items do
			local def = Items.byId[e.id]
			local part = e.data and Parts.byId[e.data]
			if def and def.category == "part" and part then
				any = true
				order += 1
				local row = Kit.new("Frame", { Size = UDim2.new(1, -8, 0, 44), BackgroundTransparency = 1, LayoutOrder = order, Parent = researchList })
				local known = d.unlocked[part.id] == true
				Kit.label(string.format("T%d %s%s", part.tier, part.name, if known then " (known)" else ""), { Size = UDim2.new(0.5, 0, 1, 0), TextSize = 14, TextWrapped = true, Parent = row })
				Kit.button("Research", { Size = UDim2.new(0.24, -4, 0, 38), Position = UDim2.new(0.5, 0, 0, 3), BackgroundColor3 = Color3.fromRGB(20, 60, 90), Parent = row }, function()
					act("research", cname, index)
				end)
				Kit.button("Scrap", { Size = UDim2.new(0.24, -4, 0, 38), Position = UDim2.new(0.76, 0, 0, 3), BackgroundColor3 = Color3.fromRGB(70, 40, 20), Parent = row }, function()
					act("scrap", cname, index)
				end)
			end
		end
	end
	if not any then
		order += 1
		Kit.label("No found parts. Destroyed ships, wrecks and crash sites drop them.", { Size = UDim2.new(1, 0, 0, 36), TextSize = 13, TextWrapped = true, TextColor3 = T.dim, LayoutOrder = order, Parent = researchList })
	end
end

local function tick()
	local now = workspace:GetServerTimeNow()
	for _, it in researchLabels do
		local part = Parts.byId[it.r.part]
		local left = it.r.start + it.r.dur - now
		if left <= 0 then
			it.label.Text = (if part then part.name else "?") .. ": done!"
			it.btn.Visible = true
		else
			it.label.Text = string.format("%s: %s left", if part then part.name else "?", fmtTime(left))
			it.btn.Visible = false
		end
	end
end

function WorkshopUI.open()
	win.Visible = true
	refresh()
	tick()
end

function WorkshopUI.init()
	local gui = Kit.screen("WorkshopUI", 10)
	local content
	win, content = Kit.window(gui, "Workshop", UDim2.new(0, 860, 0, 500))
	Kit.label("Craft up (vault + bag)", { Size = UDim2.new(0.5, -6, 0, 22), Font = T.bold, TextColor3 = T.edge, Parent = content })
	Kit.label("Research", { Position = UDim2.new(0.5, 6, 0, 0), Size = UDim2.new(0.5, -6, 0, 22), Font = T.bold, TextColor3 = T.edge, Parent = content })
	craftList = Kit.new("ScrollingFrame", {
		Position = UDim2.new(0, 0, 0, 26),
		Size = UDim2.new(0.5, -6, 1, -26),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 6,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(0, 0, 0, 0),
		Parent = content,
	}, { Kit.list(Enum.FillDirection.Vertical, 4) }) :: any
	researchList = Kit.new("ScrollingFrame", {
		Position = UDim2.new(0.5, 6, 0, 26),
		Size = UDim2.new(0.5, -6, 1, -26),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 6,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(0, 0, 0, 0),
		Parent = content,
	}, { Kit.list(Enum.FillDirection.Vertical, 6) }) :: any
	State.changed:Connect(refresh)
	local acc = 0
	RunService.Heartbeat:Connect(function(dt: number)
		acc += dt
		if acc >= 1 and win.Visible then
			acc = 0
			tick()
		end
	end)
end

return WorkshopUI
