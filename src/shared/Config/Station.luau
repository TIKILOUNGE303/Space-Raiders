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
	snap: boolean, -- sits on a snap point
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

Station.ORDER = { "command", "hangar", "storage", "workshop", "farm", "defense" }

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
		snap = false,
		desc = { "1 ship safe slot", "2 ship safe slots", "3 ship safe slots", "4 ship safe slots", "5 ship safe slots" },
	},
	storage = {
		name = "Storage Bay",
		designs = 5,
		maxTier = 5,
		cost = { 0, 1500, 6000, 25000, 90000 },
		snap = true,
		desc = { "Vault", "Vault +10 slots", "Vault +20 slots", "Vault +30 slots", "Vault +40 slots" },
	},
	workshop = {
		name = "Workshop",
		designs = 5,
		maxTier = 5,
		cost = { 600, 2500, 10000, 35000, 110000 },
		snap = true,
		desc = { "Craft 5:1, 1 research slot", "Craft 5:1, research 25% faster", "Craft 4:1, 2 research slots", "Craft 4:1, research 75% faster", "Craft 3:1, 3 research slots" },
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
	{ 35, 27 }, { 325, 27 }, { 145, 27 }, { 215, 27 }, { 60, 31 }, { 300, 31 },
	{ 120, 31 }, { 240, 31 }, { 20, 18 }, { 340, 18 }, { 160, 18 }, { 200, 18 },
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
	turretDamage = { 10, 10, 12, 16, 20 },
	vaultBonusRows = { 0, 2, 4, 6, 8 },
}

-- Snap points around the core deck where side modules can be placed (angle in degrees,
-- 0 = toward the hangar pad).
Station.SNAPS = { 90, 180, 270 }

-- Paint presets. Basic colors are free; rarer paints come from loot (paint cans).
Station.PAINTS = {
	main = { "#2E3A48", "#4A4F57", "#1F2A44", "#5B3A2E", "#2F4A3A", "#E3E8EE" },
	accent = { "#E8EEF5", "#FF8A3D", "#FFC233", "#3DA8FF", "#FF4D6D", "#7CFF4F" },
	light = { "#3DE0FF", "#FF3BD5", "#7CFF4F", "#FFC233", "#FF3B3B", "#F2F4F8" },
}

function Station.defaultData()
	return {
		theme = "SM",
		main = "#2E3A48",
		accent = "#E8EEF5",
		light = "#3DE0FF",
		modules = {
			{ id = "command", tier = 1, design = 1, snap = 0 },
			{ id = "hangar", tier = 1, design = 1, snap = 0 },
			{ id = "storage", tier = 1, design = 1, snap = 1 },
		},
	}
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

-- First snap point nobody uses, or nil.
function Station.freeSnap(st: any, except: string?): number?
	local used: { [number]: boolean } = {}
	for _, m in st.modules do
		if m.id ~= except and Station.MODULES[m.id] and Station.MODULES[m.id].snap then
			used[m.snap] = true
		end
	end
	for i = 1, #Station.SNAPS do
		if not used[i] then
			return i
		end
	end
	return nil
end

-- Can this module be built (tier 0 -> 1) or upgraded? Returns ok, coin cost, reason.
function Station.nextStep(st: any, id: string, level: number): (boolean, number, string)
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
	if tier == 0 and def.snap and not Station.freeSnap(st) then
		return false, cost, "No free spot on the deck"
	end
	return true, cost, if tier == 0 then "Build" else "Upgrade"
end

-- Makes sure older saves have every always-there module.
function Station.migrate(st: any)
	if not Station.module(st, "command") then
		table.insert(st.modules, 1, { id = "command", tier = 1, design = 1, snap = 0 })
	end
	if not Station.module(st, "hangar") then
		table.insert(st.modules, { id = "hangar", tier = 1, design = 1, snap = 0 })
	end
end

return Station
