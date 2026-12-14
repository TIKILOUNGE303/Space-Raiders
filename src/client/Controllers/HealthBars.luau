--!strict
-- Health bars (Ryan, Dec 13): a bar over every ship (its "Health"/"MaxHealth" attributes) and
-- over other players, plus your own health and your ship's health at the bottom of the screen.
local Players = game:GetService("Players")

local HealthBars = {}

local player = Players.LocalPlayer

local function barColor(f: number): Color3
	if f > 0.6 then
		return Color3.fromRGB(80, 220, 110)
	elseif f > 0.3 then
		return Color3.fromRGB(255, 200, 60)
	end
	return Color3.fromRGB(255, 80, 70)
end

-- a bar frame: dark back, coloured fill, text on top
local function makeBar(parent: Instance, size: UDim2, pos: UDim2?): (Frame, Frame, TextLabel)
	local back = Instance.new("Frame")
	back.Size = size
	back.Position = pos or UDim2.new()
	back.BackgroundColor3 = Color3.fromRGB(20, 24, 32)
	back.BackgroundTransparency = 0.25
	back.BorderSizePixel = 0
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 4)
	corner.Parent = back
	local fill = Instance.new("Frame")
	fill.Size = UDim2.fromScale(1, 1)
	fill.BackgroundColor3 = barColor(1)
	fill.BorderSizePixel = 0
	fill.Parent = back
	local c2 = Instance.new("UICorner")
	c2.CornerRadius = UDim.new(0, 4)
	c2.Parent = fill
	local text = Instance.new("TextLabel")
	text.Size = UDim2.fromScale(1, 1)
	text.BackgroundTransparency = 1
	text.Font = Enum.Font.GothamBold
	text.TextScaled = true
	text.TextColor3 = Color3.new(1, 1, 1)
	text.TextStrokeTransparency = 0.4
	text.ZIndex = 2
	text.Parent = back
	back.Parent = parent
	return back, fill, text
end

local function setBar(fill: Frame, text: TextLabel, hp: number, maxHp: number, label: string)
	local f = if maxHp > 0 then math.clamp(hp / maxHp, 0, 1) else 0
	fill.Size = UDim2.fromScale(f, 1)
	fill.BackgroundColor3 = barColor(f)
	text.Text = label .. "  " .. math.max(0, math.ceil(hp)) .. " / " .. math.ceil(maxHp)
end

local SHIELD_BLUE = Color3.fromRGB(70, 170, 255)

-- the blue shield bar (Ryan): shields drain first, then the hull
local function setShield(back: Frame, fill: Frame, text: TextLabel, sh: number, maxSh: number)
	back.Visible = maxSh > 0
	if maxSh <= 0 then
		return
	end
	fill.Size = UDim2.fromScale(math.clamp(sh / maxSh, 0, 1), 1)
	fill.BackgroundColor3 = SHIELD_BLUE
	text.Text = "Shield  " .. math.max(0, math.floor(sh)) .. " / " .. math.floor(maxSh)
end

type Tag = { gui: BillboardGui, fill: Frame, text: TextLabel, sBack: Frame?, sFill: Frame?, sText: TextLabel? }
local shipTags: { [Instance]: Tag } = {}
local playerTags: { [Instance]: Tag } = {}

local function tag(adornee: BasePart, offset: number, width: number, maxDist: number, withShield: boolean?): Tag
	local gui = Instance.new("BillboardGui")
	gui.Name = "HealthBar"
	gui.Adornee = adornee
	gui.Size = UDim2.fromOffset(width, if withShield then 30 else 16)
	gui.StudsOffsetWorldSpace = Vector3.new(0, offset, 0)
	gui.AlwaysOnTop = true
	gui.MaxDistance = maxDist
	gui.LightInfluence = 0
	if withShield then
		local _, fill, text = makeBar(gui, UDim2.new(1, 0, 0, 16), UDim2.fromOffset(0, 14))
		local sBack, sFill, sText = makeBar(gui, UDim2.new(1, 0, 0, 12), UDim2.fromOffset(0, 0))
		gui.Parent = player:WaitForChild("PlayerGui")
		return { gui = gui, fill = fill, text = text, sBack = sBack, sFill = sFill, sText = sText }
	end
	local _, fill, text = makeBar(gui, UDim2.fromScale(1, 1))
	gui.Parent = player:WaitForChild("PlayerGui")
	return { gui = gui, fill = fill, text = text }
end

