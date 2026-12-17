--!strict
-- Server entry point. Starts every service, then handles players joining and leaving.
local Players = game:GetService("Players")

-- Only one copy of the server scripts may run. Two copies (for example an old copy saved in
-- the place next to the Rojo one) would each spawn a ship, so you'd get a duplicate ship.
do
	local SSS = game:GetService("ServerScriptService")
	local first = SSS:GetAttribute("SpaceRaidersServer")
	if first ~= nil then
		warn(string.format("[Server] Two copies of the Space Raiders server scripts! This one (%s) is stopping. Delete the extra copy in ServerScriptService; keep %s.", script:GetFullName(), tostring(first)))
		return
	end
	SSS:SetAttribute("SpaceRaidersServer", script:GetFullName())
	local copies = 0
	for _, d in SSS:GetDescendants() do
		if d:IsA("Script") and d.Name == script.Name then
			copies += 1
		end
	end
	if copies > 1 then
		warn("[Server] Found " .. copies .. " server Main scripts in ServerScriptService. Only one is used; please delete the extras.")
	end
	print("[Server] Space Raiders server started from " .. script:GetFullName())
end
local Remotes = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Remotes"))

local Services = script.Parent:WaitForChild("Services")
local S = {
	World = require(Services:WaitForChild("WorldService")),
	Data = require(Services:WaitForChild("DataService")),
	Station = require(Services:WaitForChild("StationService")),
	Ship = require(Services:WaitForChild("ShipService")),
	Loot = require(Services:WaitForChild("LootService")),
	Cargo = require(Services:WaitForChild("CargoService")),
	Weapon = require(Services:WaitForChild("WeaponService")),
	POI = require(Services:WaitForChild("POIService")),
	Workshop = require(Services:WaitForChild("WorkshopService")),
	Farm = require(Services:WaitForChild("FarmService")),
	Raid = require(Services:WaitForChild("RaidService")),
	Defense = require(Services:WaitForChild("DefenseService")),
	Crates = require(Services:WaitForChild("CrateService")),
	Market = require(Services:WaitForChild("MarketService")),
	Trader = require(Services:WaitForChild("TraderService")),
	Drones = require(Services:WaitForChild("DroneService")),
	Party = require(Services:WaitForChild("PartyService")),
	StudioKit = require(Services:WaitForChild("StudioKitService")),
	Gear = require(Services:WaitForChild("GearService")),
	BaseDrones = require(Services:WaitForChild("BaseDroneService")),
}

Players.CharacterAutoLoads = false

-- Start each service on its own, so one problem can't stop the whole game.
-- Any error shows in Studio's Output window (View > Output).
local bootClock = os.clock()
local function start(name: string, fn: () -> ())
	local t = os.clock()
	local ok, err = pcall(fn)
	if not ok then
		warn("[Server] " .. name .. " failed to start: " .. tostring(err))
	end
	-- shows in the live game's F9 > Server log, so slow startups can be found
	print(string.format("[Server] %s ready in %.2f s (%.1f s since start)", name, os.clock() - t, os.clock() - bootClock))
end
-- Imported Blender models: tidy them into ReplicatedStorage.PartModels and report in Output.
start("PartModels", function()
	local PartVisuals = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("PartVisuals"))
	PartVisuals.gatherModels()
end)
start("Data", function()
	S.Data.init()
end)
start("Station", function()
	S.Station.init(S)
end)
start("Ship", function()
	S.Ship.init(S)
end)
start("Loot", function()
	S.Loot.init(S)
end)
start("Weapon", function()
	S.Weapon.init(S)
end)
start("Cargo", function()
	S.Cargo.init(S)
end)
start("Workshop", function()
	S.Workshop.init(S)
end)
start("Studio kit", function()
	S.StudioKit.init(S)
end)
start("Party", function()
	S.Party.init(S)
end)
start("Gear", function()
	S.Gear.init(S)
end)
start("Market", function()
	S.Market.init(S)
end)
start("Trader", function()
	S.Trader.init(S)
end)
start("Farm", function()
	S.Farm.init(S)
end)
start("BaseDrones", function()
	S.BaseDrones.init(S)
end)
start("Raid", function()
	S.Raid.init(S)
end)
start("Defense", function()
	S.Defense.init(S)
end)
start("Crates", function()
	S.Crates.init(S)
end)
-- after a station is built or rebuilt: farm plots, turrets
S.Station.onRebuilt = function(player: Player)
	pcall(S.Farm.setup, player)
	pcall(S.Defense.setup, player)
	pcall(S.Crates.setup, player)
end

