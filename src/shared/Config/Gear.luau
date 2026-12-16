--!strict
-- On-foot gear: weapons, gadgets and the booster pack. Every piece has tiers 1-6, upgraded
-- at the workshop with coins and materials. Players carry 2 weapons + 1 gadget (their
-- loadout); the booster pack is always worn.
local Gear = {}

export type GearDef = {
	id: string,
	name: string,
	kind: string, -- "weapon", "gadget" or "pack"
	desc: string,
	art: string?, -- imported model name prefix (Blaster_T1, Jetpack_T1...)
	unlockCoins: number, -- 0 = everyone has it
	unlockMaterial: string?,
	unlockCount: number?,
}

Gear.LIST = {
	{ id = "blaster", name = "Blaster", kind = "weapon", desc = "Fast laser shots. Good range.", art = "Blaster", unlockCoins = 0 },
	{ id = "scatter", name = "Scatter Blaster", kind = "weapon", desc = "5 pellets at once. Short range, big hits up close.", art = "Scatter", unlockCoins = 900, unlockMaterial = "metal_1", unlockCount = 6 },
	{ id = "sword", name = "Energy Sword", kind = "weapon", desc = "Melee swing that hits everything right in front of you.", art = "Sword", unlockCoins = 600, unlockMaterial = "wires_1", unlockCount = 5 },
	{ id = "shield", name = "Shield Bubble", kind = "gadget", desc = "Blocks all damage for a few seconds.", art = "Gadget_Shield", unlockCoins = 1200, unlockMaterial = "glass_1", unlockCount = 6 },
	{ id = "scanner", name = "Scanner Pulse", kind = "gadget", desc = "Shows loot, players and drones through walls for a while.", art = "Gadget_Scanner", unlockCoins = 800, unlockMaterial = "wires_1", unlockCount = 4 },
	{ id = "jetpack", name = "Booster Pack", kind = "pack", desc = "More fuel, faster climb and faster flying each tier.", art = "Jetpack", unlockCoins = 0 },
	{ id = "boots", name = "Sprint Boots", kind = "pack", desc = "Hold Shift (or tap SPRINT) to run faster. Faster every tier.", unlockCoins = 0 },
} :: { GearDef }

Gear.byId = {} :: { [string]: GearDef }
for _, g in Gear.LIST do
	Gear.byId[g.id] = g
end

-- Cost to reach each tier (index = tier). Same for every piece of gear.
Gear.UPGRADE_COINS = { 0, 400, 1200, 3000, 7000, 15000 }
Gear.UPGRADE_MATERIAL = { "", "metal_1", "wires_2", "metal_2", "wires_3", "metal_3" }
Gear.UPGRADE_COUNT = { 0, 4, 3, 4, 3, 4 }

-- Stats by tier.
Gear.STATS = {
	blaster = { damage = { 12, 16, 21, 27, 34, 42 }, cooldown = 0.35, range = { 120, 140, 165, 190, 220, 250 } }, -- range grows by tier (Ryan, Dec 13)
	scatter = { damage = { 6, 8, 10, 13, 16, 20 }, pellets = 5, spread = 7, cooldown = 0.9, range = { 40, 45, 52, 60, 68, 78 } },
	sword = { damage = { 22, 29, 37, 47, 59, 72 }, cooldown = 0.6, reach = 9 },
	shield = { seconds = { 3, 3.5, 4, 5, 6, 7 }, cooldown = { 25, 24, 23, 22, 20, 18 } },
	scanner = { radius = { 150, 200, 250, 300, 350, 450 }, seconds = 6, cooldown = { 20, 19, 18, 17, 16, 14 } },
	jetpack = {
		fuel = { 100, 130, 165, 200, 250, 300 },
		lift = { 34, 38, 42, 46, 50, 56 },
		air = { 32, 36, 40, 44, 48, 54 },
		regen = { 30, 34, 38, 42, 46, 52 },
	},
	-- sprint speed x walk speed (Ryan, Dec 16: 1.5x at tier 1 up to 2.5x at max; 1.1 felt like nothing)
	boots = { sprint = { 1.5, 1.7, 1.9, 2.1, 2.3, 2.5 } },
}

Gear.TIER_GLOW = {
	"#E6E6E6", -- T1 white
	"#5AE66E", -- T2 green
	"#50A0FF", -- T3 blue
	"#BE6EFF", -- T4 purple
	"#FFC83C", -- T5 gold
	"#FF4646", -- T6 red
}

-- Default saved gear for a new player.
function Gear.defaultData()
	return { tiers = { blaster = 1, jetpack = 1, boots = 1 }, loadout = { "blaster", "", "" } }
end

-- Fill in anything missing from an older save. `oldBlaster` = the old blasterTier field.
function Gear.migrate(g: any, oldBlaster: number?): any
	if type(g) ~= "table" then
		g = Gear.defaultData()
	end
	g.tiers = g.tiers or {}
	g.tiers.blaster = math.max(g.tiers.blaster or 1, oldBlaster or 1)
	g.tiers.dash = nil -- Dash Boots were removed from the game
	g.tiers.jetpack = g.tiers.jetpack or 1
	g.tiers.boots = g.tiers.boots or 1
	if type(g.loadout) ~= "table" then
		g.loadout = { "blaster", "", "" }
	end
	for i = 1, 3 do
		if type(g.loadout[i]) ~= "string" or not Gear.byId[g.loadout[i]] then
			g.loadout[i] = ""
		end
	end
	return g
end

-- Highest gear tier an Armory of tier `armoryTier` can make (T5 armory = T6 gear).
function Gear.maxTierFor(armoryTier: number): number
	return math.clamp(armoryTier + 1, 1, 6)
end

function Gear.tier(g: any, id: string): number
	return (g and g.tiers and g.tiers[id]) or 0
end

-- Can this gear go in loadout slot `slot` (1-2 weapons, 3 gadget)?
function Gear.fitsSlot(id: string, slot: number): boolean
	local def = Gear.byId[id]
	if not def then
		return false
	end
	return if slot == 3 then def.kind == "gadget" else (slot == 1 or slot == 2) and def.kind == "weapon"
end

return Gear
