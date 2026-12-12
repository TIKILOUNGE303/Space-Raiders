--!strict
-- Server entry point. Starts every service, then handles players joining and leaving.
local Players = game:GetService("Players")
local Remotes = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Remotes"))

local Services = script.Parent:WaitForChild("Services")
local S = {
	World = require(Services:WaitForChild("WorldService")),
	Data = require(Services:WaitForChild("DataService")),
	Station = require(Services:WaitForChild("StationService")),
	Ship = require(Services:WaitForChild("ShipService")),
	Loot = require(Services:WaitForChild("LootService")),
	Cargo = require(Services:WaitForChild("CargoService")),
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
start("Cargo", function()
	S.Cargo.init(S)
end)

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
	local humanoid = character:WaitForChild("Humanoid", 10) :: Humanoid?
	if humanoid then
		humanoid.Died:Connect(function()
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
