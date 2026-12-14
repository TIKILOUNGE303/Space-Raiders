--!strict
-- Raiding: sneak onto another player's station or parked ship and steal what isn't locked
-- away. What can be stolen:
--   * fully grown farm plants (FarmService asks canSteal)
--   * a found part being researched on their workbench
--   * one stack at a time from a parked ship's hold (safe slots never)
--   * placeable storage crates around their station (CrateService)
-- The vault and safe slots can never be stolen (the Storage Bay can). Stations are only raidable while their owner
-- is online, never by party members, and not for new players.
-- After the first theft the raiders get a short window, then the station gets a shield.
-- If you die, the things in your bag (not the safe slot) drop where you fell.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")
local Game = require(Config:WaitForChild("Game"))
local Items = require(Config:WaitForChild("Items"))
local Parts = require(Config:WaitForChild("Parts"))
local CargoGrid = require(Shared:WaitForChild("CargoGrid"))
local Remotes = require(Shared:WaitForChild("Remotes"))

local RaidService = {}
local S: any

type RaidState = { start: number?, shieldUntil: number? }
local state: { [Player]: RaidState } = {}

-- New players are protected. In Studio this is off, so a 2-player local test can raid.
local function newbieLevel(): number
	local studio = false
	pcall(function()
		studio = game:GetService("RunService"):IsStudio()
	end)
	return if studio then 1 else Game.Raid.newbieLevel
end

local function notify(player: Player, text: string, kind: string?)
	pcall(function()
		Remotes.event("Notify"):FireClient(player, text, kind)
	end)
end

local function now(): number
	return os.clock()
end

-- Is `owner`'s station protected right now? Returns protected, reason.
function RaidService.protected(owner: Player): (boolean, string?)
	local st = state[owner]
	if not st then
		return false, nil
	end
	local t = now()
	if st.shieldUntil and t < st.shieldUntil then
		if st.start and t < st.start + Game.Raid.windowSeconds then
			return false, nil -- raid window still open
		end
		return true, "shield"
	end
	if st.shieldUntil and t >= st.shieldUntil then
		state[owner] = nil
	end
	return false, nil
end

-- Seconds of shield left (0 if none) - for the HUD.
function RaidService.shieldLeft(owner: Player): number
	local st = state[owner]
	if not st or not st.shieldUntil then
		return 0
	end
	local protected = RaidService.protected(owner)
	return if protected then math.max(0, st.shieldUntil - now()) else 0
end

function RaidService.canSteal(owner: Player, thief: Player): boolean
	if owner == thief then
		return false
	end
	if S.Party and S.Party.same(owner, thief) then
		return false
	end
	local od, td = S.Data.get(owner), S.Data.get(thief)
	if not od or not td then
		return false
	end
	if od.level < newbieLevel() or td.level < newbieLevel() then
		return false
	end
	return not RaidService.protected(owner)
end

-- Can these two players hurt each other on foot? (not partners, neither still new)
function RaidService.canFight(a: Player, b: Player): boolean
	if a == b or (S.Party and S.Party.same(a, b)) then
		return false
	end
	local ad, bd = S.Data.get(a), S.Data.get(b)
	if not ad or not bd then
		return false
	end
	return ad.level >= newbieLevel() and bd.level >= newbieLevel()
end

-- Why a theft was refused, in plain words.
local function refuseReason(owner: Player, thief: Player): string
	if S.Party and S.Party.same(owner, thief) then
		return "You're in the same party."
	end
	local od, td = S.Data.get(owner), S.Data.get(thief)
	if od and od.level < newbieLevel() then
		return owner.DisplayName .. " is new here (protected until level " .. newbieLevel() .. ")."
	end
	if td and td.level < newbieLevel() then
		return "Reach level " .. newbieLevel() .. " to start raiding."
	end
	return owner.DisplayName .. "'s station is shielded right now."
end

-- Call after every successful theft: starts the raid window and alerts the owner.
function RaidService.noteTheft(owner: Player, thief: Player)
	local st = state[owner]
	if not st or not st.start then
		local t = now()
		state[owner] = { start = t, shieldUntil = t + Game.Raid.windowSeconds + Game.Raid.shieldMinutes * 60 }
		notify(owner, "RAID! " .. thief.DisplayName .. " is stealing from you! Your turrets are firing. Shield in " .. Game.Raid.windowSeconds .. " s.", "bad")
		pcall(S.Data.addXP, thief, 25)
	end
end

----------------------------------------------------------------------------------------
-- Theft spots
----------------------------------------------------------------------------------------

-- Steal the first found part on the owner's research bench.
local function stealResearch(owner: Player, thief: Player)
	local od, td = S.Data.get(owner), S.Data.get(thief)
	if not od or not td then
		return
	end
	if not RaidService.canSteal(owner, thief) then
		notify(thief, refuseReason(owner, thief), "bad")
		return
	end
	local r = od.research and od.research[1]
	local part = r and Parts.byId[r.part]
	if not part then
		notify(thief, "Nothing on the bench.", "info")
		return
	end
	if CargoGrid.add(td.backpack, S.Data.backpackRows(td), Items.partItemId(part.tier), 1, part.id) == 0 then
		notify(thief, "Your bag is full!", "bad")
		return
	end
	table.remove(od.research, 1)
	notify(thief, "You stole a " .. part.name .. " off the workbench!", "good")
	notify(owner, thief.DisplayName .. " stole the " .. part.name .. " you were researching!", "bad")
	RaidService.noteTheft(owner, thief)
	S.Data.push(owner)
	S.Data.push(thief)
