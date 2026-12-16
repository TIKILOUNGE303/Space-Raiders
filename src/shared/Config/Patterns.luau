--!strict
-- Pattern overlays (Ryan, Dec 14): a pattern shades darker over whatever Main color you pick,
-- so you can mix pink + Zebra, green + Tiger, blue + Multicam. Found in Pattern Cans (a
-- paint can roll sometimes gives one) and unlocked forever, like paint colors.
-- Looks: a Decal or Texture named Pattern_<key> in ReplicatedStorage.PaintTextures (white
-- pattern on transparent PNG, made by world-art/patterns). Without the image, parts get a
-- simple light/dark shading instead.
local Patterns = {}

export type Pattern = { key: string, name: string, group: string }

Patterns.LIST = {
	{ key = "Founder", name = "Founder Stars", group = "founder" },
	{ key = "Stripes", name = "Stripes", group = "basic" },
	{ key = "Checker", name = "Checker", group = "basic" },
	{ key = "Zebra", name = "Zebra", group = "animal" },
	{ key = "Tiger", name = "Tiger", group = "animal" },
	{ key = "Leopard", name = "Leopard", group = "animal" },
	{ key = "Cheetah", name = "Cheetah", group = "animal" },
	{ key = "Jaguar", name = "Jaguar", group = "animal" },
	{ key = "Giraffe", name = "Giraffe", group = "animal" },
	{ key = "Snake", name = "Snake", group = "animal" },
	{ key = "Python", name = "Python", group = "animal" },
	{ key = "Crocodile", name = "Crocodile", group = "animal" },
	{ key = "Dalmatian", name = "Dalmatian", group = "animal" },
	{ key = "Cow", name = "Cow", group = "animal" },
	{ key = "FishScales", name = "Fish Scales", group = "animal" },
	{ key = "TurtleShell", name = "Turtle Shell", group = "animal" },
	{ key = "Hyena", name = "Hyena", group = "animal" },
	{ key = "Okapi", name = "Okapi", group = "animal" },
	{ key = "Woodland", name = "Woodland", group = "camo" },
	{ key = "WoodlandDense", name = "Woodland Dense", group = "camo" },
	{ key = "WoodlandLight", name = "Woodland Light", group = "camo" },
	{ key = "Jungle", name = "Jungle", group = "camo" },
	{ key = "ForestBlob", name = "Forest Blob", group = "camo" },
	{ key = "Multicam", name = "Multicam", group = "camo" },
	{ key = "MulticamSoft", name = "Multicam Soft", group = "camo" },
	{ key = "MulticamBold", name = "Multicam Bold", group = "camo" },
	{ key = "Digital", name = "Digital", group = "camo" },
	{ key = "DigitalFine", name = "Digital Fine", group = "camo" },
	{ key = "DigitalBold", name = "Digital Bold", group = "camo" },
	{ key = "DigitalArctic", name = "Digital Arctic", group = "camo" },
	{ key = "HexDigital", name = "Hex Digital", group = "camo" },
	{ key = "TigerStripeCamo", name = "Tiger Stripe Camo", group = "camo" },
	{ key = "TigerStripeBold", name = "Tiger Stripe Bold", group = "camo" },
	{ key = "Splinter", name = "Splinter", group = "camo" },
	{ key = "SplinterShards", name = "Splinter Shards", group = "camo" },
	{ key = "Brushstroke", name = "Brushstroke", group = "camo" },
	{ key = "BrushstrokeWide", name = "Brushstroke Wide", group = "camo" },
	{ key = "Lizard", name = "Lizard", group = "camo" },
	{ key = "LizardWide", name = "Lizard Wide", group = "camo" },
	{ key = "Flecktarn", name = "Flecktarn", group = "camo" },
	{ key = "FlecktarnDense", name = "Flecktarn Dense", group = "camo" },
	{ key = "Rain", name = "Rain", group = "camo" },
	{ key = "RainDense", name = "Rain Dense", group = "camo" },
	{ key = "ChocolateChip", name = "Chocolate Chip", group = "camo" },
	{ key = "DesertStorm", name = "Desert Storm", group = "camo" },
	{ key = "UrbanBlocks", name = "Urban Blocks", group = "camo" },
	{ key = "UrbanShatter", name = "Urban Shatter", group = "camo" },
	{ key = "Arctic", name = "Arctic", group = "camo" },
	{ key = "ArcticSpeckle", name = "Arctic Speckle", group = "camo" },
	{ key = "Swamp", name = "Swamp", group = "camo" },
	{ key = "Puzzle", name = "Puzzle", group = "camo" },
	{ key = "Cloud", name = "Cloud", group = "camo" },
	{ key = "Dazzle", name = "Dazzle", group = "camo" },
	{ key = "Zigzag", name = "Zigzag", group = "camo" },
	{ key = "StealthGrid", name = "Stealth Grid", group = "camo" },
	{ key = "NightOps", name = "Night Ops", group = "camo" },
	{ key = "CelShade", name = "Cel Shade", group = "basic" },
} :: { Pattern }

Patterns.byKey = {} :: { [string]: Pattern }
for _, p in Patterns.LIST do
	Patterns.byKey[p.key] = p
end

-- Rare patterns (Ryan, Dec 14): 1 in 15,000 paint cans (nebula level), never in normal Pattern Cans.
Patterns.RARE = { "Dazzle", "CelShade", "HexDigital", "SplinterShards", "Jaguar", "TurtleShell" }
Patterns.RARE_CHANCE = 1 / 15000

-- Everyone has these.
Patterns.FREE = { "Stripes", "Checker" }

-- How far apart the pattern repeats on a part, in studs.
Patterns.TILE = { basic = 8, animal = 10, camo = 14, founder = 10 }

-- FOUNDER (Ryan, Dec 14): the star pattern is given to everyone who plays while this is true
-- (the play test). Set it to false after the test: players who got it keep it forever, and it
-- is never in Pattern Cans.
Patterns.FOUNDER = "Founder"
Patterns.FOUNDER_OPEN = true

-- How dark the pattern shades the base color (0 = black, 1 = no change).
Patterns.SHADE = 0.5
-- Soft, many-tone patterns (Cloud most of all) barely show on small ship parts at 50%, so on
-- ships they shade up to 75% darker (Ryan, Dec 16; bases keep 50%, they looked good there).
Patterns.SHIP_SHADE_SOFT = 0.25
Patterns.SOFT = {
	Cloud = true, Swamp = true, UrbanShatter = true, DesertStorm = true,
	Puzzle = true, NightOps = true, SplinterShards = true, CelShade = true,
}

-- Chance a paint can found in loot is a Pattern Can instead.
Patterns.CAN_CHANCE = 0.25

function Patterns.owns(list: { string }?, key: string): boolean
	return table.find(Patterns.FREE, key) ~= nil or table.find(list or {}, key) ~= nil
end

-- A random pattern for a Pattern Can (never a free one).
function Patterns.roll(rng: Random): string
	local pool = {}
	for _, p in Patterns.LIST do
		if not table.find(Patterns.FREE, p.key) and not table.find(Patterns.RARE, p.key) and p.key ~= Patterns.FOUNDER then
			table.insert(pool, p.key)
		end
	end
	return pool[rng:NextInteger(1, #pool)]
end

-- A random rare pattern.
function Patterns.rollRare(rng: Random): string
	return Patterns.RARE[rng:NextInteger(1, #Patterns.RARE)]
end

return Patterns
