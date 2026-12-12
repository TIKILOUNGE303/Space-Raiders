--!strict
-- Tier names and glow colors. Glow colors match the Blender renders (Light slot).
local Tiers = {}

Tiers.list = {
	[0] = { name = "Basic", glow = "#9FB4C8" }, -- untiered structure pieces
	[1] = { name = "Common", glow = "#F2F4F8" },
	[2] = { name = "Uncommon", glow = "#4CFF7A" },
	[3] = { name = "Rare", glow = "#3DA8FF" },
	[4] = { name = "Epic", glow = "#B45CFF" },
	[5] = { name = "Legendary", glow = "#FFC233" },
	[6] = { name = "Mythic", glow = "#FF3B3B" },
}

Tiers.MAX = 6

function Tiers.get(tier: number)
	return Tiers.list[tier] or Tiers.list[1]
end

return Tiers
