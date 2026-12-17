--!strict
-- Global tuning numbers. Change values here, not in the code.
local Game = {}

Game.CELL = 2 -- studs per build grid cell (matches the Blender part pipeline)

-- Ship build volume, in cells (x = width, y = height, z = length; z = 0 is the nose)
-- Ryan (Dec 16): 30% bigger build area/hangar for bigger ships (was 18 x 10 x 26). Old saved
-- designs are moved by GRID_SHIFT so they stay in the middle (DataService "gridV2").
Game.GRID = { x = 24, y = 13, z = 34 }
Game.GRID_SHIFT = { x = 3, z = 4 }

-- Flight feel (thrust-to-weight bands are hidden from players behind the Speed bar)
Game.Flight = {
	minTWR = 1.0, -- below this the ship cannot lift off
	slowTWR = 1.5, -- 1.0 - 1.5 = Slow (yellow)
	fastTWR = 2.5, -- 1.5 - 2.5 = Balanced (green), above = Fast
	baseSpeed = 20, -- (old straight-line speed model, kept for reference)
	speedPerTWR = 18,
	-- Top speed slides: ceiling from your engine mix (blended between the tier caps below,
	-- better engines weigh more), times a share from thrust vs weight.
	speedAtMinTWR = 0.65, -- share of the ceiling at TWR 1 (Ryan, Dec 14: weight hurt small ships too much; was 0.45)
	speedSharePerTWR = 0.25, -- more share per point of TWR (full at TWR 2.4)
	speedCapByTier = { 55, 75, 100, 130, 165, 210 },
	maxSpeed = 210, -- hard ceiling
	baseTurn = 1.6, -- radians/s
	-- handling (turning and speeding up), separate from top speed: by ship size (cells),
	-- wings (+6% each, up to +18%) and a little by thrust vs weight
	handling = { smallCells = 12, bigCells = 90, smallMul = 1.25, bigMul = 0.75, perWing = 0.06, maxWing = 0.18, min = 0.65, max = 1.4 }, -- modest (Ryan: nothing crazy)
	verticalFactor = 0.86, -- (+20% twice, Ryan Dec 14) -- vertical speed as a fraction of max speed
}

-- Ship weapons: pilot-fired, with aim assist toward the nearest target in front.
Game.Weapons = {
	cooldown = 0.35, -- seconds between shots (all guns fire together)
	-- slower with low-tier guns: the starter T1 Laser fires about like the hand blaster's
	-- slow pace (Ryan); the best gun on the ship sets the pace
	cooldownByTier = { 0.9, 0.7, 0.55, 0.45, 0.4, 0.35 },
	range = 400, -- studs
	assistAngle = 18, -- degrees: targets inside this cone pull your shots onto them
	freeAimAngle = 75, -- degrees: PC mouse aim allowed this far off your nose
	missileBurst = 4, -- rockets per missile pod shot
	missileGap = 0.07, -- seconds between rockets in a burst
	missileSpeed = 180, -- studs/s
	missileTurn = 4, -- how hard rockets steer toward an aim-assist target
}

-- Jetpack base numbers (T1). Higher tiers are in Config/Gear.luau (STATS.jetpack).
Game.Jetpack = {
	fuel = 100, -- seconds of fuel x 25
	burn = 22, -- fuel per second while boosting
	regen = 30, -- fuel per second when standing on something
	liftSpeed = 34, -- studs/s upward while holding Space
	airSpeed = 32, -- studs/s sideways while boosting (slower than any ship)
	hoverDrain = 0, -- reserved for later tiers
}

-- World layout
Game.World = {
	orbitRadius = 820, -- stations ~630 studs apart (Ryan: spread players out); was 520
	orbitHeight = 360,
	orbitSlots = 8, -- old; station spots now come from Game.StationRings
	planetSize = 2048,
	planetCenterY = -900,
	asteroidInner = 1150,
	asteroidOuter = 1550,
	-- level plateaus on the home planet (Mars) for its places: { x, z, diameter }
	marsSites = { { -170, 110, 130 }, { 230, -150, 110 }, { 70, 300, 120 } },
	asteroidCount = 46,
	maxCrates = 28, -- loose crates in the asteroid belt at once
	-- far field: asteroids out past the moons with the best loose loot
	farInner = 2400,
	farOuter = 3900,
	farCount = 40,
	farCrates = 18,
	-- asteroids all the way round each planet with bases (Mars, Ember, Frostara), above,
	-- beside and below, so bases under Mars have loot close by (Ryan, Dec 14). Their loot is
	-- one planet below that planet ("easy loot"): Mars and Ember halos like Mars, Frostara like Ember.
	haloCount = 44, -- asteroids per planet
	haloCrates = 14, -- loose crates per planet at once
	crateRespawn = 15,
}

