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

local StationUI = {}
local T = Kit.Theme
local win: Frame
local list: ScrollingFrame

local function act(action: string, id: string)
	local ok, msg = Remotes.func("StationAction"):InvokeServer(action, id)
	Toast.show(msg, if ok then "good" else "bad")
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
		local def = StationConfig.MODULES[id]
		local tier = StationConfig.tier(d.station, id)
		local row = Kit.panel({ Size = UDim2.new(1, -8, 0, 96), LayoutOrder = i, BackgroundColor3 = T.panel2, Parent = list })
		Kit.corner(10).Parent = row
		Kit.label(def.name, { Position = UDim2.new(0, 12, 0, 8), Size = UDim2.new(0.5, 0, 0, 22), Font = T.bold, TextSize = 18, TextColor3 = T.edge, Parent = row })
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
		Kit.label(now .. nextText, { Position = UDim2.new(0, 12, 0, 32), Size = UDim2.new(1, -24, 0, 18), TextSize = 13, TextColor3 = T.dim, TextWrapped = true, Parent = row })
		local buttons = Kit.new("Frame", { Position = UDim2.new(0, 12, 0, 54), Size = UDim2.new(1, -24, 0, 36), BackgroundTransparency = 1, Parent = row }, {
			Kit.list(Enum.FillDirection.Horizontal, 8),
		})
		local ok, cost, why = StationConfig.nextStep(d.station, id, d.level)
		if tier < def.maxTier then
			local label = if ok then (if tier == 0 then "Build" else "Upgrade") .. "  " .. Util.formatNumber(cost) .. " coins" else why
			Kit.button(label, {
				Size = UDim2.new(0, 230, 0, 36),
				LayoutOrder = 1,
				BackgroundColor3 = if ok and d.coins >= cost then Color3.fromRGB(20, 80, 50) else Color3.fromRGB(50, 40, 40),
				Parent = buttons,
			}, function()
				act("upgrade", id)
			end)
		end
		if tier > 0 and def.snap then
			Kit.button("Move", { Size = UDim2.new(0, 90, 0, 36), LayoutOrder = 2, Parent = buttons }, function()
				act("move", id)
			end)
		end
		if tier > 0 and def.designs > 1 then
			Kit.button("Change Look", { Size = UDim2.new(0, 130, 0, 36), LayoutOrder = 3, Parent = buttons }, function()
				act("style", id)
			end)
		end
	end
end

function StationUI.open()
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
	Kit.label("The Command Center's tier is the highest any other module can reach.", { Size = UDim2.new(1, 0, 0, 20), TextSize = 13, TextColor3 = T.dim, Parent = content })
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
	State.changed:Connect(refresh)
end

return StationUI