local function update(ui: { you: { Frame }, ship: { Frame }, youFill: Frame, youText: TextLabel, shipFill: Frame, shipText: TextLabel, shipBack: Frame, sBack: Frame, sFill: Frame, sText: TextLabel, bBack: Frame, bFill: Frame, bText: TextLabel })
	-- ships
	local ships = workspace:FindFirstChild("Ships")
	local seen: { [Instance]: boolean } = {}
	local mine: Model? = nil
	if ships then
		for _, m in ships:GetChildren() do
			local hp = m:GetAttribute("Health") :: number?
			local maxHp = m:GetAttribute("MaxHealth") :: number?
			local root = m:IsA("Model") and (m :: Model).PrimaryPart
			if hp and maxHp and root then
				seen[m] = true
				if m:GetAttribute("OwnerId") == player.UserId then
					mine = m :: Model
				end
				local t = shipTags[m]
				if not t then
					local size = (m :: Model):GetExtentsSize()
					t = tag(root, size.Y / 2 + 4, 140, 450, true)
					shipTags[m] = t
				end
				setBar(t.fill, t.text, hp, maxHp, "Ship")
				if t.sBack and t.sFill and t.sText then
					setShield(t.sBack, t.sFill, t.sText, m:GetAttribute("Shield") :: number? or 0, m:GetAttribute("MaxShield") :: number? or 0)
				end
			end
		end
	end
	for m, t in shipTags do
		if not seen[m] then
			t.gui:Destroy()
			shipTags[m] = nil
		end
	end
	-- other players
	local seenP: { [Instance]: boolean } = {}
	for _, plr in Players:GetPlayers() do
		local char = plr.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		local head = char and char:FindFirstChild("Head") :: BasePart?
		if plr ~= player and hum and head and hum.Health > 0 and not hum.SeatPart then
			seenP[char :: Instance] = true
			local t = playerTags[char :: Instance]
			if not t then
				t = tag(head, 2.6, 100, 120)
				playerTags[char :: Instance] = t
				pcall(function()
					hum.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
				end)
			end
			setBar(t.fill, t.text, hum.Health, hum.MaxHealth, plr.DisplayName)
		end
	end
	for c, t in playerTags do
		if not seenP[c] then
			t.gui:Destroy()
			playerTags[c] = nil
		end
	end
	-- your own bars
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if hum then
		setBar(ui.youFill, ui.youText, hum.Health, hum.MaxHealth, "You")
	end
	-- Shield Bubble gadget: time left while it's on, then when it's ready again
	local now = workspace:GetServerTimeNow()
	local untilT = char and char:GetAttribute("BubbleUntil") :: number?
	local readyT = char and char:GetAttribute("BubbleReady") :: number?
	if untilT and now < untilT then
		ui.bBack.Visible = true
		ui.bFill.Size = UDim2.fromScale(math.clamp((untilT - now) / 7, 0, 1), 1)
		ui.bFill.BackgroundColor3 = SHIELD_BLUE
		ui.bText.Text = "Shield Bubble ON  " .. math.ceil(untilT - now) .. "s"
	elseif readyT and now < readyT then
		ui.bBack.Visible = true
		ui.bFill.Size = UDim2.fromScale(0, 1)
		ui.bText.Text = "Shield Bubble ready in " .. math.ceil(readyT - now) .. "s"
	else
		ui.bBack.Visible = false
	end
	local seated = hum and hum.SeatPart ~= nil
	ui.shipBack.Visible = mine ~= nil and seated == true
	ui.sBack.Visible = false
	if mine and seated then
		setBar(ui.shipFill, ui.shipText, mine:GetAttribute("Health") :: number? or 0, mine:GetAttribute("MaxHealth") :: number? or 1, "Ship")
		setShield(ui.sBack, ui.sFill, ui.sText, mine:GetAttribute("Shield") :: number? or 0, mine:GetAttribute("MaxShield") :: number? or 0)
		local t = shipTags[mine]
		if t then
			t.gui.Enabled = false -- your own ship shows at the bottom instead
		end
	elseif mine and shipTags[mine] then
		-- hidden while the ship builder hides your parked ship
		local ok, building = pcall(function() return player:GetAttribute("Building") end)
		shipTags[mine].gui.Enabled = not (ok and building == true)
	end
end

function HealthBars.init()
	local sg = Instance.new("ScreenGui")
	sg.Name = "HealthBars"
	sg.ResetOnSpawn = false
	sg.IgnoreGuiInset = false
	sg.Parent = player:WaitForChild("PlayerGui")
	-- top-left under the coins box, so they never sit over touch prompts near your feet
	-- (Ryan's phone check, Dec 14)
	local youBack, youFill, youText = makeBar(sg, UDim2.fromOffset(220, 22), UDim2.new(0, 12, 0, 168))
	local shipBack, shipFill, shipText = makeBar(sg, UDim2.fromOffset(220, 22), UDim2.new(0, 12, 0, 194))
	shipBack.Visible = false
	local sBack, sFill, sText = makeBar(sg, UDim2.fromOffset(220, 18), UDim2.new(0, 12, 0, 220))
	sBack.Visible = false
	local bBack, bFill, bText = makeBar(sg, UDim2.fromOffset(220, 18), UDim2.new(0, 12, 0, 242))
	bBack.Visible = false
	local ui = { you = { youBack }, ship = { shipBack }, youFill = youFill, youText = youText, shipFill = shipFill, shipText = shipText, shipBack = shipBack, sBack = sBack, sFill = sFill, sText = sText, bBack = bBack, bFill = bFill, bText = bText }
	task.spawn(function()
		while true do
			pcall(update, ui)
			task.wait(0.25)
		end
	end)
end

return HealthBars
