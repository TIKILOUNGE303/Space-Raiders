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

-- Built-in plant looks, matched to the loot icons (Ryan, Dec 12). Stage 1 = seedling,
-- 2 = young plant, 3 = budding, 4 = ripe (glows).
local STEM = Color3.fromRGB(38, 140, 110)
local LEAF = Color3.fromRGB(120, 205, 120)

local function piece(m: Model, class: string, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material?, shape: Enum.PartType?): BasePart
	local p = Instance.new(class) :: BasePart
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	if shape and p:IsA("Part") then
		(p :: Part).Shape = shape
	end
	p.Parent = m
	return p
end

-- a curvy stem of `n` short segments that sways side to side; returns the top
local function curvyStem(m: Model, cf: CFrame, height: number, n: number, thick: number): CFrame
	local at = cf
	local seg = height / n
	for i = 1, n do
		local lean = math.sin(i * 1.3) * 0.35
		local nextAt = at * CFrame.new(0, seg, 0) * CFrame.Angles(0, 0, lean * 0.5)
		piece(m, "Part", Vector3.new(thick, seg + 0.1, thick), at * CFrame.new(0, seg / 2, 0) * CFrame.Angles(0, 0, lean * 0.25), STEM, Enum.Material.SmoothPlastic)
		at = nextAt
	end
	return at
end

local function leafPair(m: Model, at: CFrame, size: number, turn: number)
	for _, side in { -1, 1 } do
		piece(m, "WedgePart", Vector3.new(0.12, size * 0.35, size), at * CFrame.Angles(0, turn + (side > 0 and math.pi or 0), 0) * CFrame.new(0, 0, -size / 2) * CFrame.Angles(math.rad(-25), 0, 0), LEAF)
	end
end

local function starFlower(m: Model, at: CFrame, size: number, open: boolean)
	local pink, gold = Color3.fromRGB(255, 120, 190), Color3.fromRGB(230, 170, 60)
	if not open then
		piece(m, "Part", Vector3.one * size * 0.55, at, pink, Enum.Material.SmoothPlastic, Enum.PartType.Ball)
		return
	end
	for k = 0, 4 do
		piece(m, "WedgePart", Vector3.new(0.12, size * 0.5, size * 0.7), at * CFrame.Angles(0, k * math.pi * 2 / 5, 0) * CFrame.new(0, 0, -size * 0.38) * CFrame.Angles(math.rad(-80), 0, 0), pink, Enum.Material.Neon)
	end
	piece(m, "Part", Vector3.new(size * 0.35, size * 0.15, size * 0.35), at * CFrame.new(0, 0.05, 0), gold, Enum.Material.SmoothPlastic, Enum.PartType.Cylinder).CFrame = at * CFrame.new(0, 0.05, 0) * CFrame.Angles(0, 0, math.pi / 2)
end

