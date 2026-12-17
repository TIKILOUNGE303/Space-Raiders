--!strict
-- Interstellar Trader (Ryan, Dec 16): a copper-and-gold trade ship (built from Rocket Age game
-- parts, wearing the Founder Stars overlay) lands on a random planet about every 2 hours,
-- stays a while and sells a few rare things for crystals only: Blueprints, paint cans and
-- pattern overlays. Each offer has a small stock for this server's visit; when it's sold out,
-- it's gone. Players see 2 to 5 of the offers, more as they unlock more planets.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")
local Game = require(Config:WaitForChild("Game"))
local Parts = require(Config:WaitForChild("Parts"))
local Items = require(Config:WaitForChild("Items"))
local Patterns = require(Config:WaitForChild("Patterns"))
local Market = require(Shared:WaitForChild("Market"))
local PartVisuals = require(Shared:WaitForChild("PartVisuals"))
local PaintFx = require(Shared:WaitForChild("PaintFx"))
local Remotes = require(Shared:WaitForChild("Remotes"))

local TraderService = {}
local S: any
local rng = Random.new()
local TR = Game.Trader

export type Offer = { kind: string, id: string, name: string, price: number, left: number, buyers: { [number]: boolean } }

local visit: { offers: { Offer }, counter: BasePart, model: Model, leaveAt: number, planet: string }? = nil

local leaving: thread? = nil
local leaveParts: { Instance? } = {}

local function now(): number
	return os.clock()
end

local function announce(text: string)
	for _, p in Players:GetPlayers() do
		Remotes.event("Notify"):FireClient(p, text, "good")
	end
end

-- How many offers a player sees: 2 with only Mars, up to 5 with every planet unlocked.
function TraderService.visibleCount(level: number): number
	local unlocked, total = 0, 0
	for _, p in Game.Planets do
		total += 1
		if (level or 1) >= p.level then
			unlocked += 1
		end
	end
	if total == 0 then
		return TR.offers
	end
	return math.clamp(2 + math.floor((TR.offers - 2) * unlocked / total + 0.0001), 2, TR.offers)
end

local function weighted(weights: { [string]: number }): string
	local total = 0
	for _, w in weights do
		total += w
	end
	local pick = rng:NextNumber() * total
	local last = ""
	for k, w in weights do
		last = k
		pick -= w
		if pick <= 0 then
			return k
		end
	end
	return last
end

