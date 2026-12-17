--!strict
-- Inventory actions across the bag, ship hold and vault grids: drag moves, transfers,
-- safe slots, dropping, and (at your station) selling, stashing and learning Blueprints. (Parts are never bought with coins.)
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")
local Items = require(Config:WaitForChild("Items"))
local Patterns = require(Config:WaitForChild("Patterns"))
local Parts = require(Config:WaitForChild("Parts"))
local CargoGrid = require(Shared:WaitForChild("CargoGrid"))
local ShipCost = require(Shared:WaitForChild("ShipCost"))
local Util = require(Shared:WaitForChild("Util"))
local Remotes = require(Shared:WaitForChild("Remotes"))

local CargoService = {}
local S: any

-- Coins for scrapping a blueprint you already know, by tier.

local function atStation(player: Player): boolean
	return S.Station.isNear(player, 90)
end

-- Vault, selling and stashing only work standing at your storage bay terminal.
local function atStorage(player: Player): boolean
	return S.Station.isAtStorage(player, 20)
end

-- Three grids: "bag" (on your person), "ship" (your ship's hold, with safe slots) and
-- "vault" (at your station, can't be stolen). Returns the hold and its row count,
-- or nil + a reason when you're too far away to reach it.
local function container(player: Player, data: any, name: any): (any?, number, string?)
	if name == "bag" then
		return data.backpack, S.Data.backpackRows(data), nil
	elseif name == "ship" then
		local info = S.Ship.get(player)
		local hrp = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
		local near = false
		if info and hrp then
			local seated = info.seat and info.seat.Occupant and info.seat.Occupant.Parent == player.Character
			if seated or (hrp.Position - info.root.Position).Magnitude <= 45 then
				near = true
			end
		end
		if not near then
			return nil, 0, "Get closer to your ship."
		end
		return data.cargo, S.Data.cargoRows(data), nil
	elseif name == "crate" then
		local idx = S.Crates and S.Crates.nearOwnCrate(player)
		local c = idx and data.crates and data.crates[idx]
		if not c then
			return nil, 0, "Stand next to one of your storage crates."
		end
		return c.hold, S.Crates.rows(c), nil
	elseif name == "loot" then
		if not S.Loot then
			return nil, 0, "No loot box open."
		end
		return S.Loot.openHold(player)
	elseif name == "vault" then
		if not atStorage(player) then
			return nil, 0, "Go to the storage bay terminal at your base to use the vault."
		end
		return data.vault, S.Data.vaultRows(data), nil
	elseif name == "bay" then
		if not atStorage(player) then
			return nil, 0, "Go to the storage bay terminal at your base to use the Storage Bay."
		end
		return data.bay, S.Data.bayRows(data), nil
	end
	return nil, 0, "Bad request"
end

CargoService.container = container

local function readPos(pos: any): { x: number, y: number, r: number }?
	if type(pos) ~= "table" then
		return nil
	end
	local x, y, r = tonumber(pos.x), tonumber(pos.y), tonumber(pos.r)
	if not x or not y or not r or x % 1 ~= 0 or y % 1 ~= 0 or (r ~= 0 and r ~= 1) then
		return nil
	end
	return { x = x, y = y, r = r }
end

local function sellEntries(data: any, hold: any): (number, number, number)
	local coins, crystals, sold = 0, 0, 0
	local keep = {}
	for _, e in hold.items do
		local def = Items.byId[e.id]
		if def and (def.value > 0 or def.crystals > 0) then
			coins += Items.sellPrice(def) * e.n
			crystals += def.crystals * e.n
			sold += e.n
		else
			table.insert(keep, e)
		end
	end
	hold.items = keep
	return coins, crystals, sold
end

local actions: { [string]: (Player, any, any, any, any, any) -> (boolean, string) } = {}

-- Drag inside one grid.
actions.move = function(player, data, cname, index, pos)
	local hold, rows, why = container(player, data, cname)
	local p = readPos(pos)
	if not hold then
		return false, why :: string
	end
	if type(index) ~= "number" or not p then
		return false, "Bad request"
	end
	local ok, err = CargoGrid.move(hold, rows, index, p.x, p.y, p.r)
	return ok, if ok then "" else err :: string
end

-- Drag from one grid to another (pos optional: auto-place when missing).
actions.transfer = function(player, data, fromName, index, toName, pos)
	if fromName == toName then
		return false, "Bad request"
	end
	local from, _, why1 = container(player, data, fromName)
	if not from then
		return false, why1 :: string
	end
	local to, toRows, why2 = container(player, data, toName)
	if not to then
		return false, why2 :: string
	end
	local e = type(index) == "number" and from.items[index]
	if not e then
		return false, "Nothing there"
	end
	-- you can put things back in an open loot box to swap for other loot (Ryan, Dec 13),
	-- from your bag or ship hold
	if toName == "loot" and fromName ~= "bag" and fromName ~= "ship" then
		return false, "Put things in the loot box from your bag or ship."
	end
	if toName == "vault" then
		local def = Items.byId[e.id]
		if not def or not def.vaultable then
			return false, "The vault holds materials and seeds only."
		end
	end
	local p = if pos ~= nil then readPos(pos) else nil
	local ok, err = CargoGrid.transfer(from, index, to, toRows, p)
	return ok, if ok then "" else err :: string
end

-- Combine stacks and tidy one container (bag, ship, vault or crate).
actions.stack = function(player, data, name)
	if type(name) ~= "string" or name == "loot" then
		return false, "Bad request"
	end
	local hold, rows, why = container(player, data, name)
	if not hold then
		return false, why :: string
	end
	if not CargoGrid.compact(hold, rows) then
		return false, "Couldn't tidy it up: it's too full."
	end
	return true, "Stacked and tidied."
end

-- Take everything from the open loot box.
actions.takeAll = function(player, _data)
	return S.Loot.takeAll(player)
end

actions.toSafe = function(player, data, index, slot)
	local hold, _, why = container(player, data, "ship")
	if not hold then
		return false, why :: string
	end
	if type(index) ~= "number" or type(slot) ~= "number" then
		return false, "Bad request"
	end
	local ok, err = CargoGrid.toSafe(hold, index, slot)
	return ok, if ok then "Locked in your safe slot. It can't be stolen." else err :: string
end

-- Drag from the bag straight into a ship safe slot.
actions.bagToSafe = function(player, data, index, slot)
	local hold, _, why = container(player, data, "ship")
	if not hold then
		return false, why :: string
	end
	local e = type(index) == "number" and data.backpack.items[index]
	if not e or type(slot) ~= "number" then
		return false, "Bad request"
	end
	local def = Items.byId[e.id]
	if not def or def.w ~= 1 or def.h ~= 1 then
		return false, "Only 1x1 items fit in a safe slot"
	end
	if hold.safe[slot] ~= false then
		if hold.safe[slot] ~= nil and CargoGrid.stackSafe(hold.safe, slot, e) > 0 then
			if e.n <= 0 then
				table.remove(data.backpack.items, index)
			end
			return true, "Stacked in the safe slot."
		end
		return false, if hold.safe[slot] == nil then "No such safe slot" else "Safe slot is full"
	end
	table.remove(data.backpack.items, index)
	e.x, e.y, e.r = 0, 0, 0
	hold.safe[slot] = e
	return true, "Locked in your safe slot. It can't be stolen."
end

-- Personal / ship safe slots, any direction.
-- lock: item `index` of grid `fromName` -> safe slot `slot` of `owner` ("bag" or "ship").
actions.lock = function(player, data, fromName, index, owner, slot)
	if owner ~= "bag" and owner ~= "ship" then
		return false, "Bad request"
	end
	local from, _, why1 = container(player, data, fromName)
	if not from then
		return false, why1 :: string
	end
	local safeHold, _, why2 = container(player, data, owner)
	if not safeHold then
		return false, why2 :: string
	end
	local e = type(index) == "number" and from.items[index]
	if not e then
		return false, "Nothing there"
	end
	local def = Items.byId[e.id]
	if not def or def.w ~= 1 or def.h ~= 1 then
		return false, "Only 1x1 items fit in a safe slot"
	end
	if type(slot) ~= "number" or safeHold.safe[slot] == nil then
		return false, "No such safe slot"
	end
	if safeHold.safe[slot] ~= false then
		if CargoGrid.stackSafe(safeHold.safe, slot, e) > 0 then
			if e.n <= 0 then
				table.remove(from.items, index)
			end
			return true, "Stacked in your safe slot. It can't be stolen."
		end
		return false, "Safe slot is full"
	end
	table.remove(from.items, index)
	safeHold.safe[slot] = e
	return true, "Locked in your safe slot. It can't be stolen."
end

-- unlock: safe slot `slot` of `owner` -> grid `toName` (default: the owner's own grid).
actions.unlock = function(player, data, owner, slot, toName, pos)
	if owner ~= "bag" and owner ~= "ship" then
		return false, "Bad request"
	end
	local hold, rows, why = container(player, data, owner)
	if not hold then
		return false, why :: string
	end
	if type(slot) ~= "number" then
		return false, "Bad request"
	end
	local target = if toName == nil then owner else toName
	if target == owner then
		local ok, err = CargoGrid.fromSafe(hold, rows, slot)
		return ok, if ok then "Unlocked." else err :: string
	end
	local to, toRows, why2 = container(player, data, target)
	if not to then
		return false, why2 :: string
	end
	local e = hold.safe[slot]
	if not e then
		return false, "Safe slot is empty"
	end
	if target == "vault" or target == "bay" then
		local def = Items.byId[e.id]
		if not def or def.vaultable == false then
			return false, "That can't go in storage."
		end
	end
	-- where you dropped it if it fits there, otherwise the first free spot (Ryan, Dec 16:
	-- safe slots move straight anywhere, no bag stop first)
	local x: number?, y: number?, r: number?
	local p = if pos ~= nil then readPos(pos) else nil
	if p and CargoGrid.fits(to, toRows, e.id, p.x, p.y, p.r) then
		x, y, r = p.x, p.y, p.r
	else
		x, y, r = CargoGrid.findSpot(to, toRows, e.id)
	end
	if not x then
		return false, "No room there"
	end
	e.x, e.y, e.r = x :: number, y :: number, r :: number
	table.insert(to.items, e)
	hold.safe[slot] = false
	return true, "Unlocked."
end

-- safe slot -> another safe slot (bag <-> ship, or a different slot of the same one)
actions.safeMove = function(player, data, owner, slot, toOwner, toSlot)
	if (owner ~= "bag" and owner ~= "ship") or (toOwner ~= "bag" and toOwner ~= "ship") then
		return false, "Bad request"
	end
	local hold, _, why = container(player, data, owner)
	if not hold then
		return false, why :: string
	end
	local to, _, why2 = container(player, data, toOwner)
	if not to then
		return false, why2 :: string
	end
	if type(slot) ~= "number" or type(toSlot) ~= "number" or to.safe[toSlot] == nil then
		return false, "No such safe slot"
	end
	local e = hold.safe[slot]
	if not e then
		return false, "Safe slot is empty"
	end
	if hold == to and slot == toSlot then
		return true, ""
	end
	if to.safe[toSlot] ~= false then
		if CargoGrid.stackSafe(to.safe, toSlot, e) > 0 then
			if e.n <= 0 then
				hold.safe[slot] = false
			end
			return true, "Stacked."
		end
		return false, "Safe slot is full"
	end
	to.safe[toSlot] = e
	hold.safe[slot] = false
	return true, "Moved to the other safe slot."
end

actions.fromSafe = function(player, data, slot)
	local hold, rows, why = container(player, data, "ship")
	if not hold then
		return false, why :: string
	end
	if type(slot) ~= "number" then
		return false, "Bad request"
	end
	local ok, err = CargoGrid.fromSafe(hold, rows, slot)
	return ok, if ok then "Moved back to the hold." else err :: string
end

-- Use a paint can: unlocks its color for your station and ship (permanent).
actions.usePaint = function(player, data, cname, index)
	local hold, _, why = container(player, data, cname)
	if not hold then
		return false, why :: string
	end
	local e = type(index) == "number" and hold.items[index]
	if not e or e.id ~= "paint_can" or type(e.data) ~= "string" then
		return false, "That's not a paint can"
	end
	data.paints = data.paints or {}
	if table.find(data.paints, e.data) then
		return false, "You already have this color. Sell the can instead."
	end
	table.remove(hold.items, index)
	table.insert(data.paints, e.data)
	return true, "New paint unlocked! Open Paint Station to use it."
end

-- Use a pattern can: unlocks its pattern overlay for your ships (permanent).
actions.usePattern = function(player, data, cname, index)
	local hold, _, why = container(player, data, cname)
	if not hold then
		return false, why :: string
	end
	local e = type(index) == "number" and hold.items[index]
	if not e or e.id ~= "pattern_can" or type(e.data) ~= "string" or not Patterns.byKey[e.data] then
		return false, "That's not a pattern can"
	end
	data.patterns = data.patterns or {}
	if Patterns.owns(data.patterns, e.data) then
		return false, "You already have this pattern. Sell the can instead."
	end
	table.remove(hold.items, index)
	table.insert(data.patterns, e.data)
	return true, "New pattern: " .. Patterns.byKey[e.data].name .. "! Pick it in the Ship Builder."
end

actions.drop = function(player, data, cname, index)
	local hold, _, why = container(player, data, cname)
	if not hold then
		return false, why :: string
	end
	local e = type(index) == "number" and hold.items[index]
	if not e then
		return false, "Nothing there"
	end
	local hrp = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not hrp then
		return false, "No character"
	end
	local at = hrp.Position + hrp.CFrame.LookVector * 6
	-- flying: drop it just behind the ship, not inside it
	local ship = S.Ship.get(player)
	local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	if ship and ship.seat and hum and ship.seat.Occupant == hum then
		local size = ship.model:GetExtentsSize()
		local cf = ship.root.CFrame
		at = cf.Position - cf.LookVector * (size.Z / 2 + 5)
	end
	table.remove(hold.items, index)
	S.Loot.drop(at, { { id = e.id, n = e.n, data = e.data } })
	return true, "Dropped. Anyone can grab it now!"
end

-- Sell one stack from any grid (at your station).
actions.sellItem = function(player, data, cname, index)
	-- at the storage terminal, or right from one of your own storage crates (Ryan, Dec 16;
	-- container() checks you're standing at that crate)
	if cname ~= "crate" and not atStorage(player) then
		return false, "Sell at your station's storage bay or a storage crate."
	end
	local hold, _, why = container(player, data, cname)
	if not hold then
		return false, why :: string
	end
	local e = type(index) == "number" and hold.items[index]
	local def = e and Items.byId[e.id]
	if not e or not def then
		return false, "Nothing there"
	end
	if def.value <= 0 and def.crystals <= 0 then
		return false, "This can't be sold (learn Blueprints, or sell them at the MARKET)."
	end
	table.remove(hold.items, index)
	data.coins += Items.sellPrice(def) * e.n
	data.crystals += def.crystals * e.n
	S.Data.addXP(player, math.floor(def.value * e.n / 10))
	return true, "Sold " .. e.n .. " " .. def.name .. " for " .. Util.formatNumber(Items.sellPrice(def) * e.n) .. " coins"
end

-- Sell everything in your bag and ship hold (safe slots and the vault are left alone).
actions.sellAll = function(player, data)
	if not atStorage(player) then
		return false, "Sell at your station's storage bay."
	end
	local c1, k1, n1 = sellEntries(data, data.backpack)
	local c2, k2, n2 = 0, 0, 0
	if container(player, data, "ship") then -- only if your ship is parked right here
		c2, k2, n2 = sellEntries(data, data.cargo)
	end
	local coins, crystals, sold = c1 + c2, k1 + k2, n1 + n2
	if sold == 0 then
		return false, "Nothing to sell (Blueprints are learned or sold at the MARKET)."
	end
	data.coins += coins
	data.crystals += crystals
	S.Data.addXP(player, math.floor(coins / 10))
	local msg = "Sold " .. sold .. " items for " .. Util.formatNumber(coins) .. " coins"
	if crystals > 0 then
		msg ..= " and " .. crystals .. " crystals"
	end
	return true, msg
end

-- Move every material and seed from your bag and ship into the vault.
-- Move everything in the bag (not its safe slot) into the ship hold, while the hold has room.
actions.bagToShip = function(player, data)
	local ship, srows, why = container(player, data, "ship")
	if not ship then
		return false, why :: string
	end
	local moved, stuck = 0, false
	local i = 1
	while i <= #data.backpack.items do
		local e = data.backpack.items[i]
		local before = e.n
		local added = CargoGrid.add(ship, srows, e.id, e.n, e.data)
		moved += added
		if added >= before then
			table.remove(data.backpack.items, i)
			continue
		end
		e.n -= added
		stuck = true
		i += 1
	end
	if moved == 0 then
		return false, if stuck then "Your ship hold is full." else "Your bag is empty."
	end
	return true, if stuck then "Moved " .. moved .. " to your ship. The hold is full, so some stayed in your bag." else "Moved " .. moved .. " to your ship."
end

actions.stashAll = function(player, data)
	-- Stash All fills the Storage Bay (the small safe vault is for what you choose to keep safe)
	local vault, vrows, why = container(player, data, "bay")
	if not vault then
		return false, why :: string
	end
	local moved, stuck = 0, false
	local holds = { data.backpack }
	if container(player, data, "ship") then
		table.insert(holds, data.cargo)
	end
	for _, hold in holds do
		local i = 1
		while i <= #hold.items do
			local e = hold.items[i]
			local def = Items.byId[e.id]
			if def and def.vaultable then
				local before = e.n
				local added = CargoGrid.add(vault, vrows, e.id, e.n, e.data)
				moved += added
				if added >= before then
					table.remove(hold.items, i)
					continue
				end
				e.n -= added
				stuck = true
			end
			i += 1
		end
	end
	if moved == 0 then
		return false, if stuck then "Your Storage Bay is full." else "Nothing to stash."
	end
	return true, "Stashed " .. moved .. " items in your Storage Bay. Raiders can steal from it: put your best things in the safe vault." .. (if stuck then " (Storage Bay is full now.)" else "")
end

-- Learn a Blueprint (one from the stack). If you already know it, keep it to trade or sell.
-- cname is "bag", "ship", "vault", "safe" (a ship safe slot) or "bagsafe" (personal safe slot).
actions.learn = function(player, data, cname, index)
	if not atStation(player) then
		return false, "Bring it home to your station to learn it."
	end
	local fromSafe = cname == "safe" or cname == "bagsafe"
	local hold, _, why = container(player, data, if cname == "safe" then "ship" elseif cname == "bagsafe" then "bag" else cname)
	if not hold then
		return false, why :: string
	end
	local e
	if fromSafe then
		e = type(index) == "number" and hold.safe[index]
	else
		e = type(index) == "number" and hold.items[index]
	end
	local itemDef = e and Items.byId[e.id]
	local isPart = itemDef ~= nil and itemDef.category == "part"
	if not e or (e.id ~= "bp_copy" and not isPart) or type(e.data) ~= "string" then
		return false, "That's not a Blueprint or a ship part"
	end
	local def = Parts.byId[e.data]
	if not def then
		return false, "Unknown blueprint"
	end
	if data.unlocked[def.id] then
		if isPart then
			return false, "You already know " .. def.name .. ". Disassemble it for materials, or sell it at your storage."
		end
		return false, "You already know " .. def.name .. ". Trade it, or sell it at the MARKET."
	end
	e.n = (e.n or 1) - 1
	if e.n <= 0 then
		if fromSafe then
			hold.safe[index] = false
		else
			table.remove(hold.items, index)
		end
	end
	data.unlocked[def.id] = true
	S.Data.addXP(player, 25 * math.max(1, def.tier))
	return true, "Learned " .. def.name .. "! It's in your ship builder now."
end

-- Break a found part you already know into materials (more for higher tiers: what it costs
-- to build). They go to your vault, then your bag. At your station.
actions.disassemble = function(player, data, cname, index)
	if not atStation(player) then
		return false, "Bring it home to your station to take it apart."
	end
	local hold, _, why = container(player, data, cname)
	if not hold then
		return false, why :: string
	end
	local e = type(index) == "number" and hold.items[index]
	local itemDef = e and Items.byId[e.id]
	local part = e and type(e.data) == "string" and Parts.byId[e.data]
	if not e or not itemDef or itemDef.category ~= "part" or not part then
		return false, "Only ship parts can be taken apart."
	end
	table.remove(hold.items, index)
	local cost = ShipCost.partCost(part)
	if ShipCost.isFree(cost) then
		cost = { metal_1 = 2 }
	end
	for id, n in cost do
		local added = S.Data.storeAtBase(data, id, n)
		if added < n then
			CargoGrid.add(data.backpack, S.Data.backpackRows(data), id, n - added)
		end
	end
	return true, "Took apart " .. part.name .. ": got " .. ShipCost.describe(cost) .. "."
end

-- Coins found in loot show as a gold stack; once it lands in one of your own holds
-- it becomes real coins (Ryan, Dec 14: "I feel like I found them").
local function claimCoins(player: Player, data: any): number
	local got = 0
	local function sweep(hold: any)
		if type(hold) ~= "table" or type(hold.items) ~= "table" then
			return
		end
		for i = #hold.items, 1, -1 do
			local e = hold.items[i]
			if e.id == "coins" then
				got += e.n
				table.remove(hold.items, i)
			end
		end
		for i, e in hold.safe or {} do
			if e and e.id == "coins" then
				got += e.n
				hold.safe[i] = false
			end
		end
	end
	sweep(data.backpack)
	sweep(data.cargo)
	sweep(data.vault)
	if data.bay then
		sweep(data.bay)
	end
	for _, c in data.crates or {} do
		sweep(c.hold)
	end
	if got > 0 then
		data.coins += got
		pcall(function()
			Remotes.event("Notify"):FireClient(player, "+" .. got .. " coins!", "good")
		end)
	end
	return got
end
CargoService.claimCoins = claimCoins

function CargoService.init(services: any)
	S = services
	Remotes.func("CargoAction").OnServerInvoke = function(player: Player, action: any, a: any, b: any, c: any, d: any)
		local data = S.Data.get(player)
		if not data or type(action) ~= "string" or not actions[action] then
			return false, "Bad request"
		end
		local fn = actions[action]
		local ok, msg = fn(player, data, a, b, c, d)
		if ok then
			claimCoins(player, data)
			if type(data.tut) == "table" and data.vault and #data.vault.items > 0 then
				data.tut.stored = true
				if data.tut.launched and data.tut.looted then
					data.tut.done = true
				end
			end
			S.Data.push(player)
			S.Ship.updateStats(player)
			if S.Loot and (a == "loot" or c == "loot" or action == "takeAll") then
				pcall(S.Loot.afterChange, player)
			end
		end
		return ok, msg
	end

	-- Parts are never sold for coins (Ryan, Dec 12): a part is unlocked only by finding it
	-- (or its blueprint) and learning it. The old remote stays so old clients get an answer.
	Remotes.func("BuyBlueprint").OnServerInvoke = function()
		return false, "Parts can't be bought. Find the part or its blueprint, then learn it at your Workshop."
	end
end

CargoService._actions = actions

return CargoService
