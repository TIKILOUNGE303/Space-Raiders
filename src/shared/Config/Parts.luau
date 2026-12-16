--!strict
-- Every ship part in the game. Tiered parts are generated from the BASE tables below,
-- so adding a tier, type or style is a data change.
--
-- size  = cells on the build grid {x, y, z} before rotation (1 cell = 2 studs)
-- power = positive supplies power (reactors), negative draws power
-- (Ryan, Dec 16: two engines should need only a few reactors of their tier; engine draw
-- cut ~25-40%, Small Reactor 4 -> 6)
-- thrust is in "mass units" so thrust / mass = thrust-to-weight ratio (TWR)

export type PartDef = {
	id: string,
	type: string, -- cockpit, hull, reactor, engine, cargo, armor, utility, weapon, structure
	kind: string, -- visual / sub type (e.g. engine size "dual")
	tier: number, -- 0 = untiered structure, 1..6
	style: string, -- art style id; "SM" = the Blender "Sleek Military" models (mesh prefix)
	line: string, -- design line id (see Parts.LINES)
	name: string,
	size: { number },
	mass: number,
	health: number,
	thrust: number,
	power: number,
	cargo: number, -- extra cargo slots
	shield: number,
	damage: number,
	cost: { coins: number, crystals: number },
	range: number?, -- weapons: how far shots reach (studs), grows with tier
	mesh: string?, -- name of an imported model in ReplicatedStorage.PartModels
	meshNew: string?, -- newer model (All_Ship_FBX_v4 set); used first when it's imported
	look: string?, -- which procedural look to use when it differs from kind/type
	mirror: boolean?, -- right-hand version of a left/right part
	seats: number?, -- cockpits: pilot + passengers (up to 4)
	seatSpots: { { number } }?, -- cockpits: seat positions in studs from the part center (pilot first)
	frontSocket: { number }?, -- cockpits: flat nose mount on the front face, { width, height } in cells, bottom centre
	starter: boolean,
}

local Parts = {}

-- Design lines (looks only for now; every type and tier can come in every line, and
-- players mix and match). Expansions can add more lines here.
-- comingSoon = no parts made for that line yet.
Parts.LINES = {
	{ id = "SP", name = "Star Patrol", comingSoon = false }, -- today's sleek, modern parts
	{ id = "RA", name = "Rocket Age", comingSoon = false },
	{ id = "NN", name = "Neon Nova", comingSoon = false },
	{ id = "CC", name = "Cosmic Critter", comingSoon = false },
	{ id = "SS", name = "Space Shark", comingSoon = false },
}
Parts.lineById = {} :: { [string]: { id: string, name: string, comingSoon: boolean } }
for _, l in Parts.LINES do
	Parts.lineById[l.id] = l
end
Parts.STYLES = { SM = { name = "Sleek Military", meshPrefix = "SM" } } -- kept for older code

Parts.TYPE_ORDER = { "cockpit", "hull", "cargo", "reactor", "engine", "armor", "utility", "weapon", "structure" }
Parts.TYPE_NAMES = {
	cockpit = "Cockpits",
	hull = "Hull",
	cargo = "Cargo",
	reactor = "Reactors",
	engine = "Engines",
	armor = "Armor",
	utility = "Utility",
	weapon = "Weapons",
	structure = "Structure",
}

-- Blueprint price by tier (coins); T6 costs crystals.
local TIER_COINS = { 0, 400, 1500, 6000, 25000, 0 }
local TIER_CRYSTALS = { 0, 0, 0, 0, 0, 250 }

-- Ship weapon reach by tier (studs). Damage grows with power(t) below.
local WEAPON_RANGE = { 260, 310, 360, 420, 490, 560 }
Parts.WEAPON_RANGE = WEAPON_RANGE

-- Tier scaling: higher tiers are stronger AND lighter, never just bigger.
local function power(t: number): number
	return 1 + 0.3 * (t - 1)
end
local function lighter(t: number): number
	return 1 - 0.07 * (t - 1)
