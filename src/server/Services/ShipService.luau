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
local ShipCost = require(Shared:WaitForChild("ShipCost"))
local Items = require(Config:WaitForChild("Items"))
local Paints = require(Config:WaitForChild("Paints"))
local Patterns = require(Config:WaitForChild("Patterns"))
local StationConfig = require(Config:WaitForChild("Station"))
local Util = require(Shared:WaitForChild("Util"))
local Remotes = require(Shared:WaitForChild("Remotes"))

local ShipService = {}

type ShipInfo = { model: Model, root: BasePart, seat: Seat?, design: any }
local ships: { [Player]: ShipInfo } = {}
local launching: { [Player]: boolean } = {} -- stops double launches (double taps, two prompts)
local S: any
local rng = Random.new()

local function notify(player: Player, text: string, kind: string?)
	Remotes.event("Notify"):FireClient(player, text, kind)
end

-- Rest a ship on its pad: if any piece (an imported model can be bigger than its grid
-- cells) reaches below the pad top, lift the whole ship (Ryan saw one spawn in the floor).
local function liftOnPad(model: Model, plate: BasePart)
	pcall(function()
		local up = plate.CFrame.UpVector
		local plateTop = plate.Position + up * (plate.Size.Y / 2)
		local lowest = math.huge
		for _, d in model:GetDescendants() do
			if d:IsA("BasePart") and d.Transparency < 1 then
				local half = d.Size / 2
				for _, sx in { -1, 1 } do
					for _, sy in { -1, 1 } do
						for _, sz in { -1, 1 } do
							local corner = (d.CFrame * CFrame.new(half.X * sx, half.Y * sy, half.Z * sz)).Position
							lowest = math.min(lowest, (corner - plateTop):Dot(up))
						end
					end
				end
			end
		end
		if lowest < -0.05 and lowest > -60 then
			model:PivotTo(model:GetPivot() + up * (-lowest + 0.1))
		end
	end)
end
ShipService._liftOnPad = liftOnPad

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
			if type(c) == "string" and (string.match(c, "^#%x%x%x%x%x%x$") or Paints.byId[c]) then
				out.colors[k] = c
			end
		end
		local pt = design.colors.pattern
		if type(pt) == "string" and Patterns.byKey[pt] then
			out.colors.pattern = pt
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
	-- shield parts: a pool that soaks damage first and recharges (Ryan, Dec 14: shields did nothing)
	info.model:SetAttribute("MaxShield", stats.shield)
	if info.model:GetAttribute("Shield") == nil then
		info.model:SetAttribute("Shield", stats.shield)
	end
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

-- Boom effect where a ship blew up (server side, everyone sees it).
local function explode(pos: Vector3)
	local TweenService = game:GetService("TweenService")
	for i = 1, 3 do
		local ball = Instance.new("Part")
		ball.Shape = Enum.PartType.Ball
		ball.Size = Vector3.new(4, 4, 4)
		ball.Anchored = true
		ball.CanCollide = false
		ball.CanQuery = false
		ball.CanTouch = false
		ball.Material = Enum.Material.Neon
		ball.Color = if i == 1 then Color3.fromRGB(255, 240, 160) elseif i == 2 then Color3.fromRGB(255, 140, 40) else Color3.fromRGB(255, 70, 30)
		ball.CFrame = CFrame.new(pos + Vector3.new(rng:NextNumber(-3, 3), rng:NextNumber(-2, 2), rng:NextNumber(-3, 3)))
		ball.Parent = workspace
		pcall(function()
			TweenService:Create(ball, TweenInfo.new(0.9 + i * 0.2), { Size = Vector3.new(26, 26, 26) + Vector3.one * i * 6, Transparency = 1 }):Play()
		end)
		task.delay(1.6, function()
			ball:Destroy()
		end)
	end
end

-- Picks the 1 random thing a destroyed ship drops: any part it was built with, or its paint.
function ShipService.rollWreckDrop(design: any, roll: number?): { id: string, n: number, data: string? }
	local n = #design.parts
	local pick = math.floor((roll or rng:NextNumber()) * (n + 1)) + 1
	if pick > n then
		local color = (design.colors and design.colors.main) or "#3B4654"
		return { id = "paint_can", n = 1, data = color }
	end
	local def = Parts.byId[design.parts[pick].id]
	if not def then
		return { id = "metal_1", n = 2 }
	end
	return { id = Items.partItemId(def.tier), n = 1, data = def.id }
end

