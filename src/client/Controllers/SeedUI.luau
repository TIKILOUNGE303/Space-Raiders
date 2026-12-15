--!strict
-- "Which seed?" window: opens when you tap an empty farm plot and have more than one kind of
-- seed (Ryan, Dec 15). One big button per seed kind.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Items = require(Shared:WaitForChild("Config"):WaitForChild("Items"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local ItemIcons = require(Shared:WaitForChild("ItemIcons"))
local Kit = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("Kit"))
local Toast = require(script.Parent:WaitForChild("Toast"))

local SeedUI = {}
local T = Kit.Theme
local win: Frame
local list: ScrollingFrame
local openedAt: Vector3? = nil

local function hrpPos(): Vector3?
	local char = Players.LocalPlayer.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	return if hrp then hrp.Position else nil
end

function SeedUI.open(arg: any)
	if type(arg) ~= "table" or type(arg.kinds) ~= "table" then
		return
	end
	for _, c in list:GetChildren() do
		if c:IsA("Frame") then
			c:Destroy()
		end
	end
	for i, k in arg.kinds do
		local def = Items.byId[k.id]
		local name = if def then def.name else k.id
		local row = Kit.new("Frame", {
			Size = UDim2.new(1, -8, 0, 64),
			BackgroundColor3 = T.panel,
			BackgroundTransparency = 0.2,
			BorderSizePixel = 0,
			LayoutOrder = i,
			Parent = list,
		}, { Kit.corner(8) })
		local icon = ItemIcons.get(k.id)
		if icon then
			Kit.new("ImageLabel", { Image = icon, Size = UDim2.new(0, 52, 0, 52), Position = UDim2.new(0, 6, 0, 6), BackgroundTransparency = 1, Parent = row })
		end
		Kit.label(name, { Position = UDim2.new(0, 66, 0, 8), Size = UDim2.new(0.6, -60, 0, 24), Font = T.bold, TextSize = 18, Parent = row })
		Kit.label("You have " .. tostring(k.n), { Position = UDim2.new(0, 66, 0, 34), Size = UDim2.new(0.6, -60, 0, 20), TextSize = 14, TextColor3 = T.dim, Parent = row })
		Kit.button("Plant", {
			Size = UDim2.new(0.3, 0, 0, 48),
			Position = UDim2.new(0.68, 0, 0, 8),
			TextSize = 18,
			BackgroundColor3 = Color3.fromRGB(40, 150, 70),
			Parent = row,
		}, function()
			local ok, msg = Remotes.func("PlantSeed"):InvokeServer(arg.plot, k.id)
			if not ok then
				Toast.show(msg or "Can't plant that.", "bad")
			end
			win.Visible = false
		end)
	end
	openedAt = hrpPos()
	win.Visible = true
end

function SeedUI.isOpen(): boolean
	return (win :: Frame?) ~= nil and win.Visible
end

function SeedUI.init()
	local gui = Kit.screen("SeedPicker", 10)
	local content
	win, content = Kit.window(gui, "Plant a Seed", UDim2.new(0, 380, 0, 360))
	Kit.new("UISizeConstraint", { MaxSize = Vector2.new(380, 360) }).Parent = win
	win.Size = UDim2.new(0.9, 0, 0.75, 0)
	Kit.label("Pick which seed to plant here.", { Size = UDim2.new(1, 0, 0, 20), TextColor3 = T.dim, TextSize = 14, Parent = content })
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
	-- closes when you walk away from the plot
	local acc = 0
	game:GetService("RunService").Heartbeat:Connect(function(dt: number)
		acc += dt
		if acc < 0.5 then
			return
		end
		acc = 0
		local here = hrpPos()
		if win.Visible and openedAt and here and (here - (openedAt :: Vector3)).Magnitude > 16 then
			win.Visible = false
		end
	end)
end

return SeedUI