end
-- shield strength by tier (Ryan, Dec 14: a single T1 shield = 25, scaling up to T6)
local SHIELD_TIER = { 1, 1.5, 2.1, 2.8, 3.6, 4.5 }
local function tougher(t: number): number
	return 1 + 0.35 * (t - 1)
end
local function efficient(t: number): number
	return 1 + 0.15 * (t - 1) -- power draw grows slower than output
end

type Base = {
	type: string,
	kind: string,
	name: string,
	size: { number },
	mass: number,
	health: number,
	thrust: number?,
	power: number?,
	cargo: number?,
	shield: number?,
	damage: number?,
	price: number?, -- price multiplier
	mesh: string?,
	look: string?,
	mirror: boolean?,
	seats: number?,
	seatSpots: { { number } }?,
	line: string?, -- design line (default Star Patrol)
}

-- Seat spots from the Blender grid_manifest.json (same for every design line).
local SEATS_1 = { { 0, -0.3, 0.3 } }
local SEATS_2 = { { -1.4, -0.3, 0.3 }, { 1.4, -0.3, 0.3 } }
local SEATS_4 = { { -2, -0.3, -0.7 }, { 2, -0.3, -0.7 }, { -2, -0.3, 2.5 }, { 2, -0.3, 2.5 } }

local BASE: { Base } = {
	-- mesh = imported model name in ReplicatedStorage.PartModels (%d = tier). If it isn't there
	-- the game draws the part out of Roblox parts instead, so importing is optional.
	{ type = "cockpit", kind = "cockpit", name = "Cockpit", size = { 2, 4, 4 }, mass = 4, health = 120, price = 1.2, seats = 1, seatSpots = SEATS_1, mesh = "Cockpit_1Seat_SM_T%d" },
	{ type = "cockpit", kind = "cockpit_duo", name = "Duo Cockpit", size = { 3, 4, 4 }, mass = 5.5, health = 170, price = 1.6, seats = 2, seatSpots = SEATS_2, look = "cockpit", mesh = "Cockpit_2Seat_SM_T%d" },
	{ type = "cockpit", kind = "cockpit_crew", name = "Crew Cockpit (4 seats)", size = { 4, 4, 5 }, mass = 8, health = 260, price = 2.2, seats = 4, seatSpots = SEATS_4, look = "cockpit", mesh = "Cockpit_4Seat_SM_T%d" },
	-- hull blocks in four sizes
	{ type = "hull", kind = "hull_s", name = "Small Hull", size = { 1, 1, 1 }, mass = 0.2, health = 15, price = 0.15, look = "hull", mesh = "Hull_SM_Small_T%d" },
	{ type = "hull", kind = "hull_m", name = "Medium Hull", size = { 1, 1, 2 }, mass = 0.4, health = 28, price = 0.2, look = "hull", mesh = "Hull_SM_Medium_T%d" },
	{ type = "hull", kind = "hull", name = "Hull Frame", size = { 2, 2, 2 }, mass = 1, health = 50, price = 0.3, mesh = "Hull_SM_Large_T%d" },
	{ type = "hull", kind = "hull_long", name = "Long Hull", size = { 2, 2, 4 }, mass = 2, health = 100, price = 0.5, look = "hull", mesh = "Hull_SM_Xl_T%d" },
	{ type = "hull", kind = "hull_wide", name = "Wide Hull", size = { 4, 2, 4 }, mass = 4, health = 200, price = 0.9, look = "hull", mesh = "Hull_Wide_SM_T%d" },
	{ type = "reactor", kind = "reactor_s", name = "Small Reactor", size = { 1, 1, 1 }, mass = 0.8, health = 15, power = 6, price = 0.5, look = "reactor", mesh = "Reactor_S_SM_T%d" },
	{ type = "reactor", kind = "reactor", name = "Reactor", size = { 2, 2, 2 }, mass = 2, health = 40, power = 10, mesh = "Reactor_SM_T%d" },
	{ type = "reactor", kind = "reactor_big", name = "Big Reactor", size = { 3, 3, 3 }, mass = 5, health = 110, power = 30, price = 2.5, look = "reactor", mesh = "Reactor_Big_SM_T%d" },
	{ type = "engine", kind = "small", name = "Small Engine", size = { 1, 1, 2 }, mass = 1, health = 30, thrust = 8, power = -1.5, price = 0.6, mesh = "Engine_SM_Small_T%d" },
	{ type = "engine", kind = "single", name = "Engine", size = { 2, 2, 4 }, mass = 2, health = 50, thrust = 18, power = -3, mesh = "Engine_SM_T%d" },
	{ type = "engine", kind = "dual", name = "Dual Engine", size = { 3, 2, 4 }, mass = 3.5, health = 90, thrust = 40, power = -5, price = 1.8, mesh = "Engine_SM_Dual_T%d" },
	{ type = "engine", kind = "quad", name = "Quad Engine", size = { 3, 3, 4 }, mass = 7, health = 160, thrust = 90, power = -10, price = 3, mesh = "Engine_SM_Quad_T%d" },
	-- cargo blocks are hull blocks with storage inside: they add cargo slots but are weaker
	{ type = "cargo", kind = "cargo_s", name = "Cargo Hull", size = { 2, 2, 2 }, mass = 1, health = 30, cargo = 5, price = 0.6, look = "cargo", mesh = "Cargo_Hull_SM_T%d" },
	{ type = "cargo", kind = "cargo", name = "Long Cargo Hull", size = { 2, 2, 4 }, mass = 2, health = 55, cargo = 10, look = "cargo", mesh = "Cargo_Hull_Long_SM_T%d" },
	{ type = "cargo", kind = "cargo_big", name = "Wide Cargo Hull", size = { 4, 2, 4 }, mass = 4, health = 110, cargo = 22, price = 2, look = "cargo", mesh = "Cargo_Hull_Wide_SM_T%d" },
	-- wedges: sloped hull blocks (connect on the bottom and back)
	{ type = "hull", kind = "wedge_s", name = "Small Wedge", size = { 1, 1, 1 }, mass = 0.15, health = 12, price = 0.15, look = "nose" },
	{ type = "hull", kind = "wedge", name = "Wedge", size = { 2, 2, 2 }, mass = 0.8, health = 40, price = 0.3, look = "nose" },
	{ type = "hull", kind = "wedge_long", name = "Long Wedge", size = { 2, 2, 4 }, mass = 1.6, health = 80, price = 0.5, look = "nose" },
	-- armor: flat plates for tops and bottoms, tall plates for the sides
	{ type = "armor", kind = "armor", name = "Armor Plate", size = { 2, 1, 2 }, mass = 2.5, health = 150, price = 0.8, mesh = "Armor_Flat_SM_T%d" },
	{ type = "armor", kind = "armor_side", name = "Side Armor", size = { 1, 2, 4 }, mass = 4, health = 260, price = 1.2, look = "armor_side", mesh = "Armor_Side_SM_T%d" },
	{ type = "armor", kind = "armor_big", name = "Heavy Armor", size = { 4, 1, 4 }, mass = 8, health = 520, price = 2, look = "armor", mesh = "Armor_Heavy_SM_T%d" },
	-- shields and weapons mount on any face of hulls, armor, cargo or structure
	{ type = "utility", kind = "shield_s", name = "Mini Shield", size = { 1, 1, 1 }, mass = 0.6, health = 15, power = -3, shield = 15, price = 0.8, look = "shield", mesh = "Shield_S_SM_T%d" },
	{ type = "utility", kind = "shield", name = "Shield Emitter", size = { 2, 2, 2 }, mass = 1.5, health = 30, power = -6, shield = 25, price = 1.5, mesh = "Shield_SM_T%d" },
	{ type = "weapon", kind = "laser", name = "Laser Cannon", size = { 1, 1, 4 }, mass = 1.5, health = 40, power = -1.5, damage = 10, price = 1.5, mesh = "Gun_L_SM_T%d" },
	{ type = "weapon", kind = "laser_twin", name = "Twin Laser", size = { 2, 1, 4 }, mass = 2.8, health = 70, power = -3.5, damage = 22, price = 2.5, look = "laser_twin", mesh = "Twin_Laser_SM_T%d" },
	{ type = "weapon", kind = "missile", name = "Missile Pod", size = { 2, 2, 3 }, mass = 3, health = 60, power = -2.5, damage = 30, price = 3, look = "missile", mesh = "Missile_Pod_SM_T%d" },
}

