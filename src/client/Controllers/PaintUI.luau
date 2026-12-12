--!strict
-- Pick your station's colors. Basic paints are free; rarer paints come later from loot.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local StationConfig = require(Shared:WaitForChild("Config"):WaitForChild("Station"))
local Util = require(Shared:WaitForChild("Util"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local Kit = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("Kit"))
local State = require(script.Parent:WaitForChild("State"))
local Toast = require(script.Parent:WaitForChild("Toast"))

local PaintUI = {}
local win: Frame
local rows: { [string]: Frame } = {}
local T = Kit.Theme

local function refresh()
	local d = State.data()
	if not d then
		return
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

function PaintUI.toggle()
	win.Visible = not win.Visible
	refresh()
end

function PaintUI.init()
	local gui = Kit.screen("Paint", 10)
	local content
	win, content = Kit.window(gui, "Paint Your Station", UDim2.new(0, 440, 0, 300))
	Kit.list(Enum.FillDirection.Vertical, 6).Parent = content
	local titles = { main = "Main color", accent = "Accent color", light = "Lights" }
	for i, slot in { "main", "accent", "light" } do
		Kit.label(titles[slot], { Font = T.bold, TextColor3 = T.dim, LayoutOrder = i * 2 - 1, Parent = content })
		local row = Kit.new("Frame", { Size = UDim2.new(1, 0, 0, 44), BackgroundTransparency = 1, LayoutOrder = i * 2, Parent = content }, {
			Kit.list(Enum.FillDirection.Horizontal, 8),
		})
		rows[slot] = row
		for _, hex in StationConfig.PAINTS[slot] do
			local b = Kit.button("", { Size = UDim2.new(0, 52, 0, 40), BackgroundColor3 = Util.color(hex), Parent = row }, function()
				local ok, msg = Remotes.func("SetStationPaint"):InvokeServer(slot, hex)
				Toast.show(msg, if ok then "good" else "bad")
			end)
			b:SetAttribute("Hex", hex)
		end
	end
	State.changed:Connect(refresh)
end

return PaintUI
