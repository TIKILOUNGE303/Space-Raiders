--!strict
-- Cargo hold actions: safe slots, dropping, and (at your station) selling, the vault
-- and learning blueprint chips. Also buying blueprints with coins/crystals.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")
local Items = require(Config:WaitForChild("Items"))
local Parts = require(Config:WaitForChild("Parts"))
local CargoGrid = require(Shared:WaitForChild("CargoGrid"))
local Util = require(Shared:WaitForChild("Util"))
local Remotes = require(Shared:WaitForChild("Remotes"))

local CargoService = {}
local S: any

-- Coins for scrapping a blueprint you already know, by tier.
local SCRAP_VALUE = { [0] = 10, 50, 150, 500, 2000, 8000, 30000 }

local function atStation(player: Player): boolean
	return S.Station.isNear(player, 90)
end

local actions: { [string]: (Player, any, any, any) -> (boolean, string) } = {}

actions.toSafe = function(player, data, index, slot)
	if type(index) ~= "number" or type(slot) ~= "number" then
		return false, "Bad request"
	end
	local ok, err = CargoGrid.toSafe(data.cargo, index, slot)
	return ok, if ok then "Locked in your safe slot. It can't be stolen." else err :: string
end

actions.move = function(player, data, index, pos)
	if type(index) ~= "number" or type(pos) ~= "table" then
		return false, "Bad request"
	end
	local x, y, r = tonumber(pos.x), tonumber(pos.y), tonumber(pos.r)
	if not x or not y or not r or x % 1 ~= 0 or y % 1 ~= 0 then
		return false, "Bad request"
	end
	local ok, err = CargoGrid.move(data.cargo, S.Data.cargoRows(data), index, x, y, r)
	return ok, if ok then "" else err :: string
end

actions.fromSafe = function(player, data, slot)
	if type(slot) ~= "number" then
		return false, "Bad request"
	end
	local ok, err = CargoGrid.fromSafe(data.cargo, S.Data.cargoRows(data), slot)
	return ok, if ok then "Moved back to the hold." else err :: string
end

actions.drop = function(player, data, index)
	local e = type(index) == "number" and data.cargo.items[index]
	if not e then
		return false, "Nothing there"
	end
	local hrp = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not hrp then
		return false, "No character"
	end
	table.remove(data.cargo.items, index)
	S.Loot.drop(hrp.Position + hrp.CFrame.LookVector * 6, { { id = e.id, n = e.n, data = e.data } })
	return true, "Dropped. Anyone can grab it now!"
end

actions.sellAll = function(player, data)
	if not atStation(player) then
		return false, "Sell at your station's storage bay."
	end
	local coins, crystals, sold = 0, 0, 0
	local keep = {}
	for _, e in data.cargo.items do
		local def = Items.byId[e.id]
		if def and (def.value > 0 or def.crystals > 0) then
			coins += def.value * e.n
			crystals += def.crystals * e.n
			sold += e.n
		else
			table.insert(keep, e)
		end
	end
	if sold == 0 then
		return false, "Nothing to sell (blueprint chips must be learned)."
	end
	data.cargo.items = keep
	data.coins += coins
	data.crystals += crystals
	S.Data.addXP(player, math.floor(coins / 10))
	local msg = "Sold " .. sold .. " items for " .. Util.formatNumber(coins) .. " coins"
	if crystals > 0 then
		msg ..= " and " .. crystals .. " crystals"
	end
	return true, msg
end

actions.toVault = function(player, data)
	if not atStation(player) then
		return false, "Use the vault at your station's storage bay."
	end
	local cap = S.Data.vaultCapacity(data)
	local moved = 0
	local keep = {}
	for _, e in data.cargo.items do
		local def = Items.byId[e.id]
		local stored = false
		if def and def.vaultable and e.data == nil then
			local before = data.vault[e.id] or 0
			data.vault[e.id] = before + e.n
			if S.Data.vaultUsed(data) <= cap then
				stored = true
				moved += e.n
			else
				data.vault[e.id] = if before > 0 then before else nil
			end
		end
		if not stored then
			table.insert(keep, e)
		end
	end
	data.cargo.items = keep
	if moved == 0 then
		return false, "Nothing could go in the vault (it holds materials and seeds)."
	end
	return true, "Stored " .. moved .. " items in your vault. They're safe from raiders."