-- Untiered, cheap, light, recolorable shape pieces. Wings come as left/right pairs.
local STRUCTURE: { Base } = {
	{ type = "structure", kind = "wing_s", name = "Small Wing (Left)", size = { 2, 1, 2 }, mass = 0.25, health = 10, price = 40, look = "wing", mesh = "Wing_S_L_SM_T1" },
	{ type = "structure", kind = "wing_s_r", name = "Small Wing (Right)", size = { 2, 1, 2 }, mass = 0.25, health = 10, price = 40, look = "wing", mirror = true, mesh = "Wing_S_R_SM_T1" },
	{ type = "structure", kind = "wing", name = "Wing (Left)", size = { 4, 1, 4 }, mass = 0.5, health = 20, price = 60, mesh = "Wing_L_SM_T1" },
	{ type = "structure", kind = "wing_r", name = "Wing (Right)", size = { 4, 1, 4 }, mass = 0.5, health = 20, price = 60, look = "wing", mirror = true, mesh = "Wing_R_SM_T1" },
	{ type = "structure", kind = "wing_big", name = "Big Wing (Left)", size = { 6, 1, 6 }, mass = 1, health = 40, price = 150, look = "wing", mesh = "Wing_Big_L_SM_T1" },
	{ type = "structure", kind = "wing_big_r", name = "Big Wing (Right)", size = { 6, 1, 6 }, mass = 1, health = 40, price = 150, look = "wing", mirror = true, mesh = "Wing_Big_R_SM_T1" },
	{ type = "structure", kind = "nose", name = "Nose Cone", size = { 2, 2, 2 }, mass = 0.3, health = 15, price = 40, mesh = "Nose_SM_T1" },
	{ type = "structure", kind = "fin", name = "Tail Fin", size = { 1, 2, 2 }, mass = 0.2, health = 10, price = 40, mesh = "Fin_SM_T1" },
	{ type = "structure", kind = "slope", name = "Slope", size = { 2, 2, 2 }, mass = 0.3, health = 15, price = 40, look = "nose", mesh = "Slope_SM_T1" },
	{ type = "structure", kind = "slope_long", name = "Long Slope", size = { 2, 2, 4 }, mass = 0.5, health = 25, price = 60, look = "nose", mesh = "Slope_Long_SM_T1" },
	{ type = "structure", kind = "slope_corner", name = "Corner Slope", size = { 2, 2, 2 }, mass = 0.3, health = 15, price = 40, look = "nose", mesh = "Slope_Corner_SM_T1" },
	{ type = "structure", kind = "panel", name = "Deck Panel", size = { 2, 1, 2 }, mass = 0.2, health = 10, price = 30, mesh = "Panel_SM_T1" },
}

