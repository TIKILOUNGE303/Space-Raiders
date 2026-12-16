--!strict
-- On-foot gear. Every player carries a loadout of 2 weapons + 1 gadget (tool bar: tap on
-- phones, 1-3 on PC) and wears a booster pack. Gear is bought and upgraded (T1-T6) at the
-- Armory module; the loadout can be changed anywhere from the Gear window.
--   Weapons: Blaster (range), Scatter Blaster (close spread), Energy Sword (melee).
--   Gadgets: Shield Bubble (no damage for
--   a few seconds), Scanner Pulse (client highlights loot/players/drones).
-- Weapons hurt guardian drones and other players (not party partners or new players).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")
local Debris = game:GetService("Debris")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")
local Gear = require(Config:WaitForChild("Gear"))
local Items = require(Config:WaitForChild("Items"))
local StationConfig = require(Config:WaitForChild("Station"))
local Util = require(Shared:WaitForChild("Util"))
local ShipCost = require(Shared:WaitForChild("ShipCost"))
local WorldArt = require(Shared:WaitForChild("WorldArt"))
local Sfx = require(Shared:WaitForChild("Sfx"))
local Remotes = require(Shared:WaitForChild("Remotes"))

local GearService = {}
local S: any
local lastUse: { [Player]: { [string]: number } } = {}

local function glowOf(tier: number): Color3
	return Util.color(Gear.TIER_GLOW[math.clamp(tier, 1, 6)])
end

local function gearOf(player: Player): any
	local data = S and S.Data.get(player)
	if not data then
		return Gear.defaultData()
	end
	data.gear = Gear.migrate(data.gear, data.blasterTier)
	return data.gear
end

function GearService.tierOf(player: Player, id: string): number
	return math.clamp(Gear.tier(gearOf(player), id), 1, 6)
end

local function weld(a: BasePart, b: BasePart)
	local w = Instance.new("WeldConstraint")
	w.Part0 = a
	w.Part1 = b
	w.Parent = b
end

----------------------------------------------------------------------------------------
-- Tools
----------------------------------------------------------------------------------------
local ART_SIZE = {
	blaster = Vector3.new(1.05, 1.65, 4.4) * 0.6,
	scatter = Vector3.new(1.35, 1.55, 3.05) * 0.75,
	sword = Vector3.new(1.9, 0.5, 9.25) * 0.55,
	shield = Vector3.new(0.9, 0.55, 1.1),
	scanner = Vector3.new(0.9, 1.0, 1.1),
}

-- Colors for imported gear art (it comes in plain gray): a bright shell, the tier colour on
-- the accents, dark trim. T5-T6 get a dark shell so their gold/red really shows.
function GearService.colors(tier: number): { main: Color3, accent: Color3, trim: Color3 }
	local glow = Color3.fromHex(Gear.TIER_GLOW[tier] or "#FFFFFF")
	local shell = if tier >= 5 then Color3.fromRGB(52, 54, 64) elseif tier >= 3 then Color3.fromRGB(205, 212, 226) else Color3.fromRGB(232, 234, 240)
	local accent = if tier == 1 then Color3.fromRGB(230, 130, 50) else glow:Lerp(Color3.new(0, 0, 0), 0.25)
	return { main = shell, accent = accent, trim = Color3.fromRGB(38, 42, 50) }
end