local LOOKS: { [string]: (Model, CFrame, number) -> () } = {
	-- stacked round mint pads, more layers as it grows
	glowmoss = function(m, cf, stage)
		local mint = { Color3.fromRGB(140, 230, 190), Color3.fromRGB(95, 200, 160) }
		local layers = ({ 1, 3, 5, 7 })[stage]
		for i = 1, layers do
			local w = (2.2 - math.abs(i - layers / 2) * 0.18) * (0.55 + stage * 0.12)
			for k = 0, 2 do
				local off = CFrame.Angles(0, k * 2.1 + i, 0) * CFrame.new(w * 0.22, 0, 0)
				piece(m, "Part", Vector3.new(0.35, w * 0.8, w * 0.8), cf * CFrame.new(0, 0.3 + i * 0.55, 0) * off * CFrame.Angles(0, 0, math.pi / 2), mint[(i + k) % 2 + 1], if stage == 4 then Enum.Material.Neon else Enum.Material.SmoothPlastic, Enum.PartType.Cylinder)
			end
		end
	end,
	-- curvy teal stem, leaves, pink star flowers with a gold centre
	starbloom = function(m, cf, stage)
		local h = ({ 0.8, 2.4, 3.6, 4.4 })[stage]
		local top = curvyStem(m, cf, h, stage + 1, 0.3)
		for i = 1, stage do
			leafPair(m, cf * CFrame.new(0, h * i / (stage + 1), 0), 0.6 + stage * 0.3, i * 1.2)
		end
		if stage >= 3 then
			starFlower(m, top * CFrame.new(0, 0.3, 0), 1.2 + (stage - 3) * 0.8, stage == 4)
		end
		if stage == 4 then
			starFlower(m, cf * CFrame.new(0.9, h * 0.6, 0.3), 0.8, true)
			starFlower(m, cf * CFrame.new(-0.8, h * 0.45, -0.4), 0.7, true)
		end
	end,
	-- twisting stem with leaves and hanging blue-purple peppers
	voidpepper = function(m, cf, stage)
		local h = ({ 0.8, 2.6, 3.8, 4.6 })[stage]
		curvyStem(m, cf, h, stage + 2, 0.3)
		for i = 1, stage + 1 do
			leafPair(m, cf * CFrame.new(0, h * i / (stage + 2), 0), 0.5 + stage * 0.25, i * 1.7)
		end
		if stage >= 3 then
			local pod = if stage == 4 then Color3.fromRGB(95, 95, 235) else Color3.fromRGB(110, 190, 110)
			for i = 1, (if stage == 4 then 5 else 3) do
				local y = h * (0.3 + i * 0.13)
				local side = CFrame.Angles(0, i * 2.4, 0) * CFrame.new(0.75, 0, 0)
				local pc = cf * CFrame.new(0, y, 0) * side
				piece(m, "Part", Vector3.new(0.6, 1.1, 0.6), pc * CFrame.new(0, -0.45, 0), pod, if stage == 4 then Enum.Material.Neon else Enum.Material.SmoothPlastic, Enum.PartType.Ball)
				piece(m, "Part", Vector3.new(0.35, 0.2, 0.35), pc * CFrame.new(0, 0.1, 0), STEM)
			end
		end
	end,
}

local function plantModel(seedId: string, cf: CFrame, g: number): Model
	local base = string.gsub(seedId, "^seed_", "")
	local stageN = if g >= 1 then 4 elseif g >= 0.5 then 3 elseif g >= 0.15 then 2 else 1
	-- imported crop model for this stage (Crop_Glowmoss_S1..S4, see docs/WORLD_ART.md);
	-- the older Plant_* models didn't match the icons, so they aren't used any more
	local art = WorldArt.clone("Crop_" .. string.upper(base:sub(1, 1)) .. base:sub(2) .. "_S" .. stageN)
	if art and art.PrimaryPart then
		art:PivotTo(cf * CFrame.new(0, art.PrimaryPart.Size.Y / 2, 0))
		art.Name = "Plant"
		return art
	end
	local m = Instance.new("Model")
	m.Name = "Plant"
	local look = LOOKS[base]
	if look then
		look(m, cf, stageN)
	else
		curvyStem(m, cf, 1 + stageN, stageN + 1, 0.3)
	end
	if stageN == 4 then
		-- ripe: a soft glow so it's easy to see it's ready
		local seed = (Game.Farm.seeds :: any)[seedId]
		local plantDef = seed and Items.byId[seed.plant]
		local glow = piece(m, "Part", Vector3.new(0.2, 0.2, 0.2), cf * CFrame.new(0, 2, 0), Color3.new(1, 1, 1))
		glow.Transparency = 1
		local l = Instance.new("PointLight")
		l.Color = if plantDef then Util.color(plantDef.color) else Color3.fromRGB(90, 255, 180)
		l.Range = 8
		l.Parent = glow
	end
	return m
end

-- Refresh one plot's look and prompt text.
local function updatePlot(owner: Player, i: number, view: PlotView, entry: any, plotCF: CFrame)
	local g = FarmService.growth(entry)
	local stage = if not entry then -1 elseif g >= 1 then 4 elseif g >= 0.5 then 3 elseif g >= 0.15 then 2 else 1
	if stage ~= view.stage then
		view.stage = stage
		if view.plant then
			view.plant:Destroy()
			view.plant = nil
		end
		if entry then
			local m = plantModel(entry.seed, plotCF, g)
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