-- Parts every new player owns.
local STARTER = {
	cockpit_t1 = true,
	hull_t1 = true,
	reactor_t1 = true,
	small_t1 = true,
	single_t1 = true,
	cargo_t1 = true,
	hull_s_t1 = true,
	cargo_s_t1 = true,
	wing = true,
	wing_r = true,
	wing_s = true,
	wing_s_r = true,
	nose = true,
	laser_t1 = true, -- Ryan: a basic ship gun from the start (fires slowly, like the hand blaster)
}

Parts.byId = {} :: { [string]: PartDef }
Parts.list = {} :: { PartDef }

local function add(def: PartDef)
	assert(Parts.byId[def.id] == nil, "duplicate part id " .. def.id)
	Parts.byId[def.id] = def
	table.insert(Parts.list, def)
end

-- Imported model names for each extra design line, by part kind (%d = tier).
-- Star Patrol uses the `mesh` field in BASE/STRUCTURE above. A line only gets the kinds it
-- has models for. New lines (expansions) = add a table here.
local LINE_MESHES: { [string]: { [string]: string } } = {
	RA = {
		cockpit = "Cockpit_1Seat_RA_T%d", cockpit_duo = "Cockpit_2Seat_RA_T%d", cockpit_crew = "Cockpit_4Seat_RA_T%d",
		small = "Engine_RA_Small_T%d", single = "Engine_RA_T%d", dual = "Engine_RA_Dual_T%d", quad = "Engine_RA_Quad_T%d",
		hull_s = "Hull_RA_Small_T%d", hull = "Hull_RA_Frame_T%d", hull_long = "Hull_RA_Long_T%d", hull_wide = "Hull_RA_Wide_T%d",
		cargo_s = "Cargo_RA_Frame_T%d", cargo = "Cargo_RA_Long_T%d", cargo_big = "Cargo_RA_Wide_T%d",
		wedge_s = "Wedge_RA_Small_T%d", wedge = "Wedge_RA_Frame_T%d", wedge_long = "Wedge_RA_Long_T%d",
		reactor_s = "Reactor_RA_Small_T%d", reactor = "Reactor_RA_T%d", reactor_big = "Reactor_RA_Big_T%d",
		armor = "Armor_RA_T%d", armor_side = "Armor_RA_Side_T%d", armor_big = "Armor_RA_Heavy_T%d",
		shield_s = "Shield_RA_Mini_T%d", shield = "Shield_RA_T%d",
		laser = "Laser_RA_T%d", laser_twin = "Laser_RA_Twin_T%d", missile = "Missile_RA_T%d",
		wing_s = "Wing_RA_Small_L", wing_s_r = "Wing_RA_Small_R", wing = "Wing_RA_L", wing_r = "Wing_RA_R",
		wing_big = "Wing_RA_Big_L", wing_big_r = "Wing_RA_Big_R", nose = "Nose_RA", fin = "Fin_RA", panel = "Panel_RA",
	},
	NN = {
		cockpit = "Cockpit_1Seat_NN_T%d", cockpit_duo = "Cockpit_2Seat_NN_T%d", cockpit_crew = "Cockpit_4Seat_NN_T%d",
		small = "Engine_NN_Small_T%d",
		single = "Engine_NN_T%d",
		dual = "Engine_NN_Dual_T%d",
		quad = "Engine_NN_Quad_T%d",
		hull_s = "Hull_NN_Small_T%d",
		hull = "Hull_NN_Frame_T%d",
		hull_long = "Hull_NN_Long_T%d",
		hull_wide = "Hull_NN_Wide_T%d",
		cargo_s = "Cargo_NN_Frame_T%d",
		cargo = "Cargo_NN_Long_T%d",
		cargo_big = "Cargo_NN_Wide_T%d",
		wedge_s = "Wedge_NN_Small_T%d",
		wedge = "Wedge_NN_Frame_T%d",
		wedge_long = "Wedge_NN_Long_T%d",
		reactor_s = "Reactor_NN_Small_T%d",
		reactor = "Reactor_NN_Normal_T%d",
		reactor_big = "Reactor_NN_Big_T%d",
		armor = "Armor_NN_Plate_T%d",
		armor_side = "Armor_NN_Side_T%d",
		armor_big = "Armor_NN_Heavy_T%d",
		shield_s = "Shield_NN_Mini_T%d",
		shield = "Shield_NN_T%d",
		laser = "Laser_NN_T%d",
		laser_twin = "Laser_NN_Twin_T%d",
		missile = "Missile_NN_Pod_T%d",
		wing_s = "Wing_NN_Small_L",
		wing_s_r = "Wing_NN_Small_R",
		wing = "Wing_NN_Normal_L",
		wing_r = "Wing_NN_Normal_R",
		wing_big = "Wing_NN_Big_L",
		wing_big_r = "Wing_NN_Big_R",
		nose = "Nose_NN",
		fin = "Fin_NN",
		panel = "Panel_NN",
	},
	CC = {
		cockpit = "Cockpit_1Seat_CC_T%d", cockpit_duo = "Cockpit_2Seat_CC_T%d", cockpit_crew = "Cockpit_4Seat_CC_T%d",
		small = "CC_small_T%d",
		single = "CC_single_T%d",
		dual = "CC_dual_T%d",
		quad = "CC_quad_T%d",
		hull_s = "CC_hull_s_T%d",
		hull = "CC_hull_T%d",
		hull_long = "CC_hull_long_T%d",
		hull_wide = "CC_hull_wide_T%d",
		cargo_s = "CC_cargo_s_T%d",
		cargo = "CC_cargo_T%d",
		cargo_big = "CC_cargo_big_T%d",
		wedge_s = "CC_wedge_s_T%d",
		wedge = "CC_wedge_T%d",
		wedge_long = "CC_wedge_long_T%d",
		reactor_s = "CC_reactor_s_T%d",
		reactor = "CC_reactor_T%d",
		reactor_big = "CC_reactor_big_T%d",
		armor = "CC_armor_T%d",
		armor_side = "CC_armor_side_T%d",
		armor_big = "CC_armor_big_T%d",
		shield_s = "CC_shield_s_T%d",
		shield = "CC_shield_T%d",
		laser = "CC_laser_T%d",
		laser_twin = "CC_laser_twin_T%d",
		missile = "CC_missile_T%d",
		wing_s = "CC_wing_s",
		wing_s_r = "CC_wing_s_r",
		wing = "CC_wing",
		wing_r = "CC_wing_r",
		wing_big = "CC_wing_big",
		wing_big_r = "CC_wing_big_r",
		nose = "CC_nose",
		fin = "CC_fin",
		panel = "CC_panel",
	},
	SS = { -- side armor attaches on its -X face
		cockpit = "Cockpit_1Seat_SS_T%d", cockpit_duo = "Cockpit_2Seat_SS_T%d", cockpit_crew = "Cockpit_4Seat_SS_T%d",
		small = "Engine_SS_Small_T%d",
		single = "Engine_SS_T%d",
		dual = "Engine_SS_Dual_T%d",
		quad = "Engine_SS_Quad_T%d",
		hull_s = "Hull_SS_Small_T%d",
		hull = "Hull_SS_T%d",
		hull_long = "Hull_SS_Long_T%d",
		hull_wide = "Hull_SS_Wide_T%d",
		cargo_s = "Cargo_SS_T%d",
		cargo = "Cargo_SS_Long_T%d",
		cargo_big = "Cargo_SS_Wide_T%d",
		wedge_s = "Wedge_SS_Small_T%d",
		wedge = "Wedge_SS_T%d",
		wedge_long = "Wedge_SS_Long_T%d",
		reactor_s = "Reactor_SS_Small_T%d",
		reactor = "Reactor_SS_T%d",
		reactor_big = "Reactor_SS_Big_T%d",
		armor = "Armor_SS_T%d",
		armor_side = "Armor_SS_Side_T%d",
		armor_big = "Armor_SS_Heavy_T%d",
		shield_s = "Shield_SS_Mini_T%d",
		shield = "Shield_SS_T%d",
		laser = "Laser_SS_T%d",
		laser_twin = "Laser_SS_Twin_T%d",
		missile = "Missile_SS_T%d",
		wing_s = "Wing_SS_Small_L",
		wing_s_r = "Wing_SS_Small_R",
		wing = "Wing_SS_L",
		wing_r = "Wing_SS_R",
		wing_big = "Wing_SS_Big_L",
		wing_big_r = "Wing_SS_Big_R",
		nose = "Nose_SS",
		fin = "Fin_SS",
		panel = "Panel_SS",
	},
}