function GearService.makeTool(id: string, tier: number): Tool?
	local def = Gear.byId[id]
	if not def or def.kind == "pack" then
		return nil
	end
	local tool = Instance.new("Tool")
	tool.Name = def.name
	tool.ToolTip = def.name .. " T" .. tier
	tool.CanBeDropped = false
	tool.RequiresHandle = true
	tool:SetAttribute("GearId", id)
	tool:SetAttribute("Tier", tier)
	local glow = glowOf(tier)
	local handle = Instance.new("Part")
	handle.Name = "Handle"
	handle.Size = Vector3.new(0.5, 1.1, 0.7)
	handle.Color = Color3.fromRGB(46, 50, 60)
	handle.Material = Enum.Material.Metal
	handle.CanCollide = false
	handle.Massless = true
	handle.Parent = tool
	local function piece(name: string, size: Vector3, off: CFrame, color: Color3, mat: Enum.Material, shape: Enum.PartType?)
		local p = Instance.new("Part")
		p.Name = name
		p.Size = size
		p.Color = color
		p.Material = mat
		p.CanCollide = false
		p.Massless = true
		if shape then
			p.Shape = shape
		end
		p.CFrame = handle.CFrame * off
		p.Parent = tool
		weld(handle, p)
		return p
	end
	local art = def.art and WorldArt.clone((def.art :: string) .. "_T" .. tier, { size = ART_SIZE[id], light = glow, anchored = false })
	if art and art.PrimaryPart then
		handle.Transparency = 1
		local sz = ART_SIZE[id] or Vector3.one
		if id == "sword" then
			-- grip end in the hand, blade pointing forward (-Z)
			art:PivotTo(handle.CFrame * CFrame.new(0, 0, -sz.Z / 2 + 0.4))
			-- make sure the glowing blade is in front of the hand, whichever way the model
			-- was made (Ryan saw it held backwards)
			local sum, n = Vector3.zero, 0
			for _, p in art:GetDescendants() do
				if p:IsA("BasePart") and string.find(string.lower(p.Name), "light") then
					sum += p.CFrame.Position
					n += 1
				end
			end
			local pivot = art:GetPivot()
			if n > 0 and pivot:PointToObjectSpace(sum / n).Z > 0 then
				-- blade is on the hand side: spin the sword end for end
				art:PivotTo(pivot * CFrame.Angles(0, math.pi, 0))
			end
		elseif def.kind == "gadget" then
			art:PivotTo(handle.CFrame * CFrame.new(0, 0.4, -sz.Z * 0.3))
		else
			art:PivotTo(handle.CFrame * CFrame.new(0, 0.35, -sz.Z * 0.3))
			-- guns: the glowing muzzle/cells sit toward the front; if the model came in the
			-- other way round, turn it (Ryan's Dec 13 blasters were backwards)
			local sum, n = Vector3.zero, 0
			for _, p in art:GetDescendants() do
				if p:IsA("BasePart") and string.find(string.lower(p.Name), "light") then
					sum += p.CFrame.Position
					n += 1
				end
			end
			local pivot = art:GetPivot()
			if n > 0 and pivot:PointToObjectSpace(sum / n).Z > 0 then
				art:PivotTo(pivot * CFrame.Angles(0, math.pi, 0))
			end
		end
		WorldArt.paint(art, GearService.colors(tier))
		tool:SetAttribute("Imported", true)
		weld(handle, art.PrimaryPart)
		art.Name = "Model"
		art.Parent = tool
	elseif id == "blaster" then
		piece("Body", Vector3.new(0.6, 0.6, 1.9), CFrame.new(0, 0.75, -0.55), Color3.fromRGB(225, 230, 238), Enum.Material.SmoothPlastic)
		piece("Barrel", Vector3.new(0.3, 0.3, 0.8), CFrame.new(0, 0.8, -1.85), Color3.fromRGB(40, 44, 52), Enum.Material.Metal)
		piece("Glow", Vector3.new(0.62, 0.15, 1.2), CFrame.new(0, 1.02, -0.5), glow, Enum.Material.Neon)
		piece("Tip", Vector3.new(0.34, 0.34, 0.1), CFrame.new(0, 0.8, -2.28), glow, Enum.Material.Neon)
	elseif id == "scatter" then
		piece("Body", Vector3.new(0.8, 0.7, 2.2), CFrame.new(0, 0.75, -0.7), Color3.fromRGB(200, 120, 60), Enum.Material.SmoothPlastic)
		for _, x in { -0.2, 0.2 } do
			piece("Barrel", Vector3.new(0.6, 0.35, 0.35), CFrame.new(x, 0.85, -2.0) * CFrame.Angles(0, math.rad(90), 0), Color3.fromRGB(40, 44, 52), Enum.Material.Metal, Enum.PartType.Cylinder)
		end
		piece("Glow", Vector3.new(0.82, 0.12, 1.4), CFrame.new(0, 1.12, -0.6), glow, Enum.Material.Neon)
		piece("Tip", Vector3.new(0.75, 0.4, 0.1), CFrame.new(0, 0.85, -2.32), glow, Enum.Material.Neon)
	elseif id == "sword" then
		handle.Size = Vector3.new(0.35, 1.2, 0.35)
		piece("Guard", Vector3.new(1.1, 0.25, 0.4), CFrame.new(0, 0.6, 0), Color3.fromRGB(225, 230, 238), Enum.Material.Metal)
		local blade = piece("Blade", Vector3.new(0.2, 4.2, 0.45), CFrame.new(0, 2.85, 0), glow, Enum.Material.Neon)
		blade.Transparency = 0.15
		local l = Instance.new("PointLight")
		l.Color = glow
		l.Range = 8
		l.Parent = blade
	else
		-- gadget: a little device on your wrist/hand
		local body = piece("Body", Vector3.new(0.9, 0.9, 0.9), CFrame.new(0, 0.8, -0.2), Color3.fromRGB(70, 80, 95), Enum.Material.Metal, Enum.PartType.Ball)
		body.Size = Vector3.one * 0.9
		piece("Glow", Vector3.new(0.12, 1.0, 1.0), CFrame.new(0, 0.8, -0.2) * CFrame.Angles(0, 0, math.rad(90)), glow, Enum.Material.Neon, Enum.PartType.Cylinder)
	end
	-- the built-in sword blade runs along +Y, so it's tipped forward (the hand's front is -Z,
	-- like the guns; the old -90 degrees pointed the blade backwards); imported swords already
	-- point forward like the guns
	local builtInSword = id == "sword" and not tool:GetAttribute("Imported")
	tool.Grip = if builtInSword then CFrame.new(0, -0.3, 0) * CFrame.Angles(math.rad(90), 0, 0) else CFrame.new(0, -0.1, 0.1)
	return tool
