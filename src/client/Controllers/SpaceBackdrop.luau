--!strict
-- Space background (only on this screen, never sent to other players): colourful nebula
-- clouds, a faint galaxy band, two far-away planets, and meteors / comets streaking past now
-- and then. It all moves with the camera so it always looks infinitely far away.
-- Built-in textures only, few parts, so it stays cheap on phones.
local RunService = game:GetService("RunService")

local SpaceBackdrop = {}

local SMOKE = "rbxasset://textures/particles/smoke_main.dds"
local SPARK = "rbxasset://textures/particles/sparkles_main.dds"
local FAR = 3600 -- how far away the backdrop sits

local holder: Model
local center: Part
local rng = Random.new()

local function quiet(p: BasePart)
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
end

local function anchorPart(name: string, cf: CFrame, size: Vector3): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.Transparency = 1
	p.CFrame = cf
	quiet(p)
	p.Parent = holder
	return p
end

-- A big soft glowing cloud made of slow, huge particles.
local function nebula(dir: Vector3, size: number, colorA: Color3, colorB: Color3, faint: boolean?)
	local p = anchorPart("Nebula", CFrame.new(dir.Unit * FAR), Vector3.new(size * 0.5, size * 0.3, size * 0.5))
	local e = Instance.new("ParticleEmitter")
	e.Texture = SMOKE
	e.Shape = Enum.ParticleEmitterShape.Box
	e.LightEmission = 1
	e.LightInfluence = 0
	e.Color = ColorSequence.new(colorA, colorB)
	e.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, size * 0.35),
		NumberSequenceKeypoint.new(1, size * 0.55),
	})
	e.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.25, if faint then 0.75 else 0.5),
		NumberSequenceKeypoint.new(0.75, if faint then 0.75 else 0.5),
		NumberSequenceKeypoint.new(1, 1),
	})
	e.Lifetime = NumberRange.new(30, 40)
	e.Rate = if faint then 0.12 else 0.6 -- few, huge particles: cheap to draw
	e.Speed = NumberRange.new(0)
	e.Rotation = NumberRange.new(0, 360)
	e.RotSpeed = NumberRange.new(-2, 2)
	e.LockedToPart = true
	e.Parent = p
	-- fill it in straight away instead of waiting for the clouds to drift in
	pcall(function()
		e:Emit(if faint then 4 else 18)
	end)
end

-- Dense starfield on top of the built-in stars: many small twinkling stars in a few
-- colours, spread all around (12 emitters, ~1,500 particles in total: fine on phones).
local function starfield()
	local colors = {
		ColorSequence.new(Color3.fromRGB(255, 255, 255)),
		ColorSequence.new(Color3.fromRGB(180, 210, 255)),
		ColorSequence.new(Color3.fromRGB(255, 220, 190)),
		ColorSequence.new(Color3.fromRGB(230, 190, 255)),
	}
	for i = 1, 12 do
		-- spread the boxes evenly over the sphere (golden-angle spiral)
		local y = 1 - (i - 0.5) / 12 * 2
		local r = math.sqrt(1 - y * y)
		local a = i * 2.39996
		local dir = Vector3.new(math.cos(a) * r, y, math.sin(a) * r)
		local p = anchorPart("Stars", CFrame.lookAt(dir * FAR * 0.9, Vector3.zero), Vector3.new(2600, 2600, 40))
		local e = Instance.new("ParticleEmitter")
		e.Texture = SPARK
		e.Shape = Enum.ParticleEmitterShape.Box
		e.LightEmission = 1
		e.LightInfluence = 0
		e.Color = colors[(i - 1) % #colors + 1]
		e.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0),
			NumberSequenceKeypoint.new(0.15, 7),
			NumberSequenceKeypoint.new(0.85, 7),
			NumberSequenceKeypoint.new(1, 0),
		})
		e.Transparency = NumberSequence.new(0.15)
		e.Lifetime = NumberRange.new(40, 60)
		e.Rate = 2.5
		e.Speed = NumberRange.new(0)
		e.LockedToPart = true
		e.Parent = p
		pcall(function()
			e:Emit(120)
		end)
	end
end

