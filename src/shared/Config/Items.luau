--!strict
-- Things that go in the cargo hold or the station vault.
-- w/h = cells in the 5-wide cargo grid. stack = how many fit in one spot.
-- value = coins when sold. weight = added ship mass per unit (slows you down).

export type ItemDef = {
	id: string,
	name: string,
	category: string, -- material, seed, plant, blueprint, crystal
	tier: number,
	w: number,
	h: number,
	stack: number,
	value: number,
	crystals: number, -- crystal value when sold (rare items)
	weight: number,
	color: string,
	vaultable: boolean, -- can go in the safe station vault
}

local Items = {}
Items.byId = {} :: { [string]: ItemDef }
Items.list = {} :: { ItemDef }

local function add(def: ItemDef)
	assert(Items.byId[def.id] == nil, "duplicate item " .. def.id)
	Items.byId[def.id] = def
	table.insert(Items.list, def)
end

-- Ship-building materials, 3 tiers each: basic (T1-2 parts), refined (T3-4), advanced (T5-6).
local TIER_PREFIX = { "", "Refined ", "Advanced " }
local MATERIALS = {
	{ key = "fuel", name = "Fuel Rod", w = 1, h = 2, stack = 10, value = 14, weight = 0.6, color = "#7CFF4F" },
	{ key = "cogs", name = "Cogs", w = 1, h = 1, stack = 20, value = 6, weight = 0.2, color = "#C9A35B" },
	{ key = "metal", name = "Metal Parts", w = 2, h = 1, stack = 12, value = 9, weight = 0.6, color = "#9AA6B4" },
	{ key = "hoses", name = "Hoses", w = 2, h = 1, stack = 10, value = 8, weight = 0.3, color = "#E0653A" },
	{ key = "wires", name = "Wires", w = 1, h = 1, stack = 20, value = 7, weight = 0.1, color = "#F2D045" },
	{ key = "glass", name = "Glass", w = 2, h = 2, stack = 8, value = 16, weight = 0.5, color = "#8FE3FF" },
	{ key = "rubber", name = "Rubber", w = 1, h = 1, stack = 15, value = 5, weight = 0.2, color = "#3B3F45" },
}

Items.MATERIAL_KEYS = {} :: { string }
for _, m in MATERIALS do
	table.insert(Items.MATERIAL_KEYS, m.key)
	for t = 1, 3 do
		add({
			id = m.key .. "_" .. t,
			name = TIER_PREFIX[t] .. m.name,
			category = "material",
			tier = t,
			w = m.w,
			h = m.h,
			stack = m.stack,
			value = m.value * (4 ^ (t - 1)),
			crystals = 0,
			weight = m.weight,
			color = m.color,
			vaultable = true,
		})
	end
end