end

-- The booster pack on the character's back, looks better each tier.
function GearService.attachPack(player: Player, character: Model)
	local torso = (character:WaitForChild("UpperTorso", 5) or character:FindFirstChild("Torso")) :: BasePart?
	if not torso then
		return
	end
	local old = character:FindFirstChild("BoosterPack")
	if old then
		old:Destroy()
	end
	local tier = GearService.tierOf(player, "jetpack")
	local glow = glowOf(tier)
	local pack = Instance.new("Model")
	pack.Name = "BoosterPack"
	pack:SetAttribute("Tier", tier)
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
		weld(torso, p)
		p.Parent = pack
		return p
	end
	local dark = Color3.fromRGB(40, 44, 52)
	local s = 1 + (tier - 1) * 0.06
	local bodyColor = if tier >= 5 then Color3.fromRGB(40, 40, 46) elseif tier >= 3 then Color3.fromRGB(90, 96, 110) else Color3.fromRGB(70, 80, 95)
	piece("Body", Vector3.new(1.4, 1.6, 0.6) * s, back, bodyColor, Enum.Material.Metal)
	for _, sx in { -0.55, 0.55 } do
		local up = CFrame.Angles(0, 0, math.rad(90))
		piece("Tank", Vector3.new(1.8, 0.6, 0.6) * s, back * CFrame.new(sx * s, 0, 0.25) * up, Color3.fromRGB(225, 230, 238), Enum.Material.SmoothPlastic, Enum.PartType.Cylinder)
		piece("Nozzle", Vector3.new(0.4, 0.5, 0.5) * s, back * CFrame.new(sx * s, -1.05 * s, 0.25) * up, dark, Enum.Material.Metal, Enum.PartType.Cylinder)
		local flame = piece("Flame", Vector3.new(1.2 + tier * 0.15, 0.4, 0.4), back * CFrame.new(sx * s, -1.8 * s - tier * 0.07, 0.25) * up, glow:Lerp(Color3.fromRGB(255, 160, 60), 0.5), Enum.Material.Neon, Enum.PartType.Cylinder)
		flame.Transparency = 1
		-- exhaust is a stream of smoke with a warm glow at the nozzle (Ryan, Dec 16: the
		-- neon cylinder looked like a white tube). The part stays invisible; Jetpack.luau
		-- switches these emitters on while you boost. Small and subtle (Ryan: "nothing crazy"), low rates for phones.
		local hot = glow:Lerp(Color3.fromRGB(255, 150, 50), 0.6)
		local fire = Instance.new("ParticleEmitter")
		fire.Name = "ExhaustGlow"
		fire.Texture = "rbxasset://textures/particles/fire_main.dds"
		fire.EmissionDirection = Enum.NormalId.Left -- the flame's -X points down out of the nozzle
		fire.Color = ColorSequence.new(hot)
		fire.LightEmission = 1
		fire.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.35), NumberSequenceKeypoint.new(1, 0.05) })
		fire.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.1), NumberSequenceKeypoint.new(1, 1) })
		fire.Lifetime = NumberRange.new(0.12, 0.2)
		fire.Rate = 20
		fire.Speed = NumberRange.new(7, 9)
		fire.SpreadAngle = Vector2.new(6, 6)
		fire.Enabled = false
		fire.Parent = flame
		local smoke = Instance.new("ParticleEmitter")
		smoke.Name = "ExhaustSmoke"
		smoke.Texture = "rbxasset://textures/particles/smoke_main.dds"
		smoke.EmissionDirection = Enum.NormalId.Left
		smoke.Color = ColorSequence.new(Color3.fromRGB(215, 215, 220):Lerp(glow, 0.15), Color3.fromRGB(150, 150, 158))
		smoke.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.2), NumberSequenceKeypoint.new(1, 0.8 + tier * 0.05) })
		smoke.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(1, 1) })
		smoke.Lifetime = NumberRange.new(0.45, 0.7)
		smoke.Rate = 10
		smoke.Speed = NumberRange.new(5, 8)
		smoke.Drag = 2.5
		smoke.Acceleration = Vector3.new(0, 1.5, 0) -- puffs slow down and drift a little
		smoke.RotSpeed = NumberRange.new(-60, 60)
		smoke.Rotation = NumberRange.new(0, 360)
		smoke.SpreadAngle = Vector2.new(5, 5)
		smoke.Enabled = false
		smoke.Parent = flame
		if tier >= 3 then
			-- little stabilizer wings
			piece("Wing", Vector3.new(0.15, 0.9, 0.9 + (tier - 3) * 0.2), back * CFrame.new(sx * (1.05 + tier * 0.05), 0.2, 0.1) * CFrame.Angles(0, 0, math.rad(sx * 20)), bodyColor, Enum.Material.Metal)
		end
	end
	piece("Light", Vector3.new(0.9, 0.12, 0.05), back * CFrame.new(0, 0.4, 0.31 * s), glow, Enum.Material.Neon)
	if tier >= 5 then
		piece("Light", Vector3.new(0.12, 1.2, 0.05), back * CFrame.new(0, -0.1, 0.31 * s), glow, Enum.Material.Neon)
	end
	local hide = {}
	for _, p in pack:GetChildren() do
		if p:IsA("BasePart") and p.Name ~= "Flame" then
			table.insert(hide, p)
		end
	end
	-- the imported packs come in facing the other way (flat backplate must touch the back)
	local ok, art = pcall(WorldArt.skin, pack, "Jetpack_T" .. tier, back * CFrame.new(0, 0, 0.15) * CFrame.Angles(0, math.pi, 0), Vector3.new(3.2, 2.9, 1.55) * 0.6, hide, glow, torso)
	if ok and art then
		WorldArt.paint(art, GearService.colors(tier))
	end
	pack.Parent = character
