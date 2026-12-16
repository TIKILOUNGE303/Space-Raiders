--!strict
-- Compass bar at the top of the screen. Shows which way you're facing and markers for your
-- base (station hangar) and, when you're on foot, your parked ship, with distances.
-- Also: crash-site events, the nearest places, and your party partners (light blue).
-- A marker that's behind you sticks to the edge of the bar with an arrow.
-- Up/down (Ryan): a marker sits on the centre line when it's level with you, above the
-- line when it's above you and below the line when it's below you (further = more).
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Kit = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("Kit"))
local T = Kit.Theme

local Compass = {}

local player = Players.LocalPlayer
local BAR_W = 440
local FOV = math.rad(140) -- how much of the world the bar spans, left to right
local BAR_H = 104
local CENTER_Y = 58 -- the centre line (level with you)
local SPREAD = 36 -- most pixels a marker moves above/below the line
local LEVEL = 12 -- studs up or down that still count as level
local LABEL_H = 20

local gui: ScreenGui
local bar: Frame
local ticks: { [string]: TextLabel } = {}
local markers: { [string]: TextLabel } = {}
local extra: { TextLabel } = {} -- labels for places and events (workspace.Markers)
local MAX_PLACES = 2 -- nearest places shown at once (events always show)

-- Set by Main: hide the compass while a full-screen tool (the builder) is open.
Compass.hidden = function(): boolean
	return false
end

local function ownModel(folderName: string): Model?
	local f = workspace:FindFirstChild(folderName)
	if not f then
		return nil
	end
	for _, m in f:GetChildren() do
		if m:IsA("Model") and m:GetAttribute("OwnerId") == player.UserId then
			return m
		end
	end
	return nil
end

local function basePos(): Vector3?
	local st = ownModel("Stations")
	if not st then
		return nil
	end
	local plate = st:FindFirstChild("BuildPlate")
	if plate and plate:IsA("BasePart") then
		return plate.Position
	end
	return st:GetPivot().Position
end

-- Signed angle (radians) from the camera's flat look direction to the target, + = right.
local function bearing(camCF: CFrame, target: Vector3): number
	local look = Vector3.new(camCF.LookVector.X, 0, camCF.LookVector.Z)
	local to = Vector3.new(target.X - camCF.Position.X, 0, target.Z - camCF.Position.Z)
	if look.Magnitude < 1e-3 or to.Magnitude < 1e-3 then
		return 0
	end
	look, to = look.Unit, to.Unit
	local cross = look.X * to.Z - look.Z * to.X -- + when target is to the right
	return math.atan2(cross, look:Dot(to))
end

-- Labels placed this frame, so close ones can be nudged apart.
local placed: { { x: number, y: number, dir: number } } = {}

-- How far above (+) or below (-) the line a target sits, in pixels.
local function lift(here: Vector3, target: Vector3): number
	local dy = target.Y - here.Y
	if math.abs(dy) < LEVEL then
		return 0
	end
	local flat = Vector2.new(target.X - here.X, target.Z - here.Z).Magnitude
	local elev = math.atan2(dy, math.max(flat, 1))
	-- at least 10 px off the line so "above" and "below" are easy to see
	local px = math.clamp(math.abs(elev) / math.rad(60), 0, 1) * (SPREAD - 10) + 10
	return if dy > 0 then px else -px
end
Compass._lift = lift

