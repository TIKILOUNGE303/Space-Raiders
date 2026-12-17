--!strict
-- Interstellar Trader window (the copper-and-gold ship that visits a random planet about
-- every 2 hours). Left: 2 to 5 rare offers for crystals only (more planets unlocked = more
-- offers). Right: the trader buys loot from your bag for coins, better than your station.
-- Buying and "Sell All" need a second tap so kids don't spend by accident.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")
local Parts = require(Config:WaitForChild("Parts"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local PaintFx = require(Shared:WaitForChild("PaintFx"))
local ItemIcons = require(Shared:WaitForChild("ItemIcons"))
local Kit = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("Kit"))
local State = require(script.Parent:WaitForChild("State"))
local Toast = require(script.Parent:WaitForChild("Toast"))
local CargoUI = require(script.Parent:WaitForChild("CargoUI"))

local TraderUI = {}
local T = Kit.Theme
local win: Frame
local offerList: ScrollingFrame
local sellList: ScrollingFrame
local header: TextLabel
local leaveAt = 0
local armed: string? = nil -- the button waiting for its second tap
local armedAt = 0
local busy = false

local TIER_COLOR = {
	Color3.fromRGB(230, 230, 230),
	Color3.fromRGB(90, 230, 110),
	Color3.fromRGB(80, 160, 255),
	Color3.fromRGB(190, 110, 255),
	Color3.fromRGB(255, 200, 60),
	Color3.fromRGB(255, 70, 70),
}
local GOLD = Color3.fromRGB(255, 200, 70)

local function clear(f: Instance)
	for _, c in f:GetChildren() do
		if c:IsA("GuiObject") then
			c:Destroy()
		end
	end
end

local function hexColor(hex: string): Color3
	local ok, c = pcall(Color3.fromHex, hex)
	return if ok then c else Color3.new(1, 1, 1)
end

-- picture box for one offer
local function picture(o: any, parent: Instance)
	local box = Kit.new("Frame", { Position = UDim2.new(0, 12, 0, 6), Size = UDim2.new(0, 72, 0, 72), BackgroundColor3 = Color3.fromRGB(20, 24, 32), BorderSizePixel = 0, Parent = parent })
	Kit.corner(6).Parent = box
	if o.kind == "blueprint" then
		local part = Parts.byId[o.id]
		if part then
			pcall(CargoUI.partPicture, part, box)
		end
	elseif o.kind == "paint" then
		local sw = Kit.new("Frame", { AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromScale(0.7, 0.7), BackgroundColor3 = hexColor(o.id), BorderSizePixel = 0, Parent = box })
		Kit.corner(36).Parent = sw
		local icon = ItemIcons.get("paint_can")
		if icon then
			Kit.new("ImageLabel", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Image = icon, Parent = box })
		end
	else
		box.BackgroundColor3 = Color3.fromRGB(110, 120, 135)
		local img = PaintFx.patternImage(o.id)
		if img then
			Kit.new("ImageLabel", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Image = img, ImageColor3 = Color3.fromRGB(40, 45, 55), Parent = box })
		else
			Kit.label("Pattern", { Size = UDim2.fromScale(1, 1), TextSize = 13, Parent = box })
		end
	end
end

-- two-tap guard: first tap arms the button, second tap (within 3 s) does it
local function confirm(key: string, b: TextButton, armedText: string, go: () -> ())
	if armed == key and os.clock() - armedAt < 3 then
		armed = nil
		go()
		return
	end
	armed = key
	armedAt = os.clock()
	b.Text = armedText
	b.BackgroundColor3 = Color3.fromRGB(190, 120, 20)
	task.delay(3, function()
		if armed == key then
			armed = nil
			TraderUI.refresh()
		end
	end)
end

local function act(action: string, a: any)
	if busy then
		return
	end
	busy = true
	local ok, msg = Remotes.func("TraderAction"):InvokeServer(action, a)
	busy = false
	Toast.show(msg, if ok then "good" else "bad")
	TraderUI.refresh()
end