-- Faint band of tiny stars across the sky (a slice of the galaxy).
local function galaxyBand()
	local tilt = CFrame.Angles(math.rad(25), math.rad(30), math.rad(15))
	for i = 0, 7 do
		local a = i / 8 * math.pi * 2
		local cf = tilt * CFrame.Angles(0, a, 0) * CFrame.new(0, 0, -FAR)
		local p = anchorPart("GalaxyBand", cf, Vector3.new(1400, 40, 60))
		local stars = Instance.new("ParticleEmitter")
		stars.Texture = SPARK
		stars.Shape = Enum.ParticleEmitterShape.Box
		stars.LightEmission = 1
		stars.LightInfluence = 0
		stars.Color = ColorSequence.new(Color3.fromRGB(220, 230, 255), Color3.fromRGB(255, 210, 240))
		stars.Size = NumberSequence.new(8)
		stars.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.2, 0.2),
			NumberSequenceKeypoint.new(0.8, 0.2),
			NumberSequenceKeypoint.new(1, 1),
		})
		stars.Lifetime = NumberRange.new(20, 30)
		stars.Rate = 8
		stars.Speed = NumberRange.new(0)
		stars.LockedToPart = true
		stars.Parent = p
		local glow = Instance.new("ParticleEmitter")
		glow.Texture = SMOKE
		glow.Shape = Enum.ParticleEmitterShape.Box
		glow.LightEmission = 1
		glow.LightInfluence = 0
		glow.Color = ColorSequence.new(Color3.fromRGB(120, 110, 200), Color3.fromRGB(80, 140, 210))
		glow.Size = NumberSequence.new(420)
		glow.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.35, 0.62),
			NumberSequenceKeypoint.new(0.65, 0.62),
			NumberSequenceKeypoint.new(1, 1),
		})
		glow.Lifetime = NumberRange.new(30, 40)
		glow.Rate = 0.5
		glow.Speed = NumberRange.new(0)
		glow.Rotation = NumberRange.new(0, 360)
		glow.LockedToPart = true
		glow.Parent = p
		pcall(function()
			stars:Emit(160)
			glow:Emit(14)
		end)
	end
end

local function planet(dir: Vector3, dist: number, size: number, color: Color3, ring: Color3?)
	local pos = dir.Unit * dist
	local ball = Instance.new("Part")
	ball.Name = "FarPlanet"
	ball.Shape = Enum.PartType.Ball
	ball.Size = Vector3.one * size
	ball.CFrame = CFrame.new(pos)
	ball.Material = Enum.Material.Neon
	ball.Color = color
	ball.Transparency = 0.3
	quiet(ball)
	ball.Parent = holder
	if ring then
		local r = Instance.new("Part")
		r.Name = "FarPlanetRing"
		r.Shape = Enum.PartType.Cylinder
		r.Size = Vector3.new(2, math.min(size * 2.1, 2048), math.min(size * 2.1, 2048))
		r.CFrame = CFrame.lookAt(pos, Vector3.zero) * CFrame.Angles(math.rad(70), math.rad(10), 0) * CFrame.Angles(0, 0, math.rad(90))
		r.Material = Enum.Material.Neon
		r.Color = ring
		r.Transparency = 0.55
		quiet(r)
		r.Parent = holder
	end
end

-- One meteor (fast, small, orange) or comet (slower, long blue-white tail) across the sky.
local function streak(comet: boolean)
	local cam = workspace.CurrentCamera
	if not cam then
		return
	end
	local dist = if comet then 2600 else rng:NextNumber(1200, 2000)
	local look = cam.CFrame.LookVector
	-- somewhere in front-ish of the camera so players actually see it
	local dir = (look + Vector3.new(rng:NextNumber(-0.8, 0.8), rng:NextNumber(0.1, 0.7), rng:NextNumber(-0.8, 0.8))).Unit
	local start = dir * dist
	local side = dir:Cross(Vector3.yAxis)
	if side.Magnitude < 0.1 then
		side = Vector3.xAxis
	end
	local travel = (side.Unit * rng:NextNumber(-1, 1) + Vector3.new(0, -0.35, 0)).Unit * (if comet then 900 else 1400)
	local head = Instance.new("Part")
	head.Name = if comet then "Comet" else "Meteor"
	head.Shape = Enum.PartType.Ball
	head.Size = Vector3.one * (if comet then 14 else 6)
	head.Material = Enum.Material.Neon
	head.Color = if comet then Color3.fromRGB(200, 240, 255) else Color3.fromRGB(255, 190, 120)
	quiet(head)
	local a0 = Instance.new("Attachment")
	a0.Position = Vector3.new(0, head.Size.Y * 0.5, 0)
	a0.Parent = head
	local a1 = Instance.new("Attachment")
	a1.Position = Vector3.new(0, -head.Size.Y * 0.5, 0)
	a1.Parent = head
	local trail = Instance.new("Trail")
	trail.Attachment0 = a0
	trail.Attachment1 = a1
	trail.LightEmission = 1
	trail.LightInfluence = 0
	trail.FaceCamera = true
	trail.Lifetime = if comet then 2.2 else 0.5
	trail.Color = if comet
		then ColorSequence.new(Color3.fromRGB(200, 240, 255), Color3.fromRGB(90, 140, 255))
		else ColorSequence.new(Color3.fromRGB(255, 230, 160), Color3.fromRGB(255, 90, 40))
	trail.Transparency = NumberSequence.new(0.1, 1)
	trail.WidthScale = NumberSequence.new(1, 0)
	trail.Parent = head
	head.Parent = holder
	local duration = if comet then 7 else 1.6
	local t = 0
	local conn: RBXScriptConnection? = nil
	conn = RunService.RenderStepped:Connect(function(dt: number)
		t += dt
		if t >= duration or not head.Parent then
			if conn then
				conn:Disconnect()
			end
			head:Destroy()
			return
		end
		-- positions are relative to the backdrop centre, which follows the camera
		head.CFrame = center.CFrame * CFrame.new(start + travel * (t / duration))
	end)
