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

S.World.init()
S.Data.init()
S.Station.init(S)
S.Ship.init(S)
S.Loot.init(S)
S.Cargo.init(S)

local function onCharacter(player: Player, character: Model)
	local spawnCF = S.Station.spawnCFrame(player)
	if spawnCF then
		local hrp = character:WaitForChild("HumanoidRootPart", 10) :: BasePart?
		if hrp then
			task.wait() -- let the character finish loading
			character:PivotTo(spawnCF)
		end
	end
	local humanoid = character:WaitForChild("Humanoid") :: Humanoid
	humanoid.Died:Connect(function()
		task.wait(Players.RespawnTime)
		if player.Parent then
			player:LoadCharacterAsync()
		end
	end)
end

local function onPlayerAdded(player: Player)
	local data = S.Data.load(player)
	if not player.Parent then
		return
	end
	S.Station.spawn(player, data)
	player.CharacterAdded:Connect(function(character)
		onCharacter(player, character)
	end)
	player:LoadCharacterAsync()
	S.Data.push(player)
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
