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
	Drones = require(Services:WaitForChild("DroneService")),
	Party = require(Services:WaitForChild("PartyService")),
	StudioKit = require(Services:WaitForChild("StudioKitService")),
	Blaster = require(Services:WaitForChild("BlasterService")),
}

Players.CharacterAutoLoads = false

-- Start each service on its own, so one problem can't stop the whole game.
-- Any error shows in Studio's Output window (View > Output).
local function start(name: string, fn: () -> ())
	local ok, err = pcall(fn)
	if not ok then
		warn("[Server] " .. name .. " failed to start: " .. tostring(err))
	end
end
-- Imported Blender models: tidy them into ReplicatedStorage.PartModels and report in Output.
start("PartModels", function()
	local PartVisuals = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("PartVisuals"))
	PartVisuals.gatherModels()
end)
start("World", function()
	S.World.init()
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
start("Places", function()
	S.POI.init(S)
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
start("Drones", function()
	S.Drones.init(S)
end)
start("Blaster", function()
	S.Blaster.init(S)
end)
start("Market", function()
	S.Market.init(S)
end)
start("Farm", function()
	S.Farm.init(S)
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

-- The free T1 booster pack on every character's back. Flames are lit by the client.
local function attachBoosterPack(character: Model)
	local torso = (character:WaitForChild("UpperTorso", 5) or character:FindFirstChild("Torso")) :: BasePart?
	if not torso then
		return
	end
	local pack = Instance.new("Model")
	pack.Name = "BoosterPack"
	local back = torso.CFrame * CFrame.new(0, 0, torso.Size.Z / 2 + 0.45)
	local function piece(name: string, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material, shape: Enum.PartType?)
		local p = Instance.new("Part")
		p.Name = name
		p.Size = size
		p.CFrame = cf
		p.Color = color
		p.Material = material
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.Massless = true
		if shape then
			p.Shape = shape
		end
		local w = Instance.new("WeldConstraint")
		w.Part0 = torso
		w.Part1 = p
		w.Parent = p
		p.Parent = pack
		return p
	end
	local dark = Color3.fromRGB(40, 44, 52)
	local light = Color3.fromRGB(61, 224, 255)
	piece("Body", Vector3.new(1.4, 1.6, 0.6), back, Color3.fromRGB(70, 80, 95), Enum.Material.Metal)
	for _, sx in { -0.55, 0.55 } do
		local up = CFrame.Angles(0, 0, math.rad(90))
		piece("Tank", Vector3.new(1.8, 0.6, 0.6), back * CFrame.new(sx, 0, 0.25) * up, Color3.fromRGB(225, 230, 238), Enum.Material.SmoothPlastic, Enum.PartType.Cylinder)
		piece("Nozzle", Vector3.new(0.4, 0.5, 0.5), back * CFrame.new(sx, -1.05, 0.25) * up, dark, Enum.Material.Metal, Enum.PartType.Cylinder)
		local flame = piece("Flame", Vector3.new(1.2, 0.4, 0.4), back * CFrame.new(sx, -1.8, 0.25) * up, Color3.fromRGB(255, 160, 60), Enum.Material.Neon, Enum.PartType.Cylinder)
		flame.Transparency = 1
	end
	piece("Light", Vector3.new(0.9, 0.12, 0.05), back * CFrame.new(0, 0.4, 0.31), light, Enum.Material.Neon)
	-- imported booster pack model (Jetpack_T1), if there is one; flames stay
	local hide = {}
	for _, p in pack:GetChildren() do
		if p:IsA("BasePart") and p.Name ~= "Flame" then
			table.insert(hide, p)
		end
	end
	local WorldArt = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("WorldArt"))
	pcall(WorldArt.skin, pack, "Jetpack_T1", back * CFrame.new(0, 0, 0.15), Vector3.new(3.2, 2.9, 1.55) * 0.6, hide, light, torso)
	pack.Parent = character
end

local function onCharacter(player: Player, character: Model)
	task.spawn(function()
		pcall(attachBoosterPack, character)
	end)
	task.spawn(function()
		pcall(S.Blaster.give, player)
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
	local ok, err = pcall(function()
		data = S.Data.load(player)
	end)
	if not ok then
		warn("[Server] loading data failed: " .. tostring(err))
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
end

-- Rescue drone: if you fall off your station down to the planet, you're brought home.
-- (Planet landing spots come later.)
local Game = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Config"):WaitForChild("Game"))
task.spawn(function()
	while true do
		task.wait(1)
		for _, player in Players:GetPlayers() do
			local character = player.Character
			local hrp = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")
			if hrp and humanoid and not humanoid.Sit and hrp.Position.Y < Game.World.orbitHeight - 180 then
				local spawnCF = S.Station.spawnCFrame(player)
				if spawnCF and character then
					character:PivotTo(spawnCF)
					hrp.AssemblyLinearVelocity = Vector3.zero
					Remotes.event("Notify"):FireClient(player, "A rescue drone flew you home.", "info")
				end
			end
		end
	end
end)

Players.PlayerAdded:Connect(onPlayerAdded)
for _, player in Players:GetPlayers() do
	task.spawn(onPlayerAdded, player)
end