-- Seed kinds you have (bag, Storage Bay, vault): { id -> count }.
local function seedKinds(data: any): { [string]: number }
	local out: { [string]: number } = {}
	local seen: { [any]: boolean } = {}
	for _, hold in { data.backpack, data.bay, data.vault } do
		if hold and not seen[hold] then
			seen[hold] = true
			for _, e in hold.items do
				if (Game.Farm.seeds :: any)[e.id] then
					out[e.id] = (out[e.id] or 0) + e.n
				end
			end
		end
	end
	return out
end

-- Take a seed (of kind `want`, or any) from the bag, then storage.
local function takeSeed(data: any, want: string?): string?
	for _, hold in { data.backpack, data.bay or data.vault, data.vault } do
		for i, e in hold.items do
			if (Game.Farm.seeds :: any)[e.id] and (want == nil or e.id == want) then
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

-- Plant seed kind `seedId` in your empty plot `i`.
function FarmService.plant(owner: Player, i: number, seedId: string): (boolean, string)
	local data = S.Data.get(owner)
	if not data then
		return false, "Still loading..."
	end
	data.farm = data.farm or {}
	local key = tostring(i)
	if data.farm[key] then
		return false, "Something is already growing there."
	end
	local seed = takeSeed(data, seedId)
	if not seed then
		return false, "You don't have that seed any more."
	end
	data.farm[key] = { seed = seed, planted = os.time(), secs = growSeconds(seed, StationConfig.tier(data.station, "farm")) }
	notify(owner, "Planted! Come back when it glows.", "good")
	S.Data.push(owner)
	FarmService.refresh(owner)
	return true, "Planted!"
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
		-- more than one kind of seed: let the player pick (Ryan, Dec 15)
		local kinds = seedKinds(data)
		local list = {}
		for id, n in kinds do
			table.insert(list, { id = id, n = n })
		end
		if #list == 0 then
			notify(owner, "You need seeds (from loot crates) in your bag or storage.", "bad")
			return
		end
		if #list > 1 then
			table.sort(list, function(a, b)
				return a.id < b.id
			end)
			pcall(function()
				Remotes.event("OpenUI"):FireClient(owner, "seeds", { plot = i, kinds = list })
			end)
			return
		end
		FarmService.plant(owner, i, list[1].id)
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

-- Wild gardens in cities (Ryan, Dec 13): small 2x2 plots where alien plants grow on their own.
-- Anyone on foot can pick a ripe plant (into the bag, sometimes with a seed); a new sprout
-- starts right away. Plants regrow in Game.Farm.wildMinutes.
type WildCell = { seed: string, planted: number, secs: number, holder: Model, plant: Model?, stage: number, prompt: ProximityPrompt, cf: CFrame }
local wildCells: { WildCell } = {}
local WILD_SEEDS = { "seed_glowmoss", "seed_glowmoss", "seed_glowmoss", "seed_starbloom", "seed_starbloom", "seed_voidpepper" }
local wildRng = Random.new()

local function wildSecs(): number
	local m = Game.Farm.wildMinutes or { 8, 14 }
	return wildRng:NextNumber(m[1], m[2]) * 60
end

local function wildGrowth(c: WildCell): number
	return math.clamp((os.time() - c.planted) / c.secs, 0, 1)
end

local function wildRefresh(c: WildCell)
	local g = wildGrowth(c)
	local stage = if g >= 1 then 4 elseif g >= 0.5 then 3 elseif g >= 0.15 then 2 else 1
	if stage ~= c.stage then
		c.stage = stage
		if c.plant then
			c.plant:Destroy()
		end
		local ok, m = pcall(plantModel, c.seed, c.cf, g)
		if ok and m then
			m.Parent = c.holder
			c.plant = m
		end
	end
	local def = Items.byId[((Game.Farm.seeds :: any)[c.seed] or {}).plant or ""]
	if g >= 1 then
		c.prompt.ActionText = "Pick"
		c.prompt.ObjectText = "Wild " .. (if def then def.name else "plant")
		c.prompt.Enabled = true
	else
		c.prompt.Enabled = false
	end
