--!strict
-- Saves ship designs, spawns ships on the hangar pad and hands flight control to the pilot.
-- Flight itself runs on the pilot's client (smooth, no lag); the server sets the limits
-- (max speed, turn rate) from the ship's stats as attributes on the ship model.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")
local Game = require(Config:WaitForChild("Game"))
local Parts = require(Config:WaitForChild("Parts"))
local ShipStats = require(Shared:WaitForChild("ShipStats"))
local ShipValidate = require(Shared:WaitForChild("ShipValidate"))
local ShipAssembler = require(Shared:WaitForChild("ShipAssembler"))
local CargoGrid = require(Shared:WaitForChild("CargoGrid"))
local Util = require(Shared:WaitForChild("Util"))
local Remotes = require(Shared:WaitForChild("Remotes"))

local ShipService = {}

type ShipInfo = { model: Model, root: BasePart, seat: Seat?, design: any }
local ships: { [Player]: ShipInfo } = {}
local launching: { [Player]: boolean } = {} -- stops double launches (double taps, two prompts)
local S: any

local function notify(player: Player, text: string, kind: string?)
	Remotes.event("Notify"):FireClient(player, text, kind)
end

-- Clean a design coming from the client: keep only the fields we expect.
local function sanitize(design: any): any?
	if type(design) ~= "table" or type(design.parts) ~= "table" then
		return nil
	end
	local out = { name = "Ship", colors = { main = "#3B4654", accent = "#E3E8EE" }, parts = {} }
	if type(design.name) == "string" then
		out.name = string.sub(design.name, 1, 24)
	end
	if type(design.colors) == "table" then
		for _, k in { "main", "accent" } do
			local c = design.colors[k]
			if type(c) == "string" and string.match(c, "^#%x%x%x%x%x%x$") then
				out.colors[k] = c
			end
		end
	end
	for i, p in design.parts do
		if i > ShipValidate.MAX_PARTS then
			break
		end
		if type(p) ~= "table" or type(p.id) ~= "string" then
			return nil
		end
		table.insert(out.parts, { id = p.id, x = tonumber(p.x) or -1, y = tonumber(p.y) or -1, z = tonumber(p.z) or -1, r = tonumber(p.r) or 0 })
	end
	return out
end

function ShipService.get(player: Player): ShipInfo?
	return ships[player]
end

-- Removes the player's ship, plus any stray copy with their OwnerId (strictly one ship each).
function ShipService.despawn(player: Player)
	local info = ships[player]
	if info then
		info.model:Destroy()
		ships[player] = nil
	end
	local folder = workspace:FindFirstChild("Ships")
	if folder then
		for _, m in folder:GetChildren() do
			if m:GetAttribute("OwnerId") == player.UserId then
				warn("[Ship] removed a stray copy of " .. player.Name .. "'s ship")
				m:Destroy()
			end
		end
	end
end

local spawnCount = 0

-- Recompute flight limits (cargo weight changes speed).
function ShipService.updateStats(player: Player)
	local info = ships[player]
	local data = S.Data.get(player)
	if not info or not data then
		return
	end
	local stats = ShipStats.compute(info.design, CargoGrid.mass(data.cargo))
	info.model:SetAttribute("MaxSpeed", stats.maxSpeed)
	info.model:SetAttribute("Accel", stats.accel)
	info.model:SetAttribute("TurnRate", stats.turnRate)
	info.model:SetAttribute("VerticalSpeed", stats.maxSpeed * Game.Flight.verticalFactor)
	info.model:SetAttribute("MaxHealth", stats.health)
	if info.model:GetAttribute("Health") == nil then
		info.model:SetAttribute("Health", stats.health)
	end
	local guns = 0
	for _, p in info.design.parts do
		local def = Parts.byId[p.id]
		if def and def.type == "weapon" then
			guns += 1
		end
	end
	info.model:SetAttribute("Weapons", guns)
	info.model:SetAttribute("CanFly", stats.canFly)
end

