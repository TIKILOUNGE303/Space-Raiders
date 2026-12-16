--!strict
-- Parties (teams): up to 4 players on the same server team up.
-- Partners can't raid or shoot each other, station turrets leave them alone, they can
-- ride in each other's ships, and they see each other on the compass.
-- Every player in a party has the attribute PartyId (the same number for the whole party).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = require(Shared:WaitForChild("Remotes"))

local PartyService = {}

PartyService.MAX = 4
PartyService.INVITE_SECONDS = 120

type Party = { id: number, leader: Player, members: { Player } }
local parties: { [number]: Party } = {}
local memberOf: { [Player]: Party } = {}
local invites: { [Player]: { [Player]: number } } = {} -- invites[target][from] = time sent
local nextId = 1

local function notify(p: Player, text: string, kind: string?)
	pcall(function()
		Remotes.event("Notify"):FireClient(p, text, kind or "info")
	end)
end

local function setAttr(p: Player, id: number?)
	pcall(function()
		p:SetAttribute("PartyId", id)
	end)
end

function PartyService.same(a: Player, b: Player): boolean
	local pa = memberOf[a]
	return pa ~= nil and pa == memberOf[b]
end

function PartyService.members(p: Player): { Player }
	local party = memberOf[p]
	return if party then table.clone(party.members) else { p }
end

local function leave(p: Player)
	local party = memberOf[p]
	if not party then
		return
	end
	memberOf[p] = nil
	setAttr(p, nil)
	local i = table.find(party.members, p)
	if i then
		table.remove(party.members, i)
	end
	for _, m in party.members do
		notify(m, p.DisplayName .. " left your party.")
	end
	if #party.members <= 1 then
		-- a party of one is no party
		for _, m in party.members do
			memberOf[m] = nil
			setAttr(m, nil)
		end
		parties[party.id] = nil
	elseif party.leader == p then
		party.leader = party.members[1]
	end
end
PartyService.leave = leave

local function findPlayer(userId: any): Player?
	if type(userId) ~= "number" then
		return nil
	end
	for _, p in PartyService._players() do
		if p.UserId == userId then
			return p
		end
	end
	return nil
end

PartyService._players = function(): { Player }
	return Players:GetPlayers()
end

local function now(): number
	return os.clock()
end

local actions: { [string]: (Player, any) -> (boolean, any) } = {}

actions.invite = function(p, userId)
	local target = findPlayer(userId)
	if not target or target == p then
		return false, "That player isn't here."
	end
	if PartyService.same(p, target) then
		return false, target.DisplayName .. " is already in your party."
	end
	local party = memberOf[p]
	if party and #party.members >= PartyService.MAX then
		return false, "Your party is full (" .. PartyService.MAX .. " players)."
	end
	invites[target] = invites[target] or {}
	invites[target][p] = now()
	notify(target, p.DisplayName .. " invited you to their party! Open Party to accept.", "good")
	return true, "Invite sent to " .. target.DisplayName .. "."
end

actions.accept = function(p, userId)
	local from = findPlayer(userId)
	local sent = from and invites[p] and invites[p][from :: Player]
	if not from or not sent or now() - sent > PartyService.INVITE_SECONDS then
		return false, "That invite ran out. Ask for a new one."
	end
	invites[p][from] = nil
	local existing = memberOf[from]
	if existing and #existing.members >= PartyService.MAX then
		return false, "That party is full."
	end
	leave(p)
	local pt: Party
	if existing then
		pt = existing
	else
		pt = { id = nextId, leader = from, members = { from } }
		nextId += 1
		parties[pt.id] = pt
		memberOf[from] = pt
		setAttr(from, pt.id)
	end
	table.insert(pt.members, p)
	memberOf[p] = pt
	setAttr(p, pt.id)
	for _, m in pt.members do
		if m ~= p then
			notify(m, p.DisplayName .. " joined your party!", "good")
		end
	end
	return true, "You joined " .. from.DisplayName .. "'s party!"
end

actions.decline = function(p, userId)
	local from = findPlayer(userId)
	if from and invites[p] then
		invites[p][from] = nil
	end
	return true, "Invite declined."
end

actions.leave = function(p)
	if not memberOf[p] then
		return false, "You're not in a party."
	end
	leave(p)
	return true, "You left the party."
end

actions.kick = function(p, userId)
	local party = memberOf[p]
	local target = findPlayer(userId)
	if not party or party.leader ~= p or not target or memberOf[target] ~= party or target == p then
		return false, "Only the party leader can remove players."
	end
	leave(target)
	notify(target, "You were removed from the party.", "bad")
	return true, target.DisplayName .. " was removed."
end

-- What the party window shows: members, leader, invites waiting for you.
actions.state = function(p)
	local party = memberOf[p]
	local members, inv = {}, {}
	if party then
		for _, m in party.members do
			table.insert(members, { userId = m.UserId, name = m.DisplayName, leader = m == party.leader })
		end
	end
	local mine: { [Player]: number } = invites[p] or {}
	for from, t in mine do
		if now() - t <= PartyService.INVITE_SECONDS and from.Parent then
			table.insert(inv, { userId = from.UserId, name = from.DisplayName })
		end
	end
	return true, { members = members, invites = inv, max = PartyService.MAX }
end

function PartyService.init(_services: any)
	-- Squad mates far away can be streamed out on your device, so their spot is shared as an
	-- attribute (Ryan, Dec 16: friends must show on the compass out to 2k+).
	task.spawn(function()
		while true do
			task.wait(0.5)
			for _, p in Players:GetPlayers() do
				if p:GetAttribute("PartyId") ~= nil then
					local hrp = p.Character and p.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
					if hrp then
						p:SetAttribute("WorldPos", hrp.Position)
					end
				end
			end
		end
	end)
	pcall(function()
		Remotes.func("PartyAction").OnServerInvoke = function(player: Player, action: any, a: any)
			if type(action) ~= "string" or not actions[action] then
				return false, "Bad request"
			end
			return actions[action](player, a)
		end
	end)
	Players.PlayerRemoving:Connect(function(p)
		leave(p)
		invites[p] = nil
		for _, list in invites do
			list[p] = nil
		end
	end)
end

PartyService._actions = actions

return PartyService