end

-- Give (or refresh) the loadout tools and the booster pack.
function GearService.give(player: Player)
	local backpack = player:FindFirstChildOfClass("Backpack") or player:WaitForChild("Backpack", 10)
	if not backpack then
		return
	end
	local holders: { Instance } = { backpack }
	if player.Character then
		table.insert(holders, player.Character)
	end
	for _, holder in holders do
		for _, t in holder:GetChildren() do
			if t:IsA("Tool") and t:GetAttribute("GearId") then
				t:Destroy()
			end
		end
	end
	local g = gearOf(player)
	for i = 1, 3 do
		local id = g.loadout[i]
		if id ~= "" and Gear.tier(g, id) > 0 and Gear.fitsSlot(id, i) then
			local tool = GearService.makeTool(id, Gear.tier(g, id))
			if tool then
				tool.Parent = backpack
			end
		end
	end
	if player.Character then
		pcall(GearService.attachPack, player, player.Character :: Model)
	end
end

----------------------------------------------------------------------------------------
-- Using gear
----------------------------------------------------------------------------------------
local function bolt(from: Vector3, to: Vector3, color: Color3, thick: number?)
	local len = (to - from).Magnitude
	if len < 0.5 then
		return
	end
	local p = Instance.new("Part")
	p.Name = "BlasterBolt"
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Material = Enum.Material.Neon
	p.Color = color
	p.Size = Vector3.new(thick or 0.22, thick or 0.22, len)
	p.CFrame = CFrame.lookAt(from, to) * CFrame.new(0, 0, -len / 2)
	p.Parent = workspace
	Debris:AddItem(p, 0.08)
