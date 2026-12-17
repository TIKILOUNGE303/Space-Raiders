--!strict
-- Shape-based cargo hold: a grid 5 cells wide. Items take w x h cells (rotatable)
-- and can stack. Safe slots are separate 1x1 slots that can never be stolen.
local Config = script.Parent:WaitForChild("Config")
local Items = require(Config:WaitForChild("Items"))
local Game = require(Config:WaitForChild("Game"))

export type Entry = { id: string, x: number, y: number, r: number, n: number, data: string? }
export type Hold = { items: { Entry }, safe: { any }, width: number? } -- safe[i] = Entry or false

local CargoGrid = {}

-- Grid width in cells: 5 for bags and ship holds; the station vault is wider (hold.width).
function CargoGrid.width(hold: Hold): number
	return hold.width or Game.Progress.cargoWidth
end

function CargoGrid.new(safeSlots: number, width: number?): Hold
	local safe = {}
	for i = 1, safeSlots do
		safe[i] = false
	end
	return { items = {}, safe = safe, width = width }
end

function CargoGrid.size(def: Items.ItemDef, r: number): (number, number)
	if r == 1 then
		return def.h, def.w
	end
	return def.w, def.h
end

local function cellsUsed(hold: Hold, rows: number, ignore: number?): { [number]: boolean }
	local used = {}
	for i, e in hold.items do
		if i ~= ignore then
			local def = Items.byId[e.id]
			if def then
				local w, h = CargoGrid.size(def, e.r)
				for dx = 0, w - 1 do
					for dy = 0, h - 1 do
						used[(e.x + dx) + (e.y + dy) * 100] = true
					end
				end
			end
		end
	end
	return used
end

local function fitsUsed(hold: Hold, rows: number, def: Items.ItemDef, x: number, y: number, r: number, used: { [number]: boolean }): boolean
	local w, h = CargoGrid.size(def, r)
	if x < 0 or y < 0 or x + w > CargoGrid.width(hold) or y + h > rows then
		return false
	end
	for dx = 0, w - 1 do
		for dy = 0, h - 1 do
			if used[(x + dx) + (y + dy) * 100] then
				return false
			end
		end
	end
	return true
end

function CargoGrid.fits(hold: Hold, rows: number, id: string, x: number, y: number, r: number, ignore: number?): boolean
	local def = Items.byId[id]
	if not def then
		return false
	end
	return fitsUsed(hold, rows, def, x, y, r, cellsUsed(hold, rows, ignore))
end

-- First free spot, scanning rows top to bottom. Tries both rotations.
-- (Works out the used cells once: big vaults used to take so long to repack that the
-- server gave up loading the save, Ryan, Dec 14.)
function CargoGrid.findSpot(hold: Hold, rows: number, id: string): (number?, number?, number?)
	local def = Items.byId[id]
	if not def then
		return nil, nil, nil
	end
	local used = cellsUsed(hold, rows)
	local maxR = if def.w == def.h then 0 else 1
	for y = 0, rows - 1 do
		for x = 0, CargoGrid.width(hold) - 1 do
			for r = 0, maxR do
				if fitsUsed(hold, rows, def, x, y, r, used) then
					return x, y, r
				end
			end
		end
	end
	return nil, nil, nil
end

-- Adds up to n units. Fills existing stacks first. Returns how many were added.
function CargoGrid.add(hold: Hold, rows: number, id: string, n: number, data: string?): number
	local def = Items.byId[id]
	if not def or n <= 0 then
		return 0
	end
	local left = n
	if def.stack > 1 then
		for _, e in hold.items do
			if left <= 0 then
				break
			end
			if e.id == id and e.data == data and e.n < def.stack then
				local add = math.min(def.stack - e.n, left)
				e.n += add
				left -= add
			end
		end
	end
	while left > 0 do
		local x, y, r = CargoGrid.findSpot(hold, rows, id)
		if not x then
			break
		end
		local add = math.min(def.stack, left)
		local entry: any = { id = id, x = x :: number, y = y :: number, r = r :: number, n = add, data = data }
		table.insert(hold.items, entry)
		left -= add
	end
	return n - left
