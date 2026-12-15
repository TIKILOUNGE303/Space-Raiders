--!strict
-- Every planet feels like its own place (Ryan, Dec 15): when you're on or near a planet you
-- get its sky tint, light weather close to you and its own background sound. All of it
-- runs on your device only and costs almost nothing (one small particle emitter that follows
-- your camera, one sound), so it stays fine on phones.
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Game = require(Shared:WaitForChild("Config"):WaitForChild("Game"))
local Sfx = require(Shared:WaitForChild("Sfx"))

local PlanetAtmos = {}

type Look = {
	tint: Color3,
	haze: Color3,
	sound: string,
	weather: { color: Color3, size: number, rate: number, speed: NumberRange, accel: Vector3, glow: number, life: number },
}
local LOOKS: { [string]: Look } = {
	mars = { tint = Color3.fromRGB(255, 228, 205), haze = Color3.fromRGB(200, 110, 70), sound = "Ambient_Mars",
		weather = { color = Color3.fromRGB(210, 120, 80), size = 0.35, rate = 18, speed = NumberRange.new(8, 14), accel = Vector3.new(6, -1, 2), glow = 0, life = 6 } },
	frostara = { tint = Color3.fromRGB(225, 240, 255), haze = Color3.fromRGB(190, 225, 250), sound = "Ambient_Frost",
		weather = { color = Color3.fromRGB(255, 255, 255), size = 0.3, rate = 30, speed = NumberRange.new(3, 6), accel = Vector3.new(1, -5, 0), glow = 0.2, life = 7 } },
	ember = { tint = Color3.fromRGB(255, 215, 190), haze = Color3.fromRGB(150, 60, 30), sound = "Ambient_Lava",
		weather = { color = Color3.fromRGB(255, 130, 40), size = 0.25, rate = 20, speed = NumberRange.new(2, 5), accel = Vector3.new(0, 3, 0), glow = 1, life = 5 } },
	verdan = { tint = Color3.fromRGB(228, 255, 225), haze = Color3.fromRGB(110, 170, 100), sound = "Ambient_Jungle",
		weather = { color = Color3.fromRGB(210, 255, 120), size = 0.22, rate = 14, speed = NumberRange.new(0.5, 2), accel = Vector3.new(0, 0.3, 0), glow = 0.8, life = 8 } },
	crystalis = { tint = Color3.fromRGB(238, 222, 255), haze = Color3.fromRGB(140, 100, 210), sound = "Ambient_Crystal",
		weather = { color = Color3.fromRGB(220, 170, 255), size = 0.25, rate = 16, speed = NumberRange.new(0.5, 2), accel = Vector3.zero, glow = 1, life = 4 } },
	jovia = { tint = Color3.fromRGB(255, 240, 215), haze = Color3.fromRGB(214, 170, 120), sound = "Ambient_Gas",
		weather = { color = Color3.fromRGB(240, 210, 170), size = 0.5, rate = 22, speed = NumberRange.new(25, 40), accel = Vector3.new(10, 0, 0), glow = 0, life = 3 } },
}

type Body = { key: string, centre: Vector3, reach: number }
local bodies: { Body } = {
	{ key = "mars", centre = Vector3.new(0, Game.World.planetCenterY, 0), reach = Game.World.planetSize / 2 + 300 },
}
for _, p in Game.Planets do
	table.insert(bodies, { key = p.key, centre = Game.planetPos(p), reach = p.size / 2 + 300 })
end

-- Which planet `pos` is on or near, or nil in open space.
function PlanetAtmos.planetAt(pos: Vector3): string?
	for _, b in bodies do
		if (pos - b.centre).Magnitude < b.reach then
			return b.key
		end
	end
	return nil
end

local current: string? = nil
local cc: ColorCorrectionEffect? = nil
local atmo: Atmosphere? = nil
local emitter: ParticleEmitter? = nil
local holder: Part? = nil
local sounds: { [string]: Sound } = {}

local function soundFor(name: string): Sound?
	if sounds[name] then
		return sounds[name]
	end
	local s = Sfx.make(name, game:GetService("SoundService"), true)
	if s then
		s.Volume = 0
		s:Play()
		sounds[name] = s
	end
	return s
end

local function fade(inst: Instance, props: { [string]: any }, secs: number)
	pcall(function()
		TweenService:Create(inst, TweenInfo.new(secs), props):Play()
	end)
end

local function apply(key: string?)
	current = key
	local look = key and LOOKS[key]
	if cc then
		fade(cc :: ColorCorrectionEffect, { TintColor = if look then look.tint else Color3.new(1, 1, 1) }, 2)
	end
	if atmo then
		fade(atmo :: Atmosphere, { Density = if look then 0.22 else 0, Haze = if look then 1.2 else 0 }, 2)
		if look then
			(atmo :: Atmosphere).Color = look.haze;
			(atmo :: Atmosphere).Decay = look.haze:Lerp(Color3.new(0, 0, 0), 0.4)
		end
	end
	for name, s in sounds do
		fade(s, { Volume = if look and look.sound == name then (Sfx.DEFS[name] and Sfx.DEFS[name].volume or 0.3) else 0 }, 2.5)
	end
	if look then
		local s = soundFor(look.sound)
		if s then
			fade(s, { Volume = Sfx.DEFS[look.sound] and Sfx.DEFS[look.sound].volume or 0.3 }, 2.5)
		end
	end
	local e = emitter
	if e then
		if look then
			local w = look.weather
			e.Color = ColorSequence.new(w.color)
			e.Size = NumberSequence.new(w.size)
			e.Rate = w.rate
			e.Speed = w.speed
			e.Acceleration = w.accel
			e.LightEmission = w.glow
			e.Lifetime = NumberRange.new(w.life * 0.7, w.life)
			e.Enabled = true
		else
			e.Enabled = false
		end
	end
end

function PlanetAtmos.init()
	pcall(function()
		local c = Instance.new("ColorCorrectionEffect")
		c.Name = "PlanetTint"
		c.Parent = Lighting
		cc = c
	end)
	pcall(function()
		-- the server removes Atmosphere for open space; this one is ours and starts clear
		local a = Instance.new("Atmosphere")
		a.Name = "PlanetAir"
		a.Density = 0
		a.Haze = 0
		a.Glare = 0
		a.Offset = 0.2
		a.Parent = Lighting
		atmo = a
	end)
	pcall(function()
		local p = Instance.new("Part")
		p.Name = "PlanetWeather"
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.Transparency = 1
		p.Size = Vector3.new(70, 1, 70)
		p.Parent = workspace.CurrentCamera
		holder = p
		local e = Instance.new("ParticleEmitter")
		e.Enabled = false
		e.EmissionDirection = Enum.NormalId.Bottom
		e.SpreadAngle = Vector2.new(30, 30)
		e.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.15, 0.2), NumberSequenceKeypoint.new(0.85, 0.3), NumberSequenceKeypoint.new(1, 1) })
		e.LightInfluence = 0.5
		e.Parent = p
		emitter = e
	end)
	task.spawn(function()
		while true do
			task.wait(0.5)
			pcall(function()
				local char = Players.LocalPlayer.Character
				local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
				if not hrp then
					return
				end
				local pos = hrp.CFrame.Position
				local key = PlanetAtmos.planetAt(pos)
				if key ~= current then
					apply(key)
				end
				local h = holder
				local cam = workspace.CurrentCamera
				if h and cam then
					h.CFrame = CFrame.new(cam.CFrame.Position + Vector3.new(0, 18, 0))
				end
			end)
		end
	end)
end

return PlanetAtmos