end

local function targetOf(inst: Instance): (Model?, Humanoid?)
	local node: Instance? = inst
	while node and node ~= workspace do
		if node:IsA("Model") then
			if node:HasTag("ShipTarget") then
				return node, nil
			end
			local hum = node:FindFirstChildOfClass("Humanoid")
			if hum then
				return nil, hum
			end
		end
		node = node.Parent
	end
	return nil, nil
end

-- Damage whatever was hit. Returns "drone", "player" or "wall".
function GearService.applyHit(player: Player, inst: Instance?, dmg: number): string
	if not inst then
		return "wall"
	end
	local target, victim = targetOf(inst :: Instance)
	if target and target:GetAttribute("Health") ~= nil and target:GetAttribute("DroneTier") then
		target:SetAttribute("LastHitBy", player.UserId)
		target:SetAttribute("Health", math.max(0, ((target:GetAttribute("Health") :: number?) or 0) - dmg))
		return "drone"
	elseif victim and victim.Health > 0 then
		local other = Players:GetPlayerFromCharacter(victim.Parent)
		if other and S.Raid.canFight(player, other) then
			victim:TakeDamage(dmg)
			return "player"
		end
	end
	return "wall"
end

-- Things a weapon may aim at or swing at: drones and fair-game players, with positions.
local function foes(player: Player): { { pos: Vector3, part: BasePart } }
	local out = {}
	for _, t in CollectionService:GetTagged("ShipTarget") do
		if t:IsA("Model") and t.PrimaryPart and t:GetAttribute("DroneTier") then
			table.insert(out, { pos = t.PrimaryPart.CFrame.Position, part = t.PrimaryPart })
		end
	end
	for _, other in Players:GetPlayers() do
		local hrp = other.Character and other.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if other ~= player and hrp and S.Raid.canFight(player, other) then
			table.insert(out, { pos = hrp.CFrame.Position, part = hrp })
		end
	end
	return out
end
GearService._foes = foes

-- Soft aim assist toward the nearest foe close to where you aimed.
local function assist(player: Player, from: Vector3, dir: Vector3, range: number): Vector3?
	local best, bestScore = nil, math.huge
	local cosMax = math.cos(math.rad(9))
	for _, f in foes(player) do
		local to = f.pos - from
		local dist = to.Magnitude
		if dist > 1 and dist < range then
			local dot = to.Unit:Dot(dir)
			if dot > cosMax then
				local score = dist * (2 - dot)
				if score < bestScore then
					best, bestScore = f.pos, score
				end
			end
		end
	end
	return best
end

