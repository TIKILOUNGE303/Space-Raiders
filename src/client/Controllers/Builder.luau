--!strict
-- The ship builder. Opens at your hangar console and builds right on your hangar pad.
--   Click/tap the pad: place the selected part (or delete it in Delete mode)
--   Drag a part from the list onto the pad to place it; drag a placed part to move it
--   R: rotate   X: delete the part under the mouse   Right-drag: look around   Scroll: zoom
-- Stats are shown as simple bars (Speed / Power / Toughness) and stars; no math.
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")
local Parts = require(Config:WaitForChild("Parts"))
local Tiers = require(Config:WaitForChild("Tiers"))
local Game = require(Config:WaitForChild("Game"))
local StationConfig = require(Config:WaitForChild("Station"))
local Paints = require(Config:WaitForChild("Paints"))
local Items = require(Config:WaitForChild("Items"))
local ShipStats = require(Shared:WaitForChild("ShipStats"))
local ShipValidate = require(Shared:WaitForChild("ShipValidate"))
local ShipCost = require(Shared:WaitForChild("ShipCost"))
local ShipAssembler = require(Shared:WaitForChild("ShipAssembler"))
local PaintFx = require(Shared:WaitForChild("PaintFx"))
local Patterns = require(Config:WaitForChild("Patterns"))
local GridMath = require(Shared:WaitForChild("GridMath"))
local PartVisuals = require(Shared:WaitForChild("PartVisuals"))
local Util = require(Shared:WaitForChild("Util"))
local CargoGrid = require(Shared:WaitForChild("CargoGrid"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local Kit = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("Kit"))
local State = require(script.Parent:WaitForChild("State"))
local Toast = require(script.Parent:WaitForChild("Toast"))

local Builder = {}
local player = Players.LocalPlayer
local T = Kit.Theme

-- state
local isOpen = false
local slot = 1
local design: any = { name = "New Ship", colors = { main = "#3B4654", accent = "#E3E8EE" }, parts = {} }
local models: { Model } = {} -- parallel to design.parts
local selectedId: string? = "hull_t1"
local rotation = 0
local deleteMode = false
local origin = CFrame.new()
local plate: BasePart? = nil
local folder: Folder? = nil
local ghost: Model? = nil
local ghostHighlight: Highlight? = nil
local ghostKey = ""
local hiddenShipParts: { [Instance]: number } = {}
local camYaw, camPitch, camDist = math.rad(200), math.rad(28), 70
local rightDown = false
local cursor: any = nil -- where the ghost is: {id, x, y, z, r}
local pointer: Vector2? = nil -- last mouse/touch position over the world
local pointerMoved = false
-- a press in progress: on the world (tap/click or drag a placed part) or on the parts list
type Press = { kind: string, start: Vector2, index: number?, lifted: any?, liftIndex: number?, moved: boolean }
local press: Press? = nil
local ghostBox: Part? = nil
local debugLabel: TextLabel
local debugInfo = { hit = "-", clicks = 0 }
local renderConn: RBXScriptConnection? = nil
local inputConns: { RBXScriptConnection } = {}
local currentType = "hull"
local currentLine = "ALL" -- design line filter in the parts list
local currentTier = 0 -- rarity filter: 0 = all tiers, 1..6 = only that tier
local onlyUnlocked = false -- "Unlocked Only" toggle: hide parts you haven't unlocked (Ryan, Dec 13)
local tierChips: Frame

-- UI refs
local gui: ScreenGui
local palette: ScrollingFrame
local tabs: Frame
local speedBar: Kit.Bar
local powerBar: Kit.Bar
local handlingBar: Kit.Bar
local toughBar: Kit.Bar
local starsLabel: TextLabel
local cargoLabel: TextLabel
local warningsLabel: TextLabel
local modelHint: TextLabel? -- explains missing imported 3D models
local statsPanel: Frame?
local costLabel: TextLabel?
local slotRow: Frame
local nameBox: TextBox
local deleteBtn: TextButton
local statusLabel: TextLabel
local mainRow: Frame
local patternBtn: TextButton
local setBucketColor: ((Color3) -> ())? = nil
local patternWin: Frame
local patternGrid: Frame
local accentRow: Frame
local addSwatch: ((row: Instance, key: string, hex: string) -> ())? = nil

local LEVEL_COLORS = {
	none = T.bad,
	slow = T.warn,
	balanced = T.good,
	fast = Color3.fromRGB(61, 224, 255),
	ok = T.good,
	tight = T.warn,
	over = T.bad,
}
local LEVEL_TEXT = {
	none = "Can't lift off",
	slow = "Slow",
	balanced = "Balanced",
	fast = "Fast",
	ok = "Good",
	tight = "Almost maxed",
	over = "Overloaded!",
}

local ROLE_TEXT = {
	cockpit = "Where you sit. One per ship.",
	hull = "Ship body block. Adds health.",
	reactor = "Makes power for engines and gear.",
	engine = "Pushes your ship. Uses power.",
	cargo = "More cargo space.",
	armor = "Tough plating. Heavy.",
	utility = "Shield. Uses power.",
	weapon = "You fire it while flying. Uses power.",
	structure = "Shape piece. Light and cheap.",
}

-- Shows a builder error on screen (and in Output / F9) instead of failing silently.
local lastErrorAt = 0
local function report(where: string, err: any)
	warn("[Builder] " .. where .. ": " .. tostring(err))
	if os.clock() - lastErrorAt > 3 then
		lastErrorAt = os.clock()
		Toast.show("Builder error (" .. where .. "): " .. string.sub(tostring(err), 1, 140), "bad")
	end
end
Builder.report = report

-- Never waits: if the PlayerModule isn't there we simply skip disabling walk controls.
-- (Waiting here used to freeze the builder half-open: no ghost, no clicks, no design.)
local function controls(): any
	local ps = player:FindFirstChild("PlayerScripts")
	local pmScript = ps and ps:FindFirstChild("PlayerModule")
	if not pmScript or not pmScript:IsA("ModuleScript") then
		return nil
	end
	local ok, controlsObj = pcall(function()
		return (require(pmScript) :: any):GetControls()
	end)
	return if ok then controlsObj else nil
end

local function emptyDesign(): any
	return { name = "New Ship", colors = { main = "#3B4654", accent = "#E3E8EE" }, parts = {} }
end

local function findPlate(): BasePart?
	local stations = workspace:FindFirstChild("Stations")
	if not stations then
		return nil
	end
	for _, st in stations:GetChildren() do
		if st:GetAttribute("OwnerId") == player.UserId then
			local p = st:FindFirstChild("BuildPlate")
			if p and p:IsA("BasePart") then
				return p
			end
		end
	end
	return nil
end

----------------------------------------------------------------------------------------
-- preview models
----------------------------------------------------------------------------------------
local function anchorAll(m: Model)
	for _, d in m:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
		end
	end
end

local function makeModel(p: any): Model?
	local def = Parts.byId[p.id]
	if not def then
		return nil
	end
	local m = PartVisuals.create(def, design.colors, { noSeat = true })
	m:PivotTo(ShipAssembler.cellCFrame(origin, def, p))
	if design.colors.pattern then
		pcall(PaintFx.pattern, m, design.colors.main, design.colors.pattern, nil, true)
	end
	anchorAll(m)
	m.Parent = folder
	return m
end

local function rebuildAll()
	for _, m in models do
		m:Destroy()
	end
	models = {}
	for i, p in design.parts do
		models[i] = makeModel(p) :: Model
	end
end

local function clearGhost()
	if ghost then
		ghost:Destroy()
		ghost = nil
	end
	if ghostBox then
		ghostBox:Destroy()
		ghostBox = nil
	end
	ghostKey = ""
end

----------------------------------------------------------------------------------------
-- stats panel
----------------------------------------------------------------------------------------
local function refreshStats()
	if not design then
		return
	end
	-- same math as launching: include what's in your ship hold right now
	local hold = State.profile and State.profile.data and State.profile.data.cargo
	local cargoMass = 0
	if type(hold) == "table" and type(hold.items) == "table" then
		local ok, m = pcall(CargoGrid.mass, hold)
		cargoMass = if ok then m else 0
	end
	local stats = ShipStats.compute(design, cargoMass)
	speedBar.set(stats.speedFill, LEVEL_COLORS[stats.speedLevel], LEVEL_TEXT[stats.speedLevel])
	handlingBar.set(stats.handlingFill, if stats.handlingLevel == "nimble" then Color3.fromRGB(61, 224, 255) elseif stats.handlingLevel == "steady" then T.good else T.warn, if stats.handlingLevel == "nimble" then "Nimble" elseif stats.handlingLevel == "steady" then "Steady" else "Heavy (turns slowly)")
	if stats.powerLevel == "none" then
		powerBar.set(0, T.dim, "No power needed")
	else
		powerBar.set(stats.powerFill, LEVEL_COLORS[stats.powerLevel], LEVEL_TEXT[stats.powerLevel])
	end
	local tough = math.clamp(stats.health / 2000, 0, 1)
	toughBar.set(tough, if tough > 0.5 then T.good elseif tough > 0.2 then T.warn else Color3.fromRGB(255, 140, 80), Util.formatNumber(stats.health) .. " HP")
	starsLabel.Text = string.rep("★", stats.stars) .. string.rep("☆", 5 - stats.stars)
	cargoLabel.Text = string.format("Top speed: %d   ·   Cargo: %d slots   ·   Parts: %d", math.floor(stats.maxSpeed + 0.5), stats.cargoSlots, stats.partCount)
	cargoLabel.TextColor3 = T.text
	if costLabel then
		local prof = State.profile
		local pd = prof and prof.data
		local have = if pd and type(pd.builtShip) == "table" then pd.builtShip else nil
		local cost = ShipCost.designCost(design, have)
		if ShipCost.isFree(cost) then
			costLabel.Text = "Build cost: Free"
			costLabel.TextColor3 = T.good
		else
			local holds = if pd then { pd.vault, pd.backpack, pd.cargo } else {}
			local missing = ShipCost.missing(cost, holds)
			if ShipCost.isFree(missing) then
				costLabel.Text = "Build cost: " .. ShipCost.describe(cost)
				costLabel.TextColor3 = T.good
			else
				costLabel.Text = "Build cost: " .. ShipCost.describe(cost) .. "\nStill need: " .. ShipCost.describe(missing)
				costLabel.TextColor3 = T.warn
			end
		end
	end
	local lines = {}
	for _, w in stats.warnings do
		table.insert(lines, "⚠ " .. w)
	end
	local ok, problems = ShipValidate.check(design, nil)
	if not ok then
		for _, pr in problems do
			if not table.find(lines, "⚠ " .. pr) then
				table.insert(lines, "✖ " .. pr)
			end
		end
	end
	if #lines == 0 then
		warningsLabel.Text = "✔ Ready to fly!"
		warningsLabel.TextColor3 = T.good
	else
		warningsLabel.Text = table.concat(lines, "\n")
		warningsLabel.TextColor3 = if not ok or not stats.canFly then T.bad else T.warn
	end
	if modelHint then
		local okHint, hint = pcall(PartVisuals.meshHint, if selectedId then Parts.get(selectedId) else nil)
		local text = if okHint and hint then hint else ""
		modelHint.Text = text
		modelHint.Visible = text ~= ""
	end
end

----------------------------------------------------------------------------------------
-- palette
----------------------------------------------------------------------------------------
local refreshPalette: () -> ()
local findSpot: (near: any?) -> any?

-- Small 3D picture of a part for the parts list (built once per part, then cloned).
local thumbCache: { [string]: Model } = {}
local THUMB_COLORS = { main = "#3B4654", accent = "#E3E8EE" }
local function partThumb(def: Parts.PartDef, parent: GuiObject, glow: Color3)
	local vp = Instance.new("ViewportFrame")
	vp.Name = "Thumb"
	vp.Size = UDim2.new(0, 50, 0, 50)
	vp.Position = UDim2.new(0, 16, 0, 6)
	vp.BackgroundColor3 = Color3.fromRGB(8, 12, 20)
	vp.BackgroundTransparency = 0.2
	vp.BorderSizePixel = 0
	vp.Ambient = Color3.fromRGB(170, 175, 190)
	vp.LightColor = Color3.new(1, 1, 1)
	vp.LightDirection = Vector3.new(-1, -2, -1)
	vp.Active = false
	vp.Parent = parent
	Kit.corner(8).Parent = vp
	Kit.stroke(glow, 1, 0.4).Parent = vp
	local ok = pcall(function()
		local key = def.id .. "#" .. PartVisuals.meshVersion()
		local template: Model? = thumbCache[key]
		if not template then
			local colors = table.clone(THUMB_COLORS)
			if design and design.colors then
				colors.main = design.colors.main or colors.main
				colors.accent = design.colors.accent or colors.accent
			end
			local made = PartVisuals.create(def, colors, { noSeat = true })
			anchorAll(made)
			thumbCache[key] = made
			template = made
		end
		local m = (template :: any):Clone() :: Model
		m:PivotTo(CFrame.new())
		m.Parent = vp
		local size = Vector3.new(def.size[1], def.size[2], def.size[3]) * Game.CELL
		local dist = math.max(size.X, size.Y, size.Z) * 1.55 + 1
		local cam = Instance.new("Camera")
		cam.FieldOfView = 40
		cam.CFrame = CFrame.lookAt(Vector3.new(1, 0.75, -1).Unit * dist, Vector3.zero)
		cam.Parent = vp
		vp.CurrentCamera = cam
	end)
	if not ok then
		vp:Destroy()
	end
end

local function partButton(def: Parts.PartDef, order: number, unlocked: boolean)
	local glow = Util.color(Tiers.get(def.tier).glow)
	local isSel = selectedId == def.id
	local b = Kit.button("", {
		Size = UDim2.new(1, -8, 0, 62),
		LayoutOrder = order,
		BackgroundColor3 = if isSel then Color3.fromRGB(30, 60, 80) else T.panel2,
		Parent = palette,
	})
	Kit.new("Frame", { Size = UDim2.new(0, 5, 1, -12), Position = UDim2.new(0, 6, 0, 6), BackgroundColor3 = glow, BorderSizePixel = 0, Parent = b }, { Kit.corner(3) })
	partThumb(def, b, glow)
	Kit.label(def.name, { Position = UDim2.new(0, 72, 0, 6), Size = UDim2.new(1, -78, 0, 18), Font = T.bold, TextSize = 15, Parent = b })
	local sx, sy, sz = def.size[1], def.size[2], def.size[3]
	local sub = string.format("%s · %dx%dx%d", if def.tier > 0 then Tiers.get(def.tier).name else "Basic", sx, sy, sz)
	Kit.label(sub, { Position = UDim2.new(0, 72, 0, 24), Size = UDim2.new(1, -78, 0, 16), TextSize = 12, TextColor3 = glow, Parent = b })
	local bottom = if def.cargo > 0 then string.format("+%d cargo slots, but weaker.", def.cargo) else (ROLE_TEXT[def.type] or "")
	if not unlocked then
		-- parts can't be bought with coins (Ryan): find the part or its blueprint and learn it
		bottom = "Locked: find this part or its blueprint"
	end
	Kit.label(bottom, { Position = UDim2.new(0, 72, 0, 40), Size = UDim2.new(1, -78, 0, 16), TextSize = 12, TextColor3 = if unlocked then T.dim else T.gold, Parent = b })
	b.InputBegan:Connect(function(input: InputObject)
		if unlocked and (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch) then
			selectedId = def.id
			cursor = nil
			press = { kind = "palette", start = Vector2.new(input.Position.X, input.Position.Y), moved = false }
		end
	end)
	b.Activated:Connect(function()
		if unlocked then
			selectedId = def.id
			cursor = findSpot(cursor)
			Toast.show("Selected " .. def.name .. ". Drag it onto the pad, click/tap the pad, or tap PLACE.", "info")
			deleteMode = false
			deleteBtn.Text = "Delete: Off  [X]"
			clearGhost()
			refreshPalette()
			pcall(refreshStats)
		else
			Toast.show("Locked. Find a " .. def.name .. " out in space, or its blueprint (loot, the Market or a trade). Bring it home and learn it at your Workshop.", "info")
		end
	end)
end

refreshPalette = function()
	for _, c in palette:GetChildren() do
		if c:IsA("GuiButton") or c.Name == "Empty" then
			c:Destroy()
		end
	end
	local data = State.data()
	local unlockedSet = (data and data.unlocked) or {}
	local list = {}
	for _, def in Parts.list do
		if def.type == currentType and (currentLine == "ALL" or def.line == currentLine) and (currentTier == 0 or def.tier == currentTier) and (not onlyUnlocked or unlockedSet[def.id] == true) then
			table.insert(list, def)
		end
	end
	if #list == 0 then
		local l = Parts.lineById[currentLine]
		local msg = if l and l.comingSoon then l.name .. " parts are coming soon!" elseif onlyUnlocked then "You haven't unlocked any parts like this yet. Turn Unlocked Only off to see them all." else "No parts match these filters."
		Kit.label(msg, {
			Size = UDim2.new(1, -8, 0, 40),
			TextWrapped = true,
			TextColor3 = T.dim,
			Name = "Empty",
			Parent = palette,
		})
	end
	-- unlocked first, then by tier
	table.sort(list, function(a, b)
		local ua, ub = unlockedSet[a.id] == true, unlockedSet[b.id] == true
		if ua ~= ub then
			return ua
		end
		if a.tier ~= b.tier then
			return a.tier < b.tier
		end
		return a.id < b.id
	end)
	for i, def in list do
		-- only show locked parts up to 2 tiers above your best unlocked tier of that kind
		partButton(def, i, unlockedSet[def.id] == true)
	end
	palette.CanvasSize = UDim2.new(0, 0, 0, #list * 68)
	for _, t in tabs:GetChildren() do
		if t:IsA("TextButton") then
			t.BackgroundColor3 = if t:GetAttribute("Type") == currentType then Color3.fromRGB(30, 60, 80) else T.panel2
		end
	end
end

local function refreshSlots()
	for _, c in slotRow:GetChildren() do
		if c:IsA("GuiButton") then
			c:Destroy()
		end
	end
	local p = State.profile
	if not p then
		return
	end
	for i = 1, p.designSlots do
		local d = p.data.designs[i]
		Kit.button(if d then tostring(i) else "+", {
			Size = UDim2.new(0, 36, 0, 34),
			LayoutOrder = i,
			BackgroundColor3 = if i == slot then Color3.fromRGB(30, 60, 80) else T.panel2,
			Parent = slotRow,
		}, function()
			Builder.loadSlot(i)
		end)
	end
end

local function refreshPatternButton()
	if patternBtn then
		local p = design and design.colors and design.colors.pattern
		local _ = p
		local main = design and design.colors and design.colors.main
		if setBucketColor and main then
			(setBucketColor :: any)(Util.color(Paints.baseHex(main)))
		end
	end
end

-- Pattern picker (Ryan, Dec 14): your patterns shown over your Main color.
local drawPatternPicker: () -> ()
function drawPatternPicker()
	for _, c in patternGrid:GetChildren() do
		if c:IsA("GuiObject") then
			c:Destroy()
		end
	end
	local d = State.profile and State.profile.data
	local mainHex = (design and design.colors.main) or "#3B4654"
	local base = Util.color(Paints.baseHex(mainHex))
	local function tile(order: number, key: string?, name: string)
		local b = Kit.button("", { Size = UDim2.new(0, 96, 0, 76), BackgroundColor3 = base, LayoutOrder = order, Parent = patternGrid }, function()
			design.colors.pattern = key
			rebuildAll()
			clearGhost()
			refreshPatternButton()
			drawPatternPicker()
		end)
		if key then
			PaintFx.patternPreview(b, key, base)
		end
		local current = (design and design.colors.pattern) == key
		Kit.label(name, { Size = UDim2.new(1, -4, 0, 20), Position = UDim2.new(0, 2, 1, -21), TextSize = 12, Font = T.bold, BackgroundTransparency = 0.3, BackgroundColor3 = Color3.new(0, 0, 0), TextColor3 = if current then T.gold else T.text, Parent = b })
	end
	tile(0, nil, "None")
	local have = 0
	for i, p in Patterns.LIST do
		if Patterns.owns(d and d.patterns, p.key) then
			have += 1
			tile(i, p.key, p.name)
		end
	end
	Kit.label("You have " .. have .. " of " .. #Patterns.LIST .. " patterns. Find Pattern Cans in loot for more.", { Size = UDim2.new(0, 220, 0, 60), TextWrapped = true, TextSize = 12, TextColor3 = T.dim, LayoutOrder = 999, Parent = patternGrid })
end

local function refreshPaintRows()
	for _, row in { mainRow, accentRow } do
		local key = row:GetAttribute("Key") :: string
		-- paints found in paint cans join the rows (rainbow too: on ships it shimmers on the hull)
		local d = State.profile and State.profile.data
		for _, hex in (d and d.paints or {}) :: { string } do
			local have = false
			for _, b in row:GetChildren() do
				if b:GetAttribute("Hex") == hex then
					have = true
				end
			end
			if not have and addSwatch then
				(addSwatch :: any)(row, key, hex)
			end
		end
		for _, b in row:GetChildren() do
			if b:IsA("TextButton") then
				local stroke = b:FindFirstChildOfClass("UIStroke")
				if stroke then
					local current = design and design.colors[key] == b:GetAttribute("Hex")
					stroke.Color = if current then Color3.new(1, 1, 1) else T.edge
					stroke.Thickness = if current then 3 else 1
				end
			end
		end
	end
end

function Builder.loadSlot(i: number)
	local p = State.profile
	if not p then
		return
	end
	slot = i
	local designs = p.data and p.data.designs
	local d = if type(designs) == "table" then designs[i] else nil
	design = if type(d) == "table" and type(d.parts) == "table" then Util.deepCopy(d) else emptyDesign()
	design.colors = design.colors or { main = "#3B4654", accent = "#E3E8EE" }
	design.name = design.name or "New Ship"
	nameBox.Text = design.name
	refreshPatternButton()
	if #design.parts == 0 then
		selectedId = "cockpit_t1"
		currentType = "cockpit"
		refreshPalette()
	end
	rebuildAll()
	clearGhost()
	refreshStats()
	refreshSlots()
	refreshPaintRows()
end

----------------------------------------------------------------------------------------
-- placing
----------------------------------------------------------------------------------------
-- What the pointer is over: a placed part (physics ray) or else the pad itself, found with
-- plain math on the pad's plane so it works even if raycasts can't see the pad.
local function mouseRay(): any?
	local pos = pointer or UserInputService:GetMouseLocation()
	local ray = workspace.CurrentCamera:ViewportPointToRay(pos.X, pos.Y)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	local include: { Instance } = {}
	if folder then
		table.insert(include, folder)
	end
	if plate then
		table.insert(include, plate)
	end
	params.FilterDescendantsInstances = include
	local hit = workspace:Raycast(ray.Origin, ray.Direction * 1000, params)
	if hit then
		return hit
	end
	local up = origin.UpVector
	local denom = ray.Direction:Dot(up)
	if math.abs(denom) < 1e-4 then
		return nil
	end
	local t = (origin.Position - ray.Origin):Dot(up) / denom
	if t <= 0 then
		return nil
	end
	local at = ray.Origin + ray.Direction * t
	local l = origin:PointToObjectSpace(at)
	local g = Game.GRID
	if l.X < -Game.CELL or l.Z < -Game.CELL or l.X > (g.x + 1) * Game.CELL or l.Z > (g.z + 1) * Game.CELL then
		return nil
	end
	return { Position = at, Normal = up, Instance = plate }
end

local function partIndexFromHit(hit: BasePart): number?
	local m = hit:FindFirstAncestorWhichIsA("Model")
	for i, model in models do
		if model == m then
			return i
		end
	end
	return nil
end

-- Where would the selected part go for this mouse hit?
local function targetPlacement(result: RaycastResult): any?
	if not selectedId then
		return nil
	end
	local def = Parts.byId[selectedId :: string]
	if not def then
		return nil
	end
	local n = origin:VectorToObjectSpace(result.Normal)
	local x, y, z = ShipAssembler.worldToCell(origin, result.Position + result.Normal * 0.05)
	local sx, sy, sz = GridMath.rotatedSize(def.size, rotation)
	if n.X < -0.5 then
		x -= sx - 1
	end
	if n.Y < -0.5 then
		y -= sy - 1
	end
	if n.Z < -0.5 then
		z -= sz - 1
	end
	-- center multi-cell parts on the cursor along the face
	if math.abs(n.Y) > 0.5 then
		x -= math.floor((sx - 1) / 2)
		z -= math.floor((sz - 1) / 2)
	elseif math.abs(n.X) > 0.5 then
		z -= math.floor((sz - 1) / 2)
	else
		x -= math.floor((sx - 1) / 2)
	end
	return { id = def.id, x = x, y = math.max(0, y), z = z, r = rotation }
end

local function setStatus(text: string, color: Color3?)
	statusLabel.Text = text
	statusLabel.TextColor3 = color or T.text
end

-- Finds the free, connected spot closest to `near` for the selected part.
findSpot = function(near: any?): any?
	if not selectedId then
		return nil
	end
	local def = Parts.byId[selectedId :: string]
	if not def then
		return nil
	end
	local g = Game.GRID
	local best, bestD = nil, math.huge
	local cx = if near then near.x else g.x / 2
	local cy = if near then near.y else 0
	local cz = if near then near.z else g.z / 2
	for x = 0, g.x - 1 do
		for z = 0, g.z - 1 do
			for y = 0, g.y - 1 do
				local p = { id = def.id, x = x, y = y, z = z, r = rotation }
				local d = (x - cx) ^ 2 + (y - cy) ^ 2 * 1.5 + (z - cz) ^ 2
				if d < bestD and ShipValidate.canPlace(design, p) then
					best, bestD = p, d
				end
			end
		end
	end
	return best
end

local function showGhost(p: any?)
	if not p then
		if ghost then
			ghost.Parent = nil
		end
		if ghostBox then
			ghostBox.Parent = nil
		end
		return
	end
	local def = Parts.byId[p.id] :: Parts.PartDef
	local key = p.id .. "_" .. design.colors.main .. design.colors.accent
	if ghostKey ~= key or not ghost then
		clearGhost()
		local g = PartVisuals.create(def, design.colors, { ghost = true, noSeat = true })
		anchorAll(g)
		local h = Instance.new("Highlight")
		h.FillTransparency = 0.6
		h.OutlineTransparency = 0
		h.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
		h.Parent = g
		ghost = g
		ghostHighlight = h
		ghostKey = key
	end
	local g = ghost :: Model
	local cf = ShipAssembler.cellCFrame(origin, def, p)
	g:PivotTo(cf)
	g.Parent = workspace
	-- a see-through box of the part's cells: always visible, even if the model isn't
	if not ghostBox then
		local b = Instance.new("Part")
		b.Name = "GhostBox"
		b.Anchored = true
		b.CanCollide = false
		b.CanQuery = false
		b.CanTouch = false
		b.CastShadow = false
		b.Material = Enum.Material.ForceField
		b.Transparency = 0.2
		ghostBox = b
	end
	local box = ghostBox :: Part
	box.Size = Vector3.new(def.size[1], def.size[2], def.size[3]) * Game.CELL - Vector3.one * 0.05
	box.CFrame = cf
	box.Parent = workspace
	local ok, why = ShipValidate.canPlace(design, p)
	if ok then
		setStatus("Click, tap or tap PLACE to add " .. def.name .. ". Drag placed parts to move them.", T.good)
	else
		setStatus((why or "Can't place here") .. " (parts must touch your ship)", T.bad)
	end
	if ghostHighlight then
		ghostHighlight.FillColor = if ok then T.good else T.bad
		ghostHighlight.OutlineColor = if ok then T.good else T.bad
	end
	box.Color = if ok then T.good else T.bad
end

local function updateGhost()
	if not isOpen then
		return
	end
	local result = mouseRay()
	debugInfo.hit = if result then result.Instance.Name else "nothing"
	debugLabel.Text = string.format(
		"pad: %s  ·  parts: %d  ·  pointing at: %s  ·  clicks: %d",
		if plate then "ok" else "MISSING",
		#design.parts,
		debugInfo.hit,
		debugInfo.clicks
	)
	if deleteMode then
		showGhost(nil)
		setStatus("Delete mode: click a part to remove it", T.bad)
		return
	end
	if not selectedId then
		showGhost(nil)
		setStatus("Pick a part on the left", T.dim)
		return
	end
	-- the mouse moves the cursor when it points at the pad or the ship
	if result and pointerMoved then
		local p = targetPlacement(result)
		if p then
			cursor = p
		end
	end
	pointerMoved = false
	if cursor and cursor.id ~= selectedId then
		cursor = nil
	end
	if cursor then
		cursor.r = rotation
	end
	showGhost(cursor)
	if not cursor then
		setStatus("Point at the pad next to your ship, or use the arrow buttons", T.dim)
	end
end

local function placeCursor(): boolean
	if not selectedId then
		Toast.show("Pick a part on the left first.", "bad")
		return false
	end
	if cursor and cursor.id ~= selectedId then
		cursor = nil
	end
	if cursor and not ShipValidate.canPlace(design, cursor) then
		-- snap to the nearest spot where it attaches
		cursor = findSpot(cursor) or cursor
	elseif not cursor then
		-- nothing aimed at: attach at the closest free spot
		cursor = findSpot(nil)
	end
	if not cursor then
		Toast.show(if #design.parts == 0 then "Pick a part on the left first." else "No free spot touching your ship for that part.", "bad")
		return false
	end
	local p = { id = cursor.id, x = cursor.x, y = cursor.y, z = cursor.z, r = cursor.r }
	local ok, why = ShipValidate.canPlace(design, p)
	if not ok then
		Toast.show(why or "Can't place there", "bad")
		return false
	end
	table.insert(design.parts, p)
	table.insert(models, makeModel(p) :: Model)
	refreshStats()
	-- jump the cursor to the next free spot so you can keep tapping PLACE
	cursor = findSpot(p) or cursor
	return true
end

-- Arrow buttons / keys: nudge the cursor one cell.
local function nudge(dx: number, dy: number, dz: number)
	if not selectedId then
		return
	end
	if not cursor then
		cursor = findSpot(nil)
		return
	end
	local g = Game.GRID
	cursor.x = math.clamp(cursor.x + dx, 0, g.x - 1)
	cursor.y = math.clamp(cursor.y + dy, 0, g.y - 1)
	cursor.z = math.clamp(cursor.z + dz, 0, g.z - 1)
end

local function placeAtMouse()
	debugInfo.clicks += 1
	local result = mouseRay()
	if deleteMode then
		local i = result and partIndexFromHit(result.Instance)
		if i then
			Builder.removeIndex(i)
		end
		return
	end
	if result then
		local p = targetPlacement(result)
		if p then
			cursor = p
		end
	end
	placeCursor()
end

-- Drag a placed part: pick it up off the ship...
local function liftPart(pr: Press)
	local i = pr.index :: number
	local part = design.parts[i]
	if not part then
		return
	end
	table.remove(design.parts, i)
	local m = table.remove(models, i)
	if m then
		m:Destroy()
	end
	pr.lifted = part
	pr.liftIndex = i
	selectedId = part.id
	rotation = part.r
	cursor = nil
	clearGhost()
	refreshStats()
end

-- ...and put it down where the pointer is (or back where it was if that doesn't work).
local function dropLifted(pr: Press)
	local part = pr.lifted
	local hit = mouseRay()
	local target = hit and targetPlacement(hit)
	cursor = target
	local placed = target ~= nil and placeCursor()
	if placed then
		local ok, problems = ShipValidate.check(design, nil)
		for _, pr2 in problems do
			if not ok and string.find(pr2, "isn't connected") then
				-- that would leave pieces floating: undo
				table.remove(design.parts)
				local m = table.remove(models)
				if m then
					m:Destroy()
				end
				placed = false
				Toast.show("That would leave parts floating. Moved it back.", "bad")
				break
			end
		end
	end
	if not placed then
		table.insert(design.parts, pr.liftIndex :: number, part)
		rebuildAll()
	end
	cursor = nil
	refreshStats()
end

function Builder.removeIndex(i: number)
	local p = design.parts[i]
	local def = p and Parts.byId[p.id]
	-- removing a part must not leave pieces floating
	local copy = Util.deepCopy(design)
	table.remove(copy.parts, i)
	if def and def.type ~= "cockpit" and #copy.parts > 0 then
		local ok, problems = ShipValidate.check(copy, nil)
		for _, pr in problems do
			if not ok and string.find(pr, "isn't connected") then
				Toast.show("Removing that would leave parts floating.", "bad")
				return
			end
		end
	end
	table.remove(design.parts, i)
	local m = table.remove(models, i)
	if m then
		m:Destroy()
	end
	refreshStats()
end

----------------------------------------------------------------------------------------
-- camera
----------------------------------------------------------------------------------------
local function updateCamera()
	local cam = workspace.CurrentCamera
	local focus = ShipAssembler.gridCenter(origin).Position - origin.UpVector * (Game.GRID.y * Game.CELL * 0.25)
	local offset = CFrame.fromAxisAngle(origin.UpVector, camYaw) * origin.Rotation * CFrame.Angles(-camPitch, 0, 0)
	local pos = focus + offset.LookVector * -camDist
	cam.CFrame = CFrame.lookAt(pos, focus, origin.UpVector)
end

----------------------------------------------------------------------------------------
-- open / close / save
----------------------------------------------------------------------------------------
local function hideShip(hide: boolean)
	pcall(function()
		player:SetAttribute("Building", hide)
	end)
	if hide then
		local ships = workspace:FindFirstChild("Ships")
		if not ships then
			return
		end
		for _, s in ships:GetChildren() do
			if s:GetAttribute("OwnerId") == player.UserId then
				for _, d in s:GetDescendants() do
					-- pattern Textures and Decals too, or the overlay floats on screen (Ryan, Dec 14)
					if d:IsA("BasePart") or d:IsA("Decal") then
						hiddenShipParts[d] = (d :: any).LocalTransparencyModifier
						;(d :: any).LocalTransparencyModifier = 1
					end
				end
			end
		end
	else
		for p, v in hiddenShipParts do
			if p.Parent then
				(p :: any).LocalTransparencyModifier = v
			end
		end
		hiddenShipParts = {}
	end
end

function Builder.close()
	if not isOpen then
		return
	end
	isOpen = false
	gui.Enabled = false
	pcall(function() -- tool bar (Blaster) back
		game:GetService("StarterGui"):SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, true)
		game:GetService("ProximityPromptService").Enabled = true
	end)
	clearGhost()
	for _, m in models do
		m:Destroy()
	end
	models = {}
	if folder then
		folder:Destroy()
		folder = nil
	end
	if renderConn then
		renderConn:Disconnect()
		renderConn = nil
	end
	for _, c in inputConns do
		c:Disconnect()
	end
	inputConns = {}
	hideShip(false)
	UserInputService.MouseBehavior = Enum.MouseBehavior.Default
	local cam = workspace.CurrentCamera
	cam.CameraType = Enum.CameraType.Custom
	press = nil
	local c = controls()
	if c then
		pcall(function()
			c:Enable()
		end)
	end
end

local function openInner()
	if isOpen then
		return
	end
	local p = State.profile
	plate = findPlate()
	if not p or not plate then
		local st = p and p.data and p.data.station
		local hasHangar = false
		for _, m in (st and st.modules or {}) :: { any } do
			if m.id == "hangar" then
				hasHangar = true
			end
		end
		Toast.show(if st and not hasHangar then "Build your Hangar first: step on a green build pad." else "Your station is still loading...", "bad")
		return
	end
	local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	if humanoid and humanoid.Sit then
		Toast.show("Leave your pilot seat first.", "bad")
		return
	end
	isOpen = true
	pcall(function() -- the tool bar (Blaster) sat on top of the bottom buttons
		game:GetService("StarterGui"):SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, false)
		game:GetService("ProximityPromptService").Enabled = false -- no "Ship Builder" prompt behind the panels
	end)
	design = emptyDesign()
	origin = ShipAssembler.gridOrigin(plate :: BasePart)
	local f = Instance.new("Folder")
	f.Name = "BuilderPreview"
	f.Parent = workspace
	folder = f
	-- faint build grid, only while the builder is open
	local grid = Instance.new("Folder")
	grid.Name = "GridLines"
	grid.Parent = f
	local g = Game.GRID
	local W, L = g.x * Game.CELL, g.z * Game.CELL
	local function line(cf: CFrame, size: Vector3)
		local ln = Instance.new("Part")
		ln.Anchored = true
		ln.CanCollide = false
		ln.CanQuery = false
		ln.CanTouch = false
		ln.Material = Enum.Material.Neon
		ln.Color = T.edge
		ln.Transparency = 0.7
		ln.Size = size
		ln.CFrame = cf
		ln.Parent = grid
	end
	for x = 0, g.x do
		line(origin * CFrame.new(x * Game.CELL, 0.03, L / 2), Vector3.new(0.08, 0.04, L))
	end
	for z = 0, g.z do
		line(origin * CFrame.new(W / 2, 0.03, z * Game.CELL), Vector3.new(W, 0.04, 0.08))
	end
	gui.Enabled = true
	workspace.CurrentCamera.CameraType = Enum.CameraType.Scriptable
	refreshPalette()
	Builder.loadSlot(p.data.activeDesign or 1)

	local lastAwayCheck = 0
	renderConn = RunService.RenderStepped:Connect(function()
		-- close automatically once you sit in your ship or leave the hangar
		if os.clock() - lastAwayCheck > 0.25 then
			lastAwayCheck = os.clock()
			local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
			if (hum and hum.Sit) or not Builder.nearHangar() then
				task.defer(Builder.close)
				return
			end
		end
		local ok, err = pcall(updateCamera)
		if not ok then
			report("camera", err)
		end
		ok, err = pcall(updateGhost)
		if not ok then
			report("preview", err)
		end
	end)

	local inset = GuiService:GetGuiInset()
	local function isPointer(input: InputObject): boolean
		return input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch
	end
	-- Is this screen point over one of the builder's panels or any button?
	local function overGui(raw: Vector2): boolean
		local pg = player:FindFirstChildOfClass("PlayerGui")
		if not pg then
			return false
		end
		local ok, objs = pcall(function()
			return (pg :: PlayerGui):GetGuiObjectsAtPosition(raw.X, raw.Y)
		end)
		if not ok then
			return false
		end
		for _, o in objs do
			if o.Visible and (o:IsA("GuiButton") or o:IsA("TextBox") or (o:IsDescendantOf(gui) and o.BackgroundTransparency < 1)) then
				return true
			end
		end
		return false
	end
	local function setPointer(raw: Vector2)
		pointer = raw + inset
		pointerMoved = true
	end

	table.insert(inputConns, UserInputService.InputBegan:Connect(function(input, processed)
		if input.UserInputType == Enum.UserInputType.MouseButton2 then
			rightDown = true
			UserInputService.MouseBehavior = Enum.MouseBehavior.LockCurrentPosition
			return
		end
		if isPointer(input) then
			-- don't trust `processed` alone: check what's actually under the pointer
			local raw = Vector2.new(input.Position.X, input.Position.Y)
			if overGui(raw) then
				return
			end
			setPointer(raw)
			local pr: Press = { kind = "world", start = raw, moved = false }
			if not deleteMode then
				local hit = mouseRay()
				pr.index = if hit and hit.Instance then partIndexFromHit(hit.Instance) else nil
			end
			press = pr
			return
		end
		if processed then
			return
		end
		if input.KeyCode == Enum.KeyCode.R then
			rotation = (rotation + 1) % 4
		elseif input.KeyCode == Enum.KeyCode.Left then
			nudge(-1, 0, 0)
		elseif input.KeyCode == Enum.KeyCode.Right then
			nudge(1, 0, 0)
		elseif input.KeyCode == Enum.KeyCode.Up then
			nudge(0, 0, -1)
		elseif input.KeyCode == Enum.KeyCode.Down then
			nudge(0, 0, 1)
		elseif input.KeyCode == Enum.KeyCode.PageUp or input.KeyCode == Enum.KeyCode.E then
			nudge(0, 1, 0)
		elseif input.KeyCode == Enum.KeyCode.PageDown or input.KeyCode == Enum.KeyCode.Q then
			nudge(0, -1, 0)
		elseif input.KeyCode == Enum.KeyCode.Return or input.KeyCode == Enum.KeyCode.Space then
			pcall(placeCursor)
		elseif input.KeyCode == Enum.KeyCode.X or input.KeyCode == Enum.KeyCode.Delete then
			local result = mouseRay()
			local i = result and partIndexFromHit(result.Instance)
			if i then
				Builder.removeIndex(i)
			end
		elseif input.KeyCode == Enum.KeyCode.Escape then
			Builder.close()
		end
	end))
	table.insert(inputConns, UserInputService.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton2 then
			rightDown = false
			UserInputService.MouseBehavior = Enum.MouseBehavior.Default
			return
		end
		local pr = press
		if not pr or not isPointer(input) then
			return
		end
		press = nil
		local raw = Vector2.new(input.Position.X, input.Position.Y)
		local ok, err = pcall(function()
			if pr.lifted then
				setPointer(raw)
				dropLifted(pr)
			elseif pr.kind == "palette" then
				-- dragged a part out of the list and let go over the pad
				if pr.moved and not overGui(raw) then
					setPointer(raw)
					placeAtMouse()
					refreshPalette()
				end
			elseif not pr.moved then
				setPointer(raw)
				placeAtMouse()
			end
		end)
		if not ok then
			report("place", err)
		end
	end))
	table.insert(inputConns, UserInputService.InputChanged:Connect(function(input: InputObject, processed: boolean)
		if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
			local raw = Vector2.new(input.Position.X, input.Position.Y)
			local pr = press
			if pr and not pr.moved and (raw - pr.start).Magnitude > 10 then
				pr.moved = true
				if pr.kind == "world" and pr.index and not deleteMode then
					liftPart(pr)
				end
			end
			if pr and pr.kind == "world" and pr.moved and not pr.lifted and input.UserInputType == Enum.UserInputType.Touch then
				-- one-finger drag on empty space turns the camera (phones and iPads)
				camYaw -= input.Delta.X * 0.008
				camPitch = math.clamp(camPitch + input.Delta.Y * 0.006, math.rad(5), math.rad(80))
			elseif input.UserInputType == Enum.UserInputType.Touch or not overGui(raw) or pr then
				setPointer(raw)
			end
		end
		if input.UserInputType == Enum.UserInputType.MouseMovement and rightDown then
			camYaw -= input.Delta.X * 0.008
			camPitch = math.clamp(camPitch + input.Delta.Y * 0.006, math.rad(5), math.rad(80))
		elseif input.UserInputType == Enum.UserInputType.MouseWheel and not processed then
			camDist = math.clamp(camDist - input.Position.Z * 6, 20, 160)
		end
	end))

	-- risky bits last, so they can never leave the builder half-open
	pcall(hideShip, true)
	task.spawn(function()
		local c = controls()
		if c then
			pcall(function()
				c:Disable()
			end)
		end
	end)
end

function Builder.open()
	local ok, err = xpcall(openInner, debug.traceback)
	if not ok then
		report("open", err)
		pcall(Builder.close)
	end
end

-- True when you're close enough to your own hangar to use the builder.
function Builder.nearHangar(): boolean
	local p = findPlate()
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	return p ~= nil and hrp ~= nil and ((hrp :: BasePart).Position - (p :: BasePart).Position).Magnitude < 160
end

local function save(): boolean
	design.name = if nameBox.Text ~= "" then nameBox.Text else "My Ship"
	local ok, msg = Remotes.func("SaveDesign"):InvokeServer(slot, design)
	Toast.show(msg, if ok then "good" else "bad")
	return ok
end

----------------------------------------------------------------------------------------
-- UI layout
----------------------------------------------------------------------------------------
local function buildUI()
	gui = Kit.screen("Builder", 5)
	gui.Enabled = false

	-- left: parts palette
	local left = Kit.panel({ Size = UDim2.new(0, 290, 1, -150), Position = UDim2.new(0, 12, 0, 12), Parent = gui })
	Kit.label("SHIP PARTS", { Position = UDim2.new(0, 14, 0, 8), Font = T.bold, TextColor3 = T.edge, TextSize = 18, Parent = left })
	tabs = Kit.new("Frame", { Position = UDim2.new(0, 10, 0, 34), Size = UDim2.new(1, -20, 0, 76), BackgroundTransparency = 1, Parent = left })
	Kit.new("UIGridLayout", { CellSize = UDim2.new(0, 84, 0, 22), CellPadding = UDim2.new(0, 4, 0, 4), SortOrder = Enum.SortOrder.LayoutOrder, Parent = tabs })
	for i, t in Parts.TYPE_ORDER do
		local b = Kit.button(Parts.TYPE_NAMES[t], { TextSize = 12, LayoutOrder = i, Parent = tabs }, function()
			currentType = t
			refreshPalette()
		end)
		b:SetAttribute("Type", t)
	end
	-- design line filter: All, Sleek Military, Rocket Age, ...
	local lineBtn: TextButton
	local mineBtn: TextButton
	mineBtn = Kit.button("Unlocked Only: Off", { Position = UDim2.new(0.58, 0, 0, 114), Size = UDim2.new(0.42, -10, 0, 30), TextSize = 13, Parent = left }, function()
		onlyUnlocked = not onlyUnlocked
		mineBtn.Text = if onlyUnlocked then "Unlocked Only: On" else "Unlocked Only: Off"
		mineBtn.BackgroundColor3 = if onlyUnlocked then Color3.fromRGB(20, 90, 50) else T.panel2
		refreshPalette()
	end)
	lineBtn = Kit.button("Design: All", { Position = UDim2.new(0, 10, 0, 114), Size = UDim2.new(0.58, -14, 0, 30), TextSize = 13, Parent = left }, function()
		local ids = { "ALL" }
		for _, l in Parts.LINES do
			table.insert(ids, l.id)
		end
		local i = table.find(ids, currentLine) or 1
		currentLine = ids[i % #ids + 1]
		local l = Parts.lineById[currentLine]
		lineBtn.Text = "Design: " .. (if l then l.name else "All")
		refreshPalette()
	end)
	-- rarity filter chips: All, T1 ... T6 (colored by tier)
	tierChips = Kit.new("Frame", { Position = UDim2.new(0, 10, 0, 150), Size = UDim2.new(1, -20, 0, 34), BackgroundTransparency = 1, Parent = left }, {
		Kit.list(Enum.FillDirection.Horizontal, 3),
	})
	local function paintChips()
		for _, c in tierChips:GetChildren() do
			if c:IsA("TextButton") then
				local t = c:GetAttribute("Tier") :: number
				local on = t == currentTier
				c.BackgroundColor3 = if on then Color3.fromRGB(30, 60, 80) else T.panel2
				local st = c:FindFirstChildOfClass("UIStroke")
				if st then
					st.Thickness = if on then 3 else 1
				end
			end
		end
	end
	for t = 0, 6 do
		local chip = Kit.button(if t == 0 then "All" else "T" .. t, {
			Size = UDim2.new(0, if t == 0 then 40 else 33, 0, 34),
			TextSize = 13,
			LayoutOrder = t,
			TextColor3 = if t == 0 then T.text else Util.color(Tiers.get(t).glow),
			Parent = tierChips,
		}, function()
			currentTier = t
			paintChips()
			refreshPalette()
		end)
		chip:SetAttribute("Tier", t)
		local st = chip:FindFirstChildOfClass("UIStroke")
		if st and t > 0 then
			st.Color = Util.color(Tiers.get(t).glow)
		end
	end
	paintChips()
	palette = Kit.new("ScrollingFrame", {
		Position = UDim2.new(0, 10, 0, 190),
		Size = UDim2.new(1, -14, 1, -198),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 6,
		Parent = left,
	}, { Kit.list(Enum.FillDirection.Vertical, 6) })

	-- right: stats
	-- as tall as the parts panel (stops above the bottom bar) and scrolls on short screens
	local rightPanel = Kit.panel({ Size = UDim2.new(0, 290, 1, -150), Position = UDim2.new(1, -302, 0, 12), ClipsDescendants = true, Parent = gui })
	statsPanel = rightPanel
	local right = Kit.new("ScrollingFrame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 6,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
		Parent = rightPanel,
	})
	Kit.padding(14).Parent = right
	Kit.list(Enum.FillDirection.Vertical, 6).Parent = right
	Kit.label("SHIP STATS", { Font = T.bold, TextColor3 = T.edge, TextSize = 18, LayoutOrder = 0, Parent = right })
	starsLabel = Kit.label("★☆☆☆☆", { Font = T.bold, TextColor3 = T.gold, TextSize = 26, Size = UDim2.new(1, 0, 0, 28), LayoutOrder = 1, Parent = right })
	speedBar = Kit.bar("Speed", right, 2)
	handlingBar = Kit.bar("Handling", right, 3)
	powerBar = Kit.bar("Power", right, 4)
	toughBar = Kit.bar("Toughness", right, 5)
	cargoLabel = Kit.label("", { TextSize = 15, Font = T.bold, TextWrapped = true, Size = UDim2.new(1, 0, 0, 38), TextColor3 = T.text, LayoutOrder = 6, Parent = right })
	costLabel = Kit.label("", { TextSize = 13, Font = T.bold, TextWrapped = true, TextYAlignment = Enum.TextYAlignment.Top, Size = UDim2.new(1, 0, 0, 52), TextColor3 = T.good, LayoutOrder = 7, Parent = right })
	warningsLabel = Kit.label("", {
		TextSize = 13,
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
		Size = UDim2.new(1, 0, 0, 80),
		LayoutOrder = 8,
		Parent = right,
	})
	modelHint = Kit.label("", {
		TextSize = 13,
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
		Size = UDim2.new(1, 0, 0, 84),
		TextColor3 = T.gold,
		LayoutOrder = 9,
		Visible = false,
		Parent = right,
	})

	statusLabel = Kit.label("", {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 14),
		Size = UDim2.new(1, -640, 0, 44), -- between the two side panels, never over them
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Center,
		Font = T.bold,
		TextSize = 18,
		TextStrokeTransparency = 0.3,
		Parent = gui,
	})

	debugLabel = Kit.label("", {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 60),
		Size = UDim2.new(1, -640, 0, 18),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextSize = 12,
		Visible = (pcall(function() return RunService:IsStudio() end) and RunService:IsStudio()) and not UserInputService.TouchEnabled, -- test info, Studio only
		TextColor3 = T.dim,
		TextStrokeTransparency = 0.5,
		Parent = gui,
	})

	-- control panel (touch friendly, plain words): camera, rotate, PLACE, and an optional
	-- "Fine adjust" section that nudges the ghost one cell at a time
	local pad = Kit.panel({ Size = UDim2.new(0, 230, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -312, 1, -142), Parent = gui })
	Kit.padding(8).Parent = pad
	Kit.list(Enum.FillDirection.Vertical, 6).Parent = pad
	local order = 0
	local function row(height: number): Frame
		order += 1
		local r = Kit.new("Frame", { Size = UDim2.new(1, 0, 0, height), BackgroundTransparency = 1, LayoutOrder = order, Parent = pad }, {
			Kit.list(Enum.FillDirection.Horizontal, 4),
		})
		return r
	end
	local function btn(parent: Instance, text: string, w: number, h: number, fn: () -> (), color: Color3?, textSize: number?): TextButton
		return Kit.button(text, { Size = UDim2.new(0, w, 0, h), TextSize = textSize or 14, BackgroundColor3 = color or T.panel2, Parent = parent }, function()
			local ok, err = pcall(fn)
			if not ok then
				report("button", err)
			end
		end)
	end
	-- slim by default: Rotate / Raise / Lower and PLACE. "More" opens camera turn/zoom and
	-- one-cell nudges (handy on phones, where there's no mouse wheel or right-drag).
	local quick = row(44)
	btn(quick, "Rotate", 70, 44, function() rotation = (rotation + 1) % 4 end)
	btn(quick, "Raise", 68, 44, function() nudge(0, 1, 0) end)
	btn(quick, "Lower", 68, 44, function() nudge(0, -1, 0) end)
	btn(row(56), "PLACE", 214, 56, function() placeCursor() end, Color3.fromRGB(20, 110, 60), 24)
	local moreRows: { Frame } = {}
	local moreBtn: TextButton
	moreBtn = btn(row(30), "More controls", 214, 30, function()
		local show = not moreRows[1].Visible
		for _, r in moreRows do
			r.Visible = show
		end
		moreBtn.Text = if show then "Fewer controls" else "More controls"
	end, nil, 13)
	local camRow, r1, r2 = row(40), row(40), row(40)
	btn(camRow, "Turn L", 50, 40, function() camYaw -= 0.4 end, nil, 13)
	btn(camRow, "Turn R", 50, 40, function() camYaw += 0.4 end, nil, 13)
	btn(camRow, "Zoom +", 50, 40, function() camDist = math.clamp(camDist - 15, 20, 160) end, nil, 13)
	btn(camRow, "Zoom -", 50, 40, function() camDist = math.clamp(camDist + 15, 20, 160) end, nil, 13)
	btn(r1, "Left", 68, 40, function() nudge(-1, 0, 0) end, nil, 13)
	btn(r1, "Forward", 70, 40, function() nudge(0, 0, -1) end, nil, 13)
	btn(r1, "Right", 68, 40, function() nudge(1, 0, 0) end, nil, 13)
	btn(r2, "Back", 214, 40, function() nudge(0, 0, 1) end, nil, 13)
	moreRows = { camRow, r1, r2 }
	for _, r in moreRows do
		r.Visible = false
	end

	-- help (under stats)
	local help = Kit.panel({ Size = UDim2.new(0, 290, 0, 96), Position = UDim2.new(1, -302, 0, 382), Parent = gui })
	Kit.padding(10).Parent = help
	Kit.label("Drag a part from the list onto the pad, or tap the pad.\nDrag a placed part to move it. R rotates, X deletes.\nRight-drag or one-finger drag turns the camera.\nParts must touch each other; keep engine backs clear.", {
		Size = UDim2.new(1, 0, 1, 0),
		TextSize = 12,
		TextColor3 = T.dim,
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
		Parent = help,
	})

	-- bottom bar
	local bottom = Kit.panel({ Size = UDim2.new(1, -24, 0, 124), Position = UDim2.new(0, 12, 1, -132), Parent = gui })
	Kit.label("Design", { Position = UDim2.new(0, 14, 0, 8), Size = UDim2.new(0, 60, 0, 20), Font = T.bold, TextColor3 = T.dim, Parent = bottom })
	slotRow = Kit.new("Frame", { Position = UDim2.new(0, 76, 0, 4), Size = UDim2.new(0, 420, 0, 34), BackgroundTransparency = 1, Parent = bottom }, {
		Kit.list(Enum.FillDirection.Horizontal, 4),
	})
	nameBox = Kit.new("TextBox", {
		Position = UDim2.new(0, 14, 0, 44),
		Size = UDim2.new(0, 220, 0, 32),
		BackgroundColor3 = Color3.fromRGB(8, 12, 20),
		TextColor3 = T.text,
		PlaceholderText = "Ship name",
		Font = T.bold,
		TextSize = 15,
		ClearTextOnFocus = false,
		Text = "",
		Parent = bottom,
	}, { Kit.corner(8), Kit.stroke(T.edge, 1, 0.6) })

	-- one paint button; special paints (found in paint cans) show their name
	addSwatch = function(row: Instance, key: string, hex: string)
		local fx = Paints.byId[hex]
		local b = Kit.button("", { Size = UDim2.new(0, 92, 0, 64), BackgroundColor3 = Util.color(hex), Parent = row }, function()
			design.colors[key] = hex
			rebuildAll()
			clearGhost()
			refreshPaintRows()
			drawPatternPicker() -- pattern previews follow the new Main color
		end)
		b:SetAttribute("Hex", hex)
		PaintFx.swatch(b, hex)
		-- every color shows its name (Ryan, Dec 14)
		Kit.label(if fx then fx.name else Items.paintName(hex), { Size = UDim2.new(1, -2, 0, 28), Position = UDim2.new(0, 1, 1, -29), TextSize = 12, Font = T.bold, TextWrapped = true, BackgroundTransparency = 0.3, BackgroundColor3 = Color3.new(0, 0, 0), ZIndex = 5, Parent = b })
	end
	-- Colors and patterns live in their own big pop-up (Ryan, Dec 14: the bottom bar was cramped)
	local pinner
	patternWin, pinner = Kit.window(gui, "Paint Your Ship", UDim2.new(0, 340, 0, 560))
	-- docked on the right and see-through, so you watch the ship change as you pick (Ryan)
	patternWin.AnchorPoint = Vector2.new(1, 0)
	patternWin.Position = UDim2.new(1, -8, 0, 8)
	patternWin.BackgroundTransparency = 0.35
	local paintScroll = Kit.new("ScrollingFrame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 8, AutomaticCanvasSize = Enum.AutomaticSize.Y, CanvasSize = UDim2.new(), Parent = pinner }, {
		Kit.list(Enum.FillDirection.Vertical, 8),
	}) :: any
	local order = 0
	local function section(title: string)
		order += 1
		Kit.label(title, { Size = UDim2.new(1, -12, 0, 26), Font = T.bold, TextSize = 18, TextXAlignment = Enum.TextXAlignment.Left, LayoutOrder = order, Parent = paintScroll })
	end
	local function wrapGrid(gap: number): Frame
		order += 1
		local layout = Kit.list(Enum.FillDirection.Horizontal, gap)
		pcall(function()
			(layout :: any).Wraps = true
		end)
		return Kit.new("Frame", { Size = UDim2.new(1, -12, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, LayoutOrder = order, Parent = paintScroll }, { layout }) :: Frame
	end
	local function paintRow(key: string, title: string, colors: { string }): Frame
		section(title)
		local row = wrapGrid(8)
		row:SetAttribute("Key", key)
		for _, hex in colors do
			(addSwatch :: any)(row, key, hex)
		end
		return row
	end
	mainRow = paintRow("main", "Main color", StationConfig.PAINTS.main)
	accentRow = paintRow("accent", "Accent color", StationConfig.PAINTS.accent)
	section("Pattern (shades over your Main color)")
	patternGrid = wrapGrid(8)
	-- paint bucket button, same as at the station (Ryan, Dec 16)
	patternBtn, setBucketColor = Kit.paintBucket({ Position = UDim2.new(0, 250, 0, 44), Size = UDim2.new(0, 72, 0, 72), Parent = bottom }, function()
		patternWin.Visible = true
		refreshPaintRows()
		drawPatternPicker()
	end)

	-- action buttons
	local actions = Kit.new("Frame", { AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -12, 0, 10), Size = UDim2.new(0, 560, 0, 104), BackgroundTransparency = 1, Parent = bottom })
	Kit.new("UIGridLayout", { CellSize = UDim2.new(0, 134, 0, 48), CellPadding = UDim2.new(0, 6, 0, 6), SortOrder = Enum.SortOrder.LayoutOrder, HorizontalAlignment = Enum.HorizontalAlignment.Right, Parent = actions })
	local touch = UserInputService.TouchEnabled
	local delOff = if touch then "Delete: Off" else "Delete: Off  [X]"
	Kit.button(if touch then "Rotate" else "Rotate  [R]", { LayoutOrder = 1, Parent = actions }, function()
		rotation = (rotation + 1) % 4
	end)
	deleteBtn = Kit.button(delOff, { LayoutOrder = 2, Parent = actions }, function()
		deleteMode = not deleteMode
		deleteBtn.Text = if deleteMode then "Delete: ON" else delOff
		deleteBtn.TextColor3 = if deleteMode then T.bad else T.text
	end)
	Kit.button("New Ship", { LayoutOrder = 3, BackgroundColor3 = Color3.fromRGB(60, 24, 34), Parent = actions }, function()
		Builder.newShip()
	end)
	Kit.button("Starter", { LayoutOrder = 3, Parent = actions }, function()
		design = Util.deepCopy(Parts.starterDesign())
		rebuildAll()
		clearGhost()
		refreshStats()
		Toast.show("Loaded the starter ship. Save to keep it in this slot.", "info")
	end)
	Kit.button("Close", { LayoutOrder = 4, Parent = actions }, function()
		Builder.close()
	end)
	Kit.button("Save", { LayoutOrder = 5, BackgroundColor3 = Color3.fromRGB(20, 50, 80), Parent = actions }, function()
		save()
	end)
	Kit.button("Save & Launch", { LayoutOrder = 6, BackgroundColor3 = Color3.fromRGB(20, 80, 50), Parent = actions }, function()
		if save() then
			Builder.close()
			local ok, msg = Remotes.func("LaunchShip"):InvokeServer(slot)
			Toast.show(msg, if ok then "good" else "bad")
		end
	end)

	State.changed:Connect(function()
		if isOpen then
			refreshPalette()
			refreshSlots()
		end
	end)
end

-- current design being edited (used by tests)
-- Start from an empty pad: place a cockpit, then attach parts one by one.
function Builder.newShip()
	local keepName = design.name
	design = emptyDesign()
	design.name = if keepName and keepName ~= "" then keepName else "New Ship"
	selectedId = "cockpit_t1"
	currentType = "cockpit"
	cursor = nil
	rebuildAll()
	clearGhost()
	refreshPalette()
	refreshStats()
	Toast.show("Empty pad. Place any part, then attach more one by one. Add a cockpit before you launch.", "info")
end

function Builder._select(id: string)
	selectedId = id
end

function Builder._design(): any
	return design
end

function Builder.isOpen(): boolean
	return isOpen
end

function Builder.init()
	buildUI()
end

return Builder
