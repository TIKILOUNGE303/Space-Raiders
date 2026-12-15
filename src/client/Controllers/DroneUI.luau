--!strict
-- Drone Bay window (Ryan, Dec 14): the Cargo Drone console at the hangar opens this. Unload
-- your ship, upgrade the Cargo Drone, build/upgrade the Farm Drone and turn auto-sell on/off.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")
local Remotes = require(Shared:WaitForChild("Remotes"))
local Game = require(Config:WaitForChild("Game"))
local Kit = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("Kit"))
local State = require(script.Parent:WaitForChild("State"))
local Toast = require(script.Parent:WaitForChild("Toast"))
local Picture = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("Picture"))

local DroneUI = {}
local T = Kit.Theme
local B = Game.BaseDrones
local win: Frame
local body: Frame

local GREEN = Color3.fromRGB(40, 140, 80)
type Btn = { text: string, action: string, color: Color3? }

local function act(action: string)
	local ok, msg = Remotes.func("DroneAction"):InvokeServer(action)
	Toast.show(msg, if ok then "good" else "bad")
	if action == "unload" and ok then
		win.Visible = false
	end
	task.delay(0.3, DroneUI.refresh)
end

local function card(order: number, title: string, lines: { string }, buttons: { Btn }, pic: { names: { string }, glow: Color3, label: string }?)
	local c = Kit.panel({ Size = UDim2.new(1, 0, 0, 150), LayoutOrder = order, Parent = body })
	Kit.padding(10).Parent = c
	if pic then
		Picture.tile(pic.names, c, { size = 96, position = UDim2.new(1, -96, 0, 4), glow = pic.glow, label = pic.label, yaw = math.pi })
	end
	Kit.label(title, { Size = UDim2.new(1, 0, 0, 26), Font = T.bold, TextSize = 20, TextScaled = false, TextXAlignment = Enum.TextXAlignment.Left, Parent = c })
	for i, l in lines do
		Kit.label(l, {
			Size = UDim2.new(1, 0, 0, 20),
			Position = UDim2.new(0, 0, 0, 6 + 22 * i),
			TextSize = 15,
			TextScaled = false,
			TextColor3 = T.dim,
			TextXAlignment = Enum.TextXAlignment.Left,
			Parent = c,
		})
	end
	for i, b in buttons do
		Kit.button(b.text, {
			Size = UDim2.new(0, 220, 0, 40),
			Position = UDim2.new(0, (i - 1) * 232, 1, -42),
			BackgroundColor3 = b.color or T.panel2,
			Parent = c,
		}, function()
			act(b.action)
		end).Parent = c
	end
end

function DroneUI.refresh()
	for _, c in body:GetChildren() do
		if c:IsA("GuiObject") then
			c:Destroy()
		end
	end
	local p = State.profile
	if not p then
		return
	end
	local data = p.data
	local bots = data.bots or { cargo = 1, farm = 0 }
	local cargo = math.clamp(bots.cargo or 1, 1, #B.cargo.squares)
	local farm = math.clamp(bots.farm or 0, 0, #B.farm.plants)
	-- Cargo Drone
	local cBtns: { Btn } = { { text = "Unload Ship", action = "unload", color = GREEN } }
	local nextCost = B.cargo.cost[cargo + 1]
	table.insert(cBtns, { text = if nextCost then "Upgrade (" .. nextCost .. " coins)" else "Max level", action = "upgradeCargo" })
	card(1, "Cargo Drone   Level " .. cargo, {
		"Carries " .. B.cargo.squares[cargo] .. " squares per trip from your parked ship.",
		if nextCost then "Next level: " .. B.cargo.squares[cargo + 1] .. " squares per trip." else "Fastest drone there is!",
	}, cBtns, { names = { "Drone_Cargo_T" .. cargo, "Drone_Guardian_T1" }, glow = Color3.fromRGB(255, 205, 80), label = "Cargo Drone" })
	-- Farm Drone
	local fBtns: { Btn } = {}
	local fCost = B.farm.cost[farm + 1]
	if farm == 0 then
		table.insert(fBtns, { text = "Build (" .. fCost .. " coins)", action = "upgradeFarm", color = GREEN })
		card(2, "Farm Drone   Not built", {
			"Picks ripe plants on its own and takes them to your Storage Bay.",
			"Needs a Farm. Waters your plants too!",
		}, fBtns, { names = { "Drone_Farm_T1", "Drone_Guardian_T1" }, glow = Color3.fromRGB(120, 230, 120), label = "Farm Drone" })
	else
		table.insert(fBtns, { text = if fCost then "Upgrade (" .. fCost .. " coins)" else "Max level", action = "upgradeFarm" })
		if farm >= B.farm.autoSellLevel then
			table.insert(fBtns, { text = if bots.autoSell then "Auto-sell: ON" else "Auto-sell: OFF", action = "autoSell", color = if bots.autoSell then GREEN else nil })
		end
		card(2, "Farm Drone   Level " .. farm, {
			"Picks up to " .. B.farm.plants[farm] .. " ripe plants every " .. B.farm.every[farm] .. " seconds.",
			if farm >= B.farm.autoSellLevel then "Can sell plants for you (auto-sell)." else "Level " .. B.farm.autoSellLevel .. " can sell plants for you.",
		}, fBtns, { names = { "Drone_Farm_T" .. farm, "Drone_Guardian_T1" }, glow = Color3.fromRGB(120, 230, 120), label = "Farm Drone" })
	end
	-- Scout Guards (up to 3, all level 1)
	local guards = math.clamp(bots.guards or 0, 0, B.guard.max)
	local gCost = B.guard.cost[guards + 1]
	card(3, "Scout Guards   " .. guards .. " of " .. B.guard.max, {
		"Fly round your base and shoot raiders who land on it.",
		if gCost then "Each one is a level 1 scout drone." else "All your Scout Guards are on patrol!",
	}, { { text = if gCost then "Add one (" .. gCost .. " coins)" else "All built", action = "buyGuard", color = if gCost then GREEN else nil } },
	{ names = { "Drone_Guardian_T1" }, glow = Color3.fromRGB(80, 200, 255), label = "Scout Guard" })
end

function DroneUI.open()
	win.Visible = true
	DroneUI.refresh()
end

function DroneUI.init()
	local gui = Kit.screen("DroneBay", 11)
	local inner
	win, inner = Kit.window(gui, "Drone Bay", UDim2.new(0, 520, 0, 540))
	-- scrolls on small screens (three drone cards)
	body = Kit.new("ScrollingFrame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 6,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(0, 0, 0, 0),
		Parent = inner,
	}) :: any
	Kit.list(Enum.FillDirection.Vertical, 10).Parent = body
	State.changed:Connect(function()
		if win.Visible then
			DroneUI.refresh()
		end
	end)
end

DroneUI._body = function(): Frame
	return body
end

return DroneUI