local function ready(player: Player, id: string, cooldown: number): boolean
	lastUse[player] = lastUse[player] or {}
	local now = os.clock()
	if now - (lastUse[player][id] or -1e9) < cooldown then
		return false
	end
	lastUse[player][id] = now
	return true
end

local function shoot(player: Player, char: Model, from: Vector3, dir: Vector3, range: number, dmg: number, color: Color3, thick: number?): string
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { char }
	local hit = workspace:Raycast(from, dir * range, params)
	bolt(from, if hit then hit.Position else from + dir * range, color, thick)
	return GearService.applyHit(player, if hit then hit.Instance else nil, dmg)
end

-- Use the gear in your hand. Returns ok and what happened (for tests).
function GearService.use(player: Player, id: any, aim: any): (boolean, string?)
	local def = if type(id) == "string" then Gear.byId[id] else nil
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local head = char and char:FindFirstChild("Head") :: BasePart?
	if not def or not char or not hum or hum.Health <= 0 or hum.SeatPart or not head then
		return false, "not ready"
	end
	local tool: Tool? = nil
	for _, t in (char :: Model):GetChildren() do
		if t:IsA("Tool") and t:GetAttribute("GearId") == id then
			tool = t
		end
	end
	if not tool then
		return false, "not holding it"
	end
	local tier = math.clamp(Gear.tier(gearOf(player), id), 1, 6)
	local st = (Gear.STATS :: any)[id]
	local glow = glowOf(tier)
	local h = (tool :: Tool):FindFirstChild("Handle") :: BasePart?
	-- shots start at the muzzle: the imported guns sit lower and shorter than the built-in
	-- one (Ryan, Dec 13: the shot came out too high)
	local imported = (tool :: Tool):GetAttribute("Imported") == true
	local muzzle = if imported then CFrame.new(0, 0.4, if id == "scatter" then -1.85 else -2.15) else CFrame.new(0, 0.8, -2.4)
	local from = if h then (h.CFrame * muzzle).Position else head.CFrame.Position

	if id == "blaster" or id == "scatter" then
		if typeof(aim) ~= "Vector3" or not ready(player, id, st.cooldown) then
			return false, "cooldown"
		end
		local dir = (aim :: Vector3) - from
		if dir.Magnitude < 0.1 then
			return false, "bad aim"
		end
		dir = dir.Unit
		local snap = assist(player, from, dir, st.range[tier])
		if snap then
			dir = (snap - from).Unit
		end
		pcall(Sfx.playAt, if id == "blaster" then "Blaster_Shot" else "Scatter_Shot", from, 1.1 - tier * 0.03)
		if id == "blaster" then
			return true, shoot(player, char :: Model, from, dir, st.range[tier], st.damage[tier], glow)
		end
		local result = "wall"
		for i = 1, st.pellets do
			local a = (i - (st.pellets + 1) / 2) * math.rad(st.spread) / 2
			local d2 = (CFrame.lookAt(Vector3.zero, dir) * CFrame.Angles((math.random() - 0.5) * 0.05, a, 0)).LookVector
			local r = shoot(player, char :: Model, from, d2, st.range[tier], st.damage[tier], glow, 0.16)
			if r ~= "wall" then
				result = r
			end
		end
		return true, result
	elseif id == "sword" then
		if not ready(player, id, st.cooldown) then
			return false, "cooldown"
		end
		local hrp = char:FindFirstChild("HumanoidRootPart") :: BasePart?
		if not hrp then
			return false, "no body"
		end
		local here = hrp.CFrame.Position
		pcall(Sfx.playAt, "Sword_Swing", here)
		local look = hrp.CFrame.LookVector
		-- swing look: tip the sword forward for a moment, and a glowing arc
		pcall(function()
			local grip = (tool :: Tool).Grip
			;(tool :: Tool).Grip = grip * CFrame.Angles(math.rad(70), 0, 0)
			task.delay(0.18, function()
				if (tool :: Tool).Parent then
					(tool :: Tool).Grip = grip
				end
			end)
		end)
		-- a curved slash trail (Ryan, Dec 13: the old flat block looked like a square): thin
		-- glowing slivers along an arc, swept right to left, each fading out
		local radius = st.reach * 0.75
		local center = CFrame.lookAt(here, here + look) * CFrame.new(0, 0.6, 0) * CFrame.Angles(0, 0, math.rad(-20))
		local SEGS = 18
		local span = math.rad(130)
		local chord = 2 * radius * math.sin(span / SEGS / 2) * 1.25 + 0.1
		for k = 0, SEGS - 1 do
			local a = -span / 2 + (k + 0.5) / SEGS * span
			local sliver = Instance.new("Part")
			sliver.Name = "SwordArc"
			sliver.Anchored = true
			sliver.CanCollide = false
			sliver.CanQuery = false
			sliver.CanTouch = false
			sliver.CastShadow = false
			sliver.Material = Enum.Material.Neon
			sliver.Color = glow
			sliver.Transparency = 0.25 + 0.4 * math.abs(a) / (span / 2)
			sliver.Size = Vector3.new(chord, 0.12, 0.35 + 0.35 * (1 - math.abs(a) / (span / 2)))
			sliver.CFrame = center * CFrame.Angles(0, -a, 0) * CFrame.new(0, 0, -radius)
			task.delay(k * 0.012, function()
				sliver.Parent = workspace
				pcall(function()
					game:GetService("TweenService"):Create(sliver, TweenInfo.new(0.16), { Transparency = 1 }):Play()
				end)
				Debris:AddItem(sliver, 0.2)
			end)
		end
		local result = "miss"
		for _, f in foes(player) do
			local to = f.pos - here
			if to.Magnitude <= st.reach + 2 and to.Magnitude > 0.1 and to.Unit:Dot(look) > 0.25 then
				local r = GearService.applyHit(player, f.part, st.damage[tier])
				if r ~= "wall" then
					result = r
				end
			end
		end
		return true, result
	elseif id == "shield" then
		if not ready(player, id, st.cooldown[tier]) then
			return false, "cooldown"
		end
		local ff = Instance.new("ForceField")
		ff.Name = "ShieldBubble"
		ff.Visible = true
		ff.Parent = char
		Debris:AddItem(ff, st.seconds[tier])
		-- so the shield bar can show time left and when it's ready again (Ryan)
		local now = workspace:GetServerTimeNow()
		char:SetAttribute("BubbleUntil", now + st.seconds[tier])
		char:SetAttribute("BubbleReady", now + st.cooldown[tier])
		return true, "shield"
	elseif id == "scanner" then
		-- highlights happen on your screen; the server only keeps the cooldown
		local cd = st.cooldown[tier]
		if not ready(player, id, cd - 0.3) then
			return false, "cooldown"
		end
		return true, id
	end
	return false, "unknown"