local function placeOnBar(label: TextLabel, angle: number, text: string, here: Vector3, target: Vector3)
	local half = FOV / 2
	local x = math.clamp(angle / half, -1, 1)
	if angle < -half then
		label.Text = "< " .. text
	elseif angle > half then
		label.Text = text .. " >"
	else
		label.Text = text
	end
	local up = lift(here, target)
	local px = (0.5 + x * 0.5) * BAR_W
	local y = CENTER_Y - LABEL_H / 2 - up
	local dir = if up >= 0 then -1 else 1 -- which way to push when two labels overlap
	for _, o in placed do
		if math.abs(o.x - px) < 110 and math.abs(o.y - y) < LABEL_H - 2 then
			y = o.y + dir * (LABEL_H - 2)
		end
	end
	y = math.clamp(y, 0, BAR_H - LABEL_H)
	table.insert(placed, { x = px, y = y, dir = dir })
	label.Position = UDim2.new(0.5 + x * 0.5, 0, 0, y)
	label.AnchorPoint = Vector2.new(0.5 + x * 0.5, 0) -- edge labels stay inside the bar
	label.Visible = true
end

local function fmtDist(d: number): string
	if d >= 1000 then
		return string.format("%.1fk", d / 1000)
	end
	return tostring(math.floor(d + 0.5))
end