end

function SpaceBackdrop.init()
	local cam = workspace.CurrentCamera
	holder = Instance.new("Model")
	holder.Name = "SpaceBackdrop"
	center = Instance.new("Part")
	center.Name = "Center"
	center.Size = Vector3.one
	center.Transparency = 1
	quiet(center)
	center.Parent = holder
	holder.PrimaryPart = center

	nebula(Vector3.new(1, 0.35, -0.6), 1600, Color3.fromRGB(190, 70, 255), Color3.fromRGB(255, 80, 170))
	nebula(Vector3.new(-0.8, 0.2, 0.9), 1800, Color3.fromRGB(40, 170, 255), Color3.fromRGB(90, 255, 220))
	nebula(Vector3.new(-0.3, 0.75, -1), 1200, Color3.fromRGB(255, 120, 60), Color3.fromRGB(255, 70, 140))
	nebula(Vector3.new(0.9, -0.3, 0.8), 1400, Color3.fromRGB(80, 90, 255), Color3.fromRGB(170, 70, 255))
	nebula(Vector3.new(0.1, -0.6, -1), 1500, Color3.fromRGB(40, 220, 180), Color3.fromRGB(60, 120, 255))
	nebula(Vector3.new(-1, -0.4, -0.2), 1700, Color3.fromRGB(255, 60, 120), Color3.fromRGB(140, 60, 255))
	nebula(Vector3.new(0.2, 0.9, 0.6), 1600, Color3.fromRGB(60, 200, 255), Color3.fromRGB(150, 90, 255))
	nebula(Vector3.new(0.6, 0.1, -1), 1300, Color3.fromRGB(255, 170, 60), Color3.fromRGB(255, 90, 90))
	-- faint colour wash behind everything so the sky is never flat black
	for _, d in { Vector3.xAxis, -Vector3.xAxis, Vector3.zAxis, -Vector3.zAxis, Vector3.yAxis, -Vector3.yAxis } do
		nebula(d, 2600, Color3.fromRGB(60, 40, 130), Color3.fromRGB(30, 70, 140), true)
	end
	pcall(starfield)
	galaxyBand()
	planet(Vector3.new(-1, 0.45, -0.5), 4200, 700, Color3.fromRGB(214, 150, 92), Color3.fromRGB(240, 210, 160))
	planet(Vector3.new(0.7, 0.55, 1), 4000, 260, Color3.fromRGB(110, 190, 255), nil)

	holder.Parent = cam or workspace
	RunService.RenderStepped:Connect(function()
		local c = workspace.CurrentCamera
		if c then
			if holder.Parent ~= c then
				holder.Parent = c
			end
			holder:PivotTo(CFrame.new(c.CFrame.Position))
		end
	end)

	-- meteors every few seconds, a comet now and then
	task.spawn(function()
		local sinceComet = 0
		while true do
			local wait = rng:NextNumber(5, 12)
			task.wait(wait)
			sinceComet += wait
			local comet = sinceComet > 45 and rng:NextNumber() < 0.5
			if comet then
				sinceComet = 0
			end
			pcall(streak, comet)
		end
	end)
end

-- For tests.
SpaceBackdrop._holder = function(): Model
	return holder
end
SpaceBackdrop._streak = streak

return SpaceBackdrop