add({
	id = "seed_glowmoss",
	name = "Glowmoss Seed",
	category = "seed",
	tier = 1,
	w = 1,
	h = 1,
	stack = 20,
	value = 12,
	crystals = 0,
	weight = 0.05,
	color = "#5CFFC8",
	vaultable = true,
})
add({
	id = "seed_starbloom",
	name = "Starbloom Seed",
	category = "seed",
	tier = 2,
	w = 1,
	h = 1,
	stack = 20,
	value = 40,
	crystals = 0,
	weight = 0.05,
	color = "#FF7AE6",
	vaultable = true,
})
add({
	id = "seed_voidpepper",
	name = "Voidpepper Seed",
	category = "seed",
	tier = 3,
	w = 1,
	h = 1,
	stack = 20,
	value = 110,
	crystals = 0,
	weight = 0.05,
	color = "#7A5CFF",
	vaultable = true,
})
-- Grown plants (from the farm). Long and awkward to carry, and they can be stolen.
add({
	id = "plant_glowmoss",
	name = "Glowmoss",
	category = "plant",
	tier = 1,
	w = 1,
	h = 3,
	stack = 1,
	value = 90,
	crystals = 0,
	weight = 0.3,
	color = "#5CFFC8",
	vaultable = true, -- Ryan, Dec 13: everything can go in the vault
})
add({
	id = "plant_starbloom",
	name = "Starbloom",
	category = "plant",
	tier = 2,
	w = 1,
	h = 3,
	stack = 1,
	value = 260,
	crystals = 0,
	weight = 0.3,
	color = "#FF7AE6",
	vaultable = true, -- Ryan, Dec 13: everything can go in the vault
})
add({
	id = "plant_voidpepper",
	name = "Voidpepper",
	category = "plant",
	tier = 3,
	w = 1,
	h = 4,
	stack = 1,
	value = 700,
	crystals = 1,
	weight = 0.4,
	color = "#7A5CFF",
	vaultable = true, -- Ryan, Dec 13: everything can go in the vault
})
-- Legendary crash-site salvage: sells for crystals.
add({
	id = "salvage_core",
	name = "Salvage Core",
	category = "crystal",
	tier = 5,
	w = 2,
	h = 2,
	stack = 1,
	value = 652, -- sells for 750 (Ryan, Dec 15)
	crystals = 8,
	weight = 1,
	color = "#FFD34D",
	vaultable = true, -- Ryan, Dec 13: everything can go in the vault
})
add({
	id = "crystal_shard",
	name = "Crystal Shard",
	category = "crystal",
	tier = 3,
	w = 1,
	h = 1,
	stack = 50,
	value = 0,
	crystals = 1,
	weight = 0.1,
	color = "#D46BFF",
	vaultable = true, -- Ryan, Dec 13: everything can go in the vault
})
-- A Blueprint (entry.data = part id). New part? Learn it at your station.
-- Already know it? Trade it or sell it at the MARKET (coins for low tiers, crystals for high).
add({
	id = "bp_copy",
	name = "Blueprint",
	category = "blueprint",
	tier = 2,
	w = 1,
	h = 1,
	stack = 5, -- Ryan: stack up to 5 in storage; finds are always 1,
	value = 0,
	crystals = 0,
	weight = 0.02,
	color = "#7FC8FF",
	vaultable = true,
})
-- Data Chip: rare, high-tier loot worth lots of coins. Sell it at your storage. No unlock use.
-- (Old saves: chips that held a blueprint turn into Blueprints when you join.)
add({
	id = "bp_chip",
	name = "Data Chip",
	category = "valuable",
	tier = 5,
	w = 1,
	h = 1,
	stack = 10,
	value = 500,
	crystals = 0,
	weight = 0.05,
	color = "#3DA8FF",
	vaultable = true,
})

-- A real ship part found in the world (entry.data = part id). Research it at the workshop to
-- learn the blueprint, or sell it. Bigger tiers take more room (T6 fills a whole hold).
local PART_SIZES = { { 1, 2 }, { 2, 2 }, { 2, 3 }, { 2, 4 }, { 3, 4 }, { 4, 5 } }
for t = 1, 6 do
	add({
		id = "part_t" .. t,
		name = "Found Part",
		category = "part",
		tier = t,
		w = PART_SIZES[t][1],
		h = PART_SIZES[t][2],
		stack = 1,
		value = 30 * (3 ^ (t - 1)),
		crystals = 0,
		weight = 0.5 * t,
		color = "#B8C4D6",
		vaultable = true,
	})
end

function Items.partItemId(tier: number): string
	return "part_t" .. math.clamp(math.floor(tier), 1, 6)
end

-- A can of paint (entry.data = color hex). Use it to unlock that color for ship and station.
add({
	id = "paint_can",
	name = "Paint Can",
	category = "paint",
	tier = 2,
	w = 1,
	h = 1,
	stack = 1,
	value = 25,
	crystals = 0,
	weight = 0.1,
	color = "#FF8A3D",
	vaultable = true,
})

