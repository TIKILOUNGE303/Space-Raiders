--!strict
-- First-time guide for new players (ages 8+): one short step at a time in a banner under
-- the compass. Steps: build the Hangar, build the Storage Bay, launch your ship, open a loot
-- box, bring the loot home to your Storage. Players who already know the game never see it.
local Kit = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("Kit"))
local State = require(script.Parent:WaitForChild("State"))
local T = Kit.Theme

local Guide = {}

Guide.STEPS = {
	{ key = "hangar", text = "Walk onto a glowing green pad. Build your Hangar!" },
	{ key = "storage", text = "Walk onto another green pad. Build your Storage Bay!" },
	{ key = "launched", text = "Go to your Hangar. Use the LAUNCH console to fly your ship!" },
	{ key = "looted", text = "Fly to a place on your compass. Open a loot box!" },
	{ key = "stored", text = "Fly home. Put your loot in your Storage Bay!" },
}

local gui: ScreenGui
local banner: Frame
local stepLabel: TextLabel
local textLabel: TextLabel
local hidden = false
local doneAtStart: boolean? = nil
local cheerUntil = 0

local function hasModule(st: any, id: string): boolean
	for _, m in (st and st.modules or {}) :: { any } do
		if m.id == id then
			return true
		end
	end
	return false
end

-- Which step the player is on (1-5), 0 = all done. Exposed for tests.
function Guide.currentStep(d: any): number
	if not d then
		return 0
	end
	local tut = d.tut or {}
	if tut.done then
		return 0
	end
	for i, s in Guide.STEPS do
		local done = if s.key == "hangar" or s.key == "storage" then hasModule(d.station, s.key) else tut[s.key] == true
		if not done then
			return i
		end
	end
	return 0
end

-- Ryan (Dec 15): the step box covered window title bars, so it hides while a window is open.
local function windowOpen(): boolean
	for _, w in (Kit :: any)._windows or {} do
		if w.Visible then
			return true
		end
	end
	-- the Ship Builder is its own full screen, not a Kit window
	local pg = game:GetService("Players").LocalPlayer:FindFirstChild("PlayerGui")
	local b = pg and pg:FindFirstChild("Builder")
	return b ~= nil and (b :: ScreenGui).Enabled
end

local function refresh()
	local d = State.data()
	if not d then
		banner.Visible = false
		return
	end
	local step = Guide.currentStep(d)
	if doneAtStart == nil then
		doneAtStart = step == 0
	end
	if step == 0 then
		if not doneAtStart and cheerUntil == 0 then
			cheerUntil = os.clock() + 12
		end
		if os.clock() < cheerUntil then
			stepLabel.Text = "ALL DONE!"
			textLabel.Text = "Great job, pilot! Upgrade your base on the yellow pads."
			banner.Visible = not hidden and not windowOpen()
		else
			banner.Visible = false
		end
		return
	end
	stepLabel.Text = "STEP " .. step .. " OF " .. #Guide.STEPS
	textLabel.Text = Guide.STEPS[step].text
	banner.Visible = not hidden and not windowOpen()
end

function Guide.init()
	gui = Kit.screen("Guide", 3)
	gui.IgnoreGuiInset = true -- right under the compass (Ryan, Dec 16)
	banner = Kit.new("Frame", {
		Name = "Banner",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 84),
		Size = UDim2.new(0.9, 0, 0, 70),
		BackgroundColor3 = Color3.fromRGB(14, 40, 26),
		BackgroundTransparency = 0.15,
		BorderSizePixel = 0,
		Visible = false,
		Parent = gui,
	}, { Kit.corner(12), Kit.stroke(Color3.fromRGB(70, 255, 120), 2, 0.2) })
	Kit.new("UISizeConstraint", { MaxSize = Vector2.new(520, 70) }).Parent = banner
	stepLabel = Kit.label("", {
		Position = UDim2.new(0, 14, 0, 6),
		Size = UDim2.new(1, -100, 0, 18),
		Font = T.bold,
		TextSize = 14,
		TextColor3 = T.gold,
		Parent = banner,
	})
	textLabel = Kit.label("", {
		Position = UDim2.new(0, 14, 0, 26),
		Size = UDim2.new(1, -100, 0, 38),
		Font = T.bold,
		TextScaled = true,
		TextWrapped = true,
		TextColor3 = T.text,
		Parent = banner,
	})
	Kit.button("Hide", {
		Size = UDim2.new(0, 72, 0, 44),
		Position = UDim2.new(1, -82, 0.5, -22),
		TextSize = 16,
		Parent = banner,
	}, function()
		hidden = true
		banner.Visible = false
	end)
	State.changed:Connect(refresh)
	-- the cheer message hides itself after a while
	task.spawn(function()
		while true do
			task.wait(0.25)
			pcall(refresh)
		end
	end)
	refresh()
end

-- Help window: short tips for kids (Ryan, Dec 15: the Help button did nothing once the guide
-- was finished).
local TIPS = {
	{ "Fly", "Sit in your ship. W/S or the stick to fly, E and Q (or the up/down buttons) to go up and down." },
	{ "Loot", "Open crates on foot. Floating crates in space: fly close and press Tractor Beam." },
	{ "Bring it home", "Carry loot in your bag or ship hold. Stash it at your Storage Bay so it's safe." },
	{ "Build your ship", "Walk into your hangar and use the console to open the Ship Builder." },
	{ "Upgrade your base", "Stand on a yellow pad to upgrade, paint or change a building. Green pads build new ones." },
	{ "Safe slots", "Drag small items onto gold safe slots. Raiders can't steal them." },
	{ "Watch out", "Drones guard cities and wrecks. Other players can raid your Storage Bay." },
	{ "Party up", "Tap Party to play with friends. Party members show on your compass." },
}
local helpWin: Frame? = nil
local function openHelp()
	if not helpWin then
		local win, inner = Kit.window(gui, "How to Play", UDim2.new(0, 520, 0, 470))
		local scroll = Kit.new("ScrollingFrame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 8, AutomaticCanvasSize = Enum.AutomaticSize.Y, CanvasSize = UDim2.new(), Parent = inner }, {
			Kit.list(Enum.FillDirection.Vertical, 8),
		})
		for i, tip in TIPS do
			local row = Kit.new("Frame", { Size = UDim2.new(1, -12, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundColor3 = T.panel2, BorderSizePixel = 0, LayoutOrder = i, Parent = scroll }, {
				Kit.corner(8),
				Kit.list(Enum.FillDirection.Vertical, 2),
			})
			local pad = Instance.new("UIPadding")
			pad.PaddingLeft, pad.PaddingRight, pad.PaddingTop, pad.PaddingBottom = UDim.new(0, 10), UDim.new(0, 10), UDim.new(0, 6), UDim.new(0, 6)
			pad.Parent = row
			Kit.label(tip[1], { Size = UDim2.new(1, 0, 0, 22), Font = T.bold, TextSize = 17, TextColor3 = T.edge, TextXAlignment = Enum.TextXAlignment.Left, LayoutOrder = 1, Parent = row })
			Kit.label(tip[2], { Size = UDim2.new(1, 0, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, TextSize = 14, TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Left, LayoutOrder = 2, Parent = row })
		end
		helpWin = win
	end
	(helpWin :: Frame).Visible = true
end

-- Show the guide again (HUD "Help" button), and the tips window.
function Guide.show()
	hidden = false
	refresh()
	pcall(openHelp)
end

Guide._refresh = function()
	refresh()
end
Guide._banner = function(): Frame
	return banner
end
Guide._text = function(): string
	return textLabel.Text
end

return Guide