-- Newer models (All_Ship_FBX_v4, Dec 12): one naming pattern for all 5 lines
-- (%s = line id SP/RA/NN/CC/SS, %d = tier). When imported they're used instead of the
-- older model; otherwise the older model (or the stand-in shape) is used.
local V4_MESHES: { [string]: string } = {
	cockpit = "Cockpit_%s_1Seat_T%d", cockpit_duo = "Cockpit_%s_2Seat_T%d", cockpit_crew = "Cockpit_%s_4Seat_T%d",
	small = "Engine_%s_Small_T%d", single = "Engine_%s_Single_T%d", dual = "Engine_%s_Dual_T%d", quad = "Engine_%s_Quad_T%d",
	hull_s = "Hull_%s_1x1x1_T%d", hull_m = "Hull_%s_1x1x2_T%d", hull = "Hull_%s_2x2x2_T%d", hull_long = "Hull_%s_2x2x4_T%d",
	-- not modelled yet in the v4 set (names reserved so they work as soon as they're imported)
	hull_wide = "Hull_%s_4x2x4_T%d",
	cargo_s = "Cargo_%s_2x2x2_T%d", cargo = "Cargo_%s_2x2x4_T%d", cargo_big = "Cargo_%s_4x2x4_T%d",
	wedge_s = "Wedge_%s_1x1x1_T%d", wedge = "Wedge_%s_2x2x2_T%d", wedge_long = "Wedge_%s_2x2x4_T%d",
	reactor_s = "Reactor_%s_1x1x1_T%d", reactor = "Reactor_%s_2x2x2_T%d", reactor_big = "Reactor_%s_3x3x3_T%d",
	armor = "Armor_%s_2x1x2_T%d", armor_side = "Armor_%s_1x2x4_T%d", armor_big = "Armor_%s_4x1x4_T%d",
	shield_s = "Shield_%s_1x1x1_T%d", shield = "Shield_%s_2x2x2_T%d",
	laser = "Laser_%s_1x1x4_T%d", laser_twin = "TwinLaser_%s_2x1x4_T%d", missile = "Missile_%s_2x2x3_T%d",
}
-- Untiered structure pieces in the v4 naming (%s = line id).
local V4_STRUCTURE: { [string]: string } = {
	wing_s = "Wing_%s_2x1x2_L", wing_s_r = "Wing_%s_2x1x2_R", wing = "Wing_%s_4x1x4_L", wing_r = "Wing_%s_4x1x4_R",
	wing_big = "Wing_%s_6x1x6_L", wing_big_r = "Wing_%s_6x1x6_R", nose = "Nose_%s_2x2x2", fin = "Fin_%s_1x2x2",
	slope = "Slope_%s_2x2x2", slope_long = "SlopeLong_%s_2x2x4", slope_corner = "SlopeCorner_%s_2x2x2", panel = "Panel_%s_2x1x2",
}
Parts.V4_STRUCTURE = V4_STRUCTURE
Parts.V4_MESHES = V4_MESHES

local function addTiered(b: Base, line: string, mesh: string?)
	local lineName = Parts.lineById[line] and Parts.lineById[line].name or line
	local suffix = if line == "SP" then "" else "_" .. string.lower(line)
	for t = 1, 6 do
		local id = b.kind .. suffix .. "_t" .. t
		local priceMul = b.price or 1
		add({
			id = id,
			type = b.type,
			kind = b.kind,
			tier = t,
			style = "SM",
			line = line,
			name = (if line == "SP" then "" else lineName .. " ") .. b.name .. " T" .. t,
			size = b.size,
			mass = math.floor(b.mass * lighter(t) * 100 + 0.5) / 100,
			-- hulls are cheap filler for shapes (Ryan, Dec 15): 40% less health to match their 40%
			-- lower cost, so stacking hulls never beats armor
			health = math.floor(b.health * tougher(t) * (if b.type == "hull" then 0.6 else 1)),
			thrust = math.floor((b.thrust or 0) * power(t) * 10 + 0.5) / 10,
			power = if (b.power or 0) > 0
				then math.floor((b.power :: number) * (1 + 0.4 * (t - 1)) + 0.5) -- rounded (floor cut small reactors short)
				else -math.floor(-(b.power or 0) * efficient(t) * 10 + 0.5) / 10,
			cargo = if b.cargo then (b.cargo :: number) + 2 * (t - 1) else 0,
			shield = math.floor((b.shield or 0) * SHIELD_TIER[t]), -- T1 Shield Emitter = 25 (Ryan)
			damage = math.floor((b.damage or 0) * power(t)),
			range = if b.type == "weapon" then WEAPON_RANGE[t] else nil,
			cost = {
				coins = math.floor(TIER_COINS[t] * priceMul),
				crystals = math.floor(TIER_CRYSTALS[t] * priceMul),
			},
			mesh = if mesh then string.format(mesh, t) else nil,
			meshNew = if V4_MESHES[b.kind] then string.format(V4_MESHES[b.kind], line, t) else nil,
			look = b.look,
			seats = b.seats,
			seatSpots = b.seatSpots,
			frontSocket = if b.type == "cockpit" then { 2, 2 } else nil,
			starter = STARTER[id] == true,
		})
	end
end

local function addStructure(b: Base, line: string, mesh: string?)
	local lineName = Parts.lineById[line] and Parts.lineById[line].name or line
	local id = if line == "SP" then b.kind else b.kind .. "_" .. string.lower(line)
	add({
		id = id,
		type = b.type,
		kind = b.kind,
		tier = 0,
		style = "SM",
		line = line,
		name = (if line == "SP" then "" else lineName .. " ") .. b.name,
		size = b.size,
		mass = b.mass,
		health = b.health,
		thrust = 0,
		power = 0,
		cargo = 0,
		shield = 0,
		damage = 0,
		cost = { coins = b.price or 50, crystals = 0 },
		mesh = mesh,
		meshNew = if V4_STRUCTURE[b.kind] then string.format(V4_STRUCTURE[b.kind], line) else nil,
		look = b.look,
		mirror = b.mirror,
		starter = STARTER[id] == true,
	})
end

for _, b in BASE do
	addTiered(b, "SP", b.mesh)
end
for _, b in STRUCTURE do
	addStructure(b, "SP", b.mesh)
end
for _, l in Parts.LINES do
	local meshes = LINE_MESHES[l.id]
	if meshes then
		for _, b in BASE do
			if meshes[b.kind] or V4_MESHES[b.kind] then
				addTiered(b, l.id, meshes[b.kind])
			end
		end
		for _, b in STRUCTURE do
			if meshes[b.kind] or V4_STRUCTURE[b.kind] then
				addStructure(b, l.id, meshes[b.kind])
			end
		end
	end
end

function Parts.get(id: string): PartDef?
	return Parts.byId[id]
end

-- The free starter ship every player gets (and can always rebuild for free).
-- Coordinates are the min corner cell; r = yaw rotation in 90 degree steps.
function Parts.starterDesign()
	return {
		name = "Starter Skiff",
		colors = { main = "#3B4654", accent = "#E3E8EE" },
		parts = {
			{ id = "nose", x = 11, y = 0, z = 8, r = 0 },
			{ id = "cockpit_t1", x = 11, y = 0, z = 10, r = 0 },
			{ id = "hull_t1", x = 11, y = 0, z = 14, r = 0 },
			{ id = "reactor_t1", x = 11, y = 0, z = 16, r = 0 },
			{ id = "wing", x = 7, y = 0, z = 14, r = 0 },
			{ id = "wing_r", x = 13, y = 0, z = 14, r = 0 },
			{ id = "cargo_t1", x = 11, y = 0, z = 18, r = 0 },
			{ id = "small_t1", x = 10, y = 0, z = 20, r = 0 },
			{ id = "small_t1", x = 13, y = 0, z = 20, r = 0 },
			{ id = "single_t1", x = 11, y = 0, z = 22, r = 0 },
			{ id = "laser_t1", x = 11, y = 2, z = 14, r = 0 },
		},
	}
end

return Parts
