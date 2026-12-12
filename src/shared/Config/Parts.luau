--!strict
-- Every ship part in the game. Tiered parts are generated from the BASE tables below,
-- so adding a tier, type or style is a data change.
--
-- size  = cells on the build grid {x, y, z} before rotation (1 cell = 2 studs)
-- power = positive supplies power (reactors), negative draws power
-- thrust is in "mass units" so thrust / mass = thrust-to-weight ratio (TWR)

export type PartDef = {
	id: string,
	type: string, -- cockpit, hull, reactor, engine, cargo, armor, utility, weapon, structure
	kind: string, -- visual / sub type (e.g. engine size "dual")
	tier: number, -- 0 = untiered structure, 1..6
	style: string,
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
	mesh: string?, -- name of an imported model in ReplicatedStorage.PartModels
	starter: boolean,
}

local Parts = {}

Parts.STYLES = {
	SM = { name = "Sleek Military", meshPrefix = "SM" },
}

Parts.TYPE_ORDER = { "cockpit", "hull", "reactor", "engine", "cargo", "armor", "utility", "weapon", "structure" }
Parts.TYPE_NAMES = {
	cockpit = "Cockpits",
	hull = "Hull",
	reactor = "Reactors",
	engine = "Engines",
	cargo = "Cargo",
	armor = "Armor",
	utility = "Utility",
	weapon = "Weapons",
	structure = "Structure",
}

-- Blueprint price by tier (coins); T6 costs crystals.
local TIER_COINS = { 0, 400, 1500, 6000, 25000, 0 }
local TIER_CRYSTALS = { 0, 0, 0, 0, 0, 250 }

-- Tier scaling: higher tiers are stronger AND lighter, never just bigger.
local function power(t: number): number
	return 1 + 0.3 * (t - 1)
end
local function lighter(t: number): number
	return 1 - 0.07 * (t - 1)
end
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
}

local BASE: { Base } = {
	{ type = "cockpit", kind = "cockpit", name = "Cockpit", size = { 2, 4, 4 }, mass = 4, health = 120, price = 1.2 },
	{ type = "hull", kind = "hull", name = "Hull Frame", size = { 2, 2, 2 }, mass = 1, health = 50, price = 0.3 },
	{ type = "reactor", kind = "reactor", name = "Reactor", size = { 2, 2, 2 }, mass = 2, health = 40, power = 10 },
	{ type = "engine", kind = "small", name = "Small Engine", size = { 1, 1, 2 }, mass = 1, health = 30, thrust = 8, power = -2, price = 0.6, mesh = "Engine_SM_Small_T%d" },
	{ type = "engine", kind = "single", name = "Engine", size = { 2, 2, 4 }, mass = 2, health = 50, thrust = 18, power = -4, mesh = "Engine_SM_T%d" },
	{ type = "engine", kind = "dual", name = "Dual Engine", size = { 3, 2, 4 }, mass = 3.5, health = 90, thrust = 40, power = -8, price = 1.8, mesh = "Engine_SM_Dual_T%d" },
	{ type = "engine", kind = "quad", name = "Quad Engine", size = { 3, 3, 4 }, mass = 7, health = 160, thrust = 90, power = -16, price = 3, mesh = "Engine_SM_Quad_T%d" },
	{ type = "cargo", kind = "cargo", name = "Cargo Pod", size = { 2, 2, 4 }, mass = 2, health = 40, cargo = 10 },
	{ type = "armor", kind = "armor", name = "Armor Plate", size = { 2, 1, 2 }, mass = 2.5, health = 150, price = 0.8 },
	{ type = "utility", kind = "shield", name = "Shield Emitter", size = { 2, 2, 2 }, mass = 1.5, health = 30, power = -6, shield = 100, price = 1.5 },
	{ type = "weapon", kind = "laser", name = "Laser Cannon", size = { 1, 1, 4 }, mass = 1.5, health = 40, power = -4, damage = 10, price = 1.5 },
}

