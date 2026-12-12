--!strict
-- data.farm uses string keys ("1", "2", ...) so saves never have array holes.
-- Farm module: plant seeds from your bag (or vault) in the farm plots, wait for them to grow,
-- then harvest the plants and sell them for coins. Fully grown plants can be stolen by
-- raiders (see RaidService). Growth keeps going while you're offline.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")
local Game = require(Config:WaitForChild("Game"))
local Items = require(Config:WaitForChild("Items"))
local StationConfig = require(Config:WaitForChild("Station"))
local CargoGrid = require(Shared:WaitForChild("CargoGrid"))
local Util = require(Shared:WaitForChild("Util"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local WorldArt = require(Shared:WaitForChild("WorldArt"))

local FarmService = {}
local S: any

type PlotView = { prompt: ProximityPrompt, holder: BasePart, plant: Model? , stage: number }
local views: { [Player]: { PlotView } } = {}

local function growSeconds(seedId: string, farmTier: number?): number
	local seed = (Game.Farm.seeds :: any)[seedId]
	local speed = Game.Farm.speedByTier[math.clamp(farmTier or 1, 1, #Game.Farm.speedByTier)]
	local secs = (if seed then seed.minutes else 30) * 60 / speed
	if RunService:IsStudio() then
		secs /= Game.Workshop.studioSpeed
	end
	return secs
end

-- 0..1 growth of a plot entry.
function FarmService.growth(entry: any, now: number?): number
	if type(entry) ~= "table" or not entry.seed then
		return 0
	end
	-- the grow time is fixed when planted (by the Farm tier then)
	local secs = if type(entry.secs) == "number" then entry.secs else growSeconds(entry.seed)
	return math.clamp(((now or os.time()) - entry.planted) / secs, 0, 1)
end

local function notify(player: Player, text: string, kind: string?)
	pcall(function()
		Remotes.event("Notify"):FireClient(player, text, kind)
	end)
end

local function plantModel(seedId: string, cf: CFrame, g: number): Model
	-- imported plant model for this growth stage (Plant_Glowmoss_S1..S4), if there is one
	local base = string.gsub(seedId, "^seed_", "")
	local stageN = if g >= 1 then 4 elseif g >= 0.5 then 3 elseif g >= 0.25 then 2 else 1
	local art = WorldArt.clone("Plant_" .. string.upper(base:sub(1, 1)) .. base:sub(2) .. "_S" .. stageN)
	if art and art.PrimaryPart then
		art:PivotTo(cf * CFrame.new(0, art.PrimaryPart.Size.Y / 2, 0))
		art.Name = "Plant"
		return art
	end
	local seed = (Game.Farm.seeds :: any)[seedId]
	local plantDef = seed and Items.byId[seed.plant]
	local color = if plantDef then Util.color(plantDef.color) else Color3.fromRGB(90, 255, 180)
	local m = Instance.new("Model")
	m.Name = "Plant"
	local h = 1 + g * 5
	local stem = Instance.new("Part")
	stem.Anchored = true
	stem.CanCollide = false
	stem.Size = Vector3.new(0.4, h, 0.4)
	stem.CFrame = cf * CFrame.new(0, h / 2, 0)
	stem.Color = Color3.fromRGB(60, 140, 70)
	stem.Material = Enum.Material.Grass
	stem.Parent = m
	for i = 1, 3 do
		local leaf = Instance.new("WedgePart")
		leaf.Anchored = true
		leaf.CanCollide = false
		leaf.Size = Vector3.new(0.2, 0.6 + g, 1 + g * 1.5)
		leaf.CFrame = cf * CFrame.Angles(0, i * 2.1, 0) * CFrame.new(0, h * (0.3 + i * 0.15), -0.6 - g * 0.5) * CFrame.Angles(math.rad(-30), 0, 0)
		leaf.Color = Color3.fromRGB(70, 170, 80)
		leaf.Material = Enum.Material.Grass
		leaf.Parent = m
	end
	if g > 0.35 then
		local bulb = Instance.new("Part")
		bulb.Shape = Enum.PartType.Ball
		bulb.Anchored = true
		bulb.CanCollide = false
		local bs = 0.6 + g * 1.4
		bulb.Size = Vector3.one * bs
		bulb.CFrame = cf * CFrame.new(0, h + bs / 3, 0)
		bulb.Color = color
		bulb.Material = if g >= 1 then Enum.Material.Neon else Enum.Material.SmoothPlastic
		bulb.Parent = m
		if g >= 1 then
			local l = Instance.new("PointLight")
			l.Color = color
			l.Range = 8
			l.Parent = bulb
		end
	end
	return m
end

-- Refresh one plot's look and prompt text.
local function updatePlot(owner: Player, i: number, view: PlotView, entry: any, plotCF: CFrame)
	local g = FarmService.growth(entry)
	local stage = if not entry then -1 elseif g >= 1 then 4 else math.floor(g * 4)
	if stage ~= view.stage then
		view.stage = stage
		if view.plant then
			view.plant:Destroy()
			view.plant = nil
		end
		if entry then
			local m = plantModel(entry.seed, plotCF, if g >= 1 then 1 else math.max(0.1, g))
			m.Parent = view.holder
			view.plant = m
		end
	end
	local pp = view.prompt
	if not entry then
		pp.ActionText = "Plant"
		pp.ObjectText = "Empty plot"
		pp.HoldDuration = 0.3
	elseif g >= 1 then
		local seed = (Game.Farm.seeds :: any)[entry.seed]
		local def = seed and Items.byId[seed.plant]
		pp.ActionText = "Harvest"
		pp.ObjectText = "Grown " .. (if def then def.name else "plant")
		pp.HoldDuration = 1
	else
		pp.ActionText = "Growing " .. math.floor(g * 100) .. "%"
		pp.ObjectText = (Items.byId[entry.seed] and (Items.byId[entry.seed] :: Items.ItemDef).name or "Seed")
		pp.HoldDuration = 0
	end
end

-- Take the first seed from the bag, then the vault.
local function takeSeed(data: any): string?
	for _, hold in { data.backpack, data.vault } do
		for i, e in hold.items do
			if (Game.Farm.seeds :: any)[e.id] then
				local id = e.id
				e.n -= 1
				if e.n <= 0 then
					table.remove(hold.items, i)
				end
				return id
			end
		end
	end
	return nil
end

local function onPlot(owner: Player, i: number, who: Player)
	local data = S.Data.get(owner)
	if not data then
		return
	end
	data.farm = data.farm or {}
	local key = tostring(i)
	local entry = data.farm[key]
	local g = FarmService.growth(entry)
	if who ~= owner then
		-- someone else's farm: only fully grown plants, and only when raiding is allowed
		if not entry or g < 1 then
			notify(who, "That's " .. owner.DisplayName .. "'s farm.", "bad")
			return
		end
		if not (S.Raid and S.Raid.canSteal(owner, who)) then
			notify(who, owner.DisplayName .. "'s station is protected right now.", "bad")
			return
		end
	elseif not entry then
		local seed = takeSeed(data)
		if not seed then
			notify(owner, "You need seeds (from loot crates) in your bag or vault.", "bad")
			return
		end
		data.farm[key] = { seed = seed, planted = os.time(), secs = growSeconds(seed, StationConfig.tier(data.station, "farm")) }
		notify(owner, "Planted! Come back when it glows.", "good")
		S.Data.push(owner)
		FarmService.refresh(owner)
		return
	elseif g < 1 then
		notify(owner, "Still growing (" .. math.floor(g * 100) .. "%).", "info")
		return
	end
	-- harvest (owner) or steal (raider): plant goes into the bag of whoever picked it
	local seed = (Game.Farm.seeds :: any)[entry.seed]
	local whoData = S.Data.get(who)
	if not seed or not whoData then
		return
	end
	if CargoGrid.add(whoData.backpack, S.Data.backpackRows(whoData), seed.plant, 1) == 0 then
		notify(who, "Your bag is full!", "bad")
		return
	end
	data.farm[key] = nil
	local def = Items.byId[seed.plant] :: Items.ItemDef
	if who == owner then
		notify(owner, "Harvested " .. def.name .. "! Sell it at your storage bay.", "good")
		S.Data.addXP(owner, 10 * def.tier)
	else
		notify(who, "You stole " .. owner.DisplayName .. "'s " .. def.name .. "!", "good")
		notify(owner, who.DisplayName .. " stole a " .. def.name .. " from your farm!", "bad")
		if S.Raid then
			S.Raid.noteTheft(owner, who)
		end
	end
	S.Data.push(owner)
	if who ~= owner then
		S.Data.push(who)
	end
	FarmService.refresh(owner)
end

-- (Re)builds the plot prompts for a player's station (after spawn or rebuild).
function FarmService.setup(owner: Player)
	local info = S.Station.get(owner)
	if views[owner] then
		for _, v in views[owner] do
			v.holder:Destroy()
		end
	end
	views[owner] = {}
	if not info then
		return
	end
	for i, cf in info.farmPlots do
		local holder = Instance.new("Part")
		holder.Name = "FarmPlot" .. i
		holder.Anchored = true
		holder.CanCollide = false
		holder.Transparency = 1
		holder.Size = Vector3.new(4, 1, 4)
		holder.CFrame = cf * CFrame.new(0, 1, 0)
		holder.Parent = info.model
		local pp = Instance.new("ProximityPrompt")
		pp.MaxActivationDistance = 8
		pp.RequiresLineOfSight = false
		pp.Parent = holder
		local view: PlotView = { prompt = pp, holder = holder, plant = nil, stage = -2 }
		views[owner][i] = view
		pp.Triggered:Connect(function(who: Player)
			onPlot(owner, i, who)
		end)
	end
	FarmService.refresh(owner)
end

function FarmService.refresh(owner: Player)
	local info = S.Station.get(owner)
	local data = S.Data.get(owner)
	local list = views[owner]
	if not info or not data or not list then
		return
	end
	data.farm = data.farm or {}
	for i, view in list do
		local cf = info.farmPlots[i]
		if cf then
			updatePlot(owner, i, view, data.farm[tostring(i)], cf)
		end
	end
end

-- Grown plants a raider could take right now (for raid alerts and tests).
function FarmService.grownCount(owner: Player): number
	local data = S.Data.get(owner)
	local n = 0
	if data and data.farm then
		for _, e in data.farm do
			if FarmService.growth(e) >= 1 then
				n += 1
			end
		end
	end
	return n
end

function FarmService.init(services: any)
	S = services
	Players.PlayerRemoving:Connect(function(p)
		views[p] = nil
	end)
	pcall(function()
		local acc = 0
		RunService.Heartbeat:Connect(function(dt: number)
			acc += dt
			if acc < 3 then
				return
			end
			acc = 0
			for p in views do
				pcall(FarmService.refresh, p)
			end
		end)
	end)
end

FarmService._onPlot = onPlot

return FarmService