function TraderUI.refresh()
	if not win or not win.Visible then
		return
	end
	local info = Remotes.func("TraderAction"):InvokeServer("info")
	if type(info) ~= "table" or not info.here then
		clear(offerList)
		clear(sellList)
		header.Text = "The trader has left. It comes back about every 2 hours."
		return
	end
	leaveAt = os.clock() + (info.leaveIn or 0)
	clear(offerList)
	for i, o in info.offers do
		local row = Kit.panel({ Size = UDim2.new(1, -8, 0, 84), LayoutOrder = i, BackgroundColor3 = T.panel2, Parent = offerList })
		Kit.corner(8).Parent = row
		local part = if o.kind == "blueprint" then Parts.byId[o.id] else nil
		local stripe = if part then TIER_COLOR[math.clamp(part.tier, 1, 6)] else GOLD
		Kit.new("Frame", { Size = UDim2.new(0, 6, 1, 0), BackgroundColor3 = stripe, BorderSizePixel = 0, Parent = row })
		picture(o, row)
		Kit.label(o.name, { Position = UDim2.new(0, 92, 0, 6), Size = UDim2.new(1, -248, 0, 26), Font = T.bold, TextSize = 16, TextWrapped = true, Parent = row })
		local sub = if o.left <= 0 then "Sold out" else (o.left .. " left on this server")
		Kit.label(sub, { Position = UDim2.new(0, 92, 0, 34), Size = UDim2.new(1, -248, 0, 22), TextSize = 13, TextColor3 = if o.left <= 0 then T.dim else stripe, Parent = row })
		local can = not o.owned and not o.bought and o.left > 0 and (info.crystals or 0) >= o.price
		local text = if o.bought then "Bought" elseif o.owned then "Owned" elseif o.left <= 0 then "Sold out" else ("Buy  " .. o.price .. " crystals")
		local b: TextButton
		b = Kit.button(text, {
			Position = UDim2.new(1, -150, 0, 18),
			Size = UDim2.new(0, 140, 0, 48),
			TextSize = 15,
			BackgroundColor3 = if can then Color3.fromRGB(80, 40, 120) else Color3.fromRGB(40, 40, 46),
			Parent = row,
		}, function()
			if not can then
				if not o.owned and not o.bought and o.left > 0 then
					Toast.show("You need " .. o.price .. " crystals.", "bad")
				end
				return
			end
			confirm("buy" .. i, b, "Tap again to buy", function()
				act("buy", i)
			end)
		end)
	end
	local note = "You have " .. (info.crystals or 0) .. " crystals. Crystals only, one of each per player."
	if (info.hidden or 0) > 0 then
		note ..= " Unlock more planets to see " .. info.hidden .. " more offer" .. (if info.hidden == 1 then "" else "s") .. "!"
	end
	Kit.label(note, { Size = UDim2.new(1, -8, 0, 44), TextSize = 13, TextWrapped = true, TextColor3 = T.dim, LayoutOrder = 20, Parent = offerList })

	clear(sellList)
	local total = 0
	for order, it in info.bag or {} do
		total += it.coins
		local row = Kit.new("Frame", { Size = UDim2.new(1, -8, 0, 50), BackgroundTransparency = 1, LayoutOrder = order + 1, Parent = sellList })
		local icon = ItemIcons.get(it.id)
		if icon then
			Kit.new("ImageLabel", { Position = UDim2.new(0, 0, 0, 2), Size = UDim2.new(0, 46, 0, 46), BackgroundTransparency = 1, Image = icon, Parent = row })
		end
		local pay = it.coins .. " coins"
		if (it.crystals or 0) > 0 then
			pay ..= " + " .. it.crystals .. " crystals"
		end
		Kit.label(it.n .. "x " .. it.name .. "  (" .. pay .. ")", { Position = UDim2.new(0, 52, 0, 0), Size = UDim2.new(1, -164, 1, 0), TextSize = 14, TextWrapped = true, Parent = row })
		local b: TextButton
		b = Kit.button("Sell", { Position = UDim2.new(1, -104, 0, 4), Size = UDim2.new(0, 100, 0, 42), BackgroundColor3 = Color3.fromRGB(20, 80, 50), Parent = row }, function()
			confirm("sell" .. it.index, b, "Tap again", function()
				act("sell", it.index)
			end)
		end)
	end
	if total > 0 then
		local b: TextButton
		b = Kit.button("Sell All  " .. total .. " coins", { Size = UDim2.new(1, -8, 0, 48), LayoutOrder = 0, BackgroundColor3 = Color3.fromRGB(20, 100, 60), TextSize = 16, Parent = sellList }, function()
			confirm("sellall", b, "Tap again to sell everything", function()
				act("sell", "all")
			end)
		end)
	else
		Kit.label("Nothing in your bag to sell. Bring loot here: the trader pays more than your station!", { Size = UDim2.new(1, -8, 0, 60), TextSize = 13, TextWrapped = true, TextColor3 = T.dim, Parent = sellList })
	end
end

function TraderUI.open()
	win.Visible = true
	armed = nil
	task.spawn(TraderUI.refresh)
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

function TraderUI.init()
	local gui = Kit.screen("TraderUI", 10)
	local content
	win, content = Kit.window(gui, "Interstellar Trader", UDim2.new(0, 860, 0, 480))
	Kit.label("Rare finds for crystals", { Size = UDim2.new(0.55, -6, 0, 22), Font = T.bold, TextColor3 = GOLD, Parent = content })
	header = Kit.label("", { Position = UDim2.new(0, 0, 0, 22), Size = UDim2.new(0.55, -6, 0, 20), TextSize = 13, TextColor3 = T.dim, Parent = content })
	Kit.label("Sell your loot (better prices!)", { Position = UDim2.new(0.55, 6, 0, 0), Size = UDim2.new(0.45, -6, 0, 22), Font = T.bold, TextColor3 = T.edge, Parent = content })
	offerList = scroller(UDim2.new(0, 0, 0, 46), UDim2.new(0.55, -6, 1, -46), content)
	sellList = scroller(UDim2.new(0.55, 6, 0, 26), UDim2.new(0.45, -6, 1, -26), content)
	local acc = 0
	RunService.Heartbeat:Connect(function(dt: number)
		acc += dt
		if acc >= 1 and win.Visible then
			acc = 0
			local left = math.max(0, math.floor(leaveAt - os.clock()))
			if leaveAt > 0 then
				header.Text = string.format("Leaves in %dm %02ds", left // 60, left % 60)
			end
		end
	end)
	State.changed:Connect(function()
		if win.Visible and not busy then
			task.spawn(TraderUI.refresh)
		end
	end)
end

return TraderUI
