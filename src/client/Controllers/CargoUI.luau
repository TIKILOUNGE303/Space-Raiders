--!strict
-- Inventory window: three drag-and-drop grids side by side.
--   Bag   - what you carry on foot (20 slots, grows as you level)
--   Ship  - your ship's hold (30 with the starter cargo pod) + gold safe slots
--   Vault - at your station's storage bay, can never be stolen
-- Drag an item inside a grid to move it, onto another grid to transfer it, or onto a
-- gold safe slot to lock it. Works with mouse and touch. The server checks everything.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")
local Items = require(Config:WaitForChild("Items"))
local Parts = require(Config:WaitForChild("Parts"))
local Tiers = require(Config:WaitForChild("Tiers"))
local CargoGrid = require(Shared:WaitForChild("CargoGrid"))
local ItemIcons = require(Shared:WaitForChild("ItemIcons"))
local PartVisuals = require(Shared:WaitForChild("PartVisuals"))
local Game = require(Config:WaitForChild("Game"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local Util = require(Shared:WaitForChild("Util"))
local Kit = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("Kit"))
local State = require(script.Parent:WaitForChild("State"))
local Toast = require(script.Parent:WaitForChild("Toast"))

local CargoUI = {}
local T = Kit.Theme
local CELL = 44
local COLS = 5
local GRID_W = COLS * CELL + 10
local VISIBLE_ROWS = 6
local ICONS = { material = "⚙", seed = "🌱", crystal = "💎", blueprint = "📘", plant = "🌿", part = "🔧", paint = "🎨", pattern = "🦓", coin = "🪙", key = "🔑" }
local TITLES = { bag = "Bag (on you)", ship = "Ship Hold", vault = "Vault (safe)", bay = "Storage Bay (raiders can steal)", crate = "Storage Crate", loot = "Loot Box" }
local COLUMN_ORDER = { "loot", "bag", "ship", "vault", "bay", "crate" }
local StationConfig = require(Config:WaitForChild("Station"))
local Paints = require(Config:WaitForChild("Paints"))
local Patterns = require(Config:WaitForChild("Patterns"))
local PaintFx = require(Shared:WaitForChild("PaintFx"))

type Sel = { kind: string, index: number } -- kind: bag / ship / vault / safe
type Column = { name: string, root: Frame, title: TextLabel, grid: ScrollingFrame, safe: Frame? }

local player = Players.LocalPlayer
local win: Frame
local body: Frame
local infoFrame: Frame
local stationBar: Frame
local barTitle: TextLabel
local storageButtons: { GuiObject } = {}
local toShipButton: GuiObject
local columns: { [string]: Column } = {}
local storageMode = false
local selected: Sel? = nil

local function act(action: string, ...: any)
	local ok, msg = Remotes.func("CargoAction"):InvokeServer(action, ...)
	if msg and msg ~= "" then
		Toast.show(msg, if ok then "good" else "bad")
	end
	if ok then
		selected = nil
	end
	CargoUI.refresh()
end

----------------------------------------------------------------------------------------
-- what can I reach right now? (the server re-checks)
----------------------------------------------------------------------------------------
local function rootPos(): Vector3?
	local hrp = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
	return if hrp then hrp.Position else nil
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

-- Vault and selling: only standing at your storage bay terminal (the server re-checks).
local function atStorage(): boolean
	local pos, st = rootPos(), ownModel("Stations")
	if not pos or not st then
		return false
	end
	for _, d in (st :: Model):GetDescendants() do
		if d:IsA("BasePart") and d:GetAttribute("StorageTerminal") then
			return ((d :: BasePart).CFrame.Position - (pos :: Vector3)).Magnitude <= 20
		end
	end
	return false
end

-- Sitting in your own ship's seat?
local function seatedInShip(): boolean
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local ship = ownModel("Ships")
	return hum ~= nil and hum.SeatPart ~= nil and ship ~= nil and hum.SeatPart:IsDescendantOf(ship)
end

local function nearShip(): boolean
	local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	if humanoid and humanoid.Sit then
		return true
	end
	local pos, ship = rootPos(), ownModel("Ships")
	return pos ~= nil and ship ~= nil and ((ship :: Model):GetPivot().Position - (pos :: Vector3)).Magnitude <= 45
end

-- Index of your own storage crate within reach (the server re-checks), or nil.
local function nearCrate(): number?
	local pos = rootPos()
	local stations = workspace:FindFirstChild("Stations")
	if not pos or not stations then
		return nil
	end
	local best, bestD = nil, 12
	for _, d in stations:GetDescendants() do
		if d.Name == "StorageCrate" and d:IsA("Model") and d:GetAttribute("OwnerId") == player.UserId then
			local box = d:FindFirstChild("Box") :: BasePart?
			if box then
				local dist = (box.Position - (pos :: Vector3)).Magnitude
				if dist < bestD then
					best, bestD = d:GetAttribute("CrateIndex") :: number?, dist
				end
			end
		end
	end
	return best
end
local crateIndex: number? = nil

-- the loot column only shows while you stand at the open box
local function nearLootBox(l: any): boolean
	local char = game:GetService("Players").LocalPlayer.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not hrp or typeof(l.pos) ~= "Vector3" then
		return hrp ~= nil
	end
	return (hrp.Position - l.pos).Magnitude <= 30
end

local function holdOf(d: any, name: string): any
	if name == "loot" then
		local l = State.profile and State.profile.loot
		return if l then { items = l.items or {}, safe = {} } else { items = {}, safe = {} }
	end
	if name == "crate" then
		local c = crateIndex and d.crates and d.crates[crateIndex]
		return if c then c.hold else { items = {}, safe = {} }
	end
	if name == "bag" then
		return d.backpack
	elseif name == "ship" then
		return d.cargo
	elseif name == "bay" then
		return d.bay or { items = {}, safe = {}, width = 8 }
	end
	return d.vault
end

local function rowsOf(p: any, name: string): number
	if name == "loot" then
		return if p.loot then p.loot.rows or 2 else 2
	end
	if name == "crate" then
		local c = crateIndex and p.data.crates and p.data.crates[crateIndex]
		local def = c and (StationConfig.CRATES :: any)[c.size]
		return if def then def.rows else 2
	end
	if name == "bag" then
		return p.backpackRows or 4
	elseif name == "ship" then
		return p.cargoRows or 6
	elseif name == "bay" then
		return p.bayRows or 5
	end
	return p.vaultRows or 4
end

----------------------------------------------------------------------------------------
-- drag and drop
----------------------------------------------------------------------------------------
type Drag = { kind: string, index: number, entry: any, tile: GuiObject, ghost: Frame, start: Vector2, grab: Vector2, moved: boolean, r: number, onClick: () -> () }
local drag: Drag? = nil
local overlay: ScreenGui

local function cellPixels(grid: GuiObject): number
	-- CELL after any UIScale on the window (the vault grid is wider than the others)
	local cols = (grid:GetAttribute("Cols") :: number?) or COLS
	return grid.AbsoluteSize.X / (cols * CELL + 10) * CELL
end

local function inside(gui: GuiObject, p: Vector2): boolean
	if not gui.Visible then
		return false
	end
	local a, sz = gui.AbsolutePosition, gui.AbsoluteSize
	return p.X >= a.X and p.Y >= a.Y and p.X <= a.X + sz.X and p.Y <= a.Y + sz.Y
end

-- Safe-slot selection kinds: "safe" = ship safe slot, "bagsafe" = personal (bag) safe slot.
local function safeOwner(kind: string): string?
	return if kind == "safe" then "ship" elseif kind == "bagsafe" then "bag" else nil
end

local function safeList(d: any, owner: string): { any }
	local hold = if owner == "bag" then d.backpack else d.cargo
	return (hold and hold.safe) or {}
end

local function freeSafeSlot(d: any, owner: string, item: any?): number?
	-- a matching stack with room first (crystals stack in safe slots), then an empty slot
	if item then
		local def = Items.byId[item.id]
		for i, v in safeList(d, owner) do
			if v and def and def.stack > 1 and v.id == item.id and v.data == item.data and v.n < def.stack then
				return i
			end
		end
	end
	for i, v in safeList(d, owner) do
		if not v then
			return i
		end
	end
	return nil
end

local function finishDrag(pos: Vector2)
	local d = drag
	drag = nil
	if not d then
		return
	end
	d.ghost:Destroy()
	d.tile.Visible = true
	if not d.moved then
		d.onClick()
		return
	end
	-- onto a safe slot (personal one under the bag, or the ship's)?
	for _, owner in { "bag", "ship" } do
		local col = columns[owner]
		if col.root.Visible and col.safe then
			for _, slot in (col.safe :: Frame):GetChildren() do
				if slot:IsA("Frame") and inside(slot, pos) then
					local from = safeOwner(d.kind)
					if from then
						act("safeMove", from, d.index, owner, slot.LayoutOrder)
					else
						act("lock", d.kind, d.index, owner, slot.LayoutOrder)
					end
					return
				end
			end
		end
	end
	-- onto a grid?
	for name, col in columns do
		if col.root.Visible and inside(col.grid, pos) then
			local px = cellPixels(col.grid)
			local rel = pos - col.grid.AbsolutePosition + col.grid.CanvasPosition - d.grab
			local x = math.floor(rel.X / px + 0.5)
			local y = math.floor(rel.Y / px + 0.5)
			local owner = safeOwner(d.kind)
			if owner then
				act("unlock", owner, d.index, name, { x = x, y = y, r = d.r or 0 })
				return
			end
			if name == d.kind then
				act("move", name, d.index, { x = x, y = y, r = d.r })
			else
				act("transfer", d.kind, d.index, name, { x = x, y = y, r = d.r })
			end
			return
		end
	end
	CargoUI.refresh() -- dropped somewhere else: snap back
end

local function startDrag(kind: string, index: number, e: any, tile: GuiObject, input: InputObject, onClick: () -> ())
	if drag then
		return
	end
	local pos = Vector2.new(input.Position.X, input.Position.Y)
	local ghost = tile:Clone() :: Frame
	for _, c in ghost:GetDescendants() do
		if c:IsA("GuiButton") then
			c.Active = false
		end
	end
	ghost.Size = UDim2.fromOffset(tile.AbsoluteSize.X, tile.AbsoluteSize.Y)
	ghost.Position = UDim2.fromOffset(tile.AbsolutePosition.X, tile.AbsolutePosition.Y)
	ghost.BackgroundTransparency = 0.2
	ghost.Visible = false
	ghost.Parent = overlay
	drag = {
		kind = kind,
		index = index,
		entry = e,
		tile = tile,
		ghost = ghost,
		start = pos,
		grab = pos - tile.AbsolutePosition,
		moved = false,
		r = e.r or 0,
		onClick = onClick,
	}
end

local function rotateDrag()
	local d = drag
	if not d then
		return
	end
	local def = Items.byId[d.entry.id]
	if not def or def.w == def.h then
		return
	end
	d.r = 1 - d.r
	local px = cellPixels(columns.bag.grid)
	local w, h = CargoGrid.size(def, d.r)
	d.ghost.Size = UDim2.fromOffset(w * px - 4, h * px - 4)
	d.grab = Vector2.new(math.min(d.grab.X, w * px - 8), math.min(d.grab.Y, h * px - 8))
end

----------------------------------------------------------------------------------------
-- drawing
----------------------------------------------------------------------------------------
-- Same look as the ship builder's part pictures (same colors and camera angle).
local partPicCache: { [string]: Model } = {}
local PIC_COLORS = { main = "#3B4654", accent = "#E3E8EE" }
local function partPicture(p: Parts.PartDef, tile: GuiObject): boolean
	local vp = Instance.new("ViewportFrame")
	vp.Name = "PartPicture"
	vp.Size = UDim2.new(1, -6, 1, -6)
	vp.Position = UDim2.new(0, 3, 0, 3)
	vp.BackgroundTransparency = 1
	vp.Ambient = Color3.fromRGB(170, 175, 190)
	vp.LightColor = Color3.new(1, 1, 1)
	vp.LightDirection = Vector3.new(-1, -2, -1)
	vp.Active = false
	vp.Parent = tile
	local ok = pcall(function()
		local key = p.id .. "#" .. PartVisuals.meshVersion()
		local template = partPicCache[key]
		if not template then
			local made = PartVisuals.create(p, PIC_COLORS, { noSeat = true })
			for _, d in made:GetDescendants() do
				if d:IsA("BasePart") then
					d.Anchored = true
				end
			end
			partPicCache[key] = made
			template = made
		end
		local m = template:Clone()
		m:PivotTo(CFrame.new())
		m.Parent = vp
		local size = Vector3.new(p.size[1], p.size[2], p.size[3]) * Game.CELL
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
	return ok
end

-- Other windows (market) show the same part pictures.
function CargoUI.partPicture(p: Parts.PartDef, tile: GuiObject): boolean
	return partPicture(p, tile)
end

local function itemTile(parent: Instance, e: any, pos: UDim2, size: UDim2, isSelected: boolean, kind: string, index: number, onClick: () -> ())
	local def = Items.byId[e.id]
	if not def then
		return
	end
	local color = Util.color(def.color)
	local tile = Kit.new("TextButton", {
		Text = "",
		AutoButtonColor = false,
		Position = pos,
		Size = size,
		BackgroundColor3 = color:Lerp(Color3.new(0, 0, 0), 0.6),
		BorderSizePixel = 0,
		Parent = parent,
	}, { Kit.corner(6), Kit.stroke(if isSelected then Color3.new(1, 1, 1) else color, if isSelected then 3 else 1.5, 0) })
	local name = def.name
	if e.data and Parts.byId[e.data] then
		local p = Parts.byId[e.data] :: Parts.PartDef
		name = p.name
		local stroke = tile:FindFirstChildOfClass("UIStroke")
		if stroke and not isSelected then
			if def.category == "blueprint" then
				-- Blueprints stand out with a thick gold frame (Ryan, Dec 14)
				stroke.Color = Color3.fromRGB(255, 200, 40)
				stroke.Thickness = 3
			else
				stroke.Color = Util.color(Tiers.get(p.tier).glow)
			end
		end
	end
	-- pattern cans use the paint can picture (Ryan), with the pattern in the corner swatch
	local icon = if def.category == "pattern" then (ItemIcons.get("paint_can") or ItemIcons.get(e.id)) else ItemIcons.get(e.id)
	if def.category == "pattern" and type(e.data) == "string" and Patterns.byKey[e.data] then
		local sw = Kit.new("Frame", {
			Name = "PaintSwatch",
			Size = UDim2.new(0.45, 0, 0.45, 0),
			Position = UDim2.new(0.05, 0, 0.5, 0),
			BackgroundColor3 = Color3.fromRGB(200, 205, 215),
			BorderSizePixel = 0,
			ClipsDescendants = true,
			ZIndex = 3,
			Parent = tile,
		}, { Kit.corner(4), Kit.stroke(Color3.new(1, 1, 1), 1, 0.3) })
		pcall(PaintFx.patternPreview, sw, e.data, Color3.fromRGB(200, 205, 215))
	end
	-- a paint can shows a little swatch of its color (all colors for fades, nebulas...)
	if def.category == "paint" and type(e.data) == "string" then
		local sw = Kit.new("Frame", {
			Name = "PaintSwatch",
			Size = UDim2.new(0.45, 0, 0.45, 0),
			Position = UDim2.new(0.05, 0, 0.5, 0),
			BackgroundColor3 = Util.color(Paints.baseHex(e.data)),
			BorderSizePixel = 0,
			ZIndex = 3,
			Parent = tile,
		}, { Kit.corner(4), Kit.stroke(Color3.new(1, 1, 1), 1, 0.3) })
		PaintFx.swatch(sw, e.data)
	end
	-- a found ship part shows the same 3D picture as that part in the ship builder
	if def.category == "part" and e.data and Parts.byId[e.data] then
		if partPicture(Parts.byId[e.data] :: Parts.PartDef, tile) then
			icon = "part"
		end
	elseif def.id == "vault_key" then
		-- Ryan (Dec 15): the key on the tile was too small, so draw a big gold key that fills it
		icon = "key"
		local gold = Color3.fromRGB(255, 194, 51)
		local keyArt = Kit.new("Frame", {
			BackgroundTransparency = 1,
			Size = UDim2.new(1, -8, 1, -8),
			Position = UDim2.new(0, 4, 0, 4),
			Rotation = -35,
			Parent = tile,
		})
		Kit.new("Frame", { -- ring
			BackgroundTransparency = 1,
			Size = UDim2.new(0.42, 0, 0.42, 0),
			Position = UDim2.new(0.02, 0, 0.29, 0),
			Parent = keyArt,
		}, { Kit.corner(100), Kit.stroke(gold, 5, 0) })
		Kit.new("Frame", { -- shaft
			BackgroundColor3 = gold,
			BorderSizePixel = 0,
			Size = UDim2.new(0.56, 0, 0.13, 0),
			Position = UDim2.new(0.42, 0, 0.435, 0),
			Parent = keyArt,
		})
		if type(e.data) == "string" then
			Kit.label(Game.planetName(e.data), {
				Size = UDim2.new(1, -4, 0, 12),
				Position = UDim2.new(0, 2, 0, 1),
				TextScaled = true,
				Font = T.bold,
				TextColor3 = gold,
				Parent = tile,
			})
		end
		for _, tx in { 0.72, 0.86 } do -- teeth
			Kit.new("Frame", {
				BackgroundColor3 = gold,
				BorderSizePixel = 0,
				Size = UDim2.new(0.09, 0, 0.17, 0),
				Position = UDim2.new(tx, 0, 0.56, 0),
				Parent = keyArt,
			})
		end
	elseif icon then
		Kit.new("ImageLabel", {
			Image = icon,
			BackgroundTransparency = 1,
			ScaleType = Enum.ScaleType.Fit,
			Size = UDim2.new(1, -6, 1, -6),
			Position = UDim2.new(0, 3, 0, 3),
			Parent = tile,
		})
	end
	Kit.label(if icon then name else (ICONS[def.category] or "") .. " " .. name, {
		Visible = icon == nil or def.w * def.h > 1,
		Size = if icon then UDim2.new(1, -6, 0, 14) else UDim2.new(1, -6, 1, -16),
		Position = UDim2.new(0, 3, 0, 2),
		TextWrapped = true,
		TextScaled = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		Font = T.bold,
		TextColor3 = T.text,
		Parent = tile,
	})
	if e.n > 1 then
		Kit.label("x" .. e.n, {
			Size = UDim2.new(1, -4, 0, 14),
			Position = UDim2.new(0, 0, 1, -15),
			TextXAlignment = Enum.TextXAlignment.Right,
			Font = T.bold,
			TextSize = 13,
			TextColor3 = color,
			Parent = tile,
		})
	end
	tile.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			startDrag(kind, index, e, tile, input, onClick)
		end
	end)
end

local function clear(frame: Instance)
	for _, c in frame:GetChildren() do
		if not c:IsA("UIListLayout") and not c:IsA("UIPadding") and not c:IsA("UIGridLayout") then
			c:Destroy()
		end
	end
end

local function used(hold: any): number
	return CargoGrid.usedCells(hold)
end

local function drawGrid(col: Column, hold: any, rows: number): number
	local grid = col.grid
	clear(grid)
	local cols = CargoGrid.width(hold)
	local gw = cols * CELL + 10
	grid:SetAttribute("Cols", cols)
	col.root.Size = UDim2.new(0, gw, 1, 0)
	grid.Size = UDim2.new(0, gw, 0, VISIBLE_ROWS * CELL + 4)
	grid.CanvasSize = UDim2.new(0, 0, 0, rows * CELL)
	for y = 0, rows - 1 do
		for x = 0, cols - 1 do
			Kit.new("Frame", {
				Position = UDim2.new(0, x * CELL, 0, y * CELL),
				Size = UDim2.new(0, CELL - 4, 0, CELL - 4),
				BackgroundColor3 = Color3.fromRGB(8, 12, 20),
				BorderSizePixel = 0,
				Parent = grid,
			}, { Kit.corner(6) })
		end
	end
	for i, e in hold.items do
		local def = Items.byId[e.id]
		if def then
			local w, h = CargoGrid.size(def, e.r)
			local isSel = selected ~= nil and selected.kind == col.name and selected.index == i
			itemTile(grid, e, UDim2.new(0, e.x * CELL, 0, e.y * CELL), UDim2.new(0, w * CELL - 4, 0, h * CELL - 4), isSel, col.name, i, function()
				if col.name == "loot" then
					-- tap to take: into the ship hold when flying, otherwise your bag
					act("transfer", "loot", i, if seatedInShip() then "ship" else "bag")
					return
				end
				selected = { kind = col.name, index = i }
				CargoUI.refresh()
			end)
		end
	end
	if col.name == "loot" then
		local l = State.profile and State.profile.loot
		col.title.Text = (if l and l.label then string.upper(l.label) else "LOOT BOX") .. "  (tap to take, drag in to swap)"
	else
		col.title.Text = string.format("%s  %d/%d", TITLES[col.name], used(hold), rows * cols)
	end
	return gw
end

local function drawSafe(col: Column, d: any)
	local safe = col.safe :: Frame
	clear(safe)
	local kind = if col.name == "bag" then "bagsafe" else "safe"
	for i, e in safeList(d, col.name) do
		local slot = Kit.new("Frame", {
			Size = UDim2.new(0, CELL - 4, 0, CELL - 4),
			BackgroundColor3 = Color3.fromRGB(30, 26, 8),
			BorderSizePixel = 0,
			LayoutOrder = i,
			Parent = safe,
		}, { Kit.corner(6), Kit.stroke(T.gold, 1.5, 0.2) })
		if e then
			local isSel = selected ~= nil and selected.kind == kind and selected.index == i
			itemTile(slot, e, UDim2.new(0, 0, 0, 0), UDim2.new(1, 0, 1, 0), isSel, kind, i, function()
				selected = { kind = kind, index = i }
				CargoUI.refresh()
			end)
		else
			Kit.label("🔒", { Size = UDim2.new(1, 0, 1, 0), TextXAlignment = Enum.TextXAlignment.Center, TextSize = 18, Parent = slot })
		end
	end
end

local function selectedEntry(d: any): any
	local s = selected
	if not s then
		return nil
	end
	local owner = safeOwner(s.kind)
	if owner then
		local e = safeList(d, owner)[s.index]
		return if e then e else nil
	end
	return holdOf(d, s.kind).items[s.index]
end

local function drawInfo(d: any, visible: { [string]: boolean })
	clear(infoFrame)
	local e = selectedEntry(d)
	local function hint(text: string, order: number, color: Color3?)
		Kit.label(text, { TextWrapped = true, Size = UDim2.new(1, 0, 0, 44), TextSize = 14, TextColor3 = color or T.dim, LayoutOrder = order, Parent = infoFrame })
	end
	if not e then
		selected = nil
		hint("Drag items to move them, or drag them onto another grid.", 1)
		hint("Drag a 1x1 item onto a gold safe slot to lock it. Locked items can't be stolen.", 2, T.gold)
		hint("Tap an item for more options.", 3)
		if not visible.ship then
			hint("Ship hold: walk up to your ship (or sit in it).", 4)
		end
		if not visible.vault then
			hint("Vault and selling: stand at the storage bay terminal in your base.", 5)
		end
		return
	end
	local s = selected :: Sel
	local def = Items.byId[e.id] :: Items.ItemDef
	local title = def.name
	local shown = e.data and Parts.byId[e.data] :: Parts.PartDef?
	if shown then
		title = (if def.category == "blueprint" then "Blueprint: " else "") .. shown.name
	elseif def.category == "paint" and type(e.data) == "string" and not Paints.byId[e.data] then
		title = "Paint Can: " .. Items.paintName(e.data)
	elseif def.category == "pattern" and type(e.data) == "string" and Patterns.byKey[e.data] then
		title = "Pattern Can: " .. Patterns.byKey[e.data].name
	elseif def.id == "vault_key" and type(e.data) == "string" then
		title = Game.planetName(e.data) .. " Vault Key (opens a vault on " .. Game.planetName(e.data) .. ")"
	end
	Kit.label(title, { Font = T.bold, TextSize = 17, TextWrapped = true, Size = UDim2.new(1, 0, 0, 40), LayoutOrder = 0, Parent = infoFrame })
	if shown then
		-- tap a Blueprint or found part: show the part itself (Ryan, Dec 14)
		local pic = Kit.new("Frame", {
			Size = UDim2.new(1, 0, 0, 110),
			BackgroundColor3 = T.panel2,
			BorderSizePixel = 0,
			LayoutOrder = 1,
			Parent = infoFrame,
		}, { Kit.corner(8) })
		if not partPicture(shown, pic) then
			pic:Destroy()
		end
	end
	local details = string.format("%dx%d  ·  stack %d", def.w, def.h, def.stack)
	if def.value > 0 then
		details ..= "  ·  " .. Items.sellPrice(def) .. " coins each"
	elseif def.crystals > 0 then
		details ..= "  ·  " .. def.crystals .. " crystals each"
	end
	Kit.label(details, { TextSize = 13, TextWrapped = true, Size = UDim2.new(1, 0, 0, 30), TextColor3 = T.dim, LayoutOrder = 2, Parent = infoFrame })
	local function btn(text: string, order: number, fn: () -> (), color: Color3?)
		Kit.button(text, { Size = UDim2.new(1, 0, 0, 44), TextSize = 15, LayoutOrder = order, BackgroundColor3 = color or T.panel2, Parent = infoFrame }, fn)
	end
	local selOwner = safeOwner(s.kind)
	if selOwner then
		btn(if selOwner == "bag" then "Unlock to Bag" else "Unlock to Ship Hold", 10, function()
			act("unlock", selOwner, s.index)
		end)
	else
		if def.w == 1 and def.h == 1 then
			-- personal safe slot first (always with you), then the ship's
			local owner = if freeSafeSlot(d, "bag", e) then "bag" elseif visible.ship and freeSafeSlot(d, "ship", e) then "ship" else nil
			btn("Lock in Safe Slot", 10, function()
				local slot = if owner then freeSafeSlot(d, owner, e) else nil
				if not owner or not slot then
					Toast.show("No free safe slot.", "bad")
					return
				end
				act("lock", s.kind, s.index, owner, slot)
			end, Color3.fromRGB(60, 50, 14))
		end
		local targets: { string } = { "bag", "ship", "vault", "bay", "crate", "loot" }
		for i, target in targets do
			local allowed = (s.kind ~= "loot" or table.find({ "bag", "ship" }, target) ~= nil)
				and (target ~= "loot" or s.kind == "bag" or s.kind == "ship")
			if allowed and target ~= s.kind and visible[target] and (target ~= "vault" or def.vaultable) then
				btn("To " .. (if target == "bag" then "Bag" elseif target == "ship" then "Ship" elseif target == "crate" then "Crate" elseif target == "loot" then "Loot Box" elseif target == "bay" then "Storage Bay" else "Vault"), 10 + i, function()
					act("transfer", s.kind, s.index, target)
				end, Color3.fromRGB(20, 50, 80))
			end
		end
		if def.w ~= def.h then
			btn("Rotate", 15, function()
				local cur = holdOf(d, s.kind).items[s.index]
				if cur then
					local keep = s
					act("move", s.kind, s.index, { x = cur.x, y = cur.y, r = 1 - cur.r })
					selected = keep
					CargoUI.refresh()
				end
			end)
		end
		-- sell at the storage terminal, or straight from one of your storage crates (Ryan, Dec 16).
		-- Two taps: the first asks "Tap again to sell", so nobody sells by accident.
		if (storageMode or s.kind == "crate") and (def.value > 0 or def.crystals > 0) then
			local price = Items.sellPrice(def) * (e.n or 1)
			local armed = false
			local sellBtn: TextButton
			sellBtn = Kit.button("Sell for " .. Util.formatNumber(price) .. " coins", { Size = UDim2.new(1, 0, 0, 44), TextSize = 15, LayoutOrder = 16, BackgroundColor3 = Color3.fromRGB(60, 50, 14), Parent = infoFrame }, function()
				if not armed then
					armed = true
					sellBtn.Text = "Tap again to sell"
					sellBtn.BackgroundColor3 = Color3.fromRGB(150, 110, 20)
					task.delay(3, function()
						if armed and sellBtn.Parent then
							armed = false
							sellBtn.Text = "Sell for " .. Util.formatNumber(price) .. " coins"
							sellBtn.BackgroundColor3 = Color3.fromRGB(60, 50, 14)
						end
					end)
					return
				end
				armed = false
				act("sellItem", s.kind, s.index)
			end)
		end
		if s.kind ~= "vault" then
			btn("Drop", 17, function()
				act("drop", s.kind, s.index)
			end, Color3.fromRGB(60, 24, 34))
		end
	end
	local paintOwned = false
	if def.category == "paint" and type(e.data) == "string" then
		paintOwned = table.find(d.paints or {}, e.data) ~= nil
		if Paints.byId[e.data] then
			local fx = Paints.byId[e.data]
			hint(fx.rarity .. " paint: " .. fx.name .. "!", 4, T.gold)
		else
			hint("Color: " .. Items.paintName(e.data), 4, T.gold)
		end
	end
	if def.category == "paint" and paintOwned then
		-- already unlocked: the can is only worth selling (like a known part)
		if not storageMode then
			hint("You have this color. Sell the can at your storage.", 6, T.gold)
		end
	elseif def.category == "paint" and not safeOwner(s.kind) then
		btn("Use Paint (unlock color)", 6, function()
			act("usePaint", s.kind, s.index)
		end, Color3.fromRGB(80, 40, 14))
	end
	if def.category == "pattern" and type(e.data) == "string" and Patterns.byKey[e.data] then
		local owned = Patterns.owns(d.patterns, e.data)
		local rare = table.find(Patterns.RARE, e.data) ~= nil
		hint((if rare then "RARE pattern: " else "Pattern: ") .. Patterns.byKey[e.data].name .. ". It shades over any Main color.", 4, T.gold)
		if owned then
			if not storageMode then
				hint("You have this pattern. Sell the can at your storage.", 6, T.gold)
			end
		elseif not safeOwner(s.kind) then
			btn("Use Pattern (unlock it)", 6, function()
				act("usePattern", s.kind, s.index)
			end, Color3.fromRGB(20, 70, 90))
		end
	end
	if def.category == "part" and type(e.data) == "string" and Parts.byId[e.data] then
		-- found ship parts are learned on the spot, like a Blueprint (Ryan, Dec 12)
		local known = d.unlocked and d.unlocked[e.data]
		if known then
			-- already learned: take it apart for materials, or sell it (Sell shows at storage)
			hint("You know this part already.", 4, T.gold)
			if s.kind ~= "safe" and s.kind ~= "bagsafe" then
				btn("Disassemble", 5, function()
					act("disassemble", s.kind, s.index)
				end, Color3.fromRGB(80, 50, 20))
			end
		else
			btn(if storageMode then "Learn Part" else "Learn (at your station)", 5, function()
				act("learn", s.kind, s.index)
			end, Color3.fromRGB(20, 80, 50))
		end
	end
	if def.category == "blueprint" then
		local known = d.unlocked and type(e.data) == "string" and d.unlocked[e.data]
		if known then
			hint("You know this part. Sell it at the MARKET or trade it.", 5, T.gold)
		else
			btn(if storageMode then "Learn Blueprint" else "Learn (at your station)", 5, function()
				act("learn", s.kind, s.index)
			end, Color3.fromRGB(20, 80, 50))
		end
	end
end

function CargoUI.refresh()
	local p = State.profile
	if not p or not win or not win.Visible then
		return
	end
	local d = p.data
	if not d.backpack or not d.vault or not d.vault.items then
		return -- old profile shape; a fresh one is on its way
	end
	local here = atStorage()
	storageMode = here
	crateIndex = nearCrate()
	local visible = { bag = true, ship = nearShip(), vault = here, bay = here and d.bay ~= nil, crate = crateIndex ~= nil, loot = p.loot ~= nil and #(p.loot.items or {}) > 0 and nearLootBox(p.loot) }
	local order = 0
	local gridsWidth = 0
	for _, name in COLUMN_ORDER do
		local col = columns[name]
		col.root.Visible = visible[name]
		if visible[name] then
			order += 1
			col.root.LayoutOrder = order
			gridsWidth += drawGrid(col, holdOf(d, name), rowsOf(p, name)) + 12
		end
	end
	if selected then
		local owner = safeOwner(selected.kind) or selected.kind
		if not visible[owner] then
			selected = nil
		end
	end
	drawSafe(columns.bag, d)
	if visible.ship then
		drawSafe(columns.ship, d)
	end
	-- top bar: storage buttons at the storage bay, "Bag to Ship" whenever the ship is near
	local barOn = storageMode or visible.ship
	stationBar.Visible = barOn
	barTitle.Text = if storageMode then "Storage Bay" else "Ship"
	for _, b in storageButtons do
		b.Visible = storageMode
	end
	toShipButton.Visible = visible.ship == true
	-- keep the grids below the bar when it shows
	body.Position = UDim2.new(0, 0, 0, if barOn then 54 else 0)
	body.Size = UDim2.new(1, 0, 1, if barOn then -54 else 0)
	infoFrame.LayoutOrder = order + 1
	drawInfo(d, visible)
	local width = gridsWidth + 236
	win.Size = UDim2.new(0, width + 24, 0, if barOn then 560 else 520)
end

function CargoUI.open(atStorage: boolean?)
	storageMode = atStorage == true
	selected = nil
	win.Visible = true
	CargoUI.refresh()
end

function CargoUI.toggle()
	if win.Visible then
		win.Visible = false
	else
		CargoUI.open(false)
	end
end

local function makeColumn(name: string): Column
	local root = Kit.new("Frame", { Size = UDim2.new(0, GRID_W, 1, 0), BackgroundTransparency = 1, Parent = body })
	local title = Kit.label(TITLES[name], { Font = T.bold, TextColor3 = T.edge, TextSize = 14, Size = UDim2.new(1, if name == "loot" then 0 else -74, 0, 20), Parent = root })
	if name ~= "loot" then
		-- combine partial stacks and tidy the grid (Ryan, Dec 13)
		Kit.button("Stack", { Position = UDim2.new(1, -72, 0, -6), Size = UDim2.new(0, 66, 0, 28), TextSize = 14, BackgroundColor3 = Color3.fromRGB(30, 60, 100), Parent = root }, function()
			act("stack", name)
		end)
	end
	local grid = Kit.new("ScrollingFrame", {
		Position = UDim2.new(0, 0, 0, 24),
		Size = UDim2.new(0, GRID_W, 0, VISIBLE_ROWS * CELL + 4),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 6,
		Parent = root,
	})
	local col: Column = { name = name, root = root, title = title, grid = grid, safe = nil }
	if name == "loot" then
		Kit.button("Take All", { Position = UDim2.new(0, 0, 0, VISIBLE_ROWS * CELL + 34), Size = UDim2.new(1, -10, 0, 52), TextSize = 18, BackgroundColor3 = Color3.fromRGB(20, 90, 50), Parent = root }, function()
			act("takeAll")
		end)
	end
	if name == "ship" or name == "bag" then
		Kit.label(if name == "bag" then "Personal safe slot (can't be stolen)" else "Ship safe slots (can't be stolen)", { Font = T.bold, TextColor3 = T.gold, TextSize = 13, Size = UDim2.new(1, 0, 0, 18), Position = UDim2.new(0, 0, 0, VISIBLE_ROWS * CELL + 34), Parent = root })
		col.safe = Kit.new("Frame", {
			Position = UDim2.new(0, 0, 0, VISIBLE_ROWS * CELL + 54),
			Size = UDim2.new(1, 0, 0, CELL * 2),
			BackgroundTransparency = 1,
			Parent = root,
		}, { Kit.new("UIGridLayout", { CellSize = UDim2.new(0, CELL - 4, 0, CELL - 4), CellPadding = UDim2.new(0, 4, 0, 4), SortOrder = Enum.SortOrder.LayoutOrder }) })
	end
	return col
end

function CargoUI.init()
	local gui = Kit.screen("Cargo", 10)
	local content
	win, content = Kit.window(gui, "Inventory", UDim2.new(0, 760, 0, 520))

	stationBar = Kit.new("Frame", { Size = UDim2.new(1, 0, 0, 46), BackgroundTransparency = 1, Visible = false, Parent = content }, {
		Kit.list(Enum.FillDirection.Horizontal, 8),
	})
	barTitle = Kit.label("Storage Bay", { Font = T.bold, TextColor3 = T.edge, TextSize = 18, Size = UDim2.new(0, 130, 1, 0), Parent = stationBar })
	table.insert(storageButtons, Kit.button("Sell All", { Size = UDim2.new(0, 200, 0, 44), LayoutOrder = 1, BackgroundColor3 = Color3.fromRGB(60, 50, 14), Parent = stationBar }, function()
		act("sellAll")
	end))
	table.insert(storageButtons, Kit.button("Stash All in Vault", { Size = UDim2.new(0, 200, 0, 44), LayoutOrder = 2, BackgroundColor3 = Color3.fromRGB(20, 50, 80), Parent = stationBar }, function()
		act("stashAll")
	end))
	-- move everything in your bag (not the safe slot) into the ship hold
	toShipButton = Kit.button("Bag to Ship", { Size = UDim2.new(0, 180, 0, 44), LayoutOrder = 3, BackgroundColor3 = Color3.fromRGB(20, 80, 60), Parent = stationBar }, function()
		act("bagToShip")
	end)

	body = Kit.new("Frame", { Position = UDim2.new(0, 0, 0, 0), Size = UDim2.new(1, 0, 1, 0), BackgroundTransparency = 1, Parent = content }, {
		Kit.list(Enum.FillDirection.Horizontal, 12),
	})
	for _, name in COLUMN_ORDER do
		columns[name] = makeColumn(name)
	end
	infoFrame = Kit.new("Frame", { Size = UDim2.new(0, 224, 1, 0), BackgroundTransparency = 1, Parent = body }, {
		Kit.list(Enum.FillDirection.Vertical, 6),
	})

	overlay = Instance.new("ScreenGui")
	overlay.Name = "CargoDrag"
	overlay.ResetOnSpawn = false
	overlay.DisplayOrder = 60
	overlay.Parent = player:WaitForChild("PlayerGui")

	UserInputService.InputChanged:Connect(function(input)
		local d = drag
		if not d then
			return
		end
		if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
			local pos = Vector2.new(input.Position.X, input.Position.Y)
			if not d.moved and (pos - d.start).Magnitude > 6 then
				d.moved = true
				d.ghost.Visible = true
				d.tile.Visible = false
			end
			local p = pos - d.grab
			d.ghost.Position = UDim2.fromOffset(p.X, p.Y)
		end
	end)
	UserInputService.InputEnded:Connect(function(input)
		if drag and (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch) then
			finishDrag(Vector2.new(input.Position.X, input.Position.Y))
		end
	end)
	UserInputService.InputBegan:Connect(function(input)
		if drag and (input.KeyCode == Enum.KeyCode.R or input.UserInputType == Enum.UserInputType.MouseButton2) then
			rotateDrag()
		end
	end)

	State.changed:Connect(function()
		CargoUI.refresh()
	end)
	-- walk away from your ship or the storage bay and those grids close (and come back)
	local last, acc = "", 0
	RunService.Heartbeat:Connect(function(dt)
		acc += dt
		if acc < 0.5 or not win.Visible or drag then
			return
		end
		acc = 0
		pcall(function()
			local key = tostring(nearShip()) .. tostring(atStorage()) .. tostring(nearCrate())
			if key ~= last then
				last = key
				CargoUI.refresh()
			end
		end)
	end)
end

return CargoUI
