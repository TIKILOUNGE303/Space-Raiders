--!strict
-- Picture icons for loot items in the bag, ship hold and vault.
--
-- How to add them in Studio (no code needed):
--   1. Upload the PNGs (named after item ids, like cogs_1.png, fuel_2.png, bp_chip.png):
--      View > Asset Manager > Bulk Import, pick all the PNGs.
--   2. In Asset Manager > Images, select them all, right-click > Insert. Studio drops Decals
--      into Workspace, named after the files.
--   3. Make a Folder named ItemIcons in ReplicatedStorage and drag the Decals into it.
--      (Loose Decals left in Workspace or ReplicatedStorage are found too.)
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

-- Where icons may be: the ItemIcons folder (in ReplicatedStorage or Workspace), or loose
-- Decals/images that Studio dropped into Workspace, ReplicatedStorage or PartModels when
-- they were inserted. Names are matched in any case, with or without ".png".
local index: { [string]: string } = {}
local lastScan = -math.huge

local function clean(n: string): string
	n = string.lower(n):gsub("%.png$", ""):gsub("%.jpg$", "")
	return n
end

local function scan()
	lastScan = os.clock()
	local roots: { Instance } = {}
	for _, parent in { ReplicatedStorage, workspace } do
		local f = parent:FindFirstChild("ItemIcons")
		if f then
			table.insert(roots, f)
		end
	end
	local pm = ReplicatedStorage:FindFirstChild("PartModels")
	if pm then
		table.insert(roots, pm)
	end
	for _, root in roots do
		for _, d in root:GetDescendants() do
			local img = fromInstance(d)
			if img and img ~= "" then
				local key = clean(d.Name)
				if key == "decal" or key == "texture" or key == "imagelabel" then
					key = clean(if d.Parent then d.Parent.Name else d.Name) -- a Decal on a part named after the item
				end
				index[key] = index[key] or img
			end
		end
	end
	-- loose Decals straight in Workspace / ReplicatedStorage (one level, cheap)
	for _, parent in { workspace, ReplicatedStorage } do
		for _, d in parent:GetChildren() do
			local img = fromInstance(d)
			if img and img ~= "" then
				index[clean(d.Name)] = index[clean(d.Name)] or img
			end
		end
	end
end

local function lookup(name: string): string?
	local direct = ICON_IDS[name]
	if direct and direct ~= "" then
		return direct
	end
	local key = clean(name)
	if index[key] == nil and os.clock() - lastScan > 5 then
		scan()
	end
	return index[key]
end
ItemIcons._scan = scan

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
