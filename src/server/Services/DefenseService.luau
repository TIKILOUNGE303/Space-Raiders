--!strict
-- Automatic base defense: station turrets (Defense module) shoot raiders on foot near the
-- station and enemy ships that come close. They never shoot the owner, party members,
-- or players while the station isn't being raided... except ships that attack it.
-- Raiders on foot are any non-party players standing near the station.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")
local Game = require(Config:WaitForChild("Game"))
local StationConfig = require(Config:WaitForChild("Station"))

local DefenseService = {}
local S: any

local turretsOf: { [Player]: { BasePart } } = {}

local function friendly(owner: Player, other: Player): boolean
	return owner == other or (S.Party ~= nil and S.Party.same(owner, other))
end

-- Bright bolt from a turret to its target.
local function bolt(from: Vector3, to: Vector3, color: Color3)
	local dist = (to - from).Magnitude
	local p = Instance.new("Part")
	p.Name = "TurretBolt"
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Material = Enum.Material.Neon
	p.Color = color
	p.Size = Vector3.new(0.35, 0.35, dist)
	p.CFrame = CFrame.lookAt(from, to) * CFrame.new(0, 0, -dist / 2)
	p.Parent = workspace
	task.delay(0.08, function()
		p:Destroy()
	end)
end

-- Picks a target for a station: raider on foot first, then an enemy ship. Returns the
-- position to shoot at and a function that applies the hit.
local function findTarget(owner: Player, center: Vector3, tier: number): (Vector3?, (() -> ())?)
	local raidActive = S.Raid ~= nil and S.Raid._state[owner] ~= nil
	local best: Vector3? = nil
	local bestHit: (() -> ())? = nil
	local bestDist = math.huge
	for _, p in Players:GetPlayers() do
		if not friendly(owner, p) then
			local char = p.Character
			local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
			local hum = char and char:FindFirstChildOfClass("Humanoid")
			if hrp and hum and hum.Health > 0 and not hum.SeatPart then
				local d = (hrp.Position - center).Magnitude
				-- on foot near the station: only once they've stolen something, or they're
				-- standing on the deck (inside 60 studs) during an active raid window
				if d < Game.Raid.turretRange[tier] and (raidActive or d < 45) and d < bestDist then
					bestDist = d
					best = hrp.Position
					local damage = Game.Raid.turretFootDamage[tier]
					bestHit = function()
						hum:TakeDamage(damage)
					end
				end
			end
		end
	end
	if best then
		return best, bestHit
	end
	-- enemy ships: piloted by a non-friendly player and close
	local ships = workspace:FindFirstChild("Ships")
	if ships then
		for _, m in ships:GetChildren() do
			local pilotId = m:GetAttribute("Pilot") :: number?
			local pilot = pilotId and Players:GetPlayerByUserId(pilotId)
			local root = (m :: Model).PrimaryPart
			if pilot and root and not friendly(owner, pilot) then
				local d = (root.Position - center).Magnitude
				if d < Game.Raid.turretShipRange[tier] and (raidActive or m:GetAttribute("AttackedStation") == owner.UserId) and d < bestDist then
					bestDist = d
					best = root.Position
					local dmg = StationConfig.EFFECTS.turretDamage[tier]
					bestHit = function()
						local hp = (m:GetAttribute("Health") :: number?) or 0
						m:SetAttribute("Health", math.max(0, hp - dmg))
						m:SetAttribute("LastHitBy", owner.UserId)
					end
				end
			end
		end
	end
	return best, bestHit
end

local nextFire: { [Player]: number } = {}
local function fireStation(owner: Player)
	local heads = turretsOf[owner]
	local info = S.Station.get(owner)
	if not heads or #heads == 0 or not info then
		return
	end
	local center = info.cframe.Position
	local data = S.Data.get(owner)
	local tier = math.clamp(if data then StationConfig.tier(data.station, "defense") else 1, 1, 5)
	-- faster shots at higher Defense tiers
	if os.clock() < (nextFire[owner] or 0) then
		return
	end
	local target, hit = findTarget(owner, center, tier)
	if not target or not hit then
		return
	end
	-- nearest turret fires
	local bestHead: BasePart? = nil
	local bestD = math.huge
	for _, h in heads do
		if h.Parent then
			local d = (h.Position - target).Magnitude
			if d < bestD then
				bestD = d
				bestHead = h
			end
		end
	end
	if not bestHead then
		return
	end
	local head = bestHead :: BasePart
	head.CFrame = CFrame.lookAt(head.Position, Vector3.new(target.X, head.Position.Y, target.Z))
	nextFire[owner] = os.clock() + Game.Raid.turretInterval[tier]
	-- some shots miss (Ryan, Dec 14)
	if math.random() < (Game.Raid.turretMiss or 0) then
		local wide = Vector3.new(math.random() * 2 - 1, math.random() - 0.5, math.random() * 2 - 1).Unit * (4 + math.random() * 5)
		bolt(head.Position, target + wide, Color3.fromRGB(255, 70, 70))
		return
	end
	bolt(head.Position, target, Color3.fromRGB(255, 70, 70))
	hit()
end

-- Called after a station is built or rebuilt.
function DefenseService.setup(owner: Player)
	local info = S.Station.get(owner)
	turretsOf[owner] = if info then info.turrets else {}
	pcall(S.Raid.setup, owner)
end

-- Mark a ship as having attacked a station (so turrets fight back). Called by WeaponService.
function DefenseService.noteAttack(shipModel: Model, owner: Player)
	shipModel:SetAttribute("AttackedStation", owner.UserId)
end

function DefenseService.init(services: any)
	S = services
	Players.PlayerRemoving:Connect(function(p)
		turretsOf[p] = nil
		nextFire[p] = nil
	end)
	pcall(function()
		local acc = 0
		RunService.Heartbeat:Connect(function(dt: number)
			acc += dt
			if acc < 0.2 then
				return
			end
			acc = 0
			for owner in turretsOf do
				pcall(fireStation, owner)
			end
		end)
	end)
end

DefenseService._fire = fireStation

return DefenseService