end

-- Steal one random stack from a parked ship's hold (never safe slots).
function RaidService.stealFromShip(owner: Player, thief: Player)
	local od, td = S.Data.get(owner), S.Data.get(thief)
	if not od or not td then
		return
	end
	if not RaidService.canSteal(owner, thief) then
		notify(thief, refuseReason(owner, thief), "bad")
		return
	end
	local items = od.cargo.items
	if #items == 0 then
		notify(thief, "The hold is empty.", "info")
		return
	end
	local i = math.random(1, #items)
	local e = items[i]
	local added = CargoGrid.add(td.backpack, S.Data.backpackRows(td), e.id, e.n, e.data)
	if added == 0 then
		notify(thief, "Your bag is full!", "bad")
		return
	end
	e.n -= added
	if e.n <= 0 then
		table.remove(items, i)
	end
	local def = Items.byId[e.id]
	local name = if def then def.name else e.id
	notify(thief, "Stole " .. added .. " " .. name .. " from " .. owner.DisplayName .. "'s ship!", "good")
	notify(owner, thief.DisplayName .. " is looting your parked ship!", "bad")
	RaidService.noteTheft(owner, thief)
	S.Data.push(owner)
	S.Data.push(thief)
	pcall(S.Ship.updateStats, owner)
end

-- Steal one random stack from a station's Storage Bay (Ryan, Dec 14: the bay holds lots but
-- isn't safe; the small vault is).
function RaidService.stealFromBay(owner: Player, thief: Player)
	local od, td = S.Data.get(owner), S.Data.get(thief)
	if not od or not td or not od.bay then
		return
	end
	if not RaidService.canSteal(owner, thief) then
		notify(thief, refuseReason(owner, thief), "bad")
		return
	end
	local items = od.bay.items
	if #items == 0 then
		notify(thief, "The Storage Bay is empty.", "info")
		return
	end
	local i = math.random(1, #items)
	local e = items[i]
	local added = CargoGrid.add(td.backpack, S.Data.backpackRows(td), e.id, e.n, e.data)
	if added == 0 then
		notify(thief, "Your bag is full!", "bad")
		return
	end
	e.n -= added
	if e.n <= 0 then
		table.remove(items, i)
	end
	local def = Items.byId[e.id]
	local name = if def then def.name else e.id
	notify(thief, "Stole " .. added .. " " .. name .. " from " .. owner.DisplayName .. "'s Storage Bay!", "good")
	notify(owner, thief.DisplayName .. " is looting your Storage Bay!", "bad")
	RaidService.noteTheft(owner, thief)
	S.Data.push(owner)
	S.Data.push(thief)
end

-- Adds the raid prompts: "Steal Research" at the workshop, "Loot Storage" at the storage bay.
function RaidService.setup(owner: Player)
	local info = S.Station.get(owner)
	if info and info.storageTerminal then
		local sp = Instance.new("ProximityPrompt")
		sp.Name = "LootStorage"
		sp.ActionText = "Loot Storage"
		sp.ObjectText = owner.DisplayName .. "'s Storage Bay"
		sp.HoldDuration = 2
		sp.MaxActivationDistance = 10
		sp.RequiresLineOfSight = false
		sp.KeyboardKeyCode = Enum.KeyCode.R
		sp.UIOffset = Vector2.new(0, 60)
		sp:SetAttribute("RaidOwner", owner.UserId)
		sp.Parent = info.storageTerminal
		sp.Triggered:Connect(function(who: Player)
			if who ~= owner then
				RaidService.stealFromBay(owner, who)
			end
		end)
	end
	if not info or not info.workshopTerminal then
		return
	end
	local term = info.workshopTerminal :: BasePart
	local pp = Instance.new("ProximityPrompt")
	pp.Name = "StealResearch"
	pp.ActionText = "Steal Research"
	pp.ObjectText = owner.DisplayName .. "'s Workbench"
	pp.HoldDuration = 2.5
	pp.MaxActivationDistance = 10
	pp.RequiresLineOfSight = false
	pp.KeyboardKeyCode = Enum.KeyCode.R
	pp.UIOffset = Vector2.new(0, 60)
	pp:SetAttribute("RaidOwner", owner.UserId)
	pp.Parent = term
	pp.Triggered:Connect(function(who: Player)
		if who ~= owner then
			stealResearch(owner, who)
		end
	end)
end

-- If you die, your bag (except the safe slot) drops where you fell.
function RaidService.onDied(player: Player, position: Vector3)
	local data = S.Data.get(player)
	if not data or #data.backpack.items == 0 then
		return
	end
	local drops = {}
	for _, e in data.backpack.items do
		table.insert(drops, { id = e.id, n = e.n, data = e.data })
	end
	data.backpack.items = {}
	for c = 1, math.ceil(#drops / 4) do
		local chunk = {}
		for i = (c - 1) * 4 + 1, math.min(#drops, c * 4) do
			table.insert(chunk, drops[i])
		end
		pcall(S.Loot.drop, position + Vector3.new((c - 1) * 4, 1, 0), chunk)
	end
	notify(player, "You were knocked out and dropped your bag! Your safe slot was kept.", "bad")
	S.Data.push(player)
end

function RaidService.init(services: any)
	S = services
	Players.PlayerRemoving:Connect(function(p)
		state[p] = nil
	end)
end

-- For tests.
RaidService._state = state

return RaidService
