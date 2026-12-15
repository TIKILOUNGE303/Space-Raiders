--!strict
-- Station modules. Each module has 5 tiers and one or more designs (looks).
-- Side modules (storage, workshop, farm) sit on snap points around the core deck; the hangar
-- is always on the front, the command center is the core spire, and defense turrets ring
-- the deck. The command center's tier caps every other module, and its own tier needs a
-- player level.
local Station = {}

export type ModuleDef = {
	name: string,
	designs: number,
	maxTier: number,
	cost: { number }, -- coins to build (tier 1) and to upgrade to each tier
	snap: boolean, -- sits on a build pad (hangar, storage, workshop, farm)
	desc: { string }, -- what each tier gives, in plain words
	grid: { { number } }?,
}

-- Module looks follow the 5 ship design lines. A module's `design` (1-5) picks its line.
Station.LINES = {
	{ code = "SP", name = "Star Patrol" },
	{ code = "RA", name = "Rocket Age" },
	{ code = "NN", name = "Neon Nova" },
	{ code = "CC", name = "Cosmic Critter" },
	{ code = "SS", name = "Space Shark" },
}

-- The design line of a saved module entry ({ code, name }).
function Station.lineOf(m: any): { code: string, name: string }
	local i = if m and type(m.design) == "number" then m.design else 1
	return Station.LINES[math.clamp(i, 1, #Station.LINES)]
end

-- How much bigger a module gets per tier (footprint and height).
function Station.sizeScale(tier: number): (number, number)
	local t = math.clamp(tier, 1, 5)
	return 1 + 0.12 * (t - 1), 1 + 0.18 * (t - 1)
end

Station.ORDER = { "command", "hangar", "storage", "workshop", "armory", "farm", "defense" }

Station.MODULES = {
	command = {
		name = "Command Center",
		designs = 5,
		maxTier = 5,
		cost = { 0, 5000, 20000, 60000, 200000 },
		snap = false,
		desc = { "Lets other modules reach tier 1", "Modules up to tier 2", "Modules up to tier 3", "Modules up to tier 4", "Modules up to tier 5" },
	},
	hangar = {
		name = "Hangar",
		designs = 5,
		maxTier = 5,
		cost = { 0, 2000, 8000, 30000, 100000 },
		snap = true,
		desc = { "1 ship safe slot", "2 ship safe slots", "3 ship safe slots", "4 ship safe slots", "5 ship safe slots" },
	},
	storage = {
		name = "Storage Bay",
		designs = 5,
		maxTier = 5,
		cost = { 0, 1500, 6000, 25000, 90000 },
		snap = true,
		desc = { "Vault", "Vault +10 slots, Cargo Drone (unload your ship at the hangar)", "Vault +20 slots", "Vault +30 slots", "Vault +40 slots" },
	},
	workshop = {
		name = "Workshop",
		designs = 5,
		maxTier = 5,
		cost = { 600, 2500, 10000, 35000, 110000 },
		snap = true,
		desc = { "Craft 5:1, 1 research slot", "Craft 5:1, research 25% faster", "Craft 4:1, 2 research slots", "Craft 4:1, research 75% faster", "Craft 3:1, 3 research slots" },
	},
	-- Armory (Ryan, Dec 12): buy and upgrade blasters, gadgets and booster packs here.
	-- Each armory tier lets gear go one tier higher (T5 armory = T6 gear).
	armory = {
		name = "Armory",
		designs = 5,
		maxTier = 5,
		cost = { 700, 2500, 10000, 35000, 110000 },
		snap = true,
		desc = { "Buy gear, upgrade to T2", "Gear up to T3", "Gear up to T4", "Gear up to T5", "Gear up to T6" },
	},
	farm = {
		name = "Farm",
		designs = 5,
		maxTier = 5,
		cost = { 800, 3000, 12000, 40000, 120000 },
		snap = true,
		grid = { { 4, 2 }, { 4, 3 }, { 4, 4 }, { 6, 4 }, { 6, 6 } },
		desc = { "8 plots", "12 plots", "16 plots", "24 plots", "36 plots" },
	},
	defense = {
		name = "Defense Turrets",
		designs = 5,
		maxTier = 5,
		cost = { 1000, 4000, 15000, 50000, 150000 },
		snap = false,
		desc = { "1 auto turret", "2 auto turrets", "3 auto turrets", "4 auto turrets, stronger", "6 auto turrets, stronger" },
	},
} :: { [string]: ModuleDef }

-- Placeable storage crates around the deck: cheap extra storage that raiders CAN break open
-- (it takes them a while; a lock adds time, an alarm warns you).
Station.CRATES = {
	S = { name = "Small Crate", cost = 250, rows = 2, open = 5 },
	M = { name = "Medium Crate", cost = 700, rows = 3, open = 8 },
	L = { name = "Large Crate", cost = 1800, rows = 4, open = 12 },
}
Station.CRATE_ORDER = { "S", "M", "L" }
Station.CRATE_LOCK_COST = 400
Station.CRATE_LOCK_SECONDS = 6
Station.CRATE_ALARM_COST = 250
-- Where crates can sit around the deck: { degrees around the core (0 = hangar side), distance }.
-- Players move each crate between free spots from the Station window.
Station.CRATE_SPOTS = {
	-- Ryan (Dec 15): 20% farther out. Outer ones turned to 45/135/225/315 so they stay clear of the
	-- deck turrets (30, 90, 150 ... at r35); 35 is the most the deck edge (r38) allows.
	{ 45, 32.4 }, { 315, 32.4 }, { 135, 32.4 }, { 225, 32.4 }, { 60, 35 }, { 300, 35 },
	{ 120, 35 }, { 240, 35 }, { 90, 18 }, { 270, 18 }, { 90, 28 }, { 270, 28 }, -- inner ones clear of the centre pedestals
}

-- How many crates you can place: 2 + command center tier.
function Station.crateCap(st: any): number
	return 2 + Station.tier(st, "command")
end

-- Player level needed for each command center tier.
Station.COMMAND_LEVEL = { 1, 8, 18, 30, 45 }

-- What each module tier does (index = tier).
Station.EFFECTS = {
	craftRatio = { 5, 5, 4, 4, 3 },
	researchSlots = { 1, 1, 2, 2, 3 },
	researchSpeed = { 1, 1.25, 1.25, 1.75, 2 },
	turrets = { 1, 2, 3, 4, 6 },
	turretDamage = { 10, 14, 19, 25, 32 }, -- per shot to enemy ships
	vaultBonusRows = { 0, 0, 0, 0, 0 }, -- (replaced by +15% vault per Storage tier, Game.Progress.vaultTierGrowth) -- extra SAFE vault rows (5 wide) per Storage Bay tier (Ryan, Dec 14: smaller)
	bayRows = { 5, 6, 7, 8, 10 }, -- Storage Bay rows (8 wide, stealable): 40 .. 80 cells (Ryan: bigger, not crazy)
}

-- Build pads (Ryan, Dec 12): you spawn on the round centre deck; walkways lead out to green
-- build pads. Step on a pad and pick what to build there. The Hangar comes first, then the
-- Storage Bay; after that any module can go on any free pad. Angles in degrees around the
-- deck (0 = the side facing away from the planet).
Station.PADS = { 0, 60, 120, 180, 240, 300 }
Station.PAD_DIST = 50 -- studs from the deck centre to where a module starts
Station.SNAPS = Station.PADS -- older name
-- Build order for the first modules.
Station.FIRST_BUILDS = { "hangar", "storage" }

-- Free paints: 5 per slot (Ryan, Dec 12). Ships use the main and accent lists too. Every
-- other color comes from paint cans found in loot (Items.RARE_PAINTS), for ship and station.
Station.PAINTS = {
	main = { "#3B4654", "#1F2A44", "#5B3A2E", "#2F4A3A", "#E3E8EE" },
	accent = { "#E3E8EE", "#FF8A3D", "#FFC233", "#3DA8FF", "#FF4D6D" },
	light = { "#3DE0FF", "#FF3BD5", "#7CFF4F", "#FFC233", "#F2F4F8" },
}

-- Can this player use color `hex` in paint slot `slot` (free, or found in a paint can)?
function Station.ownsPaint(paints: { string }?, slot: string, hex: string): boolean
	local free = Station.PAINTS[slot] or Station.PAINTS.main
	return table.find(free, hex) ~= nil or table.find(paints or {}, hex) ~= nil
end

function Station.defaultData()
	return {
		theme = "SM",
		main = "#3B4654",
		accent = "#E3E8EE",
		light = "#3DE0FF",
		-- new players start with just the centre deck; they build the Hangar first
		modules = {
			{ id = "command", tier = 1, design = 1, snap = 0 },
		},
	}
end

-- A station that already has its Hangar (pad 1) and Storage Bay (pad 2). For tests and tools.
function Station.starterData()
	local st = Station.defaultData()
	table.insert(st.modules, { id = "hangar", tier = 1, design = 1, snap = 1 })
	table.insert(st.modules, { id = "storage", tier = 1, design = 1, snap = 2 })
	return st
end

-- The saved entry for a module, or nil if it isn't built.
function Station.module(st: any, id: string): any?
	for _, m in st.modules do
		if m.id == id then
			return m
		end
	end
	return nil
end

-- Built tier of a module (0 = not built).
function Station.tier(st: any, id: string): number
	local m = Station.module(st, id)
	return if m then m.tier else 0
end

-- Which module (saved entry) sits on pad `pad`, or nil.
function Station.onPad(st: any, pad: number): any?
	for _, m in st.modules do
		if Station.MODULES[m.id] and Station.MODULES[m.id].snap and m.snap == pad then
			return m
		end
	end
	return nil
end

-- First pad nobody uses, or nil.
function Station.freeSnap(st: any, except: string?): number?
	for i = 1, #Station.PADS do
		local m = Station.onPad(st, i)
		if not m or m.id == except then
			return i
		end
	end
	return nil
end
Station.freePad = Station.freeSnap

-- The module that must be built next before anything else (Hangar, then Storage), or nil.
function Station.requiredFirst(st: any): string?
	for _, id in Station.FIRST_BUILDS do
		if Station.tier(st, id) == 0 then
			return id
		end
	end
	return nil
end

-- Can this module be built (tier 0 -> 1) or upgraded? Returns ok, coin cost, reason.
-- `atPad` = building it from a green build pad (pad modules can only be built there).
function Station.nextStep(st: any, id: string, level: number, atPad: boolean?): (boolean, number, string)
	local def = Station.MODULES[id]
	if not def then
		return false, 0, "Unknown module"
	end
	local tier = Station.tier(st, id)
	if tier >= def.maxTier then
		return false, 0, "Max tier"
	end
	local nextTier = tier + 1
	local cost = def.cost[nextTier]
	if id == "command" then
		local need = Station.COMMAND_LEVEL[nextTier]
		if level < need then
			return false, cost, "Needs level " .. need
		end
	else
		local cap = Station.tier(st, "command")
		if nextTier > cap then
			return false, cost, "Upgrade the Command Center first"
		end
	end
	if tier == 0 and def.snap and not atPad then
		return false, cost, "Step on a green build pad to build it"
	end
	if tier == 0 and def.snap and not Station.freeSnap(st) then
		return false, cost, "No free build pad"
	end
	return true, cost, if tier == 0 then "Build" else "Upgrade"
end

-- Modules that can be built on an empty pad right now: { id, cost, ok, reason }.
function Station.padChoices(st: any, level: number): { { id: string, cost: number, ok: boolean, reason: string } }
	local out = {}
	local first = Station.requiredFirst(st)
	for _, id in Station.ORDER do
		local def = Station.MODULES[id]
		if def.snap and Station.tier(st, id) == 0 then
			local ok, cost, why = Station.nextStep(st, id, level, true)
			if ok and first and id ~= first then
				ok, why = false, "Build your " .. Station.MODULES[first].name .. " first"
			end
			table.insert(out, { id = id, cost = cost, ok = ok, reason = why })
		end
	end
	return out
end

-- Makes sure older saves have the command center, and every pad module sits on its own pad
-- (older saves: hangar had no pad, side modules used 3 snap points).
function Station.migrate(st: any)
	if not Station.module(st, "command") then
		table.insert(st.modules, 1, { id = "command", tier = 1, design = 1, snap = 0 })
	end
	if not st.pads then
		st.pads = 1 -- pad layout version
		for _, m in st.modules do
			if m.id == "hangar" then
				m.snap = 1
			elseif Station.MODULES[m.id] and Station.MODULES[m.id].snap then
				-- old snap points 1/2/3 sat at 90/180/270 degrees: pads 2/4/5 are closest
				m.snap = ({ 2, 4, 5 })[m.snap or 1] or 2
			end
		end
	end
	-- fix any clash (two modules on one pad)
	local used: { [number]: boolean } = {}
	for _, m in st.modules do
		if Station.MODULES[m.id] and Station.MODULES[m.id].snap then
			if type(m.snap) ~= "number" or m.snap < 1 or m.snap > #Station.PADS or used[m.snap] then
				m.snap = 0
				for i = 1, #Station.PADS do
					if not used[i] then
						m.snap = i
						break
					end
				end
			end
			used[m.snap] = true
		end
	end
end

return Station