end

function CargoGrid.usedCells(hold: Hold): number
	local total = 0
	for _, e in hold.items do
		local def = Items.byId[e.id]
		if def then
			total += def.w * def.h
		end
	end
	return total
end

-- Total extra ship mass from what is carried (safe slots included).
function CargoGrid.mass(hold: Hold): number
	local m = 0
	for _, e in hold.items do
		local def = Items.byId[e.id]
		if def then
			m += def.weight * e.n
		end
	end
	for _, e in hold.safe do
		if e then
			local def = Items.byId[e.id]
			if def then
				m += def.weight * e.n
			end
		end
	end
	return m
end

-- Adds up to n units onto a matching stack that covers cell (x, y). Returns units added.
local function mergeAt(hold: Hold, id: string, data: string?, n: number, x: number, y: number, ignore: number?): number
	local def = Items.byId[id]
	if not def or data ~= nil then
		return 0
	end
	for i, other in hold.items do
		if i ~= ignore and other.id == id and other.data == nil and other.n < def.stack then
			local w, h = CargoGrid.size(def, other.r)
			if x >= other.x and x < other.x + w and y >= other.y and y < other.y + h then
				local add = math.min(def.stack - other.n, n)
				other.n += add
				return add
			end
		end
	end
	return 0
end

-- Drag-and-drop inside one grid: move an item to a new spot/rotation, or onto a matching stack.
function CargoGrid.move(hold: Hold, rows: number, index: number, x: number, y: number, r: number): (boolean, string?)
	local e = hold.items[index]
	if not e then
		return false, "Nothing there"
	end
	if r ~= 0 and r ~= 1 then
		return false, "Bad rotation"
	end
	local merged = mergeAt(hold, e.id, e.data, e.n, x, y, index)
	if merged > 0 then
		e.n -= merged
		if e.n <= 0 then
			table.remove(hold.items, index)
		end
		return true, nil
	end
	if not CargoGrid.fits(hold, rows, e.id, x, y, r, index) then
		return false, "Doesn't fit there"
	end
	e.x, e.y, e.r = x, y, r
	return true, nil
end

-- Drag-and-drop between grids (bag -> ship, ship -> vault...). With a position it tries that
-- exact spot (or a matching stack there); without one it finds room automatically.
-- Moves as much as fits; anything left stays where it was.
function CargoGrid.transfer(from: Hold, index: number, to: Hold, toRows: number, pos: { x: number, y: number, r: number }?): (boolean, string?)
	local e = from.items[index]
	if not e then
		return false, "Nothing there"
	end
	local moved = 0
	if pos then
		moved = mergeAt(to, e.id, e.data, e.n, pos.x, pos.y, nil)
		if moved == 0 then
			if CargoGrid.fits(to, toRows, e.id, pos.x, pos.y, pos.r, nil) then
				table.insert(to.items, { id = e.id, x = pos.x, y = pos.y, r = pos.r, n = e.n, data = e.data })
				moved = e.n
			end
		end
	end
	if moved == 0 then
		moved = CargoGrid.add(to, toRows, e.id, e.n, e.data)
	end
	if moved == 0 then
		return false, "No room there"
	end
	e.n -= moved
	if e.n <= 0 then
		table.remove(from.items, index)
	end
	return true, nil
end

-- Move a hold item into a safe slot. Only 1x1 items fit in safe slots.
-- Stack `e` onto the item already in a safe slot when they match (crystals, cogs...).
-- Returns how many units moved (0 = full or not the same item). e.n goes down by that.
function CargoGrid.stackSafe(safe: { any }, slot: number, e: any): number
	local occ = safe[slot]
	local def = Items.byId[e.id]
	if type(occ) ~= "table" or not def or def.stack <= 1 or occ.id ~= e.id or occ.data ~= e.data then
		return 0
	end
	local add = math.min(def.stack - occ.n, e.n)
	if add <= 0 then
		return 0
	end
	occ.n += add
	e.n -= add
	return add
