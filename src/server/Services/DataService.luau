--!strict
-- Loads and saves each player's progress with DataStoreService.
-- In Studio, turn on Game Settings > Security > "Enable Studio Access to API Services"
-- or progress won't save (the game still runs, it just warns).
local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")
local Items = require(Config:WaitForChild("Items"))
local Parts = require(Config:WaitForChild("Parts"))
local Game = require(Config:WaitForChild("Game"))
local Patterns = require(Config:WaitForChild("Patterns"))
local StationConfig = require(Config:WaitForChild("Station"))
local Gear = require(Config:WaitForChild("Gear"))
local CargoGrid = require(Shared:WaitForChild("CargoGrid"))
local ShipStats = require(Shared:WaitForChild("ShipStats"))
local Util = require(Shared:WaitForChild("Util"))
local Remotes = require(Shared:WaitForChild("Remotes"))

local DataService = {}

local STORE_NAME = "SpaceRaiders_v1"
local AUTOSAVE_SECONDS = 120

type Profile = { data: any, canSave: boolean, dirty: boolean }
local profiles: { [Player]: Profile } = {}

local store: DataStore? = nil
do
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(STORE_NAME)
	end)
	if ok then
		store = result
	else
		warn("[Data] DataStore unavailable, progress will not save:", result)
	end
end

