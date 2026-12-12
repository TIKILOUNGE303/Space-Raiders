--!strict
-- "Missing materials" window: when you try to build a ship and are short on materials, the
-- server sends a quote and this offers to buy them from the market (2x the sell price,
-- limited supply per server), then builds and launches the ship.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = require(Shared:WaitForChild("Remotes"))
local Kit = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("Kit"))
local Toast = require(script.Parent:WaitForChild("Toast"))

local BuyMaterialsUI = {}
local T = Kit.Theme
local win: Frame
local content: Frame
local offer: any = nil

local function clear()
	for _, c in content:GetChildren() do
		if not c:IsA("UIListLayout") then
			c:Destroy()
		end
	end
end

local function draw()
	clear()
	local q = offer and offer.quote
	if not q then
		return
	end
	Kit.label("You need more materials to build this ship. Buy them from the market?", { Size = UDim2.new(1, 0, 0, 40), TextWrapped = true, TextSize = 15, LayoutOrder = 1, Parent = content })
	for i, it in q.items do
		local stockText = if it.stock >= it.n then it.stock .. " in stock" else "only " .. it.stock .. " in stock"
		Kit.label(string.format("%d %s  -  %d coins  (%s)", it.n, it.name, it.price, stockText), {
			Size = UDim2.new(1, 0, 0, 26),
			TextSize = 15,
			TextColor3 = if it.stock >= it.n then T.text else T.warn,
			LayoutOrder = 1 + i,
			Parent = content,
		})
	end
	local coins = offer.coins or 0
	local canBuy = q.ok and coins >= q.total
	local why = if not q.ok then (q.why or "Not for sale right now.") elseif coins < q.total then "You have " .. coins .. " coins. You need " .. q.total .. "." else "You have " .. coins .. " coins."
	Kit.label(why, { Size = UDim2.new(1, 0, 0, 24), TextSize = 13, TextColor3 = if canBuy then T.dim else T.warn, LayoutOrder = 50, Parent = content })
	local row = Kit.new("Frame", { Size = UDim2.new(1, 0, 0, 56), BackgroundTransparency = 1, LayoutOrder = 60, Parent = content }, { Kit.list(Enum.FillDirection.Horizontal, 10) })
	Kit.button(if canBuy then "Buy for " .. q.total .. " coins and Launch" else "Can't buy", {
		Size = UDim2.new(0.62, 0, 1, 0),
		TextSize = 17,
		BackgroundColor3 = if canBuy then Color3.fromRGB(20, 100, 50) else Color3.fromRGB(60, 60, 70),
		LayoutOrder = 1,
		Parent = row,
	}, function()
		if not canBuy or not offer then
			return
		end
		local ok, msg = Remotes.func("LaunchShip"):InvokeServer(offer.slot, true)
		Toast.show(msg, if ok then "good" else "bad")
		if ok then
			win.Visible = false
		end
	end)
	Kit.button("Not now", { Size = UDim2.new(0.35, 0, 1, 0), TextSize = 17, LayoutOrder = 2, Parent = row }, function()
		win.Visible = false
	end)
end

function BuyMaterialsUI.show(o: any)
	offer = o
	win.Visible = true
	draw()
end

function BuyMaterialsUI.init()
	local gui = Kit.screen("BuyMaterials", 12)
	local inner
	win, inner = Kit.window(gui, "Missing Materials", UDim2.new(0, 460, 0, 380))
	content = Kit.new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Parent = inner }, { Kit.list(Enum.FillDirection.Vertical, 6) }) :: any
	Remotes.event("OfferMaterials").OnClientEvent:Connect(function(o: any)
		if type(o) == "table" then
			BuyMaterialsUI.show(o)
		end
	end)
end

BuyMaterialsUI._content = function(): Frame
	return content
end

return BuyMaterialsUI
