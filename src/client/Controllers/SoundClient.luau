--!strict
-- Music and the sounds that run all the time (Ryan, Dec 13: the game was too quiet).
--   Music: Music_Calm plays softly; Music_Combat fades in when a guardian drone is close.
--   Engines: every ship hums (Engine_Loop), higher and louder the faster it flies.
--   Flight: wind (Flight_Wind) while you fly, louder with speed.
--   Booster pack: Jetpack_Loop while yours is firing.
-- The sound files live in ReplicatedStorage.Audio (see Shared/Sfx). "Music" on the menu turns
-- the music on and off.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Sfx = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Sfx"))
local Jetpack = require(script.Parent:WaitForChild("Jetpack"))

local SoundClient = {}
local player = Players.LocalPlayer

SoundClient.musicOn = true
local calm: Sound? = nil
local combat: Sound? = nil
local wind: Sound? = nil
local jet: Sound? = nil
local danger = 0 -- 0..1, how close the nearest drone is (smoothed)
local engines: { [Model]: Sound } = {}

local DRONE_NEAR = 180 -- studs: combat music fully in at half this, starts at this

-- 2D sound for this player only (music, wind)
local function flat(name: string): Sound?
	local s = Sfx.make(name, game:GetService("SoundService"), true)
	if s then
		s.Volume = 0
		s:Play()
	end
	return s
end

local function myPos(): Vector3?
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	return if hrp then hrp.CFrame.Position else nil
end

local function nearestDrone(pos: Vector3): number
	local best = math.huge
	local folder = workspace:FindFirstChild("Drones")
	if not folder then
		return best
	end
	for _, m in folder:GetChildren() do
		if m:IsA("Model") then
			local p = m.PrimaryPart or m:FindFirstChildWhichIsA("BasePart")
			if p then
				best = math.min(best, (p.CFrame.Position - pos).Magnitude)
			end
		end
	end
	return best
end

local function fade(s: Sound?, target: number, dt: number, rate: number?)
	if not s then
		return
	end
	local snd = s :: Sound
	local k = math.min(1, dt * (rate or 1.5))
	snd.Volume += (target - snd.Volume) * k
end

-- engine hum on every ship in the world
local function updateEngines()
	local ships = workspace:FindFirstChild("Ships")
	local seen: { [Model]: boolean } = {}
	if ships then
		for _, m in ships:GetChildren() do
			if m:IsA("Model") and m.PrimaryPart then
				seen[m] = true
				local s = engines[m]
				if not s then
					local made = Sfx.make("Engine_Loop", m.PrimaryPart :: BasePart, true)
					if made then
						made:Play()
						engines[m] = made
						s = made
					end
				end
				if s then
					local root = m.PrimaryPart :: BasePart
					local speed = root.AssemblyLinearVelocity.Magnitude
					local maxSpeed = (m:GetAttribute("MaxSpeed") :: number?) or 60
					local f = math.clamp(speed / math.max(20, maxSpeed), 0, 1.2)
					local base = (Sfx.DEFS.Engine_Loop.volume)
					local snd = s :: Sound
					snd.PlaybackSpeed = 0.7 + f * 0.6
					snd.Volume = base * (0.35 + 0.65 * f)
				end
			end
		end
	end
	for m, s in engines do
		if not seen[m] then
			s:Destroy()
			engines[m] = nil
		end
	end
end

local function step(dt: number)
	-- music: calm all the time, combat fades in near drones
	local pos = myPos()
	local want = 0
	if pos then
		local d = nearestDrone(pos)
		want = math.clamp((DRONE_NEAR - d) / (DRONE_NEAR * 0.5), 0, 1)
	end
	danger += (want - danger) * math.min(1, dt * (if want > danger then 2 else 0.4))
	local on = if SoundClient.musicOn then 1 else 0
	fade(calm, on * Sfx.DEFS.Music_Calm.volume * (1 - danger * 0.8), dt)
	fade(combat, on * Sfx.DEFS.Music_Combat.volume * danger, dt)

	-- wind while you fly your ship
	local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	local seat = hum and hum.SeatPart
	local flying = 0
	if seat then
		local v = seat.AssemblyLinearVelocity.Magnitude
		flying = math.clamp(v / 120, 0, 1)
	end
	fade(wind, Sfx.DEFS.Flight_Wind.volume * flying, dt, 3)
	if wind then
		(wind :: Sound).PlaybackSpeed = 0.8 + flying * 0.5
	end

	-- your booster pack
	local boosting = Jetpack.isBoosting()
	if boosting and not jet then
		local hrp = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
		if hrp then
			jet = Sfx.make("Jetpack_Loop", hrp, true)
			if jet then
				(jet :: Sound):Play()
			end
		end
	elseif jet and (not boosting or not (jet :: Sound).Parent) then
		(jet :: Sound):Destroy()
		jet = nil
	end
end

function SoundClient.setMusic(on: boolean)
	SoundClient.musicOn = on
end

function SoundClient.init()
	-- sounds may arrive after the game starts (Ryan adds them in Studio), so keep trying
	task.spawn(function()
		while not (calm and combat and wind) do
			calm = calm or flat("Music_Calm")
			combat = combat or flat("Music_Combat")
			wind = wind or flat("Flight_Wind")
			task.wait(5)
		end
	end)
	task.spawn(function()
		while true do
			pcall(updateEngines)
			task.wait(0.15)
		end
	end)
	RunService.RenderStepped:Connect(function(dt)
		pcall(step, dt)
	end)
end

return SoundClient
