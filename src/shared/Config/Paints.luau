--!strict
-- Special paints (Ryan, Dec 12): ultra-rare styles found in paint cans. Each group is about
-- 1 in 2 million paint cans: gradients, animal prints and rainbow.
-- A special paint is stored like a color, as an id starting with "fx:" (data.paints,
-- ship design colors, station colors). `base` is the plain color shown where a style can't be.
--
-- How they look (no images needed; Ryan's outside AI can add print textures later):
--   gradient  fades from `a` to `b` along the ship (front to back) or up the station
--   print     stripes or spots in `b` over `a`; if a Texture named Paint_<Name> is in
--             ReplicatedStorage.PaintTextures it is laid over the parts instead
--   rainbow   ships: a slow rainbow shimmer that rolls along the hull (Main/Accent paint,
--             never the tier glow); stations: the lights cycle through the rainbow
local Paints = {}

export type Special = {
	id: string,
	name: string,
	kind: string, -- "gradient", "print", "metal", "nebula", "matte", "rainbow"
	c: string?, -- nebula: third color (swirls of a, b and c); gradient: fades a -> b -> c
	pattern: string?, -- prints: "stripes", "grain" (thin wood bands) or "spots" (`spot` = share dark)
	spot: number?,
	a: string,
	b: string,
	rarity: string,
}

Paints.LIST = {
	{ id = "fx:sunset", name = "Sunset Fade", kind = "gradient", a = "#FF4D3A", b = "#FFD23F", rarity = "Super Rare" },
	{ id = "fx:aurora", name = "Aurora Fade", kind = "gradient", a = "#00E5A8", b = "#7A3CFF", rarity = "Super Rare" },
	{ id = "fx:ocean", name = "Deep Ocean Fade", kind = "gradient", a = "#00C8FF", b = "#0A2A6B", rarity = "Super Rare" },
	{ id = "fx:candy", name = "Candy Fade", kind = "gradient", a = "#FF2E88", b = "#5BE7FF", rarity = "Super Rare" },
	-- more fades (Ryan, Dec 14): 2-color and 3-color
	{ id = "fx:bluegreen", name = "Blue to Green", kind = "gradient", a = "#1E6BFF", b = "#2EE86A", rarity = "Super Rare" },
	{ id = "fx:redyellow", name = "Red to Yellow", kind = "gradient", a = "#E8202A", b = "#FFE03A", rarity = "Super Rare" },
	{ id = "fx:purplepink", name = "Purple to Pink", kind = "gradient", a = "#6A2CFF", b = "#FF4FB8", rarity = "Super Rare" },
	{ id = "fx:tealblue", name = "Teal to Navy", kind = "gradient", a = "#1FD6C4", b = "#14215A", rarity = "Super Rare" },
	{ id = "fx:orangered", name = "Orange to Red", kind = "gradient", a = "#FF9A1F", b = "#B3001B", rarity = "Super Rare" },
	{ id = "fx:limeteal", name = "Lime to Teal", kind = "gradient", a = "#B6FF3A", b = "#0A9396", rarity = "Super Rare" },
	{ id = "fx:pinkorange", name = "Pink to Orange", kind = "gradient", a = "#FF5EA8", b = "#FF9A3C", rarity = "Super Rare" },
	{ id = "fx:whiteblue", name = "Ice to Blue", kind = "gradient", a = "#F2FBFF", b = "#1E5BFF", rarity = "Super Rare" },
	{ id = "fx:blackred", name = "Black to Red", kind = "gradient", a = "#121216", b = "#E8202A", rarity = "Super Rare" },
	{ id = "fx:blackgold", name = "Black to Gold", kind = "gradient", a = "#121216", b = "#FFC83D", rarity = "Super Rare" },
	{ id = "fx:greenyellow", name = "Green to Yellow", kind = "gradient", a = "#1FB86A", b = "#FFE03A", rarity = "Super Rare" },
	{ id = "fx:skypurple", name = "Sky to Purple", kind = "gradient", a = "#5AD2FF", b = "#7A3CFF", rarity = "Super Rare" },
	{ id = "fx:fire", name = "Fire Fade", kind = "gradient", a = "#FFE03A", b = "#FF7A1F", c = "#C4001B", rarity = "Super Rare" },
	{ id = "fx:tropical", name = "Tropical Fade", kind = "gradient", a = "#2EE86A", b = "#1FD6C4", c = "#1E6BFF", rarity = "Super Rare" },
	{ id = "fx:berry", name = "Berry Fade", kind = "gradient", a = "#FF4FB8", b = "#B03CFF", c = "#3A1E6E", rarity = "Super Rare" },
	{ id = "fx:sunrise", name = "Sunrise Fade", kind = "gradient", a = "#FFD24A", b = "#FF6F61", c = "#7A3CFF", rarity = "Super Rare" },
	{ id = "fx:toxic", name = "Toxic Fade", kind = "gradient", a = "#B6FF3A", b = "#2EE86A", c = "#0B3D2E", rarity = "Super Rare" },
	{ id = "fx:ice", name = "Glacier Fade", kind = "gradient", a = "#FFFFFF", b = "#7FE3FF", c = "#1E4AB8", rarity = "Super Rare" },
	{ id = "fx:cottoncandy", name = "Cotton Candy Fade", kind = "gradient", a = "#FFC6FF", b = "#BDB2FF", c = "#A0E7FF", rarity = "Super Rare" },
	{ id = "fx:patriot", name = "Red White Blue", kind = "gradient", a = "#E8202A", b = "#F2F2F2", c = "#1E4AB8", rarity = "Super Rare" },
	{ id = "fx:tiger", name = "Tiger Print", kind = "print", pattern = "stripes", a = "#FF8A1E", b = "#141414", rarity = "Ultra Rare" },
	{ id = "fx:zebra", name = "Zebra Print", kind = "print", pattern = "stripes", a = "#F2F2F2", b = "#141414", rarity = "Ultra Rare" },
	{ id = "fx:leopard", name = "Leopard Print", kind = "print", pattern = "spots", a = "#E8B04A", b = "#3A2412", rarity = "Ultra Rare" },
	{ id = "fx:giraffe", name = "Giraffe Print", kind = "print", pattern = "spots", a = "#F3D9A4", b = "#9A5A22", rarity = "Ultra Rare" },
	-- more looks (Ryan, Dec 14): wood grain, cheetah, chrome / silver, more fades
	{ id = "fx:lava", name = "Lava Fade", kind = "gradient", a = "#FFB300", b = "#B3001B", rarity = "Super Rare" },
	{ id = "fx:galaxy", name = "Galaxy Fade", kind = "gradient", a = "#FF5EDB", b = "#14125A", rarity = "Super Rare" },
	{ id = "fx:wood", name = "Wood Grain", kind = "print", pattern = "grain", a = "#B07A45", b = "#6E4220", rarity = "Ultra Rare" },
	{ id = "fx:cheetah", name = "Cheetah Print", kind = "print", pattern = "spots", spot = 0.22, a = "#F0C04E", b = "#22160A", rarity = "Ultra Rare" },
	{ id = "fx:chrome", name = "Chrome", kind = "metal", a = "#E4E9F0", b = "#FFFFFF", rarity = "Super Rare" },
	{ id = "fx:silver", name = "Brushed Silver", kind = "metal", a = "#AEB5BE", b = "#D5DAE0", rarity = "Super Rare" },
	{ id = "fx:goldchrome", name = "Gold Chrome", kind = "metal", a = "#FFC83D", b = "#FFE9A6", rarity = "Super Rare" },
	-- more shiny metals (Ryan, Dec 14)
	{ id = "fx:rosegold", name = "Rose Gold", kind = "metal", a = "#E8A08C", b = "#FFD2C4", rarity = "Super Rare" },
	{ id = "fx:copper", name = "Copper Chrome", kind = "metal", a = "#C8743A", b = "#FFB27A", rarity = "Super Rare" },
	{ id = "fx:bluechrome", name = "Blue Chrome", kind = "metal", a = "#3A7BFF", b = "#A8D4FF", rarity = "Super Rare" },
	{ id = "fx:purplechrome", name = "Purple Chrome", kind = "metal", a = "#8A3CFF", b = "#D7B4FF", rarity = "Super Rare" },
	{ id = "fx:emerald", name = "Emerald Chrome", kind = "metal", a = "#1FB86A", b = "#9CFFC8", rarity = "Super Rare" },
	{ id = "fx:blackchrome", name = "Black Chrome", kind = "metal", a = "#1C1E24", b = "#5A606C", rarity = "Super Rare" },
	{ id = "fx:redchrome", name = "Red Chrome", kind = "metal", a = "#D91E2E", b = "#FF9AA2", rarity = "Super Rare" },
	-- matte finishes (Ryan, Dec 14): flat, no shine
	{ id = "fx:matteblack", name = "Matte Black", kind = "matte", a = "#1E1F22", b = "#1E1F22", rarity = "Rare" },
	{ id = "fx:mattewhite", name = "Matte White", kind = "matte", a = "#E6E4DE", b = "#E6E4DE", rarity = "Rare" },
	{ id = "fx:mattegray", name = "Matte Gunmetal", kind = "matte", a = "#4A4E55", b = "#4A4E55", rarity = "Rare" },
	{ id = "fx:mattearmy", name = "Matte Army Green", kind = "matte", a = "#4B5A34", b = "#4B5A34", rarity = "Rare" },
	{ id = "fx:mattenavy", name = "Matte Navy", kind = "matte", a = "#1F2A44", b = "#1F2A44", rarity = "Rare" },
	{ id = "fx:mattesand", name = "Matte Sand", kind = "matte", a = "#B9A27A", b = "#B9A27A", rarity = "Rare" },
	{ id = "fx:mattered", name = "Matte Red", kind = "matte", a = "#8E1E22", b = "#8E1E22", rarity = "Rare" },
	{ id = "fx:matteblue", name = "Matte Blue", kind = "matte", a = "#2C5CA8", b = "#2C5CA8", rarity = "Rare" },
	{ id = "fx:mattepink", name = "Matte Pink", kind = "matte", a = "#D46A96", b = "#D46A96", rarity = "Rare" },
	{ id = "fx:matteorange", name = "Matte Orange", kind = "matte", a = "#C8621E", b = "#C8621E", rarity = "Rare" },
	-- nebula paints (Ryan, Dec 14): soft swirls of three space colors across the whole ship
	{ id = "fx:orion", name = "Orion Nebula", kind = "nebula", a = "#FF4FB8", b = "#7A3CFF", c = "#2A7BFF", rarity = "Epic" },
	{ id = "fx:crab", name = "Crab Nebula", kind = "nebula", a = "#FF8A2E", b = "#1FD6C4", c = "#3A1E6E", rarity = "Epic" },
	{ id = "fx:horsehead", name = "Horsehead Nebula", kind = "nebula", a = "#E0283C", b = "#1A0A22", c = "#9B3CFF", rarity = "Epic" },
	{ id = "fx:aurora_neb", name = "Aurora Nebula", kind = "nebula", a = "#3CFF9A", b = "#18C8FF", c = "#8A3CFF", rarity = "Epic" },
	{ id = "fx:icecloud", name = "Ice Nebula", kind = "nebula", a = "#F2FBFF", b = "#5AD2FF", c = "#1E4AB8", rarity = "Epic" },
	{ id = "fx:void", name = "Void Nebula", kind = "nebula", a = "#0A0814", b = "#6A1FB8", c = "#FF3DCB", rarity = "Epic" },
	-- a few more to round out the set (Ryan, Dec 14: 50-75 looks)
	{ id = "fx:eagle", name = "Eagle Nebula", kind = "nebula", a = "#FFB35A", b = "#2E8B7A", c = "#3A1E5E", rarity = "Epic" },
	{ id = "fx:carina", name = "Carina Nebula", kind = "nebula", a = "#FF6A3C", b = "#4FC3FF", c = "#20103A", rarity = "Epic" },
	{ id = "fx:cat", name = "Cat's Eye Nebula", kind = "nebula", a = "#5BFF9E", b = "#FF4F8B", c = "#120A2A", rarity = "Epic" },
	{ id = "fx:helix", name = "Helix Nebula", kind = "nebula", a = "#FF3B5C", b = "#3CC8FF", c = "#FFD24A", rarity = "Epic" },
	{ id = "fx:titanium", name = "Titanium", kind = "metal", a = "#8A9099", b = "#C9CED6", rarity = "Super Rare" },
	{ id = "fx:pinkchrome", name = "Pink Chrome", kind = "metal", a = "#FF4FB8", b = "#FFC2E6", rarity = "Super Rare" },
	{ id = "fx:tealchrome", name = "Teal Chrome", kind = "metal", a = "#14B8A6", b = "#9FF5EA", rarity = "Super Rare" },
	{ id = "fx:mattepurple", name = "Matte Purple", kind = "matte", a = "#5A3A8A", b = "#5A3A8A", rarity = "Rare" },
	{ id = "fx:matteteal", name = "Matte Teal", kind = "matte", a = "#2A6F6A", b = "#2A6F6A", rarity = "Rare" },
	{ id = "fx:matteyellow", name = "Matte Yellow", kind = "matte", a = "#C9A227", b = "#C9A227", rarity = "Rare" },
	{ id = "fx:mattebrown", name = "Matte Brown", kind = "matte", a = "#5C4030", b = "#5C4030", rarity = "Rare" },
	{ id = "fx:rainbow", name = "Rainbow", kind = "rainbow", a = "#FF3B3B", b = "#3B6BFF", rarity = "Mythic" },
} :: { Special }

Paints.byId = {} :: { [string]: Special }
for _, p in Paints.LIST do
	Paints.byId[p.id] = p
end

-- Chance per paint can for an animal print: 1 in 500,000 (the rarest).
Paints.GROUP_CHANCE = 1 / 500000 -- rarest tier (Ryan, Dec 14: 1 in 500k)
-- Finishes you can actually find (Ryan, Dec 14: wanted chrome, matte and nebula looks):
-- share of paint cans that hold one. Checked rarest first.
Paints.FINISH_CHANCE = { nebula = 1 / 200000, metal = 0.005, gradient = 0.01, matte = 0.03 } -- rarer (Ryan)
-- Rainbow is as rare as the animal prints (Ryan, Dec 14): 1 in 500,000 cans.
Paints.RAINBOW_CHANCE = 1 / 500000

function Paints.isSpecial(id: string?): boolean
	return type(id) == "string" and string.sub(id, 1, 3) == "fx:"
end

-- The plain hex color that stands in for a paint (itself for normal colors).
function Paints.baseHex(id: string): string
	local p = Paints.byId[id]
	return if p then p.a else id
end

-- Display name for any paint ("Tiger Print", or the hex for a plain color).
function Paints.name(id: string): string
	local p = Paints.byId[id]
	return if p then p.name else id
end

-- Rolls the special paint for one paint can, or nil (most of the time).
function Paints.roll(rng: Random): string?
	local function from(kind: string): string
		local pool = {}
		for _, p in Paints.LIST do
			if p.kind == kind then
				table.insert(pool, p.id)
			end
		end
		return pool[rng:NextInteger(1, #pool)]
	end
	if rng:NextNumber() < Paints.GROUP_CHANCE then
		return from("print")
	end
	if rng:NextNumber() < Paints.RAINBOW_CHANCE then
		return from("rainbow")
	end
	local r = rng:NextNumber()
	local acc = 0
	for _, kind in { "nebula", "metal", "gradient", "matte" } do
		acc += Paints.FINISH_CHANCE[kind]
		if r < acc then
			return from(kind)
		end
	end
	return nil
end

return Paints
