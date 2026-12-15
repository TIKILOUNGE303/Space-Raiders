--!strict
-- Sounds and music (Ryan, Dec 13: the game was too quiet).
-- Every sound has a name. The game looks for a Sound with that name in
-- ReplicatedStorage.Audio (Ryan uploads the files and drops the Sounds there; any Roblox
-- library sound works too, just name it right). A name with no Sound stays silent.
--   Music_Calm, Music_Combat   background music (combat fades in near guardian drones)
--   Blaster_Shot, Scatter_Shot, Sword_Swing, Ship_Laser, Ship_Missile, Drone_Shot,
--   Explosion, Hit               one-shots, heard in 3D where they happen
--   Engine_Loop, Flight_Wind, Jetpack_Loop   loops (engines on every ship; wind on yours)
--   Ambient_Mars/Frost/Lava/Jungle/Crystal/Gas   planet ambience loops (PlanetAtmos)
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Debris = game:GetService("Debris")

local Sfx = {}

-- Base volume and how far away a 3D sound can be heard.
Sfx.DEFS = {
	Music_Calm = { volume = 0.25 },
	Music_Combat = { volume = 0.35 },
	Blaster_Shot = { volume = 0.6, range = 160 },
	Scatter_Shot = { volume = 0.7, range = 140 },
	Sword_Swing = { volume = 0.6, range = 80 },
	Ship_Laser = { volume = 0.7, range = 400 },
	Ship_Missile = { volume = 0.7, range = 400 },
	Drone_Shot = { volume = 0.5, range = 200 },
	Explosion = { volume = 0.8, range = 500 },
	Hit = { volume = 0.5, range = 120 },
	Engine_Loop = { volume = 0.45, range = 250 },
	Flight_Wind = { volume = 0.3 },
	Jetpack_Loop = { volume = 0.35, range = 120 }, -- 30% quieter (Ryan, Dec 13)
	-- planet ambience (Ryan, Dec 15), heard while you're on a planet
	Ambient_Mars = { volume = 0.3 },
	Ambient_Frost = { volume = 0.3 },
	Ambient_Lava = { volume = 0.35 },
	Ambient_Jungle = { volume = 0.3 },
	Ambient_Crystal = { volume = 0.3 },
	Ambient_Gas = { volume = 0.35 },
} :: { [string]: { volume: number, range: number? } }

-- The Sound to copy for `name`, or nil if Ryan hasn't added it yet.
function Sfx.template(name: string): Sound?
	local folder = ReplicatedStorage:FindFirstChild("Audio")
	if not folder then
		return nil
	end
	local found = folder:FindFirstChild(name)
	if not found then
		local low = string.lower(name)
		for _, c in folder:GetChildren() do
			if string.lower(c.Name) == low then
				found = c
				break
			end
		end
	end
	return if found and found:IsA("Sound") then found else nil
end

-- A fresh copy of `name` set up for `parent` (nil if there's no such sound).
function Sfx.make(name: string, parent: Instance, looped: boolean?): Sound?
	local t = Sfx.template(name)
	if not t then
		return nil
	end
	local s = t:Clone()
	local def = Sfx.DEFS[name]
	s.Name = name
	if def then
		s.Volume = def.volume * (if t.Volume > 0 then t.Volume / 0.5 else 1)
		if def.range then
			s.RollOffMode = Enum.RollOffMode.InverseTapered
			s.RollOffMinDistance = 12
			s.RollOffMaxDistance = def.range
		end
	end
	s.Looped = looped == true
	s.Parent = parent
	return s
end

-- Play a one-shot at a spot in the world (everyone nearby hears it when called on the
-- server). `pitch` varies it a little.
function Sfx.playAt(name: string, pos: Vector3, pitch: number?)
	if not Sfx.template(name) then
		return
	end
	local a = Instance.new("Attachment")
	a.Name = "Sfx_" .. name
	a.WorldPosition = pos
	a.Parent = workspace.Terrain
	local s = Sfx.make(name, a)
	if not s then
		a:Destroy()
		return
	end
	local snd = s :: Sound
	snd.PlaybackSpeed = (pitch or 1) * (0.94 + math.random() * 0.12)
	snd:Play()
	Debris:AddItem(a, math.max(1, snd.TimeLength + 0.5))
end

return Sfx