end

----------------------------------------------------------------------------------------
-- Buying, upgrading and the loadout
----------------------------------------------------------------------------------------
local actions: { [string]: (Player, any, any, any) -> (boolean, string) } = {}

-- Gear is bought and upgraded at the Armory module (Ryan, Dec 12).
local function atArmory(player: Player): boolean
	return S.Station.isAtArmory(player, 24)
end

actions.buy = function(player, data, id)
	local found = if type(id) == "string" then Gear.byId[id] else nil
	if not found then
		return false, "Unknown gear"
	end
	local def = found :: Gear.GearDef
	local g = data.gear
	if Gear.tier(g, id) > 0 then
		return false, "You already have it."
	end
	if not atArmory(player) then
		return false, "Buy gear at your Armory. Build one on a free pad!"
	end
	if (data.coins or 0) < def.unlockCoins then
		return false, "You need " .. def.unlockCoins .. " coins."
	end
	local cost = if def.unlockMaterial then { [def.unlockMaterial :: string] = def.unlockCount or 1 } else {}
	local holds = { data.vault, data.bay, data.backpack }
	if not ShipCost.isFree(ShipCost.missing(cost, holds)) then
		return false, "You need " .. ShipCost.describe(cost) .. " (vault + bag)."
	end
	ShipCost.pay(cost, holds)
	data.coins -= def.unlockCoins
	g.tiers[id] = 1
	-- put it straight into an empty matching slot
	for i = 1, 3 do
		if g.loadout[i] == "" and Gear.fitsSlot(id, i) then
			g.loadout[i] = id
			break
		end
	end
	return true, "Got the " .. def.name .. "!"