local function board(player: Player, maxDistance: number): (boolean, string)
	local info = ships[player]
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local hrp = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not info or not info.seat or not info.seat.Parent then
		return false, "You don't have a ship out. Launch one at your hangar."
	end
	if not humanoid or not hrp or humanoid.Health <= 0 then
		return false, "You need to be alive to fly!"
	end
	if info.seat.Occupant then
		return false, "Someone is already in the seat."
	end
	if (hrp.Position - info.seat.Position).Magnitude > maxDistance then
		return false, "Get closer to your ship (use your booster pack: jump + hold Space)."
	end
	info.seat:Sit(humanoid)
	return true, "Welcome back, pilot."
end

local function onSeatChanged(player: Player, info: ShipInfo)
	local seat = info.seat :: Seat
	local occupant = seat.Occupant
	local root = info.root
	local boardPrompt = seat:FindFirstChild("BoardPrompt") :: ProximityPrompt?
	if boardPrompt then
		boardPrompt.Enabled = occupant == nil
	end
	local lv = root:FindFirstChild("FlightVelocity") :: LinearVelocity
	local ao = root:FindFirstChild("FlightGyro") :: AlignOrientation
	if occupant then
		local pilot = Players:GetPlayerFromCharacter(occupant.Parent)
		if pilot ~= player then
			-- not your ship (stealing ships could be a future feature)
			task.defer(function()
				occupant.Sit = false
			end)
			if pilot then
				notify(pilot, "That's " .. player.DisplayName .. "'s ship.", "bad")
			end
			return
		end
		local _, yaw, _ = root.CFrame:ToEulerAnglesYXZ()
		ao.CFrame = CFrame.Angles(0, yaw, 0)
		lv.VectorVelocity = Vector3.zero
		root.Anchored = false
		lv.Enabled = true
		ao.Enabled = true
		root:SetNetworkOwner(player)
		info.model:SetAttribute("Pilot", player.UserId)
	else
		info.model:SetAttribute("Pilot", nil)
		lv.VectorVelocity = Vector3.zero
		lv.Enabled = false
		ao.Enabled = false
		-- park: freeze in place, level
		local pos = root.Position
		local _, yaw, _ = root.CFrame:ToEulerAnglesYXZ()
		root.Anchored = true
		root.CFrame = CFrame.new(pos) * CFrame.Angles(0, yaw, 0)
	end
end

