--!strict
-- Studio only: a "Test Kit" button gives coins, crystals, materials, seeds and a found part
-- so every system can be tried quickly. Does nothing in a live game.
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")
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
	if data.level < 5 then
		data.level = 5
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
	S.Data.push(player)
	return true, "Test kit: +5000 coins, +300 crystals, level 5, materials in your vault, seeds, a found part and blueprint copies in your bag."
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
