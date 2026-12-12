--!strict
-- Interstellar Market + Trader, at the MARKET console on your station deck.
-- Market: 3 random blueprints (same on every server), new ones every 2 hours, paid in crystals.
-- Trader: buys spare Blueprint Copies for coins (low tiers) or crystals (high tiers).
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")
local Parts = require(Config:WaitForChild("Parts"))
local Market = require(Shared:WaitForChild("Market"))
local Remotes = require(Shared:WaitForChild("Remotes"))

local MarketService = {}
local S: any

local function now(): number
	local ok, t = pcall(function()
		return Workspace:GetServerTimeNow()
	end)
	return if ok and type(t) == "number" then t else os.time()
end
MarketService.now = now

local actions: { [string]: (Player, any, any, any) -> (boolean, string) } = {}

-- Buy one of the current offers (by index 1-3).
actions.buy = function(player, data, index)
	local offers = Market.offers(now())
	local id: string? = if type(index) == "number" then offers[index] else nil
	local found = if id then Parts.byId[id] else nil
	if not found then
		return false, "That offer is gone. The market rerolled."
	end
	local part = found :: Parts.PartDef
	local period = Market.period(now())
	if type(data.market) ~= "table" or data.market.period ~= period then
		data.market = { period = period, bought = {} }
	end
	if table.find(data.market.bought, part.id) then
		return false, "You already bought that one. New offers soon!"
	end
	if data.unlocked[part.id] then
		return false, "You already know " .. part.name .. "."
	end
	local price = Market.price(part.id)
	if (data.crystals or 0) < price then
		return false, "You need " .. price .. " crystals."
	end
	data.crystals -= price
	data.unlocked[part.id] = true
	table.insert(data.market.bought, part.id)
	return true, "Bought " .. part.name .. "! It's in your ship builder now."
end

-- Sell a whole stack of Blueprint Copies from a grid ("bag", "vault", "ship").
actions.sell = function(player, data, cname, index)
	local hold, _, why = S.Cargo.container(player, data, cname)
	if not hold then
		return false, why :: string
	end
	local e = type(index) == "number" and hold.items[index]
	if not e or e.id ~= "bp_copy" or type(e.data) ~= "string" then
		return false, "The trader only buys Blueprint Copies."
	end
	local coins, crystals = Market.copyValue(e.data)
	local n = e.n or 1
	table.remove(hold.items, index)
	data.coins = (data.coins or 0) + coins * n
	data.crystals = (data.crystals or 0) + crystals * n
	local part = Parts.byId[e.data]
	local got = if crystals > 0 then (crystals * n) .. " crystals" else (coins * n) .. " coins"
	return true, "Sold " .. n .. "x " .. (if part then part.name else "copy") .. " for " .. got .. "."
end

function MarketService.init(services: any)
	S = services
	Remotes.func("MarketAction").OnServerInvoke = function(player: Player, action: any, a: any, b: any)
		local data = S.Data.get(player)
		if not data or type(action) ~= "string" or not actions[action] then
			return false, "Bad request"
		end
		if not S.Station.isAtMarket(player, 24) then
			return false, "Go to the MARKET console on your station."
		end
		local ok, msg = actions[action](player, data, a, b)
		if ok then
			S.Data.push(player)
		end
		return ok, msg
	end
end

MarketService._actions = actions

return MarketService