-- A can of pattern (entry.data = pattern key, Config/Patterns). Unlocks a pattern overlay
-- that shades over any Main color (Ryan, Dec 14).
add({
	id = "pattern_can",
	name = "Pattern Can",
	category = "pattern",
	tier = 3,
	w = 1,
	h = 1,
	stack = 1,
	value = 40,
	crystals = 0,
	weight = 0.1,
	color = "#7CE0FF",
	vaultable = true,
})

-- Vault Key (Ryan, Dec 15): found in city chests; opens one locked vault building in any
-- city or town (it's used up). The vault holds a much better chest.
add({
	id = "vault_key",
	name = "Vault Key",
	category = "key",
	tier = 4,
	w = 1,
	h = 1,
	stack = 5,
	value = 60,
	crystals = 0,
	weight = 0.1,
	color = "#FFC233",
	vaultable = true,
})

-- Coins found in loot boxes (Ryan, Dec 14): a gold stack you can see in the box.
-- Moving it into your bag, ship or vault turns it into real coins.
add({
	id = "coins",
	name = "Coins",
	category = "coin",
	tier = 1,
	w = 1,
	h = 1,
	stack = 9999,
	value = 0,
	crystals = 0,
	weight = 0,
	color = "#FFC83D",
	vaultable = true,
})

function Items.get(id: string): ItemDef?
	return Items.byId[id]
end

export type LootEntry = { id: string, weight: number, min: number, max: number, tiers: { number }? }

-- What a loot crate can contain. weight = relative chance.
Items.CRATE_LOOT = ({
	{ id = "metal_1", weight = 20, min = 1, max = 3 },
	{ id = "cogs_1", weight = 18, min = 2, max = 5 },
	{ id = "wires_1", weight = 16, min = 2, max = 5 },
	{ id = "hoses_1", weight = 12, min = 1, max = 2 },
	{ id = "rubber_1", weight = 12, min = 1, max = 3 },
	{ id = "glass_1", weight = 8, min = 1, max = 2 },
	{ id = "fuel_1", weight = 8, min = 1, max = 2 },
	{ id = "metal_2", weight = 3, min = 1, max = 2 },
	{ id = "seed_glowmoss", weight = 6, min = 1, max = 3 },
	{ id = "seed_starbloom", weight = 2, min = 1, max = 2 },
	{ id = "crystal_shard", weight = 2, min = 1, max = 1 },
	{ id = "blueprint", weight = 1, min = 1, max = 1 },
	{ id = "paint_can", weight = 2, min = 1, max = 1 },
} :: { LootEntry })

-- Loot tables for each kind of place. weight = relative chance; rolls = items per crate.
-- "part" entries roll a Found Part of that tier range (data = a random part id).
Items.LOOT_TABLES = {
	belt = { rolls = { 1, 3 }, list = Items.CRATE_LOOT },
	wreck = { rolls = { 2, 4 }, list = ({
		{ id = "metal_1", weight = 20, min = 2, max = 4 },
		{ id = "cogs_1", weight = 16, min = 3, max = 5 },
		{ id = "hoses_1", weight = 14, min = 1, max = 2 },
		{ id = "wires_1", weight = 12, min = 2, max = 5 },
		{ id = "fuel_1", weight = 10, min = 1, max = 2 },
		{ id = "metal_2", weight = 6, min = 1, max = 2 },
		{ id = "cogs_2", weight = 4, min = 1, max = 3 },
		{ id = "part", weight = 3, min = 1, max = 1, tiers = { 1, 3 } },
		{ id = "blueprint", weight = 1, min = 1, max = 1 },
		{ id = "paint_can", weight = 2, min = 1, max = 1 },
	} :: { LootEntry }) },
	outpost = { rolls = { 2, 4 }, list = ({
		{ id = "fuel_1", weight = 14, min = 1, max = 2 },
		{ id = "glass_1", weight = 12, min = 1, max = 2 },
		{ id = "rubber_1", weight = 12, min = 2, max = 3 },
		{ id = "wires_2", weight = 6, min = 1, max = 3 },
		{ id = "hoses_2", weight = 5, min = 1, max = 2 },
		{ id = "glass_2", weight = 4, min = 1, max = 1 },
		{ id = "seed_glowmoss", weight = 8, min = 1, max = 3 },
		{ id = "seed_starbloom", weight = 4, min = 1, max = 2 },
		{ id = "blueprint", weight = 1, min = 1, max = 1 },
		{ id = "part", weight = 2, min = 1, max = 1, tiers = { 2, 3 } },
	} :: { LootEntry }) },
	ruins = { rolls = { 2, 3 }, list = ({
		{ id = "crystal_shard", weight = 6, min = 1, max = 2 },
		{ id = "seed_starbloom", weight = 10, min = 1, max = 2 },
		{ id = "seed_voidpepper", weight = 5, min = 1, max = 1 },
		{ id = "glass_2", weight = 6, min = 1, max = 2 },
		{ id = "wires_2", weight = 6, min = 1, max = 3 },
		{ id = "fuel_2", weight = 4, min = 1, max = 2 },
		{ id = "blueprint", weight = 2, min = 1, max = 1 },
		{ id = "paint_can", weight = 3, min = 1, max = 1 },
		{ id = "bp_chip", weight = 2, min = 1, max = 1 },
	} :: { LootEntry }) },
	cave = { rolls = { 2, 3 }, list = ({
		{ id = "crystal_shard", weight = 6, min = 1, max = 2 },
		{ id = "metal_2", weight = 8, min = 1, max = 2 },
		{ id = "cogs_2", weight = 8, min = 2, max = 4 },
		{ id = "fuel_2", weight = 5, min = 1, max = 2 },
		{ id = "metal_3", weight = 1, min = 1, max = 1 },
		{ id = "seed_voidpepper", weight = 3, min = 1, max = 1 },
		{ id = "blueprint", weight = 1, min = 1, max = 1 },
	} :: { LootEntry }) },
	-- city chests (every planet; farther planets roll better through the loot zone)
	city = { rolls = { 2, 4 }, list = ({
		{ id = "metal_1", weight = 12, min = 2, max = 4 },
		{ id = "wires_1", weight = 12, min = 2, max = 5 },
		{ id = "glass_1", weight = 10, min = 1, max = 2 },
		{ id = "cogs_2", weight = 6, min = 1, max = 3 },
		{ id = "wires_2", weight = 6, min = 1, max = 3 },
		{ id = "fuel_2", weight = 4, min = 1, max = 2 },
		{ id = "seed_starbloom", weight = 4, min = 1, max = 2 },
		{ id = "part", weight = 4, min = 1, max = 1, tiers = { 1, 3 } },
		{ id = "blueprint", weight = 2, min = 1, max = 1 },
		{ id = "paint_can", weight = 3, min = 1, max = 1 },
		{ id = "bp_chip", weight = 1, min = 1, max = 1 },
	} :: { LootEntry }) },
	-- city vaults (opened with a Vault Key): more and better loot
	vault = { rolls = { 4, 6 }, list = ({
		{ id = "metal_2", weight = 8, min = 2, max = 4 },
		{ id = "cogs_2", weight = 8, min = 2, max = 4 },
		{ id = "wires_2", weight = 8, min = 2, max = 4 },
		{ id = "fuel_2", weight = 6, min = 1, max = 3 },
		{ id = "glass_2", weight = 5, min = 1, max = 2 },
		{ id = "part", weight = 9, min = 1, max = 1, tiers = { 2, 4 } },
		{ id = "blueprint", weight = 6, min = 1, max = 1 },
		{ id = "paint_can", weight = 5, min = 1, max = 1 },
		{ id = "crystal_shard", weight = 4, min = 1, max = 2 },
		{ id = "bp_chip", weight = 3, min = 1, max = 1 },
	} :: { LootEntry }) },
	-- Verdan's jungle: seeds and plant-y things
	jungle = { rolls = { 2, 4 }, list = ({
		{ id = "seed_starbloom", weight = 12, min = 1, max = 3 },
		{ id = "seed_voidpepper", weight = 8, min = 1, max = 2 },
		{ id = "seed_glowmoss", weight = 8, min = 2, max = 4 },
		{ id = "rubber_2", weight = 8, min = 1, max = 3 },
		{ id = "hoses_2", weight = 6, min = 1, max = 2 },
		{ id = "glass_2", weight = 5, min = 1, max = 2 },
		{ id = "part", weight = 3, min = 1, max = 1, tiers = { 2, 4 } },
		{ id = "blueprint", weight = 2, min = 1, max = 1 },
		{ id = "paint_can", weight = 3, min = 1, max = 1 },
	} :: { LootEntry }) },
	-- Jovia's sky rigs: the best regular loot in the game
	skyrig = { rolls = { 3, 4 }, list = ({
		{ id = "fuel_2", weight = 10, min = 1, max = 3 },
		{ id = "fuel_3", weight = 4, min = 1, max = 2 },
		{ id = "metal_3", weight = 4, min = 1, max = 2 },
		{ id = "wires_3", weight = 4, min = 1, max = 2 },
		{ id = "cogs_3", weight = 4, min = 1, max = 2 },
		{ id = "part", weight = 5, min = 1, max = 1, tiers = { 3, 4 } },
		{ id = "crystal_shard", weight = 3, min = 1, max = 1 },
		{ id = "blueprint", weight = 3, min = 1, max = 1 },
		{ id = "bp_chip", weight = 2, min = 1, max = 1 },
		{ id = "paint_can", weight = 3, min = 1, max = 1 },
	} :: { LootEntry }) },
	-- the legendary crash-site cache everybody races for
	crash = { rolls = { 4, 5 }, list = ({
		{ id = "part", weight = 10, min = 1, max = 1, tiers = { 3, 5 } },
		{ id = "blueprint", weight = 5, min = 1, max = 1 },
		{ id = "salvage_core", weight = 6, min = 1, max = 1 },
		{ id = "bp_chip", weight = 4, min = 1, max = 1 },
		{ id = "crystal_shard", weight = 8, min = 1, max = 3 },
		{ id = "fuel_2", weight = 6, min = 2, max = 2 },
		{ id = "cogs_3", weight = 3, min = 1, max = 3 },
		{ id = "wires_3", weight = 3, min = 1, max = 3 },
		{ id = "metal_3", weight = 3, min = 1, max = 2 },
		{ id = "paint_can", weight = 4, min = 1, max = 1 },
	} :: { LootEntry }) },
}

-- Coins you get when selling (Ryan, Dec 13: loot +15%, grown plants +30%).
Items.SELL_BONUS = { plant = 1.3, default = 1.15 }
function Items.sellPrice(def: any): number
	if not def or (def.value or 0) <= 0 then
		return 0
	end
	local m = Items.SELL_BONUS[def.category] or Items.SELL_BONUS.default
	return math.floor(def.value * m + 0.5)
end

-- Rare paint colors that only come from loot (paint cans).
Items.RARE_PAINTS = {
	"#00E5A8", "#B14DFF", "#FF2E88", "#FFD700", "#00B3FF", "#FF5E00", "#C0C8D0", "#101014", "#8CFF00", "#FF9EC7",
	"#4A4F57", "#2E3A48", "#7CFF4F", "#FF3B3B", "#6A0DAD", "#0B6E4F", "#40E0D0", "#FF6F61", "#87CEEB", "#F4A460",
	"#800020", "#2B2B6E", "#E6E6FA", "#B87333", "#36454F", "#FFF5CC", "#5D8AA8", "#D2691E", "#9ACD32", "#C71585",
	-- 30 more (Ryan, Dec 14: at least 60 colors)
	"#00FFC8", "#FF006E", "#3A86FF", "#FFBE0B", "#FB5607", "#8338EC", "#06D6A0", "#EF476F", "#118AB2", "#073B4C",
	"#FFD6E0", "#C1FBA4", "#A0C4FF", "#BDB2FF", "#FFC6FF", "#9B2226", "#BB3E03", "#CA6702", "#EE9B00", "#005F73",
	"#0A9396", "#94D2BD", "#E9D8A6", "#3D405B", "#81B29A", "#F2CC8F", "#E07A5F", "#5E548E", "#2D6A4F", "#FF85A1",
}

-- Names shown on paint cans (Ryan, Dec 14: a can should say what color it is).
Items.PAINT_NAMES = {
	["#00E5A8"] = "Mint", ["#B14DFF"] = "Grape", ["#FF2E88"] = "Hot Pink", ["#FFD700"] = "Gold",
	["#00B3FF"] = "Sky Blue", ["#FF5E00"] = "Blaze Orange", ["#C0C8D0"] = "Silver", ["#101014"] = "Midnight",
	["#8CFF00"] = "Lime", ["#FF9EC7"] = "Bubblegum", ["#4A4F57"] = "Gunmetal", ["#2E3A48"] = "Slate",
	["#7CFF4F"] = "Alien Green", ["#FF3B3B"] = "Red", ["#6A0DAD"] = "Royal Purple", ["#0B6E4F"] = "Jungle",
	["#40E0D0"] = "Turquoise", ["#FF6F61"] = "Coral", ["#87CEEB"] = "Cloud Blue", ["#F4A460"] = "Sand",
	["#800020"] = "Cherry", ["#2B2B6E"] = "Deep Space", ["#E6E6FA"] = "Lavender", ["#B87333"] = "Copper",
	["#36454F"] = "Charcoal", ["#FFF5CC"] = "Cream", ["#5D8AA8"] = "Steel Blue", ["#D2691E"] = "Rust",
	["#9ACD32"] = "Leaf", ["#C71585"] = "Magenta",
	["#00FFC8"] = "Neon Aqua", ["#FF006E"] = "Neon Rose", ["#3A86FF"] = "Electric Blue", ["#FFBE0B"] = "Sunflower",
	["#FB5607"] = "Tangerine", ["#8338EC"] = "Ultraviolet", ["#06D6A0"] = "Jade", ["#EF476F"] = "Watermelon",
	["#118AB2"] = "Ocean", ["#073B4C"] = "Abyss", ["#FFD6E0"] = "Cotton Candy", ["#C1FBA4"] = "Pistachio",
	["#A0C4FF"] = "Periwinkle", ["#BDB2FF"] = "Lilac", ["#FFC6FF"] = "Orchid", ["#9B2226"] = "Crimson",
	["#BB3E03"] = "Burnt Orange", ["#CA6702"] = "Amber", ["#EE9B00"] = "Mustard", ["#005F73"] = "Teal",
	["#0A9396"] = "Lagoon", ["#94D2BD"] = "Seafoam", ["#E9D8A6"] = "Vanilla", ["#3D405B"] = "Storm",
	["#81B29A"] = "Sage", ["#F2CC8F"] = "Honey", ["#E07A5F"] = "Terracotta", ["#5E548E"] = "Dusk",
	["#2D6A4F"] = "Pine", ["#FF85A1"] = "Flamingo",
	-- the free starter paints (Ryan, Dec 14: every color shows its name)
	["#3B4654"] = "Steel Gray", ["#1F2A44"] = "Navy", ["#5B3A2E"] = "Rust Brown", ["#2F4A3A"] = "Forest",
	["#E3E8EE"] = "Cloud White", ["#FF8A3D"] = "Orange", ["#FFC233"] = "Sunshine", ["#3DA8FF"] = "Sky",
	["#FF4D6D"] = "Coral", ["#3DE0FF"] = "Cyan", ["#FF3BD5"] = "Neon Pink", ["#F2F4F8"] = "Snow",
}

function Items.paintName(hex: string?): string
	if type(hex) ~= "string" then
		return "Paint"
	end
	return Items.PAINT_NAMES[string.upper(hex)] or hex
end

return Items
