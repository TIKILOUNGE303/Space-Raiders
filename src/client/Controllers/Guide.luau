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
			banner.Visible = not hidden
		else
			banner.Visible = false
		end
		return
	end
	stepLabel.Text = "STEP " .. step .. " OF " .. #Guide.STEPS
	textLabel.Text = Guide.STEPS[step].text
	banner.Visible = not hidden
end

function Guide.init()
	gui = Kit.screen("Guide", 3)
	banner = Kit.new("Frame", {
		Name = "Banner",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 116),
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
			task.wait(1)
			pcall(refresh)
		end
	end)
	refresh()
end

-- Show the guide again (HUD "Help" button).
function Guide.show()
	hidden = false
	refresh()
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
