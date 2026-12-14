--!strict
-- Studio only: a "Test Kit" button gives coins, crystals, materials, seeds and a found part
-- so every system can be tried quickly. Does nothing in a live game.
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")
local Paints = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"):WaitForChild("Paints"))
local Items = require(Config:WaitForChild("Items"))
local CargoGrid = require(Shared:WaitForChild("CargoGrid"))
local Remotes = require(Shared:WaitForChild("Remotes"))

local StudioKit = {}

function StudioKit.give(S: any, player: Player): (boolean, string)
	local data = S.Data.get(player)
	if not data then
		return false, "No data yet"
	end
	data.coins += 5000
	data.crystals = (data.crystals or 0) + 300
	if data.level < 8 then
		data.level = 8 -- enough for a Tier 2 Storage Bay (Cargo Drone) in tests
	end
	local vr = S.Data.vaultRows(data)
	for _, key in Items.MATERIAL_KEYS do
		CargoGrid.add(data.vault, vr, key .. "_1", 10)
		CargoGrid.add(data.vault, vr, key .. "_2", 4)
	end
	local br = S.Data.backpackRows(data)
	CargoGrid.add(data.backpack, br, "seed_glowmoss", 3)
	CargoGrid.add(data.backpack, br, "part_t2", 1, "single_t2")
	CargoGrid.add(data.backpack, br, "bp_copy", 2, "single_t2")
	-- every special paint to try (they are about 1 in 2 million in real play)
	data.paints = data.paints or {}
	for _, p in Paints.LIST do
		if not table.find(data.paints, p.id) then
			table.insert(data.paints, p.id)
		end
	end
	-- every pattern overlay to try
	-- plain paint-can colors too, so a pink Zebra ship can be tested
	for _, hex in Items.RARE_PAINTS do
		if not table.find(data.paints, hex) then
			table.insert(data.paints, hex)
		end
	end
	data.patterns = data.patterns or {}
	for _, p in require(Config:WaitForChild("Patterns")).LIST do
		if not table.find(data.patterns, p.key) then
			table.insert(data.patterns, p.key)
		end
	end
	-- a Tier 2 blaster so crystal deposits can be mined
	if type(data.gear) == "table" and type(data.gear.tiers) == "table" then
		data.gear.tiers.blaster = math.max(data.gear.tiers.blaster or 1, 2)
	end
	S.Data.push(player)
	return true, "Test kit: +5000 coins, +300 crystals, level 5, materials, seeds, a found part, Blueprints, all can colors, special paints and a Tier 2 blaster."
end

function StudioKit.init(S: any)
	local studio = false
	pcall(function()
		studio = RunService:IsStudio()
	end)
	ReplicatedStorage:SetAttribute("StudioKit", studio)
	pcall(function()
		Remotes.func("StudioKit").OnServerInvoke = function(player: Player)
			if not studio then
				return false, "Only in Studio."
			end
			return StudioKit.give(S, player)
		end
	end)
end

return StudioKit
