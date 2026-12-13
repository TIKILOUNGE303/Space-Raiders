--!strict
-- Interstellar Market window (MARKET console on your station deck).
-- Left: 3 random blueprints for crystals, new ones every 2 hours.
-- Right: the trader buys your Blueprints.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")
local Parts = require(Config:WaitForChild("Parts"))
local Market = require(Shared:WaitForChild("Market"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local Kit = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("Kit"))
local State = require(script.Parent:WaitForChild("State"))
local Toast = require(script.Parent:WaitForChild("Toast"))
local CargoUI = require(script.Parent:WaitForChild("CargoUI"))

-- A small 3D picture of the part (same look as the builder and bag).
local function picture(part: any, parent: Instance, pos: UDim2, px: number)
	local box = Kit.new("Frame", { Position = pos, Size = UDim2.new(0, px, 0, px), BackgroundColor3 = Color3.fromRGB(20, 24, 32), BorderSizePixel = 0, Parent = parent })
	Kit.corner(6).Parent = box
	pcall(CargoUI.partPicture, part, box)
end

local MarketUI = {}
local T = Kit.Theme
local win: Frame
local offerList: ScrollingFrame
local tradeList: ScrollingFrame
local timerLabel: TextLabel
local shownPeriod = -1

local RARITY = { "Common", "Uncommon", "Rare", "Epic", "Legendary", "Mythic" }
local TIER_COLOR = {
	Color3.fromRGB(230, 230, 230),
	Color3.fromRGB(90, 230, 110),
	Color3.fromRGB(80, 160, 255),
	Color3.fromRGB(190, 110, 255),
	Color3.fromRGB(255, 200, 60),
	Color3.fromRGB(255, 70, 70),
}

local function now(): number
	return workspace:GetServerTimeNow()
end

local function act(action: string, a: any, b: any)
	local ok, msg = Remotes.func("MarketAction"):InvokeServer(action, a, b)
	Toast.show(msg, if ok then "good" else "bad")
end

local function clear(f: Instance)
	for _, c in f:GetChildren() do
		if c:IsA("GuiObject") then
			c:Destroy()
		end
	end
end

local function refresh()
	if not win or not win.Visible then
		return
	end
	local d = State.data()
	if not d then
		return
	end
	local t = now()
	shownPeriod = Market.period(t)
	local bought = if type(d.market) == "table" and d.market.period == shownPeriod then d.market.bought else {}
	clear(offerList)
	for i, id in Market.offers(t) do
		local part = Parts.byId[id]
		if part then
			local tier = math.clamp(part.tier, 1, 6)
			local row = Kit.panel({ Size = UDim2.new(1, -8, 0, 84), LayoutOrder = i, BackgroundColor3 = T.panel2, Parent = offerList })
			Kit.corner(8).Parent = row
			Kit.new("Frame", { Size = UDim2.new(0, 6, 1, 0), BackgroundColor3 = TIER_COLOR[tier], BorderSizePixel = 0, Parent = row })
			picture(part, row, UDim2.new(0, 12, 0, 6), 72)
			Kit.label(part.name, { Position = UDim2.new(0, 92, 0, 6), Size = UDim2.new(1, -248, 0, 26), Font = T.bold, TextSize = 16, TextWrapped = true, Parent = row })
			Kit.label(string.format("T%d %s blueprint", tier, RARITY[tier]), { Position = UDim2.new(0, 92, 0, 34), Size = UDim2.new(1, -248, 0, 22), TextSize = 13, TextColor3 = TIER_COLOR[tier], Parent = row })
			local known = d.unlocked[id] == true
			local got = table.find(bought, id) ~= nil
			local price = Market.price(id)
			local text = if got then "Bought" elseif known then "Known" else ("Buy  " .. price .. " crystals")
			local can = not known and not got and (d.crystals or 0) >= price
			Kit.button(text, {
				Position = UDim2.new(1, -150, 0, 18),
				Size = UDim2.new(0, 140, 0, 48),
				TextSize = 15,
				BackgroundColor3 = if can then Color3.fromRGB(80, 40, 120) else Color3.fromRGB(40, 40, 46),
				Parent = row,
			}, function()
				act("buy", i)
			end)
		end
	end
	Kit.label("You have " .. (d.crystals or 0) .. " crystals. Learned blueprints are yours forever.", {
		Size = UDim2.new(1, -8, 0, 40),
		TextSize = 13,
		TextWrapped = true,
		TextColor3 = T.dim,
		LayoutOrder = 10,
		Parent = offerList,
	})

	clear(tradeList)
	local order = 0
	for _, cname in { "bag", "vault" } do
		local hold = if cname == "bag" then d.backpack else d.vault
		for index, e in hold.items do
			local part = e.id == "bp_copy" and e.data and Parts.byId[e.data]
			if part then
				order += 1
				local coins, crystals = Market.copyValue(part.id)
				local each = if crystals > 0 then crystals .. " crystals" else coins .. " coins"
				local new = if d.unlocked and d.unlocked[part.id] then "" else "  NEW: learn it first?"
				local row = Kit.new("Frame", { Size = UDim2.new(1, -8, 0, 50), BackgroundTransparency = 1, LayoutOrder = order, Parent = tradeList })
				picture(part, row, UDim2.new(0, 0, 0, 2), 46)
				Kit.label(string.format("%dx T%d %s  (%s each)%s", e.n, part.tier, part.name, each, new), { Position = UDim2.new(0, 52, 0, 0), Size = UDim2.new(1, -172, 1, 0), TextSize = 14, TextWrapped = true, Parent = row })
				Kit.button("Sell all", { Position = UDim2.new(1, -112, 0, 4), Size = UDim2.new(0, 108, 0, 42), BackgroundColor3 = Color3.fromRGB(20, 80, 50), Parent = row }, function()
					act("sell", cname, index)
				end)
			end
		end
	end
	if order == 0 then
		Kit.label("No Blueprints to sell. Find them in loot. Learn new ones at home, sell the ones you know.", {
			Size = UDim2.new(1, -8, 0, 60),
			TextSize = 13,
			TextWrapped = true,
			TextColor3 = T.dim,
			Parent = tradeList,
		})
	end
end

local function tick()
	local left = math.max(0, math.floor(Market.secondsLeft(now())))
	timerLabel.Text = string.format("New blueprints in %dh %02dm %02ds", left // 3600, (left % 3600) // 60, left % 60)
	if Market.period(now()) ~= shownPeriod then
		refresh()
	end
end

function MarketUI.open()
	win.Visible = true
	refresh()
	tick()
end

local function scroller(pos: UDim2, size: UDim2, parent: Instance): ScrollingFrame
	return Kit.new("ScrollingFrame", {
		Position = pos,
		Size = size,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 6,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(0, 0, 0, 0),
		Parent = parent,
	}, { Kit.list(Enum.FillDirection.Vertical, 6) }) :: any
end

function MarketUI.init()
	local gui = Kit.screen("MarketUI", 10)
	local content
	win, content = Kit.window(gui, "Interstellar Market", UDim2.new(0, 860, 0, 480))
	Kit.label("Blueprints for sale", { Size = UDim2.new(0.55, -6, 0, 22), Font = T.bold, TextColor3 = T.edge, Parent = content })
	timerLabel = Kit.label("", { Position = UDim2.new(0, 0, 0, 22), Size = UDim2.new(0.55, -6, 0, 20), TextSize = 13, TextColor3 = T.dim, Parent = content })
	Kit.label("Trader: sell spare copies", { Position = UDim2.new(0.55, 6, 0, 0), Size = UDim2.new(0.45, -6, 0, 22), Font = T.bold, TextColor3 = T.edge, Parent = content })
	offerList = scroller(UDim2.new(0, 0, 0, 46), UDim2.new(0.55, -6, 1, -46), content)
	tradeList = scroller(UDim2.new(0.55, 6, 0, 26), UDim2.new(0.45, -6, 1, -26), content)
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

return MarketUI