function ShipService.launch(player: Player, slot: number): (boolean, string)
	local data = S.Data.get(player)
	local station = S.Station.get(player)
	if not data or not station then
		return false, "Still loading..."
	end
	local design = data.designs[slot]
	if not design then
		return false, "That design slot is empty."
	end
	local ok, problems = ShipValidate.check(design, data.unlocked)
	if not ok then
		return false, problems[1] or "Design has problems."
	end
	local stats = ShipStats.compute(design, CargoGrid.mass(data.cargo))
	if not stats.canFly then
		return false, stats.warnings[1] or "This ship can't fly."
	end
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then
		return false, "You need to be alive to fly!"
	end
	if humanoid.SeatPart then
		return false, "Leave your seat first."
	end
	if launching[player] then
		return false, "Launching..."
	end
	launching[player] = true
	task.delay(1, function()
		launching[player] = nil
	end)

	ShipService.despawn(player)
	data.activeDesign = slot

	-- the hold may change size with a different ship: re-pack, overflow goes to the vault
	local rows = S.Data.cargoRows(data)
	local overflow = CargoGrid.repack(data.cargo, rows)
	for _, e in overflow do
		local left = e.n - CargoGrid.add(data.vault, S.Data.vaultRows(data), e.id, e.n, e.data)
		if left > 0 then
			CargoGrid.add(data.backpack, S.Data.backpackRows(data), e.id, left, e.data)
		end
	end
	if #overflow > 0 then
		notify(player, "Some cargo didn't fit this ship and went to your vault.", "info")
	end

	local origin = ShipAssembler.gridOrigin(station.plate)
	local model, seat = ShipAssembler.assemble(design, origin)
	model.Name = "Ship_" .. player.Name
	-- stream the whole ship as one piece so it can't show up half-loaded or twice
	pcall(function()
		(model :: any).ModelStreamingMode = Enum.ModelStreamingMode.Atomic
	end)
	model:SetAttribute("OwnerId", player.UserId)
	model:SetAttribute("DesignName", design.name)
	spawnCount += 1
	model:SetAttribute("SpawnId", spawnCount)
	local info: ShipInfo = { model = model, root = model.PrimaryPart :: BasePart, seat = seat, design = Util.deepCopy(design) }
	ships[player] = info
	ShipService.updateStats(player)
	model.Parent = workspace:WaitForChild("Ships")
	pcall(function()
		-- every piece must be welded into one body; a loose group would look like a second ship
		local total, linked = 0, 0
		local root = model.PrimaryPart :: BasePart
		local connected: { [BasePart]: boolean } = {}
		for _, p in root:GetConnectedParts(true) do
			connected[p] = true
		end
		for _, d in model:GetDescendants() do
			if d:IsA("BasePart") then
				total += 1
				if connected[d] or d == root then
					linked += 1
				end
			end
		end
		print(string.format("[Ship] spawn #%d for %s: \"%s\", %d parts, %d/%d pieces welded", spawnCount, player.Name, tostring(design.name), #design.parts, linked, total))
	end)

	if seat then
		-- no touch-to-sit: otherwise you get pulled straight back in when you hop out.
		-- Boarding is done with the prompt below or the G key.
		seat.CanTouch = false
		-- big "Board" prompt so getting back in after looting is easy
		local pp = Instance.new("ProximityPrompt")
		pp.Name = "BoardPrompt"
		pp.ActionText = "Board Ship"
		pp.ObjectText = design.name
		pp.MaxActivationDistance = 22
		pp.RequiresLineOfSight = false
		pp.KeyboardKeyCode = Enum.KeyCode.E
		pp.Enabled = false
		pp.Parent = seat
		pp.Triggered:Connect(function(who)
			if who ~= player then
				notify(who, "That's " .. player.DisplayName .. "'s ship.", "bad")
				return
			end
			local ok, msg = board(player, 30)
			if not ok then
				notify(player, msg, "bad")
			end
		end)
		seat:GetPropertyChangedSignal("Occupant"):Connect(function()
			onSeatChanged(player, info)
		end)
		task.defer(function()
			if humanoid.Parent and seat.Parent then
				seat:Sit(humanoid)
			end
		end)
	end
	-- extra cockpit seats: friends can ride along (teams will use this later too)
	for _, d in model:GetDescendants() do
		if d:IsA("Seat") and d.Name == "PassengerSeat" then
			local pseat = d :: Seat
			pseat.CanTouch = false
			local rp = Instance.new("ProximityPrompt")
			rp.Name = "RidePrompt"
			rp.ActionText = "Ride Along"
			rp.ObjectText = player.DisplayName .. "'s ship"
			rp.MaxActivationDistance = 16
			rp.RequiresLineOfSight = false
			rp.KeyboardKeyCode = Enum.KeyCode.E
			rp.Parent = pseat
			rp.Triggered:Connect(function(who)
				local hum = who.Character and who.Character:FindFirstChildOfClass("Humanoid")
				if not hum or hum.Health <= 0 or hum.Sit or pseat.Occupant then
					return
				end
				local friend = who == player
				if not friend then
					local ok, isFriend = pcall(function()
						return (who :: any):IsFriendsWithAsync(player.UserId)
					end)
					if not ok then
						ok, isFriend = pcall(function()
							return (who :: any).IsFriendsWith(who, player.UserId)
						end)
					end
					friend = ok and isFriend == true
				end
				if not friend then
					notify(who, "Only " .. player.DisplayName .. "'s friends can ride in this ship.", "bad")
					return
				end
				pseat:Sit(hum)
			end)
			pseat:GetPropertyChangedSignal("Occupant"):Connect(function()
				rp.Enabled = pseat.Occupant == nil
			end)
		end
	end
	S.Data.push(player)
	return true, "Launched " .. design.name .. "! W/S thrust, A/D turn, Space/Ctrl up/down, F to exit."
end

function ShipService.init(services: any)
	S = services

	Remotes.func("SaveDesign").OnServerInvoke = function(player: Player, slot: any, rawDesign: any)
		local data = S.Data.get(player)
		if not data then
			return false, "Still loading..."
		end
		if type(slot) ~= "number" or slot % 1 ~= 0 or slot < 1 or slot > S.Data.designSlots(data) then
			return false, "Bad design slot"
		end
		local design = sanitize(rawDesign)
		if not design then
			return false, "Bad design"
		end
		local ok, problems = ShipValidate.check(design, data.unlocked)
		-- unfinished ships can be saved without a cockpit; launching still needs one
		local draft = not ok and #problems == 1 and problems[1] == ShipValidate.NEEDS_COCKPIT
		if not ok and not draft then
			return false, problems[1] or "Design has problems"
		end
		if #design.parts == 0 then
			return false, "Place at least one part first"
		end
		data.designs[slot] = design
		S.Data.push(player)
		if draft then
			return true, "Saved " .. design.name .. ". Add a cockpit before you launch."
		end
		return true, "Saved " .. design.name .. " to slot " .. slot
	end

	Remotes.func("LaunchShip").OnServerInvoke = function(player: Player, slot: any)
		if type(slot) ~= "number" then
			return false, "Bad slot"
		end
		if not S.Station.isNear(player, 120) then
			return false, "Go back to your hangar to launch."
		end
		return ShipService.launch(player, slot)
	end

	Remotes.event("ExitShip").OnServerEvent:Connect(function(player: Player)
		local info = ships[player]
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		-- passengers just hop out next to the ship
		local seatPart = humanoid and humanoid.SeatPart
		if humanoid and seatPart and seatPart.Name == "PassengerSeat" then
			local pw = seatPart:FindFirstChild("SeatWeld")
			if pw then
				pw:Destroy()
			end
			humanoid.Sit = false
			local hrp = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
			if hrp then
				hrp.AssemblyLinearVelocity = Vector3.zero
				hrp.CFrame = seatPart.CFrame * CFrame.new(0, 4, 0)
			end
			return
		end
		if not (info and humanoid and info.seat and info.seat.Occupant == humanoid) then
			return
		end
		local seat = info.seat :: Seat
		local weld = seat:FindFirstChild("SeatWeld")
		if weld then
			weld:Destroy()
		end
		humanoid.Sit = false

		-- close to home? dock the ship on the hangar pad and step out onto the deck
		local station = S.Station.get(player)
		local docked = false
		if station and (info.root.Position - station.plate.Position).Magnitude < 90 then
			docked = true
		end
		task.defer(function()
			local hrp = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
			if docked and station then
				-- wait for the seat handler to park (anchor) the ship, then line it up on the pad
				task.wait(0.1)
				info.root.Anchored = true
				info.model:PivotTo(ShipAssembler.gridCenter(ShipAssembler.gridOrigin(station.plate)))
				if character then
					character:PivotTo(station.spawn)
				end
				notify(player, "Docked at your hangar.", "good")
			elseif hrp then
				hrp.AssemblyLinearVelocity = Vector3.zero
				hrp.CFrame = seat.CFrame * CFrame.new(0, 4, 0)
			end
		end)
	end)

	Players.PlayerRemoving:Connect(ShipService.despawn)

	-- watchdog: if a second copy of someone's ship ever shows up, remove it and say so
	pcall(function()
		local acc = 0
		game:GetService("RunService").Heartbeat:Connect(function(dt: number)
			acc += dt
			if acc < 2 then
				return
			end
			acc = 0
			local folder = workspace:FindFirstChild("Ships")
			if not folder then
				return
			end
			for _, m in folder:GetChildren() do
				local owner = Players:GetPlayerByUserId((m:GetAttribute("OwnerId") :: number?) or 0)
				local info = owner and ships[owner]
				if owner and info and info.model ~= m then
					warn("[Ship] duplicate ship for " .. owner.Name .. " found and removed (spawn #" .. tostring(m:GetAttribute("SpawnId")) .. ")")
					m:Destroy()
				end
			end
		end)
	end)
end

return ShipService