local function update()
	local cam = workspace.CurrentCamera
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not cam or not hrp or Compass.hidden() then
		bar.Visible = false
		return
	end
	bar.Visible = true
	table.clear(placed)
	local camCF = cam.CFrame
	local here = hrp.Position
	-- heading letters (world -Z counts as north)
	local look = Vector3.new(camCF.LookVector.X, 0, camCF.LookVector.Z)
	local heading = if look.Magnitude > 1e-3 then math.atan2(look.X, -look.Z) else 0
	local dirs: { [string]: number } = { N = 0, E = math.pi / 2, S = math.pi, W = -math.pi / 2 }
	for name, dir in dirs do
		local a = (dir - heading + math.pi) % (2 * math.pi) - math.pi
		local l = ticks[name]
		l.Visible = math.abs(a) < FOV / 2
		l.Position = UDim2.new(0.5 + a / FOV, 0, 0, 0)
	end
	-- base
	local b = basePos()
	if b then
		placeOnBar(markers.base, bearing(camCF, b), "BASE " .. fmtDist((b - here).Magnitude), here, b)
	else
		markers.base.Visible = false
	end
	-- parked ship (only when you're not sitting in it)
	local ship = ownModel("Ships")
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local seated = hum ~= nil and hum.SeatPart ~= nil and ship ~= nil and hum.SeatPart:IsDescendantOf(ship)
	if ship and ship.PrimaryPart and not seated then
		local p = (ship.PrimaryPart :: BasePart).Position
		placeOnBar(markers.ship, bearing(camCF, p), "SHIP " .. fmtDist((p - here).Magnitude), here, p)
	else
		markers.ship.Visible = false
	end
	-- places and events from workspace.Markers
	local list = {}
	local folder = workspace:FindFirstChild("Markers")
	if folder then
		for _, m in folder:GetChildren() do
			if m:IsA("BasePart") and m:GetAttribute("MarkerText") then
				local ev = m:GetAttribute("MarkerKind") == "event"
				table.insert(list, {
					pos = m.Position,
					dist = (m.Position - here).Magnitude,
					event = ev,
					text = (if ev then "! " else "") .. string.upper(tostring(m:GetAttribute("MarkerText"))),
					color = (m:GetAttribute("MarkerColor") :: Color3?) or T.text,
				})
			end
		end
	end
	-- party partners (always shown, on the ship row)
	pcall(function()
		local myParty = player:GetAttribute("PartyId")
		if myParty == nil then
			return
		end
		for _, other in Players:GetPlayers() do
			if other ~= player and other:GetAttribute("PartyId") == myParty then
				-- their own body when it's near, else the spot the server shares (far away they
				-- aren't loaded on this device)
				local ohrp = other.Character and other.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
				local pos = if ohrp then ohrp.Position else other:GetAttribute("WorldPos") :: Vector3?
				if typeof(pos) == "Vector3" then
					-- name once; the distance is added when it's placed on the bar
					table.insert(list, { pos = pos, dist = (pos - here).Magnitude, event = true, text = other.DisplayName, color = Color3.fromRGB(110, 220, 255) })
				end
			end
		end
	end)
	table.sort(list, function(a, b)
		if a.event ~= b.event then
			return a.event
		end
		return a.dist < b.dist
	end)
	local used = 0
	local places = 0
	for _, it in list do
		if it.event or places < MAX_PLACES then
			if not it.event then
				places += 1
			end
			used += 1
			local l = extra[used]
			if not l then
				l = Kit.label("", {
					AnchorPoint = Vector2.new(0.5, 0),
					Size = UDim2.new(0, 130, 0, LABEL_H),
					TextXAlignment = Enum.TextXAlignment.Center,
					Font = T.bold,
					TextSize = 13,
					TextStrokeTransparency = 0.4,
					ZIndex = 2,
					Parent = bar,
				})
				extra[used] = l
			end
			l.TextColor3 = it.color
			l.TextSize = if it.event then 15 else 13
			placeOnBar(l, bearing(camCF, it.pos), it.text .. " " .. fmtDist(it.dist), here, it.pos)
		end
	end
	for i = used + 1, #extra do
		extra[i].Visible = false
	end
end

local function marker(name: string, color: Color3, y: number): TextLabel
	local l = Kit.label("", {
		AnchorPoint = Vector2.new(0.5, 0),
		Size = UDim2.new(0, 120, 0, LABEL_H),
		TextXAlignment = Enum.TextXAlignment.Center,
		Font = T.bold,
		TextSize = 15,
		TextColor3 = color,
		TextStrokeTransparency = 0.4,
		Visible = false,
		ZIndex = 3,
		Parent = bar,
	})
	l.Name = name
	l.Position = UDim2.new(0.5, 0, 0, y)
	markers[name] = l
	return l
end

function Compass.init()
	gui = Kit.screen("Compass", 2)
	-- sit up in the top bar's empty middle (Ryan, Dec 16: move it up on phone and PC)
	gui.IgnoreGuiInset = true
	bar = Kit.new("Frame", {
		Name = "Bar",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 2),
		Size = UDim2.new(0, BAR_W, 0, BAR_H),
		BackgroundColor3 = T.panel,
		BackgroundTransparency = 0.35,
		BorderSizePixel = 0,
		ClipsDescendants = true,
		Parent = gui,
	}, { Kit.corner(10), Kit.stroke(T.edge, 1, 0.5) })
	-- center notch
	Kit.new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 0),
		Size = UDim2.new(0, 2, 0, 10),
		BackgroundColor3 = T.edge,
		BorderSizePixel = 0,
		Parent = bar,
	})
	-- centre line: markers level with you sit on it, higher ones above, lower ones below
	Kit.new("Frame", {
		Name = "Level",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0, CENTER_Y),
		Size = UDim2.new(1, -16, 0, 1),
		BackgroundColor3 = T.edge,
		BackgroundTransparency = 0.3,
		BorderSizePixel = 0,
		Parent = bar,
	})
	for _, name in { "N", "E", "S", "W" } do
		local l = Kit.label(name, {
			AnchorPoint = Vector2.new(0.5, 0),
			Size = UDim2.new(0, 20, 0, 18),
			TextXAlignment = Enum.TextXAlignment.Center,
			Font = T.bold,
			TextSize = 14,
			TextColor3 = T.dim,
			Parent = bar,
		})
		l.Position = UDim2.new(0.5, 0, 0, 2)
		ticks[name] = l
	end
	marker("base", T.gold, CENTER_Y - LABEL_H / 2)
	marker("ship", T.good, CENTER_Y - LABEL_H / 2)
	local acc = 0
	RunService.RenderStepped:Connect(function(dt: number)
		acc += dt
		if acc < 0.05 then
			return
		end
		acc = 0
		local ok = pcall(update)
		if not ok then
			bar.Visible = false
		end
	end)
end

-- For tests.
Compass._update = function()
	update()
end
Compass._markers = markers
Compass._bearing = bearing

return Compass