end

actions.upgrade = function(player, data, id)
	local found = if type(id) == "string" then Gear.byId[id] else nil
	if not found then
		return false, "Unknown gear"
	end
	local def = found :: Gear.GearDef
	local g = data.gear
	local cur = Gear.tier(g, id)
	if cur < 1 then
		return false, "Get it first."
	end
	if cur >= 6 then
		return false, def.name .. " is already max tier."
	end
	if not atArmory(player) then
		return false, "Upgrade gear at your Armory. Build one on a free pad!"
	end
	local nxt = cur + 1
	local cap = Gear.maxTierFor(StationConfig.tier(data.station, "armory"))
	if nxt > cap then
		return false, "Upgrade your Armory to make T" .. nxt .. " gear."
	end
	local coins = Gear.UPGRADE_COINS[nxt]
	if (data.coins or 0) < coins then
		return false, "You need " .. coins .. " coins."
	end
	local mat, n = Gear.UPGRADE_MATERIAL[nxt], Gear.UPGRADE_COUNT[nxt]
	local cost = { [mat] = n }
	local holds = { data.vault, data.bay, data.backpack }
	if not ShipCost.isFree(ShipCost.missing(cost, holds)) then
		return false, "You need " .. n .. " " .. (Items.byId[mat] :: Items.ItemDef).name .. " (vault + bag)."
	end
	ShipCost.pay(cost, holds)
	data.coins -= coins
	g.tiers[id] = nxt
	if id == "jetpack" and S and S.Data and S.Data.syncBagSafe then
		S.Data.syncBagSafe(data) -- a better pack = a bigger bag and more safe slots
	end
	return true, def.name .. " upgraded to T" .. nxt .. "!"
end

-- Put gear `id` in loadout slot 1-3 ("" empties a weapon slot).
actions.equip = function(_player, data, slot, id)
	local g = data.gear
	if type(slot) ~= "number" or slot < 1 or slot > 3 or slot % 1 ~= 0 or type(id) ~= "string" then
		return false, "Bad request"
	end
	if id == "" then
		if slot == 3 then
			return false, "Keep a gadget equipped."
		end
		g.loadout[slot] = ""
		return true, "Slot emptied."
	end
	if Gear.tier(g, id) < 1 or not Gear.fitsSlot(id, slot) then
		return false, "That doesn't fit there."
	end
	-- no doubles: swap if it's already in the other weapon slot
	for i = 1, 3 do
		if i ~= slot and g.loadout[i] == id then
			g.loadout[i] = g.loadout[slot]
		end
	end
	g.loadout[slot] = id
	return true, (Gear.byId[id] :: Gear.GearDef).name .. " equipped."
end

function GearService.init(services: any)
	S = services
	pcall(function()
		Remotes.event("UseGear").OnServerEvent:Connect(function(player: Player, id: any, aim: any)
			local ok, err: any = pcall(function()
				GearService.use(player, id, aim)
			end)
			if not ok then
				warn("[Gear] " .. tostring(err))
			end
		end)
	end)
	pcall(function()
		Remotes.func("GearAction").OnServerInvoke = function(player: Player, action: any, a: any, b: any)
			local data = S.Data.get(player)
			if not data or type(action) ~= "string" or not actions[action] then
				return false, "Bad request"
			end
			data.gear = Gear.migrate(data.gear, data.blasterTier)
			local ok, msg = actions[action](player, data, a, b)
			if ok then
				S.Data.push(player)
				pcall(GearService.give, player)
			end
			return ok, msg
		end
	end)
	Players.PlayerRemoving:Connect(function(p)
		lastUse[p] = nil
	end)
end

GearService._actions = actions

return GearService
