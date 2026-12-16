--!strict
-- Tiny UI toolkit so every window shares one sci-fi look (dark glass + neon edges).
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

local Kit = {}

Kit.Theme = {
	bg = Color3.fromRGB(10, 15, 24),
	panel = Color3.fromRGB(16, 24, 38),
	panel2 = Color3.fromRGB(24, 35, 54),
	edge = Color3.fromRGB(61, 224, 255),
	text = Color3.fromRGB(232, 240, 250),
	dim = Color3.fromRGB(140, 160, 185),
	good = Color3.fromRGB(76, 255, 122),
	warn = Color3.fromRGB(255, 194, 51),
	bad = Color3.fromRGB(255, 77, 109),
	gold = Color3.fromRGB(255, 205, 80),
	crystal = Color3.fromRGB(212, 107, 255),
	font = Enum.Font.GothamMedium,
	bold = Enum.Font.GothamBold,
}
local T = Kit.Theme

function Kit.new(className: string, props: { [string]: any }?, children: { any }?): any
	local inst = Instance.new(className)
	local parent = nil
	if props then
		for k, v in props do
			if k == "Parent" then
				parent = v
			else
				(inst :: any)[k] = v
			end
		end
	end
	if children then
		for _, c in children do
			c.Parent = inst
		end
	end
	if parent then
		inst.Parent = parent
	end
	return inst
end

function Kit.corner(radius: number?): Instance
	return Kit.new("UICorner", { CornerRadius = UDim.new(0, radius or 10) })
end

function Kit.stroke(color: Color3?, thickness: number?, transparency: number?): Instance
	return Kit.new("UIStroke", {
		Color = color or T.edge,
		Thickness = thickness or 1.5,
		Transparency = transparency or 0.4,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	})
end

function Kit.padding(px: number): Instance
	local u = UDim.new(0, px)
	return Kit.new("UIPadding", { PaddingTop = u, PaddingBottom = u, PaddingLeft = u, PaddingRight = u })
end

function Kit.list(dir: Enum.FillDirection?, gap: number?, align: Enum.HorizontalAlignment?): Instance
	return Kit.new("UIListLayout", {
		FillDirection = dir or Enum.FillDirection.Vertical,
		Padding = UDim.new(0, gap or 6),
		SortOrder = Enum.SortOrder.LayoutOrder,
		HorizontalAlignment = align or Enum.HorizontalAlignment.Left,
	})
end

function Kit.panel(props: { [string]: any }): Frame
	local f = Kit.new("Frame", {
		BackgroundColor3 = T.panel,
		BackgroundTransparency = 0.12,
		BorderSizePixel = 0,
	})
	for k, v in props do
		if k ~= "Parent" then
			(f :: any)[k] = v
		end
	end
	Kit.corner(12).Parent = f
	Kit.stroke().Parent = f
	f.Parent = props.Parent
	return f
end

function Kit.label(text: string, props: { [string]: any }?): TextLabel
	local l = Kit.new("TextLabel", {
		Text = text,
		BackgroundTransparency = 1,
		TextColor3 = T.text,
		Font = T.font,
		TextSize = 16,
		TextXAlignment = Enum.TextXAlignment.Left,
		Size = UDim2.new(1, 0, 0, 20),
	})
	if props then
		for k, v in props do
			if k ~= "Parent" then
				(l :: any)[k] = v
			end
		end
		l.Parent = props.Parent
	end
	return l
end

function Kit.button(text: string, props: { [string]: any }?, onClick: (() -> ())?): TextButton
	local color = (props and props.BackgroundColor3) or T.panel2
	local b = Kit.new("TextButton", {
		Text = text,
		AutoButtonColor = false,
		BackgroundColor3 = color,
		BorderSizePixel = 0,
		TextColor3 = T.text,
		Font = T.bold,
		TextSize = 15,
		Size = UDim2.new(0, 120, 0, 34),
	})
	if props then
		for k, v in props do
			if k ~= "Parent" then
				(b :: any)[k] = v
			end
		end
	end
	Kit.corner(8).Parent = b
	local stroke = Kit.stroke(T.edge, 1, 0.6) :: UIStroke
	stroke.Parent = b
	b.MouseEnter:Connect(function()
		stroke.Transparency = 0.05
	end)
	b.MouseLeave:Connect(function()
		stroke.Transparency = 0.6
	end)
	if onClick then
		b.Activated:Connect(onClick)
	end
	if props then
		b.Parent = props.Parent
	end
	return b
end