end

function CargoGrid.toSafe(hold: Hold, index: number, slot: number): (boolean, string?)
	local e = hold.items[index]
	if not e then
		return false, "Nothing there"
	end
	local def = Items.byId[e.id]
	if not def or def.w ~= 1 or def.h ~= 1 then
		return false, "Only 1x1 items fit in a safe slot"
	end
	if hold.safe[slot] == nil then
		return false, "No such safe slot"
	end
	if hold.safe[slot] ~= false then
		-- same item already there: stack onto it (Ryan, Dec 16: crystals stack in safe slots)
		if CargoGrid.stackSafe(hold.safe, slot, e) > 0 then
			if e.n <= 0 then
				table.remove(hold.items, index)
			end
			return true, nil
		end
		return false, "Safe slot is full"
	end
	table.remove(hold.items, index)
	e.x, e.y, e.r = 0, 0, 0
	hold.safe[slot] = e
	return true, nil
end

function CargoGrid.fromSafe(hold: Hold, rows: number, slot: number): (boolean, string?)
	local e = hold.safe[slot]
	if not e then
		return false, "Safe slot is empty"
	end
	local x, y, r = CargoGrid.findSpot(hold, rows, e.id)
	if not x then
		return false, "No room in the hold"
	end
	e.x, e.y, e.r = x :: number, y :: number, r :: number
	table.insert(hold.items, e)
	hold.safe[slot] = false
	return true, nil
end

-- Re-pack everything into a hold with a new row count (after switching ships).
-- Returns the entries that no longer fit.
function CargoGrid.repack(hold: Hold, rows: number): { Entry }
	local old = hold.items
	table.sort(old, function(a, b)
		local da, db = Items.byId[a.id], Items.byId[b.id]
		local sa = if da then da.w * da.h else 0
		local sb = if db then db.w * db.h else 0
		return sa > sb
	end)
	hold.items = {}
	local overflow = {}
	for _, e in old do
		local x, y, r = CargoGrid.findSpot(hold, rows, e.id)
		if x then
			e.x, e.y, e.r = x :: number, y :: number, r :: number
			table.insert(hold.items, e)
		else
			table.insert(overflow, e)
		end
	end
	return overflow
end

-- Combine partial stacks of the same thing and pack everything neatly (Ryan, Dec 13: a
-- "Stack" button). If the tidy layout wouldn't fit, nothing changes. Returns true if it did.
function CargoGrid.compact(hold: Hold, rows: number): boolean
	local merged: { Entry } = {}
	for _, e in hold.items do
		local def = Items.byId[e.id]
		local left = e.n
		if def and def.stack > 1 then
			for _, m in merged do
				if left <= 0 then
					break
				end
				if m.id == e.id and m.data == e.data and m.n < def.stack then
					local add = math.min(def.stack - m.n, left)
					m.n += add
					left -= add
				end
			end
		end
		if left > 0 then
			local copy = table.clone(e)
			copy.n = left
			table.insert(merged, copy)
		end
	end
	table.sort(merged, function(a, b)
		local da, db = Items.byId[a.id], Items.byId[b.id]
		local sa = if da then da.w * da.h else 0
		local sb = if db then db.w * db.h else 0
		if sa ~= sb then
			return sa > sb
		end
		return a.id < b.id
	end)
	local trial: Hold = { items = {}, safe = hold.safe, width = hold.width }
	for _, e in merged do
		local x, y, r = CargoGrid.findSpot(trial, rows, e.id)
		if not x then
			return false
		end
		e.x, e.y, e.r = x :: number, y :: number, r :: number
		table.insert(trial.items, e)
	end
	hold.items = trial.items
	return true
end

-- Make sure the safe list has exactly `count` slots (keeps contents).
function CargoGrid.setSafeSlots(hold: Hold, count: number)
	for i = 1, count do
		if hold.safe[i] == nil then
			hold.safe[i] = false
		end
	end
end

return CargoGrid
