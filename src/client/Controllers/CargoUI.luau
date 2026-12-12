--!strict
-- The cargo hold window: a 5-wide shape grid, safe slots, and (at your storage bay)
-- selling, the vault and learning blueprint chips.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Players = game:GetService("Players")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")
local Items = require(Config:WaitForChild("Items"))
local Parts = require(Config:WaitForChild("Parts"))
local Tiers = require(Config:WaitForChild("Tiers"))
local CargoGrid = require(Shared:WaitForChild("CargoGrid"))
local Util = require(Shared:WaitForChild("Util"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local Kit = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("Kit"))
local State = require(script.Parent:WaitForChild("State"))
local Toast = require(script.Parent:WaitForChild("Toast"))

local CargoUI = {}
local T = Kit.Theme
local CELL = 50
local ICONS = { material = "⚙", seed = "🌱", crystal = "💎", blueprint = "📘", plant = "🌿" }

local win: Frame
local gridFrame: ScrollingFrame
local safeFrame: Frame
local infoFrame: Frame
local stationFrame: Frame
local vaultList: ScrollingFrame
local vaultLabel: TextLabel
local storageMode = false
local selected: { kind: string, index: number }? = nil

local function act(action: string, a: any?, b: any?)
	local ok, msg = Remotes.func("CargoAction"):InvokeServer(action, a, b)
	if msg and msg ~= "" then
		Toast.show(msg, if ok then "good" else "bad")
	end
	if ok then
		selected = nil
	end
end

----------------------------------------------------------------------------------------
-- drag and drop (mouse and touch): drag items around the hold or onto a safe slot
----------------------------------------------------------------------------------------
type Drag = { kind: string, index: number, entry: any, tile: GuiObject, ghost: Frame, start: Vector2, grab: Vector2, moved: boolean, r: number, onClick: () -> () }
local drag: Drag? = nil
local overlay: ScreenGui

local function cellPixels(): number
	-- CELL scaled by any UIScale on the window
	return gridFrame.AbsoluteSize.X / (5 * CELL + 12) * CELL
end

local function inside(gui: GuiObject, p: Vector2): boolean
	local a, sz = gui.AbsolutePosition, gui.AbsoluteSize
	return p.X >= a.X and p.Y >= a.Y and p.X <= a.X + sz.X and p.Y <= a.Y + sz.Y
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
	-- dropped on a safe slot?
	for _, slot in safeFrame:GetChildren() do
		if slot:IsA("Frame") and inside(slot, pos) then
			if d.kind == "hold" then
				act("toSafe", d.index, slot.LayoutOrder)
			end
			return
		end
	end
	-- dropped on the hold grid?
	if inside(gridFrame, pos) then
		if d.kind == "safe" then
			act("fromSafe", d.index)
			return
		end
		local px = cellPixels()
		local rel = pos - gridFrame.AbsolutePosition + gridFrame.CanvasPosition - d.grab
		local x = math.floor(rel.X / px + 0.5)
		local y = math.floor(rel.Y / px + 0.5)
		act("move", d.index, { x = x, y = y, r = d.r })
		return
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
	local px = cellPixels()
	local w, h = CargoGrid.size(def, d.r)
	d.ghost.Size = UDim2.fromOffset(w * px - 4, h * px - 4)
	d.grab = Vector2.new(math.min(d.grab.X, w * px - 8), math.min(d.grab.Y, h * px - 8))
end

local function itemTile(parent: Instance, e: any, pos: UDim2, size: UDim2, isSelected: boolean, onClick: () -> (), kind: string?, index: number?)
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
			stroke.Color = Util.color(Tiers.get(p.tier).glow)
		end
	end
	Kit.label((ICONS[def.category] or "") .. " " .. name, {
		Size = UDim2.new(1, -6, 1, -18),
		Position = UDim2.new(0, 4, 0, 2),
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
			Size = UDim2.new(1, -6, 0, 16),
			Position = UDim2.new(0, 0, 1, -17),
			TextXAlignment = Enum.TextXAlignment.Right,
			Font = T.bold,
			TextSize = 14,
			TextColor3 = color,
			Parent = tile,
		})
	end
	if kind and index then
		tile.InputBegan:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
				startDrag(kind, index, e, tile, input, onClick)
			end
		end)
	else
		tile.Activated:Connect(onClick)
	end
