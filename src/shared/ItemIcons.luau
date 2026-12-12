--!strict
-- Picture icons for loot items in the bag, ship hold and vault.
--
-- How to add them in Studio (no code needed):
--   1. Upload the PNGs (named after item ids, like cogs_1.png, fuel_2.png, bp_chip.png):
--      View > Asset Manager > Bulk Import, pick all the PNGs.
--   2. In Asset Manager > Images, select them all, right-click > Insert. Studio drops Decals
--      into Workspace, named after the files.
--   3. Make a Folder named ItemIcons in ReplicatedStorage and drag the Decals into it.
-- The game finds an icon by item id ("cogs_2"), then by its base name ("cogs" covers all
-- tiers). Items without an icon keep the drawn tile. You can also paste asset ids into ICON_IDS.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ItemIcons = {}

-- Optional: item id (or base name) -> "rbxassetid://123456"
local ICON_IDS: { [string]: string } = {}

local function fromInstance(inst: Instance): string?
	if inst:IsA("Decal") or inst:IsA("Texture") then
		return (inst :: Decal).Texture
	elseif inst:IsA("ImageLabel") or inst:IsA("ImageButton") then
		return (inst :: ImageLabel).Image
	elseif inst:IsA("StringValue") then
		return (inst :: StringValue).Value
	end
	return nil
end

local function lookup(name: string): string?
	local direct = ICON_IDS[name]
	if direct and direct ~= "" then
		return direct
	end
	local folder = ReplicatedStorage:FindFirstChild("ItemIcons")
	if not folder then
		return nil
	end
	local inst = folder:FindFirstChild(name, true)
	if not inst then
		-- names in any case
		local lower = string.lower(name)
		for _, c in folder:GetDescendants() do
			if string.lower(c.Name) == lower or string.lower(c.Name) == lower .. ".png" then
				inst = c
				break
			end
		end
	end
	local img = inst and fromInstance(inst)
	if img and img ~= "" then
		return img
	end
	return nil
end

-- Image for an item, or nil (use the drawn tile). `id` like "cogs_2", "part_t3", "bp_chip".
function ItemIcons.get(id: string): string?
	local img = lookup(id)
	if img then
		return img
	end
	local base = string.match(id, "^(.-)_t?%d+$")
	if base and base ~= "" then
		return lookup(base)
	end
	return nil
end

return ItemIcons
