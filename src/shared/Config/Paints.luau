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
	kind: string, -- "gradient", "print", "metal", "rainbow"
	pattern: string?, -- prints: "stripes", "grain" (thin wood bands) or "spots" (`spot` = share dark)
	spot: number?,
	a: string,
	b: string,
	rarity: string,
}

Paints.LIST = {
	{ id = "fx:sunset", name = "Sunset Fade", kind = "gradient", a = "#FF4D3A", b = "#FFD23F", rarity = "Ultra Rare" },
	{ id = "fx:aurora", name = "Aurora Fade", kind = "gradient", a = "#00E5A8", b = "#7A3CFF", rarity = "Ultra Rare" },
	{ id = "fx:ocean", name = "Deep Ocean Fade", kind = "gradient", a = "#00C8FF", b = "#0A2A6B", rarity = "Ultra Rare" },
	{ id = "fx:candy", name = "Candy Fade", kind = "gradient", a = "#FF2E88", b = "#5BE7FF", rarity = "Ultra Rare" },
	{ id = "fx:tiger", name = "Tiger Print", kind = "print", pattern = "stripes", a = "#FF8A1E", b = "#141414", rarity = "Ultra Rare" },
	{ id = "fx:zebra", name = "Zebra Print", kind = "print", pattern = "stripes", a = "#F2F2F2", b = "#141414", rarity = "Ultra Rare" },
	{ id = "fx:leopard", name = "Leopard Print", kind = "print", pattern = "spots", a = "#E8B04A", b = "#3A2412", rarity = "Ultra Rare" },
	{ id = "fx:giraffe", name = "Giraffe Print", kind = "print", pattern = "spots", a = "#F3D9A4", b = "#9A5A22", rarity = "Ultra Rare" },
	-- more looks (Ryan, Dec 14): wood grain, cheetah, chrome / silver, more fades
	{ id = "fx:lava", name = "Lava Fade", kind = "gradient", a = "#FFB300", b = "#B3001B", rarity = "Ultra Rare" },
	{ id = "fx:galaxy", name = "Galaxy Fade", kind = "gradient", a = "#FF5EDB", b = "#14125A", rarity = "Ultra Rare" },
	{ id = "fx:wood", name = "Wood Grain", kind = "print", pattern = "grain", a = "#B07A45", b = "#6E4220", rarity = "Ultra Rare" },
	{ id = "fx:cheetah", name = "Cheetah Print", kind = "print", pattern = "spots", spot = 0.22, a = "#F0C04E", b = "#22160A", rarity = "Ultra Rare" },
	{ id = "fx:chrome", name = "Chrome", kind = "metal", a = "#E4E9F0", b = "#FFFFFF", rarity = "Ultra Rare" },
	{ id = "fx:silver", name = "Brushed Silver", kind = "metal", a = "#AEB5BE", b = "#D5DAE0", rarity = "Ultra Rare" },
	{ id = "fx:goldchrome", name = "Gold Chrome", kind = "metal", a = "#FFC83D", b = "#FFE9A6", rarity = "Ultra Rare" },
	{ id = "fx:rainbow", name = "Rainbow", kind = "rainbow", a = "#FF3B3B", b = "#3B6BFF", rarity = "Mythic" },
} :: { Special }

Paints.byId = {} :: { [string]: Special }
for _, p in Paints.LIST do
	Paints.byId[p.id] = p
end

-- Chance per paint can for each group (gradient, print, metal, rainbow): 1 in 2,000,000 each.
Paints.GROUP_CHANCE = 1 / 2000000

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
	for _, kind in { "gradient", "print", "metal", "rainbow" } do
		if rng:NextNumber() < Paints.GROUP_CHANCE then
			local pool = {}
			for _, p in Paints.LIST do
				if p.kind == kind then
					table.insert(pool, p.id)
				end
			end
			return pool[rng:NextInteger(1, #pool)]
		end
	end
	return nil
end

return Paints