end

local function selectedEntry(): any
	local d = State.data()
	if not d or not selected then
		return nil
	end
	local s = selected :: { kind: string, index: number }
	if s.kind == "hold" then
		return d.cargo.items[s.index]
	end
	local e = d.cargo.safe[s.index]
	return if e then e else nil
end

local function clear(frame: Instance)
	for _, c in frame:GetChildren() do
		if not c:IsA("UIListLayout") and not c:IsA("UIPadding") then
			c:Destroy()
		end
	end
end

function CargoUI.refresh()
	local p = State.profile
	if not p or not win then
		return
	end
	local d = p.data
	local rows = p.cargoRows

	-- hold grid
	clear(gridFrame)
	gridFrame.CanvasSize = UDim2.new(0, 0, 0, rows * CELL)
	for y = 0, rows - 1 do
		for x = 0, 4 do
			Kit.new("Frame", {
				Position = UDim2.new(0, x * CELL, 0, y * CELL),
				Size = UDim2.new(0, CELL - 4, 0, CELL - 4),
				BackgroundColor3 = Color3.fromRGB(8, 12, 20),
				BorderSizePixel = 0,
				Parent = gridFrame,
			}, { Kit.corner(6) })
		end
	end
	for i, e in d.cargo.items do
		local def = Items.byId[e.id]
		if def then
			local w, h = CargoGrid.size(def, e.r)
			local isSel = selected ~= nil and selected.kind == "hold" and selected.index == i
			itemTile(gridFrame, e, UDim2.new(0, e.x * CELL, 0, e.y * CELL), UDim2.new(0, w * CELL - 4, 0, h * CELL - 4), isSel, function()
				selected = { kind = "hold", index = i }
				CargoUI.refresh()
			end, "hold", i)
		end
	end

	-- safe slots
	clear(safeFrame)
	for i, e in d.cargo.safe do
		local slot = Kit.new("Frame", {
			Size = UDim2.new(0, CELL - 4, 0, CELL - 4),
			BackgroundColor3 = Color3.fromRGB(30, 26, 8),
			BorderSizePixel = 0,
			LayoutOrder = i,
			Parent = safeFrame,
		}, { Kit.corner(6), Kit.stroke(T.gold, 1.5, 0.2) })
		if e then
			local isSel = selected ~= nil and selected.kind == "safe" and selected.index == i
			itemTile(slot, e, UDim2.new(0, 0, 0, 0), UDim2.new(1, 0, 1, 0), isSel, function()
				selected = { kind = "safe", index = i }
				CargoUI.refresh()
			end, "safe", i)
		else
			Kit.label("🔒", { Size = UDim2.new(1, 0, 1, 0), TextXAlignment = Enum.TextXAlignment.Center, TextSize = 18, Parent = slot })
		end
	end

	-- info + actions for the selected item
	clear(infoFrame)
	local e = selectedEntry()
	if not e then
		Kit.label("Drag items to move them. Drag onto a gold safe slot to lock them. Tap an item for more.", { TextWrapped = true, Size = UDim2.new(1, 0, 0, 40), TextColor3 = T.dim, Parent = infoFrame })
		Kit.label("Heavier cargo makes your ship slower.", { TextWrapped = true, Size = UDim2.new(1, 0, 0, 40), TextColor3 = T.dim, LayoutOrder = 2, Parent = infoFrame })
		Kit.label("Safe slots keep 1x1 items safe from raiders.", { TextWrapped = true, Size = UDim2.new(1, 0, 0, 40), TextColor3 = T.gold, LayoutOrder = 3, Parent = infoFrame })
	else
		local def = Items.byId[e.id] :: Items.ItemDef
		local title = def.name
		if e.data and Parts.byId[e.data] then
			title = "Blueprint: " .. (Parts.byId[e.data] :: Parts.PartDef).name
		end
		Kit.label(title, { Font = T.bold, TextSize = 17, TextWrapped = true, Size = UDim2.new(1, 0, 0, 40), LayoutOrder = 1, Parent = infoFrame })
		local details = string.format("%dx%d  ·  stack %d", def.w, def.h, def.stack)
		if def.value > 0 then
			details ..= "  ·  " .. def.value .. " coins each"
		elseif def.crystals > 0 then
			details ..= "  ·  💎 " .. def.crystals .. " each"
		end
		Kit.label(details, { TextSize = 13, TextColor3 = T.dim, LayoutOrder = 2, Parent = infoFrame })
		local s = selected :: { kind: string, index: number }
		local function btn(text: string, order: number, fn: () -> (), color: Color3?)
			Kit.button(text, { Size = UDim2.new(1, 0, 0, 34), LayoutOrder = order, BackgroundColor3 = color or T.panel2, Parent = infoFrame }, fn)
		end
		if s.kind == "hold" then
			if def.w == 1 and def.h == 1 then
				btn("Lock in Safe Slot", 10, function()
					local slot = nil
					for i, v in d.cargo.safe do
						if not v then
							slot = i
							break
						end
					end
					if not slot then
						Toast.show("No free safe slot.", "bad")
						return
					end
					act("toSafe", s.index, slot)
				end, Color3.fromRGB(60, 50, 14))
			end
			if def.w ~= def.h then
				btn("Rotate", 11, function()
					local cur = d.cargo.items[s.index]
					if cur then
						act("move", s.index, { x = cur.x, y = cur.y, r = 1 - cur.r })
						selected = s
					end
				end)
			end
			btn("Drop in Space", 12, function()
				act("drop", s.index)
			end, Color3.fromRGB(60, 24, 34))
		else
			btn("Move to Hold", 10, function()
				act("fromSafe", s.index)
			end)
		end
		if def.category == "blueprint" then
			btn(if storageMode then "Learn Blueprint" else "Learn (at your station)", 5, function()
				act("learn", s.index, s.kind == "safe")
			end, Color3.fromRGB(20, 50, 80))
		end
	end

	-- station section
	stationFrame.Visible = storageMode
	if storageMode then
		clear(vaultList)
		vaultLabel.Text = string.format("Vault: %d / %d stacks  (safe from raiders)", p.vaultUsed, p.vaultCapacity)
		local order = 0
		for id, n in d.vault do
			local def = Items.byId[id]
			if def and n > 0 then
				order += 1
				local row = Kit.new("Frame", { Size = UDim2.new(1, -8, 0, 32), BackgroundTransparency = 1, LayoutOrder = order, Parent = vaultList })
				Kit.label((ICONS[def.category] or "") .. " " .. def.name .. "  x" .. n, { Size = UDim2.new(1, -130, 1, 0), TextSize = 14, Parent = row })
				Kit.button("Take", { Size = UDim2.new(0, 56, 0, 28), Position = UDim2.new(1, -122, 0, 2), TextSize = 13, Parent = row }, function()
					act("fromVault", id)
				end)
				Kit.button("Sell", { Size = UDim2.new(0, 56, 0, 28), Position = UDim2.new(1, -60, 0, 2), TextSize = 13, BackgroundColor3 = Color3.fromRGB(60, 50, 14), Parent = row }, function()
					act("sellVault", id)
				end)
			end
		end
		vaultList.CanvasSize = UDim2.new(0, 0, 0, order * 36)
		if order == 0 then
			Kit.label("Empty. Store materials and seeds here to keep them safe.", { TextWrapped = true, Size = UDim2.new(1, 0, 0, 40), TextSize = 13, TextColor3 = T.dim, Parent = vaultList })
		end
	end