-- Paint bucket button (Ryan, Dec 16: one look everywhere you paint, no words to spill out).
-- Drawn from frames; setColor(c) tints the paint to what you're wearing now.
function Kit.paintBucket(props: { [string]: any }, onClick: () -> ()): (TextButton, (Color3) -> ())
	local b = Kit.button("", props, onClick)
	b.BackgroundColor3 = Color3.fromRGB(30, 50, 70)
	-- the game's own Paint Can icon (Ryan, Dec 16: the drawn one looked like a lock)
	local okIcon, img = pcall(function()
		local ItemIcons = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("ItemIcons")) :: any
		return ItemIcons.get("paint_can")
	end)
	if okIcon and type(img) == "string" and img ~= "" then
		Kit.new("ImageLabel", {
			Size = UDim2.fromScale(0.84, 0.84),
			Position = UDim2.fromScale(0.08, 0.08),
			BackgroundTransparency = 1,
			ScaleType = Enum.ScaleType.Fit,
			Image = img,
			Parent = b,
		})
		local stroke = b:FindFirstChildOfClass("UIStroke")
		return b, function(c: Color3)
			if stroke then
				stroke.Color = c -- the rim shows the color you're wearing
				stroke.Thickness = 3
				stroke.Transparency = 0
			end
		end
	end
	local function bit(size: UDim2, pos: UDim2, color: Color3, z: number, round: number?): Frame
		local f = Kit.new("Frame", { Size = size, Position = pos, BackgroundColor3 = color, BorderSizePixel = 0, ZIndex = z, Parent = b })
		Kit.new("UICorner", { CornerRadius = UDim.new(round or 0.2, 0), Parent = f })
		return f
	end
	local handle = Kit.new("Frame", { Size = UDim2.fromScale(0.42, 0.42), Position = UDim2.fromScale(0.29, 0.14), BackgroundTransparency = 1, ZIndex = 2, Parent = b })
	Kit.new("UICorner", { CornerRadius = UDim.new(0.5, 0), Parent = handle })
	Kit.new("UIStroke", { Thickness = 3, Color = Color3.fromRGB(200, 210, 222), Parent = handle })
	bit(UDim2.fromScale(0.5, 0.42), UDim2.fromScale(0.25, 0.42), Color3.fromRGB(215, 222, 232), 3, 0.15) -- can
	bit(UDim2.fromScale(0.58, 0.08), UDim2.fromScale(0.21, 0.38), Color3.fromRGB(150, 160, 175), 4, 0.5) -- rim
	local paint = {
		bit(UDim2.fromScale(0.5, 0.12), UDim2.fromScale(0.25, 0.45), T.good, 4, 0.1), -- paint band
		bit(UDim2.fromScale(0.12, 0.26), UDim2.fromScale(0.25, 0.5), T.good, 5, 0.5), -- drip
		bit(UDim2.fromScale(0.36, 0.08), UDim2.fromScale(0.32, 0.86), T.good, 2, 0.5), -- puddle
	}
	local function setColor(c: Color3)
		for _, f in paint do
			f.BackgroundColor3 = c
		end
	end
	return b, setColor
end

export type Bar = { frame: Frame, set: (fill: number, color: Color3, text: string) -> () }

-- A labeled meter, e.g. the Speed and Power bars in the ship builder.
function Kit.bar(title: string, parent: Instance, order: number?): Bar
	local frame = Kit.new("Frame", { Size = UDim2.new(1, 0, 0, 44), BackgroundTransparency = 1, LayoutOrder = order or 0, Parent = parent })
	local label = Kit.label(title, { Size = UDim2.new(1, 0, 0, 18), Font = T.bold, TextSize = 14, Parent = frame })
	local track = Kit.new("Frame", {
		Size = UDim2.new(1, 0, 0, 16),
		Position = UDim2.new(0, 0, 0, 22),
		BackgroundColor3 = Color3.fromRGB(6, 9, 15),
		BorderSizePixel = 0,
		Parent = frame,
	}, { Kit.corner(8) })
	local fill = Kit.new("Frame", { Size = UDim2.new(0, 0, 1, 0), BorderSizePixel = 0, BackgroundColor3 = T.good, Parent = track }, { Kit.corner(8) })
	return {
		frame = frame,
		set = function(f: number, color: Color3, text: string)
			fill.Size = UDim2.new(math.clamp(f, 0, 1), 0, 1, 0)
			fill.BackgroundColor3 = color
			label.Text = title .. ": " .. text
			label.TextColor3 = color
		end,
	}
end

