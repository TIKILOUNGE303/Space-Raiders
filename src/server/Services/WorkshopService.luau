--!strict
-- Workshop (a station module): craft materials up a tier, research found parts into
-- blueprints, and scrap found parts for materials. Use it at the workshop terminal.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")
local Game = require(Config:WaitForChild("Game"))
local Items = require(Config:WaitForChild("Items"))
local Parts = require(Config:WaitForChild("Parts"))
local StationConfig = require(Config:WaitForChild("Station"))
local CargoGrid = require(Shared:WaitForChild("CargoGrid"))
local ShipCost = require(Shared:WaitForChild("ShipCost"))
local Remotes = require(Shared:WaitForChild("Remotes"))

local WorkshopService = {}
local S: any

local function tier(data: any): number
	return StationConfig.tier(data.station, "workshop")
end

-- Research time for a part tier at this workshop (faster in Studio so it's testable).
function WorkshopService.researchTime(partTier: number, workshopTier: number): number
	local base = Game.Workshop.researchSeconds[math.clamp(partTier, 1, 6)]
	local speed = StationConfig.EFFECTS.researchSpeed[math.clamp(workshopTier, 1, 5)]
	local t = base / speed
	if RunService:IsStudio() then
		t /= Game.Workshop.studioSpeed
	end
	return math.max(5, math.floor(t))
end

-- Put an item into the vault, or the bag if the vault is full. Returns how many fit.
local function give(data: any, id: string, n: number, extra: string?): number
	local added = CargoGrid.add(data.vault, S.Data.vaultRows(data), id, n, extra)
	if added < n then
		added += CargoGrid.add(data.backpack, S.Data.backpackRows(data), id, n - added, extra)
	end
	return added
end

local actions: { [string]: (Player, any, any, any) -> (boolean, string) } = {}

-- Combine `ratio` of a material tier into 1 of the next tier (from vault + bag).
actions.craft = function(player, data, key, fromTier)
	if type(key) ~= "string" or not table.find(Items.MATERIAL_KEYS, key) or type(fromTier) ~= "number" or fromTier < 1 or fromTier > 2 or fromTier % 1 ~= 0 then
		return false, "Bad request"
	end
	local ratio = StationConfig.EFFECTS.craftRatio[math.clamp(tier(data), 1, 5)]
	local from, to = key .. "_" .. fromTier, key .. "_" .. (fromTier + 1)
	local cost = { [from] = ratio }
	local holds = { data.vault, data.backpack }
	if not ShipCost.isFree(ShipCost.missing(cost, holds)) then
		return false, "You need " .. ratio .. " " .. (Items.byId[from] :: Items.ItemDef).name .. " (vault + bag)."
	end
	ShipCost.pay(cost, holds)
	if give(data, to, 1) == 0 then
		give(data, from, ratio) -- no room: undo
		return false, "No room in your vault or bag."
	end
	return true, "Crafted 1 " .. (Items.byId[to] :: Items.ItemDef).name .. "!"
end

-- Start researching a found part from a grid ("bag", "vault" or "ship").
actions.research = function(player, data, cname, index)
	local hold, _, why = S.Cargo.container(player, data, cname)
	if not hold then
		return false, why :: string
	end
	local e = type(index) == "number" and hold.items[index]
	local def = e and Items.byId[e.id]
	if not e or not def or def.category ~= "part" or type(e.data) ~= "string" or not Parts.byId[e.data] then
		return false, "Only found parts can be researched."
	end
	local slots = StationConfig.EFFECTS.researchSlots[math.clamp(tier(data), 1, 5)]
	data.research = data.research or {}
	if #data.research >= slots then
		return false, "All research slots are busy. Upgrade the workshop for more."
	end
	local part = Parts.byId[e.data] :: Parts.PartDef
	table.remove(hold.items, index)
	local dur = WorkshopService.researchTime(part.tier, tier(data))
	table.insert(data.research, { part = part.id, start = os.time(), dur = dur })
	return true, "Researching " .. part.name .. " (" .. dur .. " s). Raiders can steal it while it's on the bench!"
end

-- Finish a research slot: learn the blueprint (or get a blueprint copy if you know it).
actions.collect = function(player, data, slot)
	data.research = data.research or {}
	local r = type(slot) == "number" and data.research[slot]
	if not r then
		return false, "Nothing there"
	end
	if os.time() < r.start + r.dur then
		return false, "Not done yet."
	end
	local part = Parts.byId[r.part]
	table.remove(data.research, slot)
	if not part then
		return false, "Unknown part"
	end
	if data.unlocked[part.id] then
		give(data, "bp_copy", 1, part.id)
		return true, "You already knew " .. part.name .. ", so you got a Blueprint Copy to trade or sell."
	end
	data.unlocked[part.id] = true
	S.Data.addXP(player, 40 * math.max(1, part.tier))
	return true, "Learned " .. part.name .. "! It's in your ship builder now."
end

-- Upgrade the hand blaster one tier (coins + materials from vault and bag).
actions.blaster = function(player, data)
	local B = Game.Blaster
	local cur = data.blasterTier or 1
	if cur >= 6 then
		return false, "Your blaster is already max tier."
	end
	local nxt = cur + 1
	local coins = B.upgradeCoins[nxt]
	if (data.coins or 0) < coins then
		return false, "You need " .. coins .. " coins."
	end
	local mat, n = B.upgradeMaterial[nxt], B.upgradeCount[nxt]
	local cost = { [mat] = n }
	local holds = { data.vault, data.backpack }
	if not ShipCost.isFree(ShipCost.missing(cost, holds)) then
		return false, "You need " .. n .. " " .. (Items.byId[mat] :: Items.ItemDef).name .. " (vault + bag)."
	end
	ShipCost.pay(cost, holds)
	data.coins -= coins
	data.blasterTier = nxt
	if S.Blaster then
		pcall(S.Blaster.give, player)
	end
	return true, "Blaster upgraded to T" .. nxt .. "!"
end

-- Break a found part down into the materials it's made of.
actions.scrap = function(player, data, cname, index)
	local hold, _, why = S.Cargo.container(player, data, cname)
	if not hold then
		return false, why :: string
	end
	local e = type(index) == "number" and hold.items[index]
	local def = e and Items.byId[e.id]
	if not e or not def or def.category ~= "part" or type(e.data) ~= "string" or not Parts.byId[e.data] then
		return false, "Only found parts can be scrapped here."
	end
	local part = Parts.byId[e.data] :: Parts.PartDef
	table.remove(hold.items, index)
	local cost = ShipCost.partCost(part)
	if ShipCost.isFree(cost) then
		cost = { metal_1 = 2 }
	end
	for id, n in cost do
		give(data, id, n)
	end
	return true, "Scrapped into " .. ShipCost.describe(cost) .. "."
end

function WorkshopService.init(services: any)
	S = services
	Remotes.func("WorkshopAction").OnServerInvoke = function(player: Player, action: any, a: any, b: any)
		local data = S.Data.get(player)
		if not data or type(action) ~= "string" or not actions[action] then
			return false, "Bad request"
		end
		if tier(data) < 1 then
			return false, "Build a Workshop first (Station Upgrades)."
		end
		if not S.Station.isAtWorkshop(player, 24) then
			return false, "Go to your workshop terminal."
		end
		local ok, msg = actions[action](player, data, a, b)
		if ok then
			S.Data.push(player)
		end
		return ok, msg
	end
end

-- For tests.
WorkshopService._actions = actions

return WorkshopService