end

function CargoUI.open(atStorage: boolean?)
	storageMode = atStorage == true
	selected = nil
	win.Size = if storageMode then UDim2.new(0, 860, 0, 520) else UDim2.new(0, 560, 0, 520)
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

function CargoUI.init()
	local gui = Kit.screen("Cargo", 10)
	local content
	win, content = Kit.window(gui, "Cargo Hold", UDim2.new(0, 560, 0, 520))

	Kit.label("Hold", { Font = T.bold, TextColor3 = T.dim, Size = UDim2.new(0, 260, 0, 18), Parent = content })
	gridFrame = Kit.new("ScrollingFrame", {
		Position = UDim2.new(0, 0, 0, 22),
		Size = UDim2.new(0, 5 * CELL + 12, 1, -112),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 6,
		Parent = content,
	})
	Kit.label("Safe slots", { Font = T.bold, TextColor3 = T.gold, Size = UDim2.new(0, 260, 0, 18), Position = UDim2.new(0, 0, 1, -84), Parent = content })
	safeFrame = Kit.new("Frame", {
		Position = UDim2.new(0, 0, 1, -62),
		Size = UDim2.new(0, 5 * CELL + 12, 0, CELL * 2),
		BackgroundTransparency = 1,
		Parent = content,
	}, { Kit.list(Enum.FillDirection.Horizontal, 4) })

	infoFrame = Kit.new("Frame", {
		Position = UDim2.new(0, 5 * CELL + 28, 0, 22),
		Size = UDim2.new(0, 240, 1, -22),
		BackgroundTransparency = 1,
		Parent = content,
	}, { Kit.list(Enum.FillDirection.Vertical, 8) })

	stationFrame = Kit.new("Frame", {
		Position = UDim2.new(0, 5 * CELL + 290, 0, 0),
		Size = UDim2.new(1, -(5 * CELL + 290), 1, 0),
		BackgroundTransparency = 1,
		Visible = false,
		Parent = content,
	})
	Kit.label("Storage Bay", { Font = T.bold, TextColor3 = T.edge, TextSize = 18, Parent = stationFrame })
	Kit.button("Sell All Cargo", { Size = UDim2.new(0.5, -4, 0, 38), Position = UDim2.new(0, 0, 0, 28), BackgroundColor3 = Color3.fromRGB(60, 50, 14), Parent = stationFrame }, function()
		act("sellAll")
	end)
	Kit.button("Store in Vault", { Size = UDim2.new(0.5, -4, 0, 38), Position = UDim2.new(0.5, 4, 0, 28), BackgroundColor3 = Color3.fromRGB(20, 50, 80), Parent = stationFrame }, function()
		act("toVault")
	end)
	vaultLabel = Kit.label("Vault", { Position = UDim2.new(0, 0, 0, 78), TextColor3 = T.dim, TextSize = 13, Parent = stationFrame })
	vaultList = Kit.new("ScrollingFrame", {
		Position = UDim2.new(0, 0, 0, 102),
		Size = UDim2.new(1, 0, 1, -102),
		BackgroundColor3 = Color3.fromRGB(8, 12, 20),
		BackgroundTransparency = 0.3,
		BorderSizePixel = 0,
		ScrollBarThickness = 6,
		Parent = stationFrame,
	}, { Kit.corner(8), Kit.padding(6), Kit.list(Enum.FillDirection.Vertical, 4) })

	overlay = Instance.new("ScreenGui")
	overlay.Name = "CargoDrag"
	overlay.ResetOnSpawn = false
	overlay.DisplayOrder = 60
	overlay.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")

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
		if win.Visible then
			CargoUI.refresh()
		end
	end)
end

return CargoUI