end

actions.fromVault = function(player, data, id, count)
	if not atStation(player) then
		return false, "Use the vault at your station."
	end
	if type(id) ~= "string" or not data.vault[id] then
		return false, "Not in the vault"
	end
	local n = math.clamp(math.floor(tonumber(count) or data.vault[id]), 1, data.vault[id])
	local added = CargoGrid.add(data.cargo, S.Data.cargoRows(data), id, n)
	data.vault[id] -= added
	if data.vault[id] <= 0 then
		data.vault[id] = nil
	end
	if added == 0 then
		return false, "No room in your hold"
	end
	return true, "Took " .. added .. " from the vault."
end

actions.sellVault = function(player, data, id)
	if not atStation(player) then
		return false, "Sell at your station."
	end
	if type(id) ~= "string" then
		return false, "Bad request"
	end
	local def = Items.byId[id]
	local n = data.vault[id]
	if not def or not n then
		return false, "Not in the vault"
	end
	data.vault[id] = nil
	data.coins += def.value * n
	return true, "Sold " .. n .. " " .. def.name .. " for " .. Util.formatNumber(def.value * n) .. " coins"
end

-- Learn a blueprint chip. If you already know it, scrap it for coins.
actions.learn = function(player, data, index, fromSafe)
	if not atStation(player) then
		return false, "Bring blueprint chips home to your station to learn them."
	end
	local e
	if fromSafe then
		e = type(index) == "number" and data.cargo.safe[index]
	else
		e = type(index) == "number" and data.cargo.items[index]
	end
	if not e or e.id ~= "bp_chip" or type(e.data) ~= "string" then
		return false, "That's not a blueprint chip"
	end
	local def = Parts.byId[e.data]
	if not def then
		return false, "Unknown blueprint"
	end
	if fromSafe then
		data.cargo.safe[index] = false
	else
		table.remove(data.cargo.items, index)
	end
	if data.unlocked[def.id] then
		local coins = SCRAP_VALUE[def.tier] or 50
		data.coins += coins
		return true, "Already known. Scrapped " .. def.name .. " for " .. coins .. " coins."
	end
	data.unlocked[def.id] = true
	S.Data.addXP(player, 25 * math.max(1, def.tier))
	return true, "Learned " .. def.name .. "! It's in your ship builder now."
end

function CargoService.init(services: any)
	S = services
	Remotes.func("CargoAction").OnServerInvoke = function(player: Player, action: any, a: any, b: any)
		local data = S.Data.get(player)
		if not data or type(action) ~= "string" or not actions[action] then
			return false, "Bad request"
		end
		local fn = actions[action]
		local ok, msg = fn(player, data, a, b)
		if ok then
			S.Data.push(player)
			S.Ship.updateStats(player)
		end
		return ok, msg
	end

	Remotes.func("BuyBlueprint").OnServerInvoke = function(player: Player, partId: any)
		local data = S.Data.get(player)
		if not data or type(partId) ~= "string" or not Parts.byId[partId] then
			return false, "Unknown part"
		end
		local def = Parts.byId[partId]
		if data.unlocked[def.id] then
			return false, "You already own this blueprint"
		end
		if data.coins < def.cost.coins or data.crystals < def.cost.crystals then
			return false, "Not enough " .. (if def.cost.crystals > 0 then "crystals" else "coins")
		end
		data.coins -= def.cost.coins
		data.crystals -= def.cost.crystals
		data.unlocked[def.id] = true
		S.Data.push(player)
		return true, "Unlocked " .. def.name .. "!"
	end
end

return CargoService