-- Roll this visit's shelf.
function TraderService.rollOffers(): { Offer }
	local out: { Offer } = {}
	local used: { [string]: boolean } = {}
	local guard = 0
	while #out < TR.offers and guard < 60 do
		guard += 1
		local kind = weighted(TR.kinds)
		local o: Offer? = nil
		if kind == "blueprint" then
			-- pick a tier, then any part of that tier
			local tw = 0
			for _, w in TR.blueprintTier do
				tw += w
			end
			local pick, tier = rng:NextNumber() * tw, 6
			for t, w in TR.blueprintTier do
				pick -= w
				if pick <= 0 then
					tier = t
					break
				end
			end
			local pool = {}
			for _, def in Parts.list do
				if def.tier == tier then
					table.insert(pool, def)
				end
			end
			if #pool > 0 then
				local def = pool[rng:NextInteger(1, #pool)]
				o = { kind = "blueprint", id = def.id, name = def.name .. " Blueprint", price = math.floor(Market.price(def.id) * TR.blueprintPrice + 0.5), left = 0, buyers = {} }
			end
		elseif kind == "paint" then
			local hex = Items.RARE_PAINTS[rng:NextInteger(1, #Items.RARE_PAINTS)]
			o = { kind = "paint", id = hex, name = Items.paintName(hex) .. " Paint", price = rng:NextInteger(TR.paintPrice[1], TR.paintPrice[2]), left = 0, buyers = {} }
		else
			-- every pattern except the free ones and Founder Stars (Founder only decorates
			-- the trader's own ship; Ryan: never sold). Rare patterns are in the mix.
			local pool = {}
			for _, pt in Patterns.LIST do
				if pt.key ~= Patterns.FOUNDER and not table.find(Patterns.FREE, pt.key) then
					table.insert(pool, pt.key)
				end
			end
			local key = pool[rng:NextInteger(1, #pool)]
			local p = Patterns.byKey[key]
			if p then
				o = { kind = "pattern", id = key, name = p.name .. " Pattern", price = rng:NextInteger(TR.patternPrice[1], TR.patternPrice[2]), left = 0, buyers = {} }
			end
		end
		if o and not used[o.kind .. o.id] then
			used[o.kind .. o.id] = true
			local st = TR.stock[o.kind]
			o.left = rng:NextInteger(st[1], st[2])
			table.insert(out, o)
		end
	end
	return out
end

-- Does this player already have it?
local function owns(data: any, o: Offer): boolean
	if o.kind == "blueprint" then
		return data.unlocked and data.unlocked[o.id] == true
	elseif o.kind == "paint" then
		return table.find(data.paints or {}, o.id) ~= nil
	end
	return Patterns.owns(data.patterns, o.id)
end

----------------------------------------------------------------------------------------
-- The ship (the concept: Rocket Age parts, copper / gold / walnut, warm lanterns)
----------------------------------------------------------------------------------------
-- { game part id, x, y, z } in studs: x right, y forward, z up (from the concept build)
local SHIP: { { any } } = {
	{ "cockpit_duo_ra_t5", 0, 16, 2 },
	{ "hull_wide_ra_t5", 0, 8, 0 }, { "hull_wide_ra_t5", 0, 0, 0 }, { "hull_wide_ra_t5", 0, -8, 0 },
	{ "cargo_big_ra_t5", 0, 4, 4 }, { "cargo_big_ra_t5", 0, -4, 4 },
	{ "cargo_s_ra_t5", -2, -2, 8 }, { "cargo_s_ra_t5", 2, 2, 8 },
	{ "cargo_ra_t5", 0, -4, -4 },
	{ "cargo_ra_t5", -6, 2, 0 }, { "cargo_ra_t5", 6, 2, 0 },
	{ "cargo_s_ra_t5", -6, -4, 0 }, { "cargo_s_ra_t5", 6, -4, 0 },
	{ "wing_ra", -12, -4, -1 }, { "wing_r_ra", 12, -4, -1 },
	{ "single_ra_t5", -6, -10, 0 }, { "single_ra_t5", 6, -10, 0 },
	{ "shield_s_ra_t5", -7, 7, 3 }, { "shield_s_ra_t5", 7, 7, 3 },
	{ "reactor_s_ra_t5", -15, -6, 1 }, { "reactor_s_ra_t5", 15, -6, 1 },
	{ "dual_ra_t5", 0, -16, 0 },
	{ "reactor_ra_t5", 0, -10, 4 },
	{ "fin_ra", 0, -14, 4 },
	{ "shield_s_ra_t5", 0, 0, 11 },
}
local COLORS = { main = "#9E4520", accent = "#F2A838", light = "#FF8C26", glass = "#40BFB3" }

local function buildShip(cf: CFrame): Model
	local model = Instance.new("Model")
	model.Name = "WanderingTrader"
	for _, row in SHIP do
		local def = Parts.byId[row[1]]
		if def then
			local ok, m = pcall(PartVisuals.create, def, COLORS, { noSeat = true })
			if ok and m then
				m:PivotTo(cf * CFrame.new(row[2], row[4], -row[3]))
				for _, d in m:GetDescendants() do
					if d:IsA("BasePart") then
						d.Anchored = true
						d.CanCollide = true
						d.CanTouch = false
					end
				end
				m.Parent = model
			end
		end
	end
	-- the Founder Stars overlay ties the look together (Ryan)
	pcall(PaintFx.pattern, model, COLORS.main, Patterns.FOUNDER, nil, true)
	-- warm lantern glow
	for _, spot in { Vector3.new(0, 13, 0), Vector3.new(0, 1, 21) } do
		local a = Instance.new("Part")
		a.Name = "Lantern"
		a.Transparency = 1
		a.Anchored = true
		a.CanCollide = false
		a.CanQuery = false
		a.Size = Vector3.one
		a.CFrame = cf * CFrame.new(spot)
		local l = Instance.new("PointLight")
		l.Color = Color3.fromRGB(255, 160, 70)
		l.Range = 30
		l.Brightness = 2
		l.Parent = a
		a.Parent = model
	end
	return model
end

-- the trade counter in front of the ship, where you open the shop
local function buildCounter(parent: Instance, cf: CFrame): BasePart
	local desk = Instance.new("Part")
	desk.Name = "TraderCounter"
	desk.Size = Vector3.new(8, 3.5, 3)
	desk.CFrame = cf * CFrame.new(0, 1.75, 0)
	desk.Color = Color3.fromRGB(70, 40, 25)
	desk.Material = Enum.Material.WoodPlanks
	desk.Anchored = true
	desk.Parent = parent
	local top = Instance.new("Part")
	top.Name = "CounterTop"
	top.Size = Vector3.new(8.4, 0.4, 3.4)
	top.CFrame = cf * CFrame.new(0, 3.7, 0)
	top.Color = Color3.fromRGB(242, 168, 56)
	top.Material = Enum.Material.Metal
	top.Anchored = true
	top.Parent = parent
	local pp = Instance.new("ProximityPrompt")
	pp.ActionText = "Trade"
	pp.ObjectText = "Interstellar Trader"
	pp.HoldDuration = 0
	pp.MaxActivationDistance = 14
	pp.RequiresLineOfSight = false
	pp.Parent = desk
	pp.Triggered:Connect(function(player: Player)
		Remotes.event("OpenUI"):FireClient(player, "trader")
	end)
	local sign = Instance.new("BillboardGui")
	sign.Size = UDim2.fromOffset(220, 40)
	sign.StudsOffset = Vector3.new(0, 4.5, 0)
	sign.MaxDistance = 220
	local t = Instance.new("TextLabel")
	t.Size = UDim2.fromScale(1, 1)
	t.BackgroundTransparency = 1
	t.Font = Enum.Font.GothamBold
	t.TextScaled = true
	t.TextColor3 = Color3.fromRGB(255, 205, 80)
	t.TextStrokeTransparency = 0.3
	t.Text = "INTERSTELLAR TRADER"
	t.Parent = sign
	sign.Parent = desk
	return desk
end

-- Land on a random planet (Mars included), away from towns.
function TraderService.arrive(): boolean
	if visit or not S or not S.POI then
		return false
	end
	local POI = S.POI
	local keys = { "mars" }
	for _, p in Game.Planets do
		if POI.BODIES[p.key] then
			table.insert(keys, p.key)
		end
	end
	local key = keys[rng:NextInteger(1, #keys)]
	local body = if key == "mars" then POI.MARS_BODY else POI.BODIES[key]
	if not body or not POI.landingSpot then
		return false
	end
	local folder = workspace:FindFirstChild("Events") or Instance.new("Folder")
	folder.Name = "Events"
	folder.Parent = workspace
	local site = Instance.new("Model")
	site.Name = "TraderSite"
	site.Parent = folder
	local top: Vector3 = POI.landingSpot(site, body, rng)
	local yaw = rng:NextNumber(0, math.pi * 2)
	local base = CFrame.new(top) * CFrame.Angles(0, yaw, 0)
	local ship = buildShip(base * CFrame.new(0, 6, 0))
	ship.Parent = site
	local counter = buildCounter(site, base * CFrame.new(0, 0, -30))
	local marker = POI.marker and POI.marker(top + Vector3.new(0, 12, 0), "TRADER", Color3.fromRGB(255, 190, 70), "event")
	local name = if key == "mars" then "Mars" else (body.name or key)
	visit = { offers = TraderService.rollOffers(), counter = counter, model = site, leaveAt = now() + TR.stay, planet = name }
	announce("The Interstellar Trader has landed on " .. name .. "! Rare Blueprints, paints and patterns for crystals, and it buys loot! Gold TRADER on your compass. Leaves in " .. math.floor(TR.stay / 60) .. " minutes.")
	leaving = task.delay(TR.stay, function()
		leaving = nil
		TraderService.leave()
	end)
	leaveParts = { site, marker }
	return true
end

-- Pack up and fly away (also used by tests).
function TraderService.leave()
	if leaving then
		pcall(task.cancel, leaving)
		leaving = nil
	end
	for _, inst in leaveParts do
		if inst then
			inst:Destroy()
		end
	end
	leaveParts = {}
	if visit then
		visit = nil
		announce("The Interstellar Trader has left. It'll be back in about 2 hours.")
	end
end

-- The trader also buys loot from your bag (Ryan: keep the loot sales), paying a better
-- price than your station: x1.25 the item's value (plants keep their own x1.3), in coins.
function TraderService.buyPrice(def: any): number
	if not def or (def.value or 0) <= 0 then
		return 0
	end
	local m = math.max(TR.lootBonus, Items.SELL_BONUS[def.category] or 0)
	return math.floor(def.value * m + 0.5)
end

local function sellable(def: any): boolean
	return def ~= nil and ((def.value or 0) > 0 or (def.crystals or 0) > 0)
end

local function bagList(data: any): { any }
	local list = {}
	for i, e in (data.backpack and data.backpack.items or {}) do
		local def = Items.byId[e.id]
		if sellable(def) then
			table.insert(list, { index = i, id = e.id, data = e.data, name = def.name, n = e.n, coins = TraderService.buyPrice(def) * e.n, crystals = (def.crystals or 0) * e.n })
		end
	end
	return list
end

local function atCounter(player: Player): boolean
	local v = visit :: any
	local hrp = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
	return v ~= nil and hrp ~= nil and (hrp.Position - v.counter.Position).Magnitude <= TR.reach
end

local function sellLoot(player: Player, data: any, index: any): (boolean, string)
	if not visit then
		return false, "The trader has left."
	end
	if not atCounter(player) then
		return false, "Walk up to the trader's counter."
	end
	local items = data.backpack.items
	local coins, crystals, sold = 0, 0, 0
	local keep = {}
	for i, e in items do
		local def = Items.byId[e.id]
		if (index == "all" or index == i) and sellable(def) then
			coins += TraderService.buyPrice(def) * e.n
			crystals += (def.crystals or 0) * e.n
			sold += e.n
		else
			table.insert(keep, e)
		end
	end
	if sold == 0 then
		return false, "Nothing the trader wants."
	end
	data.backpack.items = keep
	data.coins += coins
	data.crystals += crystals
	S.Data.addXP(player, math.floor(coins / 10))
	local msg = "Sold " .. sold .. " for " .. coins .. " coins"
	if crystals > 0 then
		msg ..= " and " .. crystals .. " crystals"
	end
	return true, msg .. "!"
end
TraderService._sell = sellLoot

local function info(player: Player, data: any): any
	if not visit then
		return { here = false }
	end
	local v = visit :: any
	local n = TraderService.visibleCount(data.level or 1)
	local list = {}
	for i = 1, math.min(n, #v.offers) do
		local o = v.offers[i]
		table.insert(list, { kind = o.kind, id = o.id, name = o.name, price = o.price, left = o.left, owned = owns(data, o), bought = o.buyers[player.UserId] == true })
	end
	return { here = true, planet = v.planet, leaveIn = math.max(0, math.floor(v.leaveAt - now())), offers = list, hidden = #v.offers - #list, bag = bagList(data), crystals = data.crystals or 0 }
end

local function buy(player: Player, data: any, index: any): (boolean, string)
	if not visit then
		return false, "The trader has left."
	end
	local v = visit :: any
	if not atCounter(player) then
		return false, "Walk up to the trader's counter."
	end
	local n = TraderService.visibleCount(data.level or 1)
	local o: Offer? = if type(index) == "number" and index >= 1 and index <= n then v.offers[index] else nil
	if not o then
		return false, "That offer is gone."
	end
	local offer = o :: Offer
	if offer.left <= 0 then
		return false, "Sold out!"
	end
	if offer.buyers[player.UserId] then
		return false, "You already bought one. Leave some for the others!"
	end
	if owns(data, offer) then
		return false, "You already have that."
	end
	if (data.crystals or 0) < offer.price then
		return false, "You need " .. offer.price .. " crystals."
	end
	data.crystals -= offer.price
	offer.left -= 1
	offer.buyers[player.UserId] = true
	if offer.kind == "blueprint" then
		data.unlocked[offer.id] = true
		return true, "You learned " .. offer.name .. "! It's in your ship builder now."
	elseif offer.kind == "paint" then
		data.paints = data.paints or {}
		table.insert(data.paints, offer.id)
		return true, "New paint: " .. offer.name .. "!"
	end
	data.patterns = data.patterns or {}
	table.insert(data.patterns, offer.id)
	return true, "New pattern: " .. offer.name .. "!"
end
TraderService._buy = buy
TraderService._info = info
function TraderService._visit(): any
	return visit
end

function TraderService.init(services: any, noSchedule: boolean?)
	S = services
	if noSchedule then
		return -- tests: no remotes, no visit timer
	end
	Remotes.func("TraderAction").OnServerInvoke = function(player: Player, action: any, a: any)
		local data = S.Data.get(player)
		if not data then
			return false, "Loading..."
		end
		if action == "info" then
			return info(player, data)
		elseif action == "buy" or action == "sell" then
			local ok, msg
			if action == "buy" then
				ok, msg = buy(player, data, a)
			else
				ok, msg = sellLoot(player, data, a)
			end
			if ok then
				S.Data.push(player)
			end
			return ok, msg
		end
		return false, "Bad request"
	end
	task.spawn(function()
		task.wait(rng:NextNumber(TR.first[1], TR.first[2]))
		while true do
			pcall(TraderService.arrive)
			task.wait(TR.stay + rng:NextNumber(TR.every[1], TR.every[2]))
		end
	end)
end

return TraderService