-- The ship is destroyed: it vanishes, its cargo floats out as crates (safe slots are kept),
-- plus 1 random part or paint. The owner rebuilds from a saved design at the hangar.
function ShipService.destroy(player: Player)
	local info = ships[player]
	if not info then
		return
	end
	local data = S.Data.get(player)
	local pos = info.root.Position
	local killerId = info.model:GetAttribute("LastHitBy") :: number?
	-- everyone out
	for _, d in info.model:GetDescendants() do
		if d:IsA("Seat") and d.Occupant then
			local hum = d.Occupant
			local w = d:FindFirstChild("SeatWeld")
			if w then
				w:Destroy()
			end
			hum.Sit = false
			local hrp = hum.Parent and hum.Parent:FindFirstChild("HumanoidRootPart") :: BasePart?
			if hrp then
				task.defer(function()
					hrp.AssemblyLinearVelocity = Vector3.zero
					hrp.CFrame = CFrame.new(pos + Vector3.new(0, 10, 0))
				end)
			end
		end
	end
	explode(pos)
	-- cargo floats out: a few crates around the wreck
	local drops: { any } = {}
	if data then
		for _, e in data.cargo.items do
			table.insert(drops, { id = e.id, n = e.n, data = e.data })
		end
		data.cargo.items = {}
		-- only your built ship is lost; losing the free Starter Skiff keeps it (Ryan, Dec 15)
		if data.activeDesign ~= 0 then
			data.builtShip = false
		end
	end
	table.insert(drops, ShipService.rollWreckDrop(info.design))
	local per = 3
	local crateCount = math.ceil(#drops / per)
	for c = 1, crateCount do
		local chunk = {}
		for i = (c - 1) * per + 1, math.min(#drops, c * per) do
			table.insert(chunk, drops[i])
		end
		local a = (c / crateCount) * math.pi * 2
		pcall(S.Loot.drop, pos + Vector3.new(math.cos(a) * 6, 0, math.sin(a) * 6), chunk)
	end
	ShipService.despawn(player)
	notify(player, "Your ship was destroyed! Its cargo floated out. Rebuild it at your hangar.", "bad")
	print(string.format("[Ship] %s's ship was destroyed (%d drops)", player.Name, #drops))
	local killer = killerId and Players:GetPlayerByUserId(killerId)
	if killer and killer ~= player then
		notify(killer, "You destroyed " .. player.DisplayName .. "'s ship! Grab the loot!", "good")
		pcall(S.Data.addXP, killer, 60)
	end
	if data then
		S.Data.push(player)
	end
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
	local lootPrompt = seat:FindFirstChild("LootPrompt") :: ProximityPrompt?
	if lootPrompt then
		lootPrompt.Enabled = occupant == nil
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

function ShipService.launch(player: Player, slot: number, buyMissing: boolean?): (boolean, string)
	local data = S.Data.get(player)
	local station = S.Station.get(player)
	if not data or not station then
		return false, "Still loading..."
	end
	if not station.plate then
		return false, "Build your Hangar first: step on a green build pad."
	end
	-- slot 0 = the free starter ship (the launch picker always offers it, Ryan, Dec 14)
	local design = if slot == 0 then Parts.starterDesign() else data.designs[slot]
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
	-- materials: pay only for parts your current ship doesn't already have (starter parts free)
	local have = if type(data.builtShip) == "table" then data.builtShip else nil
	local cost = ShipCost.designCost(design, have)
	if not ShipCost.isFree(cost) then
		local holds = { data.vault, data.bay, data.backpack, data.cargo }
		local missing = ShipCost.missing(cost, holds)
		if not ShipCost.isFree(missing) then
			-- short on materials: the market sells the missing ones (2x price, limited supply)
			local market = S.Market
			local quote = if market then market.quote(missing) else nil
			if not buyMissing or not quote then
				if quote then
					pcall(function()
						Remotes.event("OfferMaterials"):FireClient(player, { slot = slot, quote = quote, coins = data.coins or 0 })
					end)
				end
				return false, "Need materials to build this ship: " .. ShipCost.describe(missing) .. "."
			end
			if not quote.ok then
				return false, quote.why or "The market can't sell that right now."
			end
			if (data.coins or 0) < quote.total then
				return false, "You need " .. quote.total .. " coins to buy the missing materials."
			end
			data.coins -= quote.total
			market.take(missing)
			-- pay what you have; the bought units go straight into the ship
			local fromHolds: { [string]: number } = {}
			for id, n in cost do
				local left = n - (missing[id] or 0)
				if left > 0 then
					fromHolds[id] = left
				end
			end
			ShipCost.pay(fromHolds, holds)
			notify(player, "Bought " .. ShipCost.describe(missing) .. " for " .. quote.total .. " coins.", "good")
		else
			ShipCost.pay(cost, holds)
		end
		notify(player, "Built with " .. ShipCost.describe(cost) .. ".", "info")
	end
	-- remember the ship you built, so taking it out again (after leaving the game, or flying the
	-- free Starter Skiff for a while) costs nothing until it's destroyed (Ryan, Dec 15)
	if slot ~= 0 then
		local builtParts = {}
		for _, p in design.parts do
			table.insert(builtParts, { id = p.id })
		end
		data.builtShip = builtParts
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
		local left = e.n - S.Data.storeAtBase(data, e.id, e.n, e.data)
		if left > 0 then
			CargoGrid.add(data.backpack, S.Data.backpackRows(data), e.id, left, e.data)
		end
	end
	if #overflow > 0 then
		notify(player, "Some cargo didn't fit this ship and went to your Storage Bay.", "info")
	end

	local origin = ShipAssembler.gridOrigin(station.plate :: BasePart)
	local model, seat = ShipAssembler.assemble(design, origin)
	model.Name = "Ship_" .. player.Name
	liftOnPad(model, station.plate :: BasePart)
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
	local lastHp = model:GetAttribute("Health") :: number? or 0
	model:GetAttributeChangedSignal("Health"):Connect(function()
		local now = model:GetAttribute("Health") :: number? or 0
		local shield = model:GetAttribute("Shield") :: number? or 0
		if now < lastHp and shield > 0 then
			-- the shield takes the hit first
			local soak = math.min(shield, lastHp - now)
			model:SetAttribute("ShieldHitAt", os.clock())
			model:SetAttribute("Shield", shield - soak)
			lastHp = now + soak
			model:SetAttribute("Health", lastHp) -- fires this again with no drop
			return
		end
		if now < lastHp then
			model:SetAttribute("ShieldHitAt", os.clock())
		end
		lastHp = now
		local hp = now
		if hp and hp <= 0 and ships[player] == info then
			ShipService.destroy(player)
		end
	end)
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
		-- raiders can loot a parked ship's hold, one stack at a time
		local lp = Instance.new("ProximityPrompt")
		lp.Name = "LootPrompt"
		lp.ActionText = "Loot Hold"
		lp.ObjectText = player.DisplayName .. "'s ship"
		lp.HoldDuration = 2
		lp.MaxActivationDistance = 16
		lp.RequiresLineOfSight = false
		lp.KeyboardKeyCode = Enum.KeyCode.R
		lp.UIOffset = Vector2.new(0, 60)
		lp.Enabled = false
		lp:SetAttribute("RaidOwner", player.UserId)
		lp.Parent = seat
		lp.Triggered:Connect(function(who)
			if who ~= player and S.Raid then
				S.Raid.stealFromShip(player, who)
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
				local friend = who == player or (S.Party ~= nil and S.Party.same(who, player))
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
					notify(who, "Only " .. player.DisplayName .. "'s friends and party can ride in this ship.", "bad")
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
	if type(data.tut) == "table" then
		data.tut.launched = true
	end
	return true, "Launched " .. design.name .. "! Fly with the stick or W A S D. Up: Space. Down: Q. Get out: F."
end

-- Shields slowly refill after 10 s with no hits (Ryan), so a damaged ship can still fight.
local function rechargeShields(dt: number)
	for _, info in ships do
		local m = info.model
		local maxS = m:GetAttribute("MaxShield") :: number? or 0
		local cur = m:GetAttribute("Shield") :: number? or 0
		local hitAt = m:GetAttribute("ShieldHitAt") :: number? or 0
		if maxS > 0 and cur < maxS and os.clock() - hitAt > Game.ShieldRegen.delay then
			m:SetAttribute("Shield", math.min(maxS, cur + maxS / Game.ShieldRegen.fillSeconds * dt))
		end
	end
end

function ShipService.init(services: any)
	task.spawn(function()
		while true do
			local dt = task.wait(0.25)
			pcall(rechargeShields, dt)
		end
	end)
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
		-- free colors, or ones you found in paint cans
		if design.colors.pattern and not Patterns.owns(data.patterns, design.colors.pattern) then
			design.colors.pattern = nil
		end
		for k, c in design.colors do
			if k == "pattern" then
				continue
			end
			if not StationConfig.ownsPaint(data.paints, if k == "accent" then "accent" else "main", c) then
				design.colors[k] = if k == "main" then "#3B4654" else "#E3E8EE"
			end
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

	Remotes.func("LaunchShip").OnServerInvoke = function(player: Player, slot: any, buyMissing: any)
		if type(slot) ~= "number" then
			return false, "Bad slot"
		end
		if not S.Station.isNear(player, 120) then
			return false, "Go back to your hangar to launch."
		end
		return ShipService.launch(player, slot, buyMissing == true)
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
		local homePlate: BasePart? = station and station.plate
		if homePlate and (info.root.Position - homePlate.Position).Magnitude < 90 then
			docked = true
		end
		task.defer(function()
			local hrp = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
			if docked and station then
				-- wait for the seat handler to park (anchor) the ship, then line it up on the pad
				task.wait(0.1)
				info.root.Anchored = true
				info.model:PivotTo(ShipAssembler.gridCenter(ShipAssembler.gridOrigin(station.plate :: BasePart)))
				liftOnPad(info.model, station.plate :: BasePart)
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