function DataService.defaults(): any
	local unlocked = {}
	for _, def in Parts.list do
		if def.starter then
			unlocked[def.id] = true
		end
	end
	local designs: { any } = { Parts.starterDesign() }
	for i = 2, Game.Progress.designSlotsByLevel[#Game.Progress.designSlotsByLevel].slots do
		designs[i] = false
	end
	return {
		v = 1,
		coins = Game.Progress.startCoins,
		crystals = 0,
		level = 1,
		xp = 0,
		unlocked = unlocked,
		designs = designs,
		activeDesign = 1,
		safeSlots = 1,
		bagSafeSlots = 1, -- personal safe slot(s) in the bag; can't be stolen
		gear = Gear.defaultData(), -- on-foot weapons, gadgets, booster pack (tiers + loadout)
		paints = {}, -- extra paint colors unlocked from paint cans
		research = {}, -- workshop research: { part = id, start = os.time(), dur = seconds }
		crates = {}, -- placeable storage crates: { size, lock, alarm, hold }
		farm = {}, -- farm plots: [index] = { seed = item id, planted = os.time() }
		builtShip = false, -- parts of the ship you have built (rebuilding it is free until it's destroyed)
		cargo = CargoGrid.new(1), -- ship hold (safe slots live here)
		backpack = CargoGrid.new(0), -- on-person bag
		vault = CargoGrid.new(0, Game.Progress.vaultWidth), -- safe station vault (small grid)
		bay = CargoGrid.new(0, Game.Progress.bayWidth), -- Storage Bay: bigger, raiders can steal from it
		station = StationConfig.defaultData(),
		tut = {}, -- first-time guide steps done: launched, looted, stored, done
	}
end

-- Fill in anything missing from older saves.
local function reconcile(data: any, template: any)
	for k, v in template do
		if data[k] == nil then
			data[k] = Util.deepCopy(v)
		elseif type(v) == "table" and type(data[k]) == "table" and k ~= "designs" and k ~= "cargo" and k ~= "backpack" and k ~= "vault" and k ~= "bay" then
			reconcile(data[k], v)
		end
	end
end

-- Old "Blueprint Chips" held a blueprint (data = part id). They are now plain Blueprints
-- (bp_copy). The bp_chip id is the Data Chip now, which never carries data.
function DataService.migrateChips(data: any): number
	local n = 0
	local seen = {}
	local function walk(t: any, depth: number)
		if type(t) ~= "table" or seen[t] or depth > 8 then
			return
		end
		seen[t] = true
		if t.id == "bp_chip" and type(t.data) == "string" then
			t.id = "bp_copy"
			n += 1
		end
		for _, v in t do
			walk(v, depth + 1)
		end
	end
	walk(data.backpack, 0)
	walk(data.cargo, 0)
	walk(data.vault, 0)
	walk(data.bay, 0)
	walk(data.crates, 0)
	return n
end

function DataService.load(player: Player): any
	local data: any = nil
	local canSave = true
	if store then
		local key = "player_" .. player.UserId
		for attempt = 1, 3 do
			local ok, result = pcall(function()
				return (store :: DataStore):GetAsync(key)
			end)
			if ok then
				data = result
				break
			end
			warn("[Data] load failed (attempt " .. attempt .. "):", result)
			if game:GetService("RunService"):IsStudio() then
				warn("[Data] Progress won't save in Studio until the place is published and API Services are on (see README step 5).")
				canSave = false
				break
			end
			if attempt == 3 then
				canSave = false -- never overwrite a save we couldn't read
			end
			task.wait(1.5)
		end
	else
		canSave = false
	end
	local template = DataService.defaults()
	if type(data) ~= "table" then
		data = template
	else
		reconcile(data, template)
		-- starter parts added later (like the starter Laser Cannon) unlock for old saves too
		data.unlocked = if type(data.unlocked) == "table" then data.unlocked else {}
		for _, def in Parts.list do
			if def.starter then
				data.unlocked[def.id] = true
			end
		end
	end
	-- Upgrades for older saves. Each runs on its own: if one breaks on an odd save, the player
	-- still gets their real progress, and saving pauses so nothing half-done is written over
	-- the good copy in the DataStore (Ryan, Dec 14: a broken load looked like a wiped save).
	local migrateOk = true
	local function step(name: string, fn: () -> ())
		local ok, err = pcall(fn)
		if not ok then
			migrateOk = false
			DataService.upgradeError = DataService.upgradeError or {}
			DataService.upgradeError[player] = name .. ": " .. string.sub(tostring(err), 1, 140)
			warn("[Data] upgrade step '" .. name .. "' failed for " .. player.Name .. ": " .. tostring(err))
		end
	end
	step("upgrades", function()
		-- older saves kept the vault as a list of counts: turn it into a grid
		if type(data.vault) ~= "table" or data.vault.items == nil then
			local old = if type(data.vault) == "table" then data.vault else {}
			data.vault = CargoGrid.new(0, Game.Progress.vaultWidth)
			for id, n in old do
				if type(id) == "string" and type(n) == "number" then
					CargoGrid.add(data.vault, DataService.vaultRows(data), id, n)
				end
			end
		end
		if type(data.bay) ~= "table" or data.bay.items == nil then
			data.bay = CargoGrid.new(0, Game.Progress.bayWidth)
		end
		data.bay.width = Game.Progress.bayWidth
		-- the safe vault shrank (Ryan, Dec 14): repack it narrower, most valuable first; what
		-- doesn't fit moves to the Storage Bay (or stays in a taller vault if the bay is full too)
		if data.vaultV3 ~= true then
			data.vaultV3 = true
			local old = data.vault.items
			table.sort(old, function(a, b)
				local da, db = Items.byId[a.id], Items.byId[b.id]
				local wa = if da then (da.value or 0) + (da.crystals or 0) * 200 else 0
				local wb = if db then (db.value or 0) + (db.crystals or 0) * 200 else 0
				return wa > wb
			end)
			data.vault.items = {}
			data.vault.width = Game.Progress.vaultWidth
			local vrows = DataService.vaultRows(data)
			local brows = DataService.bayRows(data)
			local extraRows = 0
			for _, e in old do
				local n = e.n - CargoGrid.add(data.vault, vrows, e.id, e.n, e.data)
				if n > 0 then
					n -= CargoGrid.add(data.bay, brows, e.id, n, e.data)
				end
				if n > 0 then
					-- nothing is ever lost: it goes in a taller vault (it shrinks back once emptied)
					extraRows = 400
					n -= CargoGrid.add(data.vault, vrows + extraRows, e.id, n, e.data)
				end
			end
		end
		data.vault.width = Game.Progress.vaultWidth
		StationConfig.migrate(data.station)
		DataService.migrateChips(data)
		-- Founder stars for everyone who plays during the test, kept forever
		if Patterns.FOUNDER_OPEN then
			data.patterns = data.patterns or {}
			if not table.find(data.patterns, Patterns.FOUNDER) then
				table.insert(data.patterns, Patterns.FOUNDER)
			end
		end
		-- players from before the guide existed don't need it
		if type(data.tut) ~= "table" then
			data.tut = { done = (data.level or 1) > 1 or (data.xp or 0) > 0 }
		end
		data.gear = Gear.migrate(data.gear, data.blasterTier)
		-- ship safe slots come from the hangar tier (never fewer than before)
		data.safeSlots = math.max(data.safeSlots or 1, StationConfig.tier(data.station, "hangar"))
		CargoGrid.setSafeSlots(data.cargo, data.safeSlots)
		if type(data.bagSafeSlots) ~= "number" then
			data.bagSafeSlots = 1
		end
		if type(data.backpack.safe) ~= "table" then
			data.backpack.safe = {}
		end
		CargoGrid.setSafeSlots(data.backpack, data.bagSafeSlots)
		DataService.syncBagSafe(data)
	end)
	if not migrateOk then
		canSave = false
	end
	profiles[player] = { data = data, canSave = canSave, dirty = false }
	return data
end

-- Loading the real save failed outright: play this session on a fresh copy that never
-- saves, so the player isn't stuck and the stored save stays untouched. `why` is shown.
DataService.loadError = {} :: { [Player]: string }
DataService.upgradeError = {} :: { [Player]: string }
function DataService.fallback(player: Player, why: string): any
	local data = DataService.defaults()
	profiles[player] = { data = data, canSave = false, dirty = false }
	DataService.loadError[player] = why
	return data
end

function DataService.get(player: Player): any
	local p = profiles[player]
	return p and p.data
end

function DataService.save(player: Player)
	local p = profiles[player]
	if not p or not p.canSave or not store then
		return
	end
	local key = "player_" .. player.UserId
	local ok, err = pcall(function()
		(store :: DataStore):SetAsync(key, p.data, { player.UserId })
	end)
	if not ok then
		warn("[Data] save failed for " .. player.Name .. ":", err)
	end
end

function DataService.release(player: Player)
	DataService.save(player)
	profiles[player] = nil
	DataService.loadError[player] = nil
end

-- Derived numbers the client needs alongside the raw save.
function DataService.cargoRows(data: any): number
	local design = if data.activeDesign == 0 then Parts.starterDesign() else data.designs[data.activeDesign]
	if not design then
		return Game.Progress.cargoBaseRows
	end
	return ShipStats.compute(design, 0).cargoRows
end

-- Safe vault squares: the base (grows every 10 player levels), then +15% for every Storage
-- Bay tier past the first (Ryan, Dec 14).
function DataService.vaultCapacity(data: any): number
	local base = Game.Progress.vaultBaseSlots + Game.Progress.vaultSlotsPer10Levels * math.floor((tonumber(data.level) or 1) / 10)
	local tier = math.max(1, StationConfig.tier(data.station, "storage"))
	return math.floor(base * (1 + Game.Progress.vaultTierGrowth) ^ (tier - 1) + 0.5)
end

-- Storage Bay grid rows (8 wide) by Storage Bay tier; never smaller than what's stored.
function DataService.bayRows(data: any): number
	local rows = StationConfig.EFFECTS.bayRows[math.max(1, StationConfig.tier(data.station, "storage"))] or 5
	for _, e in (data.bay and data.bay.items) or {} do
		local def = Items.byId[e.id]
		if def then
			local _, h = CargoGrid.size(def, e.r)
			rows = math.max(rows, e.y + h)
		end
	end
	return rows
end

-- Put items into your base: the Storage Bay first, then the safe vault. Returns how many fit.
function DataService.storeAtBase(data: any, id: string, n: number, extra: string?): number
	local added = CargoGrid.add(data.bay, DataService.bayRows(data), id, n, extra)
	if added < n then
		added += CargoGrid.add(data.vault, DataService.vaultRows(data), id, n - added, extra)
	end
	return added
end

function DataService.vaultRows(data: any): number
	local bonus = StationConfig.EFFECTS.vaultBonusRows[math.max(1, StationConfig.tier(data.station, "storage"))] or 0
	local rows = math.ceil(DataService.vaultCapacity(data) / Game.Progress.vaultWidth) + bonus
	-- never smaller than what's already stored (vault sizes were cut on Dec 13)
	for _, e in (data.vault and data.vault.items) or {} do
		local def = Items.byId[e.id]
		if def then
			local _, h = CargoGrid.size(def, e.r)
			rows = math.max(rows, e.y + h)
		end
	end
	return rows
end

-- Bag size comes from the jetpack tier (Ryan, Dec 13). Never smaller than what's already in
-- it, so nothing gets lost when the rule changed.
function DataService.backpackRows(data: any): number
	local tier = math.clamp(Gear.tier(data.gear, "jetpack"), 1, 6)
	local rows = Game.Progress.bagRowsByJetpack[tier] or 3
	for _, e in (data.backpack and data.backpack.items) or {} do
		local def = Items.byId[e.id]
		if def then
			local _, h = CargoGrid.size(def, e.r)
			rows = math.max(rows, e.y + h)
		end
	end
	return rows
end

-- Bag safe slots from the jetpack tier (never fewer than the player already has).
function DataService.syncBagSafe(data: any)
	local tier = math.clamp(Gear.tier(data.gear, "jetpack"), 1, 6)
	data.bagSafeSlots = math.max(data.bagSafeSlots or 1, Game.Progress.bagSafeByJetpack[tier] or 1)
	CargoGrid.setSafeSlots(data.backpack, data.bagSafeSlots)
end

function DataService.designSlots(data: any): number
	local slots = 4
	for _, s in Game.Progress.designSlotsByLevel do
		if data.level >= s.level then
			slots = s.slots
		end
	end
	return slots
end

function DataService.addXP(player: Player, amount: number)
	local data = DataService.get(player)
	if not data then
		return
	end
	data.xp += amount
	local leveled = false
	while data.xp >= data.level * 100 do
		data.xp -= data.level * 100
		data.level += 1
		leveled = true
	end
	if leveled then
		Remotes.event("Notify"):FireClient(player, "Level up! You are now level " .. data.level, "good")
	end
end

-- Send the client a fresh copy of its data.
-- Extra things to send with the profile (the open loot box). Set by LootService.
DataService.extra = nil :: ((Player) -> any)?

function DataService.push(player: Player)
	local data = DataService.get(player)
	if not data then
		return
	end
	Remotes.event("Profile"):FireClient(player, {
		data = data,
		cargoRows = DataService.cargoRows(data),
		backpackRows = DataService.backpackRows(data),
		vaultRows = DataService.vaultRows(data),
		bayRows = DataService.bayRows(data),
		designSlots = DataService.designSlots(data),
		canSave = profiles[player] and profiles[player].canSave,
		loadError = DataService.loadError[player],
		upgradeError = DataService.upgradeError and DataService.upgradeError[player],
		loot = if DataService.extra then (DataService.extra(player) or {}).loot else nil,
	})
end

function DataService.init()
	Remotes.func("GetProfile").OnServerInvoke = function(player: Player)
		local data = DataService.get(player)
		if not data then
			return nil
		end
		return {
			data = data,
			cargoRows = DataService.cargoRows(data),
			backpackRows = DataService.backpackRows(data),
			vaultRows = DataService.vaultRows(data),
			bayRows = DataService.bayRows(data),
			designSlots = DataService.designSlots(data),
		}
	end

	task.spawn(function()
		while true do
			task.wait(AUTOSAVE_SECONDS)
			for player in profiles do
				task.spawn(DataService.save, player)
			end
		end
	end)

	game:BindToClose(function()
		local pending = 0
		for player in profiles do
			pending += 1
			task.spawn(function()
				DataService.save(player)
				pending -= 1
			end)
		end
		local t = os.clock()
		while pending > 0 and os.clock() - t < 25 do
			task.wait(0.1)
		end
	end)

	Players.PlayerRemoving:Connect(function(player)
		-- other services clean up first via their own PlayerRemoving handlers
		task.defer(DataService.release, player)
	end)
end

return DataService