-- Text never spills out of its box: every label and button in a Kit screen shrinks its
-- text to fit (never bigger than the TextSize it was given). Phones with a larger
-- "text size" setting were blowing text past buttons (Ryan's phone check, Dec 16).
-- Set the attribute NoFit on a label to opt out; auto-sized labels are left alone.
local function fitOne(o: Instance)
	if not (o:IsA("TextLabel") or o:IsA("TextButton")) then
		return
	end
	local t = o :: any
	if t.TextScaled or t:GetAttribute("NoFit") or t.AutomaticSize ~= Enum.AutomaticSize.None then
		return
	end
	local c = Instance.new("UITextSizeConstraint")
	c.MaxTextSize = math.max(1, t.TextSize)
	c.MinTextSize = math.min(8, c.MaxTextSize)
	c.Parent = t
	t.TextScaled = true
	pcall(function()
		t:GetPropertyChangedSignal("TextSize"):Connect(function()
			c.MaxTextSize = math.max(1, t.TextSize)
			c.MinTextSize = math.min(8, c.MaxTextSize)
		end)
	end)
end

function Kit.fitText(root: Instance)
	for _, d in root:GetDescendants() do
		fitOne(d)
	end
	pcall(function()
		root.DescendantAdded:Connect(fitOne)
	end)
end

-- Is a big window (or the Ship Builder) open? Corner buttons hide while one is,
-- so nothing sits on top of it.
function Kit.anyWindowOpen(): boolean
	for _, w in (Kit :: any)._windows or {} do
		if w.Visible then
			return true
		end
	end
	local pg = Players.LocalPlayer:FindFirstChild("PlayerGui")
	local b = pg and pg:FindFirstChild("Builder")
	return b ~= nil and b:IsA("ScreenGui") and b.Enabled
end

-- A ScreenGui that survives respawns.
function Kit.screen(name: string, order: number?): ScreenGui
	local player = Players.LocalPlayer
	local gui = Kit.new("ScreenGui", {
		Name = name,
		ResetOnSpawn = false,
		IgnoreGuiInset = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = order or 0,
	})
	local playerGui = player:WaitForChild("PlayerGui")
	gui.Parent = playerGui
	Kit.fitText(gui)
	-- scale every window to the screen so phones and tablets fit
	local scale = Instance.new("UIScale")
	scale.Parent = gui
	local function fit()
		local cam = workspace.CurrentCamera
		local vp = if cam then cam.ViewportSize else Vector2.new(1280, 760)
		local base = if UserInputService.TouchEnabled then Vector2.new(1000, 560) else Vector2.new(1280, 760)
		scale.Scale = math.clamp(math.min(vp.X / base.X, vp.Y / base.Y), 0.55, 1)
	end
	pcall(fit)
	pcall(function()
		workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(fit)
	end)
	-- if the PlayerGui gets cleared on respawn, put it back
	gui.AncestryChanged:Connect(function()
		if gui.Parent == nil then
			task.defer(function()
				if gui.Parent == nil then
					gui.Parent = playerGui
				end
			end)
		end
	end)
	return gui
end

-- Only one big window at a time: opening one closes the others (they all sit in the
-- middle of the screen and would overlap).
local windows: { Frame } = {}
Kit._windows = windows

-- Window with a title bar and a close button. Returns the frame and its content area.
function Kit.window(gui: ScreenGui, title: string, size: UDim2, onClose: (() -> ())?): (Frame, Frame)
	local win = Kit.panel({
		BackgroundTransparency = 0.02, -- solid, so banners and labels behind don't show through
		Size = size,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Visible = false,
		Parent = gui,
	})
	Kit.label(title, {
		Size = UDim2.new(1, -60, 0, 36),
		Position = UDim2.new(0, 16, 0, 6),
		Font = T.bold,
		TextSize = 20,
		TextColor3 = T.edge,
		Parent = win,
	})
	Kit.button("X", {
		Size = UDim2.new(0, 32, 0, 32),
		Position = UDim2.new(1, -42, 0, 8),
		BackgroundColor3 = Color3.fromRGB(60, 24, 34),
		Parent = win,
	}, function()
		win.Visible = false
		if onClose then
			onClose()
		end
	end)
	table.insert(windows, win)
	-- shrink to fit small (phone) screens, never grow (Ryan's phone check, Dec 14)
	pcall(function()
		local scale = Instance.new("UIScale")
		scale.Parent = win
		local function fit()
			local cam = workspace.CurrentCamera
			local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
			if vp.X < 10 or vp.Y < 10 then
				return
			end
			local w, h = size.X.Offset + size.X.Scale * vp.X, size.Y.Offset + size.Y.Scale * vp.Y
			scale.Scale = math.min(1, (vp.X - 40) / math.max(w, 1), (vp.Y - 70) / math.max(h, 1))
		end
		fit()
		local cam = workspace.CurrentCamera
		if cam then
			cam:GetPropertyChangedSignal("ViewportSize"):Connect(fit)
		end
	end)
	pcall(function()
		win:GetPropertyChangedSignal("Visible"):Connect(function()
			if win.Visible then
				for _, other in windows do
					if other ~= win and other.Visible then
						other.Visible = false
					end
				end
			end
		end)
	end)
	local content = Kit.new("Frame", {
		Size = UDim2.new(1, -24, 1, -56),
		Position = UDim2.new(0, 12, 0, 46),
		BackgroundTransparency = 1,
		Parent = win,
	})
	return win, content
end

return Kit