end

local function wildPick(c: WildCell, who: Player)
	if wildGrowth(c) < 1 or not S then
		return
	end
	local data = S.Data.get(who)
	local seed = (Game.Farm.seeds :: any)[c.seed]
	if not data or not seed then
		return
	end
	if CargoGrid.add(data.backpack, S.Data.backpackRows(data), seed.plant, 1) == 0 then
		notify(who, "Your bag is full!", "bad")
		return
	end
	local def = Items.byId[seed.plant] :: Items.ItemDef
	local extra = ""
	if wildRng:NextNumber() < (Game.Farm.wildSeedChance or 0.4) and CargoGrid.add(data.backpack, S.Data.backpackRows(data), c.seed, 1) > 0 then
		extra = " and a seed"
	end
	notify(who, "Picked a " .. def.name .. extra .. "!", "good")
	S.Data.push(who)
	c.seed = WILD_SEEDS[wildRng:NextInteger(1, #WILD_SEEDS)]
	c.planted = os.time()
	c.secs = wildSecs()
	c.stage = -1
	wildRefresh(c)
end

-- A 2x2 garden plot at `cf` (ground level, centre), about 10 x 10 studs. Some plants start ripe.
function FarmService.wildPlot(parent: Instance, cf: CFrame)
	local m = Instance.new("Model")
	m.Name = "WildGarden"
	m.Parent = parent
	piece(m, "Part", Vector3.new(10.4, 0.8, 10.4), cf * CFrame.new(0, 0.2, 0), Color3.fromRGB(70, 56, 44), Enum.Material.Wood)
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			local ccf = cf * CFrame.new(sx * 2.5, 0.65, sz * 2.5)
			local soil = piece(m, "Part", Vector3.new(4.4, 0.3, 4.4), ccf, Color3.fromRGB(58, 40, 30), Enum.Material.Ground)
			local att = Instance.new("Attachment")
			att.Position = Vector3.new(0, 1.5, 0)
			att.Parent = soil
			local pp = Instance.new("ProximityPrompt")
			pp.RequiresLineOfSight = false
			pp.MaxActivationDistance = 8
			pp.HoldDuration = 0.5
			pp:SetAttribute("OnFoot", true)
			pp.Parent = att
			local holder = Instance.new("Model")
			holder.Name = "Cell"
			holder.Parent = m
			local secs = wildSecs()
			local c: WildCell = {
				seed = WILD_SEEDS[wildRng:NextInteger(1, #WILD_SEEDS)],
				planted = os.time() - math.floor(secs * wildRng:NextNumber(0, 1.3)),
				secs = secs,
				holder = holder,
				plant = nil,
				stage = -1,
				prompt = pp,
				cf = ccf * CFrame.new(0, 0.15, 0),
			}
			pp.Triggered:Connect(function(who: Player)
				pcall(wildPick, c, who)
			end)
			table.insert(wildCells, c)
			wildRefresh(c)
		end
	end
	return m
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
	task.spawn(function()
		while true do
			task.wait(5)
			for _, c in wildCells do
				pcall(wildRefresh, c)
			end
		end
	end)
	S = services
	Players.PlayerRemoving:Connect(function(p)
		views[p] = nil
	end)
	-- the seed picker's answer: only your own plot, and only while you stand near it
	Remotes.func("PlantSeed").OnServerInvoke = function(player: Player, plot: any, seedId: any)
		if type(plot) ~= "number" or type(seedId) ~= "string" then
			return false, "Pick a seed."
		end
		local info = S.Station.get(player)
		local cf = info and info.farmPlots and info.farmPlots[plot]
		local char = player.Character
		local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
		if not cf or not hrp or (hrp.Position - cf.Position).Magnitude > 20 then
			return false, "Walk up to the plot first."
		end
		return FarmService.plant(player, plot, seedId)
	end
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
