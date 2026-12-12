--!strict
-- Placeable storage crates on your station deck: buy them with coins (Station Upgrades),
-- open the Bag window next to one to move things in and out. Raiders can break them open
-- (hold the prompt; bigger crates and locks take longer, an alarm warns you).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")
local StationConfig = require(Config:WaitForChild("Station"))
local CargoGrid = require(Shared:WaitForChild("CargoGrid"))
local Util = require(Shared:WaitForChild("Util"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local WorldArt = require(Shared:WaitForChild("WorldArt"))

local CrateService = {}
local S: any

local REACH = 12
local built: { [Player]: { BasePart } } = {}

local function notify(player: Player, text: string, kind: string?)
	pcall(function()
		Remotes.event("Notify"):FireClient(player, text, kind)
	end)
end

function CrateService.rows(c: any): number
	local def = (StationConfig.CRATES :: any)[c.size]
	return if def then def.rows else 2
end

-- Index of the owner's crate they're standing next to, or nil.
function CrateService.nearOwnCrate(player: Player): number?
	local list = built[player]
	local hrp = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not list or not hrp then
		return nil
	end
	local best, bestD = nil, REACH
	for i, box in list do
		local d = (box.Position - hrp.Position).Magnitude
		if d < bestD then
			best, bestD = i, d
		end
	end
	return best
end

local function openTime(c: any): number
	local def = (StationConfig.CRATES :: any)[c.size]
	return (if def then def.open else 5) + (if c.lock then StationConfig.CRATE_LOCK_SECONDS else 0)
end

-- A raider broke a crate open: everything that fits goes into their bag.
local function breakOpen(owner: Player, index: number, thief: Player)
	local od, td = S.Data.get(owner), S.Data.get(thief)
	local c = od and od.crates and od.crates[index]
	if not c or not td then
		return
	end
	if not S.Raid.canSteal(owner, thief) then
		notify(thief, owner.DisplayName .. "'s crates are protected right now.", "bad")
		return
	end
	if #c.hold.items == 0 then
		notify(thief, "It's empty!", "info")
		return
	end
	local taken = 0
	local keep = {}
	for _, e in c.hold.items do
		local added = CargoGrid.add(td.backpack, S.Data.backpackRows(td), e.id, e.n, e.data)
		taken += added
		if added < e.n then
			e.n -= added
			table.insert(keep, e)
		end
	end
	c.hold.items = keep
	if taken == 0 then
		notify(thief, "Your bag is full!", "bad")
		return
	end
	notify(thief, "You cracked " .. owner.DisplayName .. "'s crate and grabbed " .. taken .. " items!", "good")
	notify(owner, thief.DisplayName .. " broke into your storage crate!", "bad")
	S.Raid.noteTheft(owner, thief)
	S.Data.push(owner)
	S.Data.push(thief)
end

-- Builds the crate models on the deck (after the station is built or rebuilt).
function CrateService.setup(owner: Player)
	local info = S.Station.get(owner)
	local data = S.Data.get(owner)
	built[owner] = {}
	if not info or not data then
		return
	end
	data.crates = data.crates or {}
	local st = data.station
	local accent = Util.color(st.accent, "#E8EEF5")
	local light = Util.color(st.light, "#3DE0FF")
	for i, c in data.crates do
		local spot = StationConfig.CRATE_SPOTS[c.spot or i] or { i * 40, 27 }
		local angle, dist = spot[1], spot[2]
		local def = (StationConfig.CRATES :: any)[c.size] or StationConfig.CRATES.S
		local scale = if c.size == "L" then 1.5 elseif c.size == "M" then 1.2 else 1
		local cf = info.cframe * CFrame.Angles(0, -math.rad(angle), 0) * CFrame.new(0, 0, -dist) * CFrame.new(0, 1.4 * scale, 0)
		local m = Instance.new("Model")
		m.Name = "StorageCrate"
		m:SetAttribute("OwnerId", owner.UserId)
		m:SetAttribute("CrateIndex", i)
		local box = Instance.new("Part")
		box.Name = "Box"
		box.Anchored = true
		box.Size = Vector3.new(3.4, 2.8, 3.4) * scale
		box.CFrame = cf
		box.Color = Color3.fromRGB(80, 86, 96)
		box.Material = Enum.Material.DiamondPlate
		box.Parent = m
		local band = Instance.new("Part")
		band.Anchored = true
		band.CanCollide = false
		band.Size = Vector3.new(3.6, 0.4, 3.6) * scale
		band.CFrame = cf * CFrame.new(0, 0.6 * scale, 0)
		band.Color = accent
		band.Material = Enum.Material.SmoothPlastic
		band.Parent = m
		local glow = Instance.new("Part")
		glow.Anchored = true
		glow.CanCollide = false
		glow.Size = Vector3.new(1.2, 0.5, 0.1) * scale
		glow.CFrame = cf * CFrame.new(0, 0, -1.72 * scale)
		glow.Color = if c.lock then Color3.fromRGB(255, 80, 80) else light
		glow.Material = Enum.Material.Neon
		glow.Parent = m
		if c.alarm then
			local siren = Instance.new("Part")
			siren.Anchored = true
			siren.CanCollide = false
			siren.Shape = Enum.PartType.Ball
			siren.Size = Vector3.new(0.7, 0.7, 0.7)
			siren.CFrame = cf * CFrame.new(0, 1.5 * scale, 0)
			siren.Color = Color3.fromRGB(255, 160, 40)
			siren.Material = Enum.Material.Neon
			siren.Parent = m
		end
		do
			local hide: { BasePart } = { box, band }
			if c.alarm then
				-- keep the built-in siren light; the imported crate goes under it
			end
			pcall(WorldArt.skin, m, "StorageCrate_" .. (c.size or "S"), cf, box.Size * 1.05, hide, glow.Color)
		end
		-- raiders: hold to break it open
		local pp = Instance.new("ProximityPrompt")
		pp.Name = "BreakCrate"
		pp.ActionText = "Break Open"
		pp.ObjectText = owner.DisplayName .. "'s " .. def.name .. (if c.lock then " (locked)" else "")
		pp.HoldDuration = openTime(c)
		pp.MaxActivationDistance = 9
		pp.RequiresLineOfSight = false
		pp.KeyboardKeyCode = Enum.KeyCode.R
		pp:SetAttribute("RaidOwner", owner.UserId)
		pp.Parent = box
		pp.Triggered:Connect(function(who: Player)
			if who ~= owner then
				breakOpen(owner, i, who)
			end
		end)
		pp.PromptButtonHoldBegan:Connect(function(who: Player)
			local cur = S.Data.get(owner)
			local cc = cur and cur.crates and cur.crates[i]
			if who ~= owner and cc and cc.alarm then
				notify(owner, "ALARM! " .. who.DisplayName .. " is breaking into your crate!", "bad")
			end
		end)
		-- owner: open the Bag window here
		local op = Instance.new("ProximityPrompt")
		op.Name = "OpenCrate"
		op.ActionText = "Open Crate"
		op.ObjectText = def.name
		op.MaxActivationDistance = 9
		op.RequiresLineOfSight = false
		op:SetAttribute("Action", "OpenCrate")
		op:SetAttribute("OwnerId", owner.UserId)
		op.Parent = box
		m.Parent = info.model
		table.insert(built[owner], box)
	end
end

local actions: { [string]: (Player, any, any) -> (boolean, string) } = {}

actions.buy = function(player, data, size)
	local def = (StationConfig.CRATES :: any)[size]
	if not def then
		return false, "Bad request"
	end
	data.crates = data.crates or {}
	if #data.crates >= StationConfig.crateCap(data.station) then
		return false, "Crate limit reached. Upgrade the Command Center for more."
	end
	if data.coins < def.cost then
		return false, "Not enough coins (" .. def.cost .. " needed)."
	end
	data.coins -= def.cost
	table.insert(data.crates, { size = size, lock = false, alarm = false, hold = CargoGrid.new(0) })
	return true, def.name .. " placed on your deck!"
end

actions.lock = function(player, data, index)
	local c = type(index) == "number" and data.crates and data.crates[index]
	if not c then
		return false, "No such crate"
	end
	if c.lock then
		return false, "Already locked."
	end
	if data.coins < StationConfig.CRATE_LOCK_COST then
		return false, "Not enough coins."
	end
	data.coins -= StationConfig.CRATE_LOCK_COST
	c.lock = true
	return true, "Lock fitted: raiders need " .. StationConfig.CRATE_LOCK_SECONDS .. " s longer."
end

actions.alarm = function(player, data, index)
	local c = type(index) == "number" and data.crates and data.crates[index]
	if not c then
		return false, "No such crate"
	end
	if c.alarm then
		return false, "Already has an alarm."
	end
	if data.coins < StationConfig.CRATE_ALARM_COST then
		return false, "Not enough coins."
	end
	data.coins -= StationConfig.CRATE_ALARM_COST
	c.alarm = true
	return true, "Alarm fitted: you'll be warned when someone tries to open it."
end

-- Move a crate to the next free spot around the deck.
actions.move = function(_player, data, index)
	local c = type(index) == "number" and data.crates and data.crates[index]
	if not c then
		return false, "No such crate"
	end
	local used: { [number]: boolean } = {}
	for i, other in data.crates do
		if other ~= c then
			used[other.spot or i] = true
		end
	end
	local n = #StationConfig.CRATE_SPOTS
	local cur = c.spot or index
	for step = 1, n do
		local spot = ((cur - 1 + step) % n) + 1
		if not used[spot] then
			c.spot = spot
			return true, "Crate moved."
		end
	end
	return false, "No free spot."
end

function CrateService.init(services: any)
	S = services
	Remotes.func("CrateAction").OnServerInvoke = function(player: Player, action: any, arg: any)
		local data = S.Data.get(player)
		if not data or type(action) ~= "string" or not actions[action] then
			return false, "Bad request"
		end
		local ok, msg = actions[action](player, data, arg)
		if ok then
			S.Station.rebuild(player)
			S.Data.push(player)
		end
		return ok, msg
	end
	Players.PlayerRemoving:Connect(function(p)
		built[p] = nil
	end)
end

CrateService._actions = actions
CrateService._breakOpen = breakOpen

return CrateService
