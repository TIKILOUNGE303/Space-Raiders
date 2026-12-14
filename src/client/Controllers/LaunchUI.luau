--!strict
-- Launch picker (Ryan, Dec 14): the LAUNCH console shows every saved ship with a small 3D
-- preview, plus the free Starter Skiff. Tap one to launch it.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")
local Remotes = require(Shared:WaitForChild("Remotes"))
local Parts = require(Config:WaitForChild("Parts"))
local ShipAssembler = require(Shared:WaitForChild("ShipAssembler"))
local Kit = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("Kit"))
local State = require(script.Parent:WaitForChild("State"))
local Toast = require(script.Parent:WaitForChild("Toast"))

local LaunchUI = {}
local T = Kit.Theme
local win: Frame
local list: ScrollingFrame

-- A little turned 3D picture of a whole ship.
local function preview(design: any, parent: GuiObject)
	local vp = Instance.new("ViewportFrame")
	vp.Size = UDim2.new(1, -8, 1, -8)
	vp.Position = UDim2.new(0, 4, 0, 4)
	vp.BackgroundTransparency = 1
	vp.Ambient = Color3.fromRGB(170, 175, 190)
	vp.LightColor = Color3.new(1, 1, 1)
	vp.LightDirection = Vector3.new(-1, -2, -1)
	vp.Active = false
	vp.Parent = parent
	local ok = pcall(function()
		local model = ShipAssembler.assemble(design, CFrame.new())
		for _, d in model:GetDescendants() do
			if d:IsA("BasePart") then
				d.Anchored = true
			end
		end
		model.Parent = vp
		local cf, size = model:GetBoundingBox()
		local dist = math.max(size.X, size.Y, size.Z) * 1.3 + 4
		local cam = Instance.new("Camera")
		cam.FieldOfView = 40
		cam.CFrame = CFrame.lookAt(cf.Position + Vector3.new(1, 0.7, -1).Unit * dist, cf.Position)
		cam.Parent = vp
		vp.CurrentCamera = cam
	end)
	if not ok then
		vp:Destroy()
	end
end

local function card(order: number, title: string, design: any, slot: number, current: boolean)
	local c = Kit.new("TextButton", {
		Text = "",
		AutoButtonColor = true,
		BackgroundColor3 = if current then Color3.fromRGB(24, 60, 44) else T.panel2,
		BorderSizePixel = 0,
		LayoutOrder = order,
		Parent = list,
	}, { Kit.corner(10), Kit.stroke(if current then Color3.fromRGB(76, 255, 122) else T.edge, if current then 2.5 else 1, 0.2) })
	local pic = Kit.new("Frame", { Size = UDim2.new(1, 0, 1, -56), BackgroundTransparency = 1, Parent = c })
	preview(design, pic)
	Kit.label(title, {
		Size = UDim2.new(1, -12, 0, 22),
		Position = UDim2.new(0, 6, 1, -54),
		Font = T.bold,
		TextSize = 15,
		TextScaled = false,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Parent = c,
	})
	Kit.label("LAUNCH", {
		Size = UDim2.new(1, -12, 0, 26),
		Position = UDim2.new(0, 6, 1, -30),
		Font = T.bold,
		TextSize = 16,
		TextColor3 = Color3.fromRGB(76, 255, 122),
		Parent = c,
	})
	c.Activated:Connect(function()
		win.Visible = false
		local ok, msg = Remotes.func("LaunchShip"):InvokeServer(slot)
		Toast.show(msg, if ok then "good" else "bad")
	end)
end

function LaunchUI.refresh()
	for _, c in list:GetChildren() do
		if c:IsA("GuiObject") then
			c:Destroy()
		end
	end
	local p = State.profile
	if not p then
		return
	end
	local active = p.data.activeDesign or 1
	local n = 0
	for i = 1, p.designSlots or 1 do
		local d = p.data.designs[i]
		if d and d.parts and #d.parts > 0 then
			n += 1
			card(i, (d.name or "Ship") .. "  (slot " .. i .. ")", d, i, i == active)
		end
	end
	card(100, "Starter Skiff (free)", Parts.starterDesign(), 0, active == 0)
	if n == 0 then
		Kit.label("Build and save a ship at the Ship Builder to see it here.", { Size = UDim2.new(0, 200, 0, 60), TextWrapped = true, TextSize = 13, TextColor3 = T.dim, LayoutOrder = 101, Parent = list })
	end
end

function LaunchUI.open()
	win.Visible = true
	LaunchUI.refresh()
end

function LaunchUI.init()
	local gui = Kit.screen("LaunchPicker", 11)
	local inner
	win, inner = Kit.window(gui, "Pick a Ship to Launch", UDim2.new(0, 640, 0, 400))
	list = Kit.new("ScrollingFrame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 8,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
		Parent = inner,
	}) :: any
	local grid = Instance.new("UIGridLayout")
	grid.CellSize = UDim2.new(0, 190, 0, 170)
	grid.CellPadding = UDim2.new(0, 10, 0, 10)
	grid.SortOrder = Enum.SortOrder.LayoutOrder
	grid.Parent = list
end

LaunchUI._list = function(): ScrollingFrame
	return list
end

return LaunchUI