-- Untiered, cheap, light, recolorable shape pieces.
local STRUCTURE: { Base } = {
	{ type = "structure", kind = "wing", name = "Wing", size = { 4, 1, 4 }, mass = 0.5, health = 20, price = 60 },
	{ type = "structure", kind = "nose", name = "Nose Cone", size = { 2, 2, 2 }, mass = 0.3, health = 15, price = 40 },
	{ type = "structure", kind = "fin", name = "Tail Fin", size = { 1, 2, 2 }, mass = 0.2, health = 10, price = 40 },
	{ type = "structure", kind = "panel", name = "Deck Panel", size = { 2, 1, 2 }, mass = 0.2, health = 10, price = 30 },
}

-- Parts every new player owns.
local STARTER = {
	cockpit_t1 = true,
	hull_t1 = true,
	reactor_t1 = true,
	small_t1 = true,
	single_t1 = true,
	cargo_t1 = true,
	wing = true,
	nose = true,
}

Parts.byId = {} :: { [string]: PartDef }
Parts.list = {} :: { PartDef }

local function add(def: PartDef)
	assert(Parts.byId[def.id] == nil, "duplicate part id " .. def.id)
	Parts.byId[def.id] = def
	table.insert(Parts.list, def)
end

for _, b in BASE do
	for t = 1, 6 do
		local id = b.kind .. "_t" .. t
		local priceMul = b.price or 1
		add({
			id = id,
			type = b.type,
			kind = b.kind,
			tier = t,
			style = "SM",
			name = b.name .. " T" .. t,
			size = b.size,
			mass = math.floor(b.mass * lighter(t) * 100 + 0.5) / 100,
			health = math.floor(b.health * tougher(t)),
			thrust = math.floor((b.thrust or 0) * power(t) * 10 + 0.5) / 10,
			power = if (b.power or 0) > 0
				then math.floor((b.power :: number) * (1 + 0.4 * (t - 1)))
				else -math.floor(-(b.power or 0) * efficient(t) * 10 + 0.5) / 10,
			cargo = if b.cargo then (b.cargo :: number) + 2 * (t - 1) else 0,
			shield = math.floor((b.shield or 0) * tougher(t)),
			damage = math.floor((b.damage or 0) * power(t)),
			cost = {
				coins = math.floor(TIER_COINS[t] * priceMul),
				crystals = math.floor(TIER_CRYSTALS[t] * priceMul),
			},
			mesh = if b.mesh then string.format(b.mesh :: string, t) else nil,
			starter = STARTER[id] == true,
		})
	end
end

for _, b in STRUCTURE do
	add({
		id = b.kind,
		type = b.type,
		kind = b.kind,
		tier = 0,
		style = "SM",
		name = b.name,
		size = b.size,
		mass = b.mass,
		health = b.health,
		thrust = 0,
		power = 0,
		cargo = 0,
		shield = 0,
		damage = 0,
		cost = { coins = b.price or 50, crystals = 0 },
		mesh = nil,
		starter = STARTER[b.kind] == true,
	})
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
			{ id = "nose", x = 8, y = 0, z = 4, r = 0 },
			{ id = "cockpit_t1", x = 8, y = 0, z = 6, r = 0 },
			{ id = "hull_t1", x = 8, y = 0, z = 10, r = 0 },
			{ id = "reactor_t1", x = 8, y = 0, z = 12, r = 0 },
			{ id = "wing", x = 4, y = 0, z = 10, r = 0 },
			{ id = "wing", x = 10, y = 0, z = 10, r = 2 },
			{ id = "hull_t1", x = 8, y = 0, z = 14, r = 0 },
			{ id = "hull_t1", x = 8, y = 0, z = 16, r = 0 },
			{ id = "small_t1", x = 7, y = 0, z = 16, r = 0 },
			{ id = "small_t1", x = 10, y = 0, z = 16, r = 0 },
			{ id = "single_t1", x = 8, y = 0, z = 18, r = 0 },
		},
	}
end

return Parts