-- World events: crash sites. A ship crashes somewhere in the belt; the whole server races
-- for its legendary cache. Times in seconds.
Game.Events = {
	crashFirst = 150, -- first crash after server start
	crashEveryMin = 420,
	crashEveryMax = 720,
	crashLifetime = 300, -- the site disappears after this if nobody empties the cache
	cacheHold = 3, -- seconds to hold Grab on the legendary cache (so others can fight for it)
	crashMarsChance = 0.25, -- share of crash events that land on the home planet (Mars)
	crashPlanetChance = 0.35, -- share that land on one of the other planets (Ryan, Dec 16: all planets)
	crashCityChance = 0.2, -- share that land beside a city (any planet); the rest hit the belt
}

-- Interstellar Trader (Ryan, Dec 16): a copper-and-gold trade ship lands on a random planet
-- about every 2 hours (1h45 to 2h15), stays a while, and sells a few rare things for
-- crystals only. Each offer has a small stock for the whole server; when it's gone, it's gone.
Game.Trader = {
	first = { 900, 1800 }, -- first visit this long after the server starts
	every = { 6300, 8100 }, -- then every 1h45 to 2h15
	stay = 1200, -- seconds it stays parked
	offers = 5, -- rolled per visit; players see 2 to 5 of them by how many planets they've unlocked
	reach = 40, -- studs from the trader's counter to buy
	kinds = { blueprint = 50, paint = 30, pattern = 20 }, -- mix of offers (weights)
	blueprintTier = { 0, 25, 30, 25, 15, 5 }, -- T1..T6 weights
	blueprintPrice = 1.5, -- x the Interstellar Market price
	paintPrice = { 20, 45 },
	patternPrice = { 40, 90 },
	stock = { blueprint = { 1, 3 }, paint = { 2, 4 }, pattern = { 1, 2 } },
	lootBonus = 1.25, -- it buys bag loot for coins at x1.25 value (station pays x1.15)
}

-- Six planets (Ryan, Dec 13; sizes x1.5 for bigger tops): Mars in the centre (home), five more around it, each locked
-- until you reach its level. heading = compass degrees (0 = north = world -Z, 90 = east =
-- +X); dist = studs from Mars's axis; y = height of the centre. A locked planet pushes
-- your ship away and its loot won't open.
-- Base drones (Ryan, Dec 14). Level 1..6. Cargo Drone: squares carried per trip, upgrade cost
-- (level 1 comes with Storage Bay Tier 2). Farm Drone: plants per run, seconds between runs,
-- build/upgrade cost; auto-sell from level 6.
Game.BaseDrones = {
	cargo = { squares = { 15, 25, 40, 60, 90, 140 }, cost = { 0, 1000, 2500, 5000, 10000, 20000 }, flySeconds = 3.1 }, -- 40% slower trips, but it keeps going until the hold is empty (Ryan, Dec 16)
	farm = { plants = { 1, 2, 3, 4, 6, 6 }, every = { 60, 50, 40, 32, 25, 20 }, cost = { 1500, 3000, 6000, 10000, 16000, 25000 }, autoSellLevel = 6 },
	-- Scout guard drones (Ryan, Dec 15): up to 3, all level 1; fly round the base and shoot
	-- raiders on foot (same rule as the turrets: on the deck, or anywhere near during a raid)
	guard = { max = 3, cost = { 2000, 4000, 6000 }, damage = 6, interval = 1.4, range = 70, miss = 0.25 },
}