-- Spawns (or respawns) the player's character. Uses the newer API when available.
local function spawnCharacter(player: Player)
	if not player.Parent then
		return
	end
	local ok, err = pcall(function()
		(player :: any):LoadCharacterAsync()
	end)
	if not ok then
		local ok2, err2 = pcall(function()
			player:LoadCharacter()
		end)
		if not ok2 then
			warn("[Server] could not spawn " .. player.Name .. ": " .. tostring(err) .. " / " .. tostring(err2))
		end
	end
end

local function onCharacter(player: Player, character: Model)
	task.spawn(function()
		pcall(S.Gear.give, player)
	end)
	local humanoid = character:WaitForChild("Humanoid", 10) :: Humanoid?
	if humanoid then
		humanoid.Died:Connect(function()
			local hrp0 = character:FindFirstChild("HumanoidRootPart") :: BasePart?
			if hrp0 then
				pcall(S.Raid.onDied, player, hrp0.Position)
			end
			task.wait(Players.RespawnTime)
			spawnCharacter(player)
		end)
	end
	local spawnCF = S.Station.spawnCFrame(player)
	local hrp = character:WaitForChild("HumanoidRootPart", 10) :: BasePart?
	if spawnCF and hrp then
		task.wait() -- let the character finish loading
		character:PivotTo(spawnCF)
	end
end

local function onPlayerAdded(player: Player)
	player.CharacterAdded:Connect(function(character)
		onCharacter(player, character)
	end)
	local data
	local t0 = os.clock()
	local ok, err = pcall(function()
		data = S.Data.load(player)
	end)
	print(string.format("[Server] loaded %s in %.2f s", player.Name, os.clock() - t0))
	if not ok or not data then
		warn("[Server] loading data failed: " .. tostring(err))
		-- never leave the player stuck on "Loading your save...": play on a copy that
		-- doesn't save (the real save is left alone) and show why
		data = S.Data.fallback(player, string.sub(tostring(err), 1, 160))
	end
	if not player.Parent then
		return
	end
	if data then
		local ok2, err2 = pcall(function()
			S.Station.spawn(player, data)
		end)
		if not ok2 then
			warn("[Server] building station failed: " .. tostring(err2))
		end
	end
	spawnCharacter(player)
	pcall(S.Data.push, player)
	if S.Data.restored and S.Data.restored[player] then
		task.delay(4, function()
			pcall(function()
				Remotes.event("Notify"):FireClient(player, "We found your older save (level " .. S.Data.restored[player] .. ") and brought it back!", "good")
			end)
		end)
	end
end

-- Rescue drone: if you fall off your station (a long, fast fall) or end up inside the
-- planet, you're brought home. Walking around on Mars is fine.
local Game = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Config"):WaitForChild("Game"))
local planetCenter = Vector3.new(0, Game.World.planetCenterY, 0)
local planetRadius = Game.World.planetSize / 2
local function needsRescue(hrp: BasePart): boolean
	local pos = hrp.CFrame.Position
	if (pos - planetCenter).Magnitude < planetRadius - 20 or pos.Y < Game.World.planetCenterY - planetRadius - 200 then
		return true -- stuck inside the planet, or fell past it
	end
	-- falling fast (dropped well over 30 studs) and already far below the stations
	return pos.Y < Game.World.orbitHeight - 120 and hrp.AssemblyLinearVelocity.Y < -110
end
task.spawn(function()
	while true do
		task.wait(0.25)
		for _, player in Players:GetPlayers() do
			local character = player.Character
			local hrp = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")
			if hrp and humanoid and not humanoid.Sit and needsRescue(hrp) then
				local spawnCF = S.Station.spawnCFrame(player)
				if spawnCF and character then
					character:PivotTo(spawnCF)
					hrp.AssemblyLinearVelocity = Vector3.zero
					pcall(function()
						Remotes.event("Notify"):FireClient(player, "A rescue drone flew you home.", "info")
					end)
				end
			end
		end
	end
end)

Players.PlayerAdded:Connect(onPlayerAdded)
for _, player in Players:GetPlayers() do
	task.spawn(onPlayerAdded, player)
end

-- The big world (planets, asteroid fields, cities, guards) is built AFTER players can
-- join, so your save and station load in seconds instead of waiting for ~20k parts
-- (Ryan, Dec 14: the game must be playable in under 10 seconds).
task.spawn(function()
	task.wait()
	start("World", function()
		S.World.init()
	end)
	task.wait()
	start("Places", function()
		S.POI.init(S)
	end)
	task.wait()
	start("Drones", function()
		S.Drones.init(S)
	end)
end)