-- Station spots for a 50-player server (Ryan, Dec 14): rings round Mars plus rings round the
-- level 5 planet (Ember) and the level 10 planet (Frostara), so bases are spread out and a
-- raid is a trip, not 15 seconds away. `minLevel` = the level you need to be placed there.
-- `ys` = heights the spots cycle through (Ryan: not all on one flat ring, some under Mars).
-- Mars heights are world Y (Mars' centre is at -900, its bottom at about -1925); the other
-- planets' heights are relative to their centre.
Game.StationRings = {
	{ around = "mars", count = 12, radius = 820, ys = { 360, 620, -1750, 420, 820, -1650 }, minLevel = 1 },
	{ around = "mars", count = 10, radius = 1900, ys = { 360, -1100, 900, -400, 1300 }, minLevel = 1 },
	{ around = "ember", count = 14, radius = 1200, ys = { 150, 750, -700, 400, -250, 1000, 0 }, minLevel = 8 },
	{ around = "frostara", count = 14, radius = 1480, ys = { 150, 850, -850, 450, -300, 1150, 0 }, minLevel = 16 },
}

-- How much each extra ship shield adds (strongest first): 1, 1.5, 1.75 ... 2x at 6 (Ryan).
Game.ShieldStack = { 1, 0.5, 0.25, 0.125, 0.075, 0.05 }
-- Ship guns stack the same way (Ryan, Dec 14: 30 guns mustn't do 30x damage): the strongest
-- gun hits fully, the next for 60%, then 40%... 2.65x total at 6 (the max, like shields: Ryan,
-- Dec 16); guns and rocket launchers past 6 add nothing.
Game.GunStack = { 1, 0.6, 0.4, 0.3, 0.2, 0.15 }
-- Ship shields start refilling after this many seconds with no hits, and take this long to fill.
Game.ShieldRegen = { delay = 10, fillSeconds = 30 }

Game.Planets = {
	{ key = "jovia", name = "Jovia", level = 40, heading = 0, dist = 4500, y = 450, size = 2048, color = "#D6AA78", t6 = 235, boost = 3.1, kind = "gas" },
	{ key = "frostara", name = "Frostara", level = 16, heading = 75, dist = 3600, y = 350, size = 2048, color = "#BEE1F5", t6 = 950, boost = 1.43, kind = "ice" },
	{ key = "ember", name = "Ember", level = 8, heading = 180, dist = 3600, y = 150, size = 1500, color = "#AA4628", t6 = 950, boost = 1.17, kind = "lava" },
	{ key = "verdan", name = "Verdan", level = 24, heading = 245, dist = 3800, y = 300, size = 2048, color = "#469650", t6 = 750, boost = 1.9, kind = "jungle" },
	{ key = "crystalis", name = "Crystalis", level = 32, heading = 305, dist = 3900, y = 500, size = 1200, color = "#7850BE", t6 = 260, boost = 2.32, kind = "crystal" },
}
-- Big cities (Ryan, Dec 13): about 100 buildings each, sitting on a planet top (only on the
-- main planets, never out in space). Level lock and loot odds come from the planet.
-- The city covers the middle of the planet top; the planet's other places sit round it.
-- size = width (x) and length (z); cannons = defense cannons that shoot incoming ships.
-- Defense cannons per planet (Ryan, Dec 15): a few weak ones on Mars, scaling up to the most
-- and strongest on Jovia, the hardest planet. Mars has none. Each server rolls a random count.
Game.PlanetCannons = {
	ember = { tier = 1, min = 2, max = 4 },
	frostara = { tier = 2, min = 3, max = 6 },
	verdan = { tier = 3, min = 3, max = 8 },
	crystalis = { tier = 3, min = 4, max = 9 },
	jovia = { tier = 4, min = 4, max = 10 },
} :: { [string]: { tier: number, min: number, max: number } }

-- Guard drone GROUPS per planet (1-3 drones each), random each server, ramping up like the
-- cannons (Ryan, Dec 15). Moons and open space keep their own guards.
Game.PlanetDroneGroups = {
	-- Ryan: Mars 2-6, the rest = the planet's cannon range + 20%
	mars = { min = 2, max = 6 },
	ember = { min = 2, max = 5 },
	frostara = { min = 4, max = 7 },
	verdan = { min = 4, max = 10 },
	crystalis = { min = 5, max = 11 },
	jovia = { min = 5, max = 12 },
} :: { [string]: { min: number, max: number } }

Game.MegaCities = {
	{ key = "neoharbor", name = "Neo Harbor", planet = "mars", size = { 640, 800 }, style = "MARS", ground = "#8C5A41", guardTier = 1, cannons = { tier = 1, count = 0 } },
	{ key = "ironbay", name = "Iron Bay", planet = "frostara", size = { 640, 800 }, style = "FROST", ground = "#B4C8D7", guardTier = 2, cannons = { tier = 2, count = 4 } },
	{ key = "titanmetro", name = "Titan Metro", planet = "verdan", size = { 640, 800 }, style = "VERDAN", ground = "#4B7341", guardTier = 3, cannons = { tier = 3, count = 6 } },
}
Game.PLANET_LOCK_MARGIN = 260 -- studs above the surface where a locked planet pushes you back

function Game.planetPos(p: any): Vector3
	local a = math.rad(p.heading)
	return Vector3.new(math.sin(a) * p.dist, p.y, -math.cos(a) * p.dist)
end

-- The locked planet `pos` is near for a player of `level`, or nil.
-- Crystal deposits come in tiers (Ryan, Dec 13). Mining one needs ANY weapon (blaster, scatter
-- or sword) of that tier or higher. Higher tiers take more hits but give a few more shards.
Game.Deposits = {
	[2] = { hits = 3, shards = 1, bonus = 0.25, respawn = 360, colors = { "#D46BFF", "#50E6FF" } },
	[3] = { hits = 4, shards = 2, bonus = 0.25, respawn = 480, colors = { "#4C7DFF", "#9AF0FF" } },
	[4] = { hits = 5, shards = 3, bonus = 0.25, respawn = 600, colors = { "#FFC94A", "#FF7A3C" } },
}
-- Ship repair at the hangar's Repair Bay (Ryan, Dec 13): coins per point of damage, then
-- Metal Parts (each fixes hpPerMetal, more for refined tiers).
Game.Repair = { coinsPerHp = 0.5, hpPerMetal = 25 }

-- Jackpot (Ryan, Dec 13): a small chance that a deposit bursts and gives 5x the shards.
Game.DepositJackpot = { chance = 0.03, mult = 5 }
-- Which deposit tier spawns at a spot: Mars and moons mostly T2, planets level 10+ mostly T3,
-- level 20+ mostly T4; each has a small chance of one tier up.
function Game.depositTier(pos: Vector3, roll: number): number
	local base = 2
	for _, p in Game.Planets do
		if (pos - Game.planetPos(p)).Magnitude < p.size / 2 + 200 then
			base = if p.level >= 32 then 4 elseif p.level >= 16 then 3 else 2
		end
	end
	if base < 4 and roll < 0.2 then
		base += 1
	end
	return base
end

-- Which planet a spot is on or near ("mars" for Mars and open space). Vault Keys belong to
-- the planet they were found on (Ryan, Dec 16: a Mars key won't open a Frostara vault).
function Game.planetKeyAt(pos: Vector3): string
	for _, p in Game.Planets do
		if (pos - Game.planetPos(p)).Magnitude < p.size / 2 + 400 then
			return p.key
		end
	end
	return "mars"
end
function Game.planetName(key: string?): string
	for _, p in Game.Planets do
		if p.key == key then
			return p.name
		end
	end
	return "Mars"
end

function Game.lockedPlanetAt(pos: Vector3, level: number): any?
	for _, p in Game.Planets do
		if level < p.level and (pos - Game.planetPos(p)).Magnitude < p.size / 2 + Game.PLANET_LOCK_MARGIN then
			return p
		end
	end
	return nil
end

-- Tier 6 Blueprint odds (Ryan, Dec 14): 1 in t6 per Blueprint found, Mars 1 in 1,750, better the
-- farther you go. Each planet and big city has its own `t6` (1 in t6 per Blueprint found);
-- open space stays at the home odds.
-- Ryan, Dec 14: set by how often a busy server finds one: about 1 a week on Mars, 1 a day on
-- Jovia (planets between step up by level). Worked out from chest counts and refill times
-- (smoke test prints RATE lines), assuming about half the chests get opened.
Game.T6_HOME = 1750
Game.T6_FAR_SPACE = 1750
function Game.t6Odds(pos: Vector3?): number
	if not pos then
		return Game.T6_HOME
	end
	for _, p in Game.Planets do
		if (pos - Game.planetPos(p)).Magnitude < p.size / 2 + Game.PLANET_LOCK_MARGIN then
			return p.t6
		end
	end
	local z = Game.lootZone(pos)
	return Game.T6_HOME + (Game.T6_FAR_SPACE - Game.T6_HOME) * z
end

-- Farther = better loot (Ryan, Dec 12). Mars and the stations are the home area; loot gets
-- better the farther out you fly (belt a little, moons more, Ice Moon and Ember most).
-- zone 0 = home, 1 = the far edge. At zone z a crate gets: an extra item with chance z,
-- materials one tier better with chance z * materialUp, found parts +1 tier from z >= 0.65,
-- (Blueprint T3-T5 odds now follow Game.tierBoost, the per-place ladder.)
Game.Loot = {
	homeRadius = 600, -- studs from the planet's axis: inside this is home (zone 0)
	farRadius = 4000, -- zone 1 (the outer planets)
	materialUp = 0.4,
	partUpZone = 0.65,
	blueprintBoost = 3, -- unused since Dec 13 (see Game.tierBoost)
	crashCommonCrates = 7, -- crash sites: the gold cache plus this many common crates
}

-- Coins in loot boxes (Ryan, Dec 13): a stack of 50-250 coins in some boxes, paid straight
-- into your coins when you open the box.
Game.LootCoins = { chance = 0.05, min = 50, max = 250 } -- about 1 in 20 boxes (Ryan)

-- Blueprint T3-T5 boost (Ryan, Dec 13: same ladder as T6, but gentler).
-- Follows the place's T6 odds: Mars x1, Ember x1.17, Frostara x1.43,
-- Verdan x1.9, Crystalis x2.3, Jovia x3.1.
function Game.tierBoost(pos: Vector3?): number
	-- T3-T5 Blueprint boost by place (kept from before the T6 change): Mars x1 ... Jovia x3.1
	if not pos then
		return 1
	end
	for _, p in Game.Planets do
		if (pos - Game.planetPos(p)).Magnitude < p.size / 2 + Game.PLANET_LOCK_MARGIN then
			return p.boost or 1
		end
	end
	return (1 / (1 - 0.6 * Game.lootZone(pos))) ^ 0.7
end

function Game.lootZone(pos: Vector3?): number
	if not pos then
		return 0
	end
	-- on a planet, loot follows the planet's level, not just distance (Ryan, Dec 14: the
	-- level 5 planet got all the gold chests). Ember 0.6 ... Jovia 1.
	for _, pl in Game.Planets do
		if (pos - Game.planetPos(pl)).Magnitude < pl.size / 2 + 250 then
			return math.clamp(0.6 + 0.4 * (pl.level - 8) / 32, 0, 1)
		end
	end
	local L = Game.Loot
	local d = math.sqrt(pos.X * pos.X + pos.Z * pos.Z)
	-- open space tops out just under the first planet
	return math.clamp((d - L.homeRadius) / (L.farRadius - L.homeRadius), 0, 0.6)
end

-- City vaults (Ryan, Dec 15): every city and town has one locked vault building. A Vault Key
-- (found in that planet's city chests) opens its door for everyone for `openSeconds`; inside
-- is one chest from the "vault" loot table that refills after `respawn`.
Game.Vaults = { keyChance = 1 / 40, openSeconds = 45, respawn = 900 }

-- Loot areas: how long until an emptied crate refills, and crystal deposits regrow.
Game.Areas = {
	-- slow refills, 10-15 minutes (Ryan, Dec 13: don't farm the same 2 chests; go explore)
	wreckRespawn = 600,
	outpostRespawn = 720,
	ruinsRespawn = 900,
	cityRespawn = 780,
	caveRespawn = 1200, -- caves: 20 minutes (Ryan)
	-- Crystal deposits are hard (Ryan, Dec 12: crystals are the rarest loot): you need a
	-- Tier 2 blaster, it takes 3 long holds (5 s each) to crack one, you get 1 shard (25%
	-- chance of 2), then it takes 6 minutes to grow back. Progress fades if you walk away.
	depositRespawn = 360,
	depositHits = 3,
	depositHold = 5,
	depositMinBlaster = 2, -- (old; deposits now have their own tier, see Game.Deposits)
	depositBonusChance = 0.25,
	depositForget = 45, -- seconds before a half-mined deposit heals
}

-- Workshop: research turns a found part into a learned blueprint. Seconds per part tier.
Game.Workshop = {
	researchSeconds = { 60, 180, 600, 1800, 3600, 7200 },
	studioSpeed = 10, -- research and farm growth run this many times faster in Studio
}

-- Farm: minutes for a seed to grow into a full plant at Farm tier 1 (Ryan: slow at first).
-- Each Farm upgrade makes plants grow faster: minutes / speedByTier[tier].
Game.Farm = {
	seeds = {
		seed_glowmoss = { plant = "plant_glowmoss", minutes = 30 },
		seed_starbloom = { plant = "plant_starbloom", minutes = 75 },
		seed_voidpepper = { plant = "plant_voidpepper", minutes = 180 },
	},
	speedByTier = { 1, 1.25, 1.6, 2.1, 3 },
	-- wild garden plots in cities: regrow time (minutes) and chance of a bonus seed per pick
	wildMinutes = { 30, 45 }, -- rare (Ryan)
	wildSeedChance = 0.25,
}

-- Raiding other players' stations. Your station can only be raided while you're online.
Game.Raid = {
	windowSeconds = 90, -- after the first theft, raiders have this long to grab more
	shieldMinutes = 10, -- then the station is protected for this long
	newbieLevel = 3, -- players below this level can't raid or be raided
	-- Base defense turrets, by Defense module tier 1-5 (turret count and ship damage are in
	-- Station.EFFECTS).
	turretRange = { 90, 105, 120, 135, 150 }, -- studs: shoot raiders on foot this close
	turretShipRange = { 150, 175, 200, 225, 250 }, -- and enemy ships this close
	turretInterval = { 1.0, 0.9, 0.8, 0.7, 0.6 }, -- seconds between shots
	turretMiss = 0.25, -- share of shots that miss (Ryan, Dec 14)
	turretFootDamage = { 6, 8, 10, 13, 16 }, -- per shot to raiders on foot
}

-- Guardian drones that protect loot places (and crash sites). Index = drone tier 1-3.
Game.Drones = {
	-- tier 4 = Jovia only (Ryan, Dec 15: the top planet gets T4 drones)
	health = { 60, 130, 240, 380 },
	footDamage = { 6, 9, 13, 17 },
	shipDamage = { 6, 12, 20, 28 },
	interval = { 1.5, 1.2, 0.9, 0.8 },
	range = 60, -- shoots players on foot this close
	shipRange = 90, -- shoots piloted ships this close
	shipMinTier = 3,
	-- city defense cannons (Ryan, Dec 13): sit still and shoot piloted ships coming in
	cannonHealth = { 200, 400, 650, 900 },
	cannonDamage = { 8, 14, 20, 26 },
	missChance = 0.25, -- drone and cannon shots that miss (Ryan, Dec 14)
	cannonRange = { 300, 400, 500, 600 },
	cannonInterval = 1.6,
	cannonRespawn = 900, -- 15-20 min (Ryan) -- only drones this tier and up shoot ships (lower tiers: players on foot only)
	-- melee drones: fly right at players on foot and bump them (fight back with the sword!)
	meleeEvery = 3, -- every 3rd guard drone is a melee drone
	meleeDamage = { 10, 15, 22, 28 },
	meleeInterval = 1.1, -- seconds between bumps
	meleeReach = 6, -- studs: bump range
	meleeLeash = 60, -- chases a bit further from home than shooters
	meleeSpeed = { 3.0, 3.6, 4.2, 4.6 }, -- how fast they close in (shooters use 1.5)
	leash = 45, -- never chases further than this from home
	respawn = 300, -- guards come back after 5-6 min (Ryan, Dec 13: was 2 min, too fast)
	xp = { 20, 45, 90, 150 },
	loot = { "outpost", "cave", "ruins", "skyrig" },
}

-- Player progression
Game.Progress = {
	startCoins = 250,
	designSlotsByLevel = { { level = 1, slots = 4 }, { level = 15, slots = 6 }, { level = 30, slots = 8 }, { level = 50, slots = 10 } },
	maxSafeSlots = 10,
	-- Station vault (Ryan, Dec 12: should hold enough for 4-5 top ships; one big T5-T6 ship
	-- costs about 45 cells of materials). 10 wide; grows with level and Storage Bay tier.
	-- Level 1 / Storage T1: 60 cells. Level 50 / Storage T5: 300 cells.
	-- Ryan, Dec 14: the SAFE vault is small now (5 x 4 at the start); the bigger Storage Bay
	-- next to it holds lots more but raiders can steal from it. Placeable crates still matter.
	vaultWidth = 5,
	vaultBaseSlots = 20, -- vault grid cells at level 1 (4 rows of 5)
	vaultSlotsPer10Levels = 5, -- +1 row every 10 levels
	vaultTierGrowth = 0.15, -- safe vault +15% per Storage Bay tier (Ryan, Dec 14)
	bayWidth = 8, -- Storage Bay grid width (rows come from the Storage Bay tier)
	cargoWidth = 5,
	cargoBaseRows = 4, -- ship hold without cargo pods: 5 x 4 = 20 (starter has a pod: 30)
	-- on-person bag comes from the Booster Pack (jetpack) tier (Ryan, Dec 13):
	-- T1 15, T2 20, T3 25, T4 30, T5 35, T6 35 slots (5 wide)
	bagRowsByJetpack = { 3, 4, 5, 6, 7, 7 },
	-- bag safe slots: +2 every other tier, 5 at T6
	bagSafeByJetpack = { 1, 1, 3, 3, 5, 5 },
}

return Game
