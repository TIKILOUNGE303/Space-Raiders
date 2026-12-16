--!strict
-- Each player gets a station in a free orbit slot above the planet. The station is
-- rebuilt from saved data (modules, designs, paint) when they join.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")
local Game = require(Config:WaitForChild("Game"))
local StationConfig = require(Config:WaitForChild("Station"))
local Paints = require(Config:WaitForChild("Paints"))
local Patterns = require(Config:WaitForChild("Patterns"))
local Items = require(Config:WaitForChild("Items"))
local Util = require(Shared:WaitForChild("Util"))
local CargoGrid = require(Shared:WaitForChild("CargoGrid"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local WorldArt = require(Shared:WaitForChild("WorldArt"))
local PaintFx = require(Shared:WaitForChild("PaintFx"))

local StationService = {}

type StationInfo = {
	model: Model,
	slot: number,
	plate: BasePart?, -- hangar build plate (nil until the Hangar is built)
	spawn: CFrame,
	storageTerminal: BasePart?,
	padSpots: { BasePart }, -- upgrade pads in front of each built module
	cframe: CFrame,
	workshopTerminal: BasePart?,
	armoryTerminal: BasePart?,
	farmPlots: { CFrame }, -- ground-level center of each farm plot
	droneDock: CFrame?, -- where the base drones rest (centre deck pedestal)
	turrets: { BasePart }, -- turret heads (DefenseService aims and fires them)
	coreTerminal: BasePart?,
	marketTerminal: BasePart?,
}
local stations: { [Player]: StationInfo } = {}
local slotOwner: { [number]: Player } = {}
local StarMap = require(script.Parent:WaitForChild("StarMap"))
local S: any -- other services

local W = Game.World
local CYL_Y = CFrame.Angles(0, 0, math.rad(90))
local TRIM = Color3.fromRGB(28, 29, 32)
local DECK_RADIUS = 38
local PAD_DIST = StationConfig.PAD_DIST -- where modules start (walkways bridge the gap)
local WALK_W = 14 -- walkway width

local function part(parent: Instance, cf: CFrame, size: Vector3, color: Color3, material: Enum.Material, props: { [string]: any }?): BasePart
	local className = (props and props.ClassName) or "Part"
	local p = Instance.new(className) :: BasePart
	p.Anchored = true
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	if props then
		for k, v in props do
			if k ~= "ClassName" then
				(p :: any)[k] = v
			end
		end
	end
	p.Parent = parent
	return p
end

local function cylinder(parent: Instance, cf: CFrame, height: number, diameter: number, color: Color3, material: Enum.Material, props: { [string]: any }?): BasePart
	local p = part(parent, cf * CYL_Y, Vector3.new(height, diameter, diameter), color, material, props)
	;(p :: Part).Shape = Enum.PartType.Cylinder
	return p
end

local function prompt(parent: BasePart, action: string, actionText: string, objectText: string, owner: Player, key: Enum.KeyCode?, dist: number?)
	local pp = Instance.new("ProximityPrompt")
	pp.ActionText = actionText
	pp.ObjectText = objectText
	pp.MaxActivationDistance = dist or 12
	pp.RequiresLineOfSight = false
	pp.KeyboardKeyCode = key or Enum.KeyCode.E
	-- only the closest station prompt shows, so nearby consoles and pads don't pile up
	pcall(function()
		pp.Exclusivity = Enum.ProximityPromptExclusivity.OneGlobally
	end)
	pp:SetAttribute("Action", action)
	pp:SetAttribute("OwnerId", owner.UserId)
	pp.Parent = parent
	return pp
end

local function console(parent: Instance, cf: CFrame, accent: Color3, light: Color3): BasePart
	local base = part(parent, cf * CFrame.new(0, 1.75, 0), Vector3.new(3, 3.5, 2), TRIM, Enum.Material.Metal)
	part(parent, cf * CFrame.new(0, 3.7, -0.2) * CFrame.Angles(math.rad(-30), 0, 0), Vector3.new(3.4, 0.3, 2.4), accent, Enum.Material.SmoothPlastic)
	part(parent, cf * CFrame.new(0, 3.9, -0.15) * CFrame.Angles(math.rad(-30), 0, 0), Vector3.new(2.8, 0.1, 1.8), light, Enum.Material.Neon)
	return base
end

-- Floating sign above a console so players can tell them apart.
local function hologram(parent: BasePart, text: string, color: Color3)
	local bb = Instance.new("BillboardGui")
	-- sized in studs (not pixels) so far-away signs shrink instead of piling on top of each other
	bb.Size = UDim2.new(7, 0, 1.6, 0)
	bb.StudsOffset = Vector3.new(0, 4.5, 0)
	bb.AlwaysOnTop = false
	bb.MaxDistance = 70
	bb.LightInfluence = 0
	bb.Parent = parent
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Text = text
	label.TextScaled = true
	label.Font = Enum.Font.GothamBlack
	label.TextColor3 = color
	label.TextStrokeTransparency = 0.2
	label.Parent = bb
end

-- Every station spot in the server (Game.StationRings): position, the planet it circles,
-- which ring, and the level needed to be placed there. Slot numbers index this list.
type Spot = { cf: CFrame, ring: number, minLevel: number }
local SPOTS: { Spot } = {}
do
	for ri, ring in Game.StationRings do
		local centre = Vector3.new(0, 0, 0)
		if ring.around ~= "mars" then
			for _, p in Game.Planets do
				if p.key == ring.around then
					centre = Game.planetPos(p)
				end
			end
		end
		local offset = (ri * 0.37) % 1 -- rings don't line up with each other
		for i = 1, ring.count do
			local angle = ((i - 1) / ring.count + offset / ring.count) * math.pi * 2
			local dir = Vector3.new(math.cos(angle), 0, math.sin(angle))
			local y = ring.ys[(i - 1) % #ring.ys + 1]
			local pos = Vector3.new(centre.X, y + (if ring.around == "mars" then 0 else centre.Y), centre.Z) + dir * ring.radius
			-- -Z (the hangar pad side) faces away from the planet it circles
			table.insert(SPOTS, { cf = CFrame.lookAt(pos, pos + dir), ring = ri, minLevel = ring.minLevel })
		end
	end
end
StationService.SPOTS = SPOTS

local function orbitCFrame(slot: number): CFrame
	local s = SPOTS[slot] or SPOTS[1]
	return s.cf
end

----------------------------------------------------------------------------------------
-- Module buildings: the look follows the module's design line (Star Patrol, Rocket Age,
-- Neon Nova, Cosmic Critter, Space Shark) and grows bigger and fancier every tier.
-- If an imported model exists (Mod_<Type>_<LINE>_T#, or Mod_<Type>_T#) it replaces the
-- built-in building; doors, terminals and props stay.
----------------------------------------------------------------------------------------
local LINE_COLOR = {
	SP = Color3.fromRGB(61, 224, 255),
	RA = Color3.fromRGB(214, 64, 52),
	NN = Color3.fromRGB(255, 59, 213),
	CC = Color3.fromRGB(120, 255, 140),
	SS = Color3.fromRGB(90, 150, 220),
}

export type Shell = { model: Model, w: number, d: number, h: number }

-- Builds the building around `out` (floor center, +Z faces the core). The front wall has a
-- door opening `doorW` wide. Returns the shell (its own Model, so imported art can hide it).
local function moduleShell(parent: Model, out: CFrame, kind: string, m: any, w0: number, d0: number, h0: number, doorW: number, main: Color3, accent: Color3, light: Color3): Shell
	local tier = math.clamp(m.tier or 1, 1, 5)
	local line = StationConfig.lineOf(m).code
	local fs, hs = StationConfig.sizeScale(tier)
	local w, d, h = w0 * fs, d0 * fs, h0 * hs
	local shell = Instance.new("Model")
	shell.Name = "Shell_" .. kind
	shell.Parent = parent
	local sig = LINE_COLOR[line] or light
	local wallColor = main -- walls wear the Main paint on every design so paints and patterns cover them (Ryan, Dec 16)
	local wallMat = if line == "NN" then Enum.Material.SmoothPlastic elseif line == "CC" then Enum.Material.Slate else Enum.Material.Metal
	local dw = math.min(doorW * fs, w - 4)
	local dh = math.min(h - 2, 9 + tier * 0.6)
	-- walls: back, sides, front with a door opening
	part(shell, out * CFrame.new(0, h / 2, -d / 2), Vector3.new(w, h, 1), wallColor, wallMat)
	for _, sx in { -1, 1 } do
		part(shell, out * CFrame.new(sx * w / 2, h / 2, 0), Vector3.new(1, h, d), wallColor, wallMat)
		local sideW = (w - dw) / 2
		part(shell, out * CFrame.new(sx * (dw / 2 + sideW / 2), h / 2, d / 2), Vector3.new(sideW, h, 1), wallColor, wallMat)
	end
	part(shell, out * CFrame.new(0, dh + (h - dh) / 2, d / 2), Vector3.new(dw, h - dh, 1), wallColor, wallMat)
	-- glowing door frame
	part(shell, out * CFrame.new(0, dh + 0.2, d / 2 + 0.42), Vector3.new(dw + 0.6, 0.4, 0.4), light, Enum.Material.Neon, { CanCollide = false })
	for _, sx in { -1, 1 } do
		part(shell, out * CFrame.new(sx * (dw / 2 + 0.15), dh / 2, d / 2 + 0.42), Vector3.new(0.4, dh, 0.4), light, Enum.Material.Neon, { CanCollide = false })
	end
	local top = out * CFrame.new(0, h, 0)

	if line == "RA" then
		-- Rocket Age: barrel-vault roof, red bands, round portholes, tail fins; T5 rocket tower
		local roof = cylinder(shell, top * CFrame.Angles(0, math.rad(90), 0) * CFrame.new(0, 0, 0), d + 0.4, w + 0.4, wallColor, Enum.Material.Metal)
		roof.CFrame = top * CFrame.new(0, -w * 0.25, 0) * CFrame.Angles(0, math.rad(90), 0) * CYL_Y
		for _, y in { h * 0.3, h * 0.75 } do
			part(shell, out * CFrame.new(0, y, 0), Vector3.new(w + 0.3, 0.8, d + 0.3), sig, Enum.Material.SmoothPlastic, { CanCollide = false })
		end
		for i = 1, tier + 1 do
			local z = -d / 2 + i * d / (tier + 2)
			for _, sx in { -1, 1 } do
				local port = cylinder(shell, out * CFrame.new(sx * (w / 2 + 0.3), h * 0.55, z), 0.4, 2.2, Color3.fromRGB(150, 220, 255), Enum.Material.Glass, { CanCollide = false })
				port.CFrame = out * CFrame.new(sx * (w / 2 + 0.3), h * 0.55, z)
			end
		end
		if tier >= 2 then
			for _, sx in { -1, 1 } do
				part(shell, out * CFrame.new(sx * (w / 2 + 1.2), h * 0.25, -d / 2 + 2) * CFrame.Angles(0, if sx > 0 then 0 else math.pi, 0), Vector3.new(0.6, h * 0.5, 4), sig, Enum.Material.SmoothPlastic, { ClassName = "WedgePart" })
			end
		end
		if tier >= 4 then
			cylinder(shell, out * CFrame.new(w / 2 - 3, h + 3 + tier, -d / 2 + 3) * CYL_Y, 6 + tier * 2, 4, accent, Enum.Material.SmoothPlastic)
		end
		if tier >= 5 then
			local cone = part(shell, out * CFrame.new(w / 2 - 3, h + 10 + tier * 2, -d / 2 + 3), Vector3.one * 4, sig, Enum.Material.SmoothPlastic)
			;(cone :: Part).Shape = Enum.PartType.Ball
		end
	elseif line == "NN" then
		-- Neon Nova: pearl walls, glowing edges, floating rings (one more each tier)
		part(shell, top, Vector3.new(w + 0.6, 0.6, d + 0.6), wallColor, Enum.Material.SmoothPlastic)
		for _, sx in { -1, 1 } do
			for _, sz in { -1, 1 } do
				part(shell, out * CFrame.new(sx * w / 2, h / 2, sz * d / 2), Vector3.new(0.5, h + 0.2, 0.5), sig, Enum.Material.Neon, { CanCollide = false })
			end
			part(shell, top * CFrame.new(sx * w / 2, 0.35, 0), Vector3.new(0.4, 0.3, d + 0.6), sig, Enum.Material.Neon, { CanCollide = false })
		end
		for i = 1, tier do
			local ring = cylinder(shell, top * CFrame.new(0, 2 + i * 2.2, 0), 0.35, math.min(w, d) * (0.8 - i * 0.1), sig, Enum.Material.Neon, { CanCollide = false })
			ring.Transparency = 0.2
		end
		if tier >= 3 then
			for _, sx in { -1, 1 } do
				part(shell, out * CFrame.new(sx * (w / 2 + 2.5), h * 0.6, 0) * CFrame.Angles(0, 0, math.rad(sx * 12)), Vector3.new(0.3, h * 0.6, d * 0.5), wallColor, Enum.Material.SmoothPlastic, { CanCollide = false })
			end
		end
	elseif line == "CC" then
		-- Cosmic Critter: segmented carapace roof with glowing seams, chitin ridges; horns later
		local segs = 2 + tier
		for i = 1, segs do
			local z = -d / 2 + (i - 0.5) * d / segs
			for _, sx in { -1, 1 } do
				part(shell, top * CFrame.new(sx * w / 4, w * 0.12, z) * CFrame.Angles(0, if sx > 0 then math.pi / 2 else -math.pi / 2, 0), Vector3.new(d / segs + 0.4, w * 0.25, w / 2 + 0.4), wallColor:Lerp(accent, 0.15), Enum.Material.Slate, { ClassName = "WedgePart" })
			end
			if i < segs then
				part(shell, top * CFrame.new(0, w * 0.13, z + d / segs / 2), Vector3.new(w + 0.6, 0.3, 0.3), sig, Enum.Material.Neon, { CanCollide = false })
			end
		end
		part(shell, top * CFrame.new(0, w * 0.25 + 0.3, 0), Vector3.new(0.8, 0.6, d + 0.4), accent, Enum.Material.Slate, { CanCollide = false })
		for _, sx in { -1, 1 } do
			for i = 1, 2 do
				part(shell, out * CFrame.new(sx * (w / 2 + 0.3), h * (0.25 + i * 0.25), 0), Vector3.new(0.5, 0.5, d * 0.9), accent, Enum.Material.Slate, { CanCollide = false })
			end
		end
		if tier >= 4 then
			for _, sx in { -1, 1 } do
				part(shell, top * CFrame.new(sx * 2, w * 0.25 + 3, d / 2 - 1) * CFrame.Angles(math.rad(-25), 0, math.rad(sx * -20)), Vector3.new(0.5, 6, 0.5), sig, Enum.Material.Neon, { CanCollide = false })
			end
		end
	elseif line == "SS" then
		-- Space Shark: sloped jaw front, teeth over the door, gills, dorsal fin that grows
		part(shell, top, Vector3.new(w + 0.4, 0.8, d + 0.4), wallColor, Enum.Material.Metal)
		part(shell, out * CFrame.new(0, h + 1.5, d / 2 - 1.5) * CFrame.Angles(0, math.pi, 0), Vector3.new(w + 0.4, 3, 3), wallColor, Enum.Material.Metal, { ClassName = "WedgePart" })
		local teeth = math.floor(dw / 1.2)
		for i = 1, teeth do
			part(shell, out * CFrame.new(-dw / 2 + (i - 0.5) * dw / teeth, dh - 0.5, d / 2 + 0.6) * CFrame.Angles(math.pi, 0, 0), Vector3.new(0.7, 1, 0.3), Color3.fromRGB(240, 240, 240), Enum.Material.SmoothPlastic, { ClassName = "WedgePart", CanCollide = false })
		end
		for _, sx in { -1, 1 } do
			for i = 1, 3 do
				part(shell, out * CFrame.new(sx * (w / 2 + 0.3), h * 0.55, d / 2 - 2 - i * 1.4), Vector3.new(0.3, h * 0.35, 0.35), TRIM, Enum.Material.Metal, { CanCollide = false })
			end
		end
		local finH = 3 + tier * 1.6
		part(shell, top * CFrame.new(0, 0.4 + finH / 2, -d * 0.1), Vector3.new(0.6, finH, d * 0.45), sig, Enum.Material.Metal, { ClassName = "WedgePart" })
		if tier >= 3 then
			for _, sx in { -1, 1 } do
				part(shell, out * CFrame.new(sx * (w / 2 + 1.5), h * 0.35, -d * 0.2) * CFrame.Angles(0, 0, math.rad(sx * -70)), Vector3.new(0.4, 3, d * 0.35), sig, Enum.Material.Metal, { ClassName = "WedgePart", CanCollide = false })
			end
		end
	else
		-- Star Patrol: flat accent roof, vents, light strip; annex, upper deck and mast by tier
		part(shell, top, Vector3.new(w + 1.3, 0.8, d + 1.3), accent, Enum.Material.SmoothPlastic) -- wider than the walls: flush edges flickered (z-fighting)
		part(shell, out * CFrame.new(0, h - 1.5, d / 2 + 0.55), Vector3.new(w, 0.4, 0.2), sig, Enum.Material.Neon, { CanCollide = false })
		for i = 1, tier + 1 do
			part(shell, top * CFrame.new(-w / 2 + i * w / (tier + 2), 0.9, -d / 4), Vector3.new(2.4, 1.2, 2.4), TRIM, Enum.Material.Metal)
		end
		if tier >= 3 then
			part(shell, out * CFrame.new(-w / 2 - w * 0.17, h * 0.3, -d * 0.15), Vector3.new(w * 0.34, h * 0.6, d * 0.6), wallColor, Enum.Material.Metal)
			part(shell, out * CFrame.new(-w / 2 - w * 0.17, h * 0.6 + 0.3, -d * 0.15), Vector3.new(w * 0.36, 0.6, d * 0.62), accent, Enum.Material.SmoothPlastic)
		end
		if tier >= 4 then
			part(shell, top * CFrame.new(0, 2.5, -d * 0.1), Vector3.new(w * 0.6, 4, d * 0.5), wallColor, Enum.Material.Metal)
			part(shell, top * CFrame.new(0, 2.8, d * 0.15 + 0.05), Vector3.new(w * 0.55, 1.6, 0.2), Color3.fromRGB(150, 220, 255), Enum.Material.Glass, { CanCollide = false, Transparency = 0.3 })
		end
		if tier >= 5 then
			part(shell, top * CFrame.new(w * 0.35, 6, -d * 0.3), Vector3.new(0.5, 12, 0.5), TRIM, Enum.Material.Metal)
			local tip = part(shell, top * CFrame.new(w * 0.35, 12.3, -d * 0.3), Vector3.one * 1.2, sig, Enum.Material.Neon, { CanCollide = false })
			;(tip :: Part).Shape = Enum.PartType.Ball
		end
	end
	-- tier badge stripes beside the door (1 per tier)
	for i = 1, tier do
		part(shell, out * CFrame.new(dw / 2 + 1.2, 1 + i * 0.9, d / 2 + 0.55), Vector3.new(1.2, 0.4, 0.15), sig, Enum.Material.Neon, { CanCollide = false })
	end

	-- imported building, if Ryan has it: per-line first, then the shared one
	local typeName = string.upper(kind:sub(1, 1)) .. kind:sub(2)
	local names = { "Mod_" .. typeName .. "_" .. line .. "_T" .. tier, "Mod_" .. line .. "_" .. typeName .. "_T" .. tier }
	if line == "SP" then
		table.insert(names, "Mod_" .. typeName .. "_SM_T" .. tier)
	end
	table.insert(names, "Mod_" .. typeName .. "_T" .. tier)
	for _, name in names do
		local hide = {}
		for _, p in shell:GetDescendants() do
			if p:IsA("BasePart") then
				table.insert(hide, p)
			end
		end
		local ok, art = pcall(WorldArt.skin, shell, name, out * CFrame.new(0, h / 2, 0) * CFrame.Angles(0, math.pi, 0), Vector3.new(w, h, d), {}, light)
		if not ok then
			warn("[Station] model " .. name .. ": " .. tostring(art))
		end
		if ok and art then
			-- keep the walls solid (so you can't walk through) but invisible under the model
			for _, p in hide do
				(p :: BasePart).Transparency = 1
			end
			for _, dd in (art :: Model):GetDescendants() do
				if dd:IsA("BasePart") then
					local n = string.lower(dd.Name)
					if n:find("_main") then
						dd.Color = main
					elseif n:find("_accent") then
						dd.Color = accent
					end
				end
			end
			shell:SetAttribute("Art", name)
			break
		end
	end
	return { model = shell, w = w, d = d, h = h }
end

-- Builds the storage bay module at its snap point.
-- Rotated frame facing out toward pad `pad` (its -Z points away from the deck centre).
local function padRot(cf: CFrame, pad: number?): CFrame
	local a = StationConfig.PADS[pad or 1] or 0
	return cf * CFrame.Angles(0, -math.rad(a), 0)
end

local function buildStorage(model: Model, cf: CFrame, module: any, main: Color3, accent: Color3, light: Color3, owner: Player): BasePart
	local rot = padRot(cf, module.snap) -- rotate around the core
	local fs = StationConfig.sizeScale(module.tier or 1)
	local depth = 18 * fs
	local out = rot * CFrame.new(0, 0, -(PAD_DIST + depth / 2 + 3)) -- module center, past the walkway
	part(model, out * CFrame.new(0, -1, 0), Vector3.new(20 * fs + 6, 2, depth + 6), main, Enum.Material.Metal)
	part(model, out * CFrame.new(0, -0.05, 0), Vector3.new(20 * fs + 2, 0.2, depth + 2), TRIM, Enum.Material.DiamondPlate)
	local sh = moduleShell(model, out, "storage", module, 18, 16, 12, 8, main, accent, light)
	-- shelves of crates inside (more shelves at higher tiers)
	for i = 1, 1 + (module.tier or 1) do
		local x = -sh.w / 2 + 2.5 + (i - 1) * 3.4
		if x < sh.w / 2 - 2 then
			part(model, out * CFrame.new(x, 1.5, -sh.d / 2 + 2.5), Vector3.new(3, 3, 3), if i % 2 == 0 then accent else main, Enum.Material.DiamondPlate)
			part(model, out * CFrame.new(x, 4.5, -sh.d / 2 + 2.5), Vector3.new(3, 3, 3), main:Lerp(accent, 0.4), Enum.Material.DiamondPlate)
		end
	end
	-- storage terminal inside the building, by the door (Ryan, Dec 13: consoles inside)
	local termCF = out * CFrame.new(sh.w / 2 - 3, 0, 1) * CFrame.Angles(0, math.pi, 0)
	local terminal = console(model, termCF, accent, light)
	terminal:SetAttribute("StorageTerminal", true)
	prompt(terminal, "OpenStorage", "Open Storage", "Storage Bay", owner)
	hologram(terminal, "STORAGE", Color3.fromRGB(255, 194, 51))
	return terminal
end

-- Frame for a side module on snap point `snapIndex`: rot faces out from the core, out is the
-- module center just outside the deck.
local function sideFrame(cf: CFrame, snapIndex: number, depth: number): (CFrame, CFrame)
	local rot = padRot(cf, snapIndex)
	return rot, rot * CFrame.new(0, 0, -(PAD_DIST + depth / 2))
end

-- Workshop: open-front building with a workbench and a glowing forge.
local function buildWorkshop(model: Model, cf: CFrame, module: any, main: Color3, accent: Color3, light: Color3, owner: Player): BasePart
	local fs = StationConfig.sizeScale(module.tier or 1)
	local rot, out = sideFrame(cf, module.snap, 22 * fs + 2)
	part(model, out * CFrame.new(0, -1, 0), Vector3.new(22 * fs + 4, 2, 22 * fs + 4), main, Enum.Material.Metal)
	part(model, out * CFrame.new(0, -0.05, 0), Vector3.new(20 * fs - 1.4, 0.2, 20 * fs - 1.4), TRIM, Enum.Material.DiamondPlate)
	-- building (style + size from the module's line and tier), wide open toward the core
	moduleShell(model, out, "workshop", module, 20, 19, 12, 14, main, accent, light)
	-- workbench + forge + tool rack
	part(model, out * CFrame.new(-4, 1.6, -5), Vector3.new(8, 0.6, 3.5), Color3.fromRGB(120, 90, 60), Enum.Material.WoodPlanks)
	for _, x in { -7.5, -0.5 } do
		part(model, out * CFrame.new(x, 0.65, -5), Vector3.new(0.6, 1.3, 3), TRIM, Enum.Material.Metal)
	end
	cylinder(model, out * CFrame.new(5, 1.5, -5), 3, 4, TRIM, Enum.Material.Metal)
	local forge = cylinder(model, out * CFrame.new(5, 3.2, -5), 0.5, 3.4, Color3.fromRGB(255, 120, 40), Enum.Material.Neon, { CanCollide = false })
	local fl = Instance.new("PointLight")
	fl.Color = Color3.fromRGB(255, 140, 60)
	fl.Range = 16
	fl.Brightness = 2
	fl.Parent = forge
	part(model, out * CFrame.new(0, 6, -8.3), Vector3.new(12, 4, 0.3), Color3.fromRGB(80, 70, 60), Enum.Material.WoodPlanks)
	for i = -2, 2 do
		part(model, out * CFrame.new(i * 2.2, 6, -8), Vector3.new(0.3, 2.6, 0.3), accent, Enum.Material.Metal, { CanCollide = false })
	end
	-- terminal inside the building, in front of the workbench
	local termCF = out * CFrame.new(0, 0, 1) * CFrame.Angles(0, math.pi, 0)
	local terminal = console(model, termCF, accent, light)
	terminal:SetAttribute("WorkshopTerminal", true)
	prompt(terminal, "OpenWorkshop", "Open Workshop", "Workshop", owner)
	hologram(terminal, "WORKSHOP", Color3.fromRGB(255, 140, 60))
	return terminal
end

-- Armory: a building with weapon racks and a booster pack stand. Gear is bought and
-- upgraded at its terminal (the workshop keeps crafting and research).
local function buildArmory(model: Model, cf: CFrame, module: any, main: Color3, accent: Color3, light: Color3, owner: Player): BasePart
	local fs = StationConfig.sizeScale(module.tier or 1)
	local rot, out = sideFrame(cf, module.snap, 20 * fs + 2)
	part(model, out * CFrame.new(0, -1, 0), Vector3.new(20 * fs + 4, 2, 20 * fs + 4), main, Enum.Material.Metal)
	part(model, out * CFrame.new(0, -0.05, 0), Vector3.new(18 * fs, 0.2, 18 * fs), TRIM, Enum.Material.DiamondPlate)
	moduleShell(model, out, "armory", module, 18, 18, 12, 12, main, accent, light)
	-- wall rack of blasters (one more per tier) on the back wall
	part(model, out * CFrame.new(0, 4.5, -7.6), Vector3.new(12, 5, 0.4), Color3.fromRGB(50, 56, 66), Enum.Material.Metal)
	local n = 2 + (module.tier or 1)
	for i = 1, n do
		local x = -5 + (i - 0.5) * 10 / n
		local b = part(model, out * CFrame.new(x, 4.5, -7.2), Vector3.new(0.6, 2.6, 0.7), accent, Enum.Material.Metal, { CanCollide = false })
		part(model, b.CFrame * CFrame.new(0, 1.5, 0), Vector3.new(0.3, 0.4, 0.3), light, Enum.Material.Neon, { CanCollide = false })
	end
	-- booster pack stand
	cylinder(model, out * CFrame.new(5, 0.75, -3), 1.5, 3, TRIM, Enum.Material.Metal)
	part(model, out * CFrame.new(5, 2.6, -3), Vector3.new(1.8, 2.2, 1), main:Lerp(accent, 0.5), Enum.Material.Metal, { CanCollide = false })
	for _, sx in { -0.5, 0.5 } do
		cylinder(model, out * CFrame.new(5 + sx, 1.3, -2.6), 0.8, 0.5, light, Enum.Material.Neon, { CanCollide = false })
	end
	-- terminal inside the building, by the door
	local termCF = out * CFrame.new(-4, 0, 1) * CFrame.Angles(0, math.pi, 0)
	local terminal = console(model, termCF, accent, light)
	terminal:SetAttribute("ArmoryTerminal", true)
	prompt(terminal, "OpenArmory", "Open Armory", "Armory", owner)
	hologram(terminal, "ARMORY", Color3.fromRGB(255, 80, 80))
	return terminal
end

-- Farm: a glass-roofed greenhouse with a grid of plots. Returns plot centers (ground level).
local function buildFarm(model: Model, cf: CFrame, module: any, main: Color3, accent: Color3, light: Color3): { CFrame }
	local grid = (StationConfig.MODULES.farm.grid :: { { number } })[math.clamp(module.tier, 1, 5)]
	local cols, rows = grid[1], grid[2]
	local P = 5 -- plot pitch in studs
	local w, d = cols * P + 6, rows * P + 6
	local _, out = sideFrame(cf, module.snap, d + 2)
	part(model, out * CFrame.new(0, -1, 0), Vector3.new(w, 2, d), main, Enum.Material.Metal)
	-- glass frame
	for _, sx in { -1, 1 } do
		part(model, out * CFrame.new(sx * w / 2, 4, 0), Vector3.new(0.6, 8, d), Color3.fromRGB(150, 230, 255), Enum.Material.Glass, { Transparency = 0.7 })
	end
	part(model, out * CFrame.new(0, 4, -d / 2), Vector3.new(w, 8, 0.6), Color3.fromRGB(150, 230, 255), Enum.Material.Glass, { Transparency = 0.7 })
	part(model, out * CFrame.new(0, 8.2, 0), Vector3.new(w, 0.4, d), Color3.fromRGB(150, 230, 255), Enum.Material.Glass, { Transparency = 0.75 })
	local farmLine = StationConfig.lineOf(module).code
	local sig = LINE_COLOR[farmLine] or accent
	for i = 0, 3 do
		part(model, out * CFrame.new(-w / 2 + i * w / 3, 8.5, 0), Vector3.new(0.4, 0.4, d), sig, if farmLine == "NN" then Enum.Material.Neon else Enum.Material.Metal, { CanCollide = false })
	end
	-- a little of the line's look on the greenhouse
	if farmLine == "SS" then
		part(model, out * CFrame.new(0, 8.4 + 2, -d / 4), Vector3.new(0.5, 4, d / 3), sig, Enum.Material.Metal, { ClassName = "WedgePart" })
	elseif farmLine == "RA" then
		part(model, out * CFrame.new(0, 7.2, -d / 2), Vector3.new(w + 0.4, 0.8, 0.8), sig, Enum.Material.SmoothPlastic, { CanCollide = false })
	elseif farmLine == "CC" then
		for i = 1, 3 do
			part(model, out * CFrame.new(0, 8.6, -d / 2 + i * d / 4), Vector3.new(w + 0.4, 0.3, 0.3), sig, Enum.Material.Neon, { CanCollide = false })
		end
	end
	local grow = part(model, out * CFrame.new(0, 7.8, 0), Vector3.new(w - 2, 0.2, 0.6), Color3.fromRGB(255, 120, 220), Enum.Material.Neon, { CanCollide = false })
	local gl = Instance.new("PointLight")
	gl.Color = Color3.fromRGB(255, 150, 230)
	gl.Range = 24
	gl.Brightness = 1.2
	gl.Parent = grow
	local plots = {}
	for r = 0, rows - 1 do
		for c = 0, cols - 1 do
			local pcf = out * CFrame.new(-(cols - 1) * P / 2 + c * P, 0, -(rows - 1) * P / 2 + r * P)
			part(model, pcf * CFrame.new(0, 0.3, 0), Vector3.new(4, 0.6, 4), Color3.fromRGB(70, 50, 36), Enum.Material.Ground)
			part(model, pcf * CFrame.new(0, 0.2, 0), Vector3.new(4.4, 0.4, 4.4), TRIM, Enum.Material.Metal)
			table.insert(plots, pcf * CFrame.new(0, 0.6, 0))
		end
	end
	return plots
end

-- Defense turrets around the deck rim. Returns the turret heads.
local function buildDefense(model: Model, cf: CFrame, module: any, accent: Color3, light: Color3, main: Color3?): { BasePart }
	local count = StationConfig.EFFECTS.turrets[math.clamp(module.tier, 1, 5)]
	local heads = {}
	local before: { [Instance]: boolean } = {}
	for _, d in model:GetDescendants() do
		before[d] = true
	end
	for i = 1, count do
		local a = 30 + 60 * math.floor((i - 1) * 6 / count) -- between the walkways
		local tcf = cf * CFrame.Angles(0, -math.rad(a), 0) * CFrame.new(0, 0, -(DECK_RADIUS - 3))
		local post = cylinder(model, tcf * CFrame.new(0, 1.5, 0), 3, 3, TRIM, Enum.Material.Metal)
		local head = part(model, tcf * CFrame.new(0, 3.8, 0), Vector3.new(2.6, 1.8, 2.6), accent, Enum.Material.Metal)
		head.Name = "TurretHead"
		-- barrel and light ride on the head so they turn with it
		local barrel = part(model, tcf * CFrame.new(0, 3.8, -2), Vector3.new(0.5, 0.5, 2.4), TRIM, Enum.Material.Metal, { CanCollide = false, Anchored = false })
		local lamp = part(model, tcf * CFrame.new(0, 4.8, 0), Vector3.new(1, 0.2, 1), light, Enum.Material.Neon, { CanCollide = false, Anchored = false })
		for _, piece in { barrel, lamp } do
			local w = Instance.new("WeldConstraint")
			w.Part0 = head
			w.Part1 = piece
			w.Parent = piece
		end
		-- imported turret models, if there are any
		local tier = math.clamp(module.tier, 1, 5)
		local line = StationConfig.lineOf(module).code
		local baseArt = WorldArt.pick({ "Turret_Base_" .. line .. "_T" .. tier, "Turret_Base_T" .. tier })
		local headArt = WorldArt.pick({ "Turret_Head_" .. line .. "_T" .. tier, "Turret_Head_T" .. tier })
		-- imported turrets come in plain grey: paint them in the module's colours (Ryan, Dec 15)
		local colors = { main = main or accent, accent = accent, trim = TRIM }
		if baseArt then
			local ok, art = pcall(WorldArt.skin, model, baseArt, tcf * CFrame.new(0, 1.25, 0), Vector3.new(3.95, 2.45, 3.95), { post }, light)
			if ok and art then
				pcall(WorldArt.paint, art, colors)
			end
		end
		if headArt then
			local ok, art = pcall(WorldArt.skin, model, headArt, head.CFrame * CFrame.new(0, 0, -1.2), Vector3.new(3.65, 2.8, 6.9), { head, barrel, lamp }, light, head)
			if ok and art then
				pcall(WorldArt.paint, art, colors)
			end
		end
		table.insert(heads, head)
	end
	-- turrets follow the main base paint, not the Defense module's own paint (Ryan, Dec 15)
	for _, d in model:GetDescendants() do
		if not before[d] and d:IsA("BasePart") then
			d:SetAttribute("BaseColors", true)
		end
	end
	return heads
end

-- Stepping on an empty green build pad opens the "what to build here" menu (once per visit).
local lastPadOpen: { [Player]: number } = {}
local function openBuildPad(player: Player, pad: number)
	if lastPadOpen[player] and os.clock() - lastPadOpen[player] < 1.5 then
		return
	end
	lastPadOpen[player] = os.clock()
	pcall(function()
		Remotes.event("OpenUI"):FireClient(player, "buildpad", pad)
	end)
end
-- Touched fires over and over while you stand on a pad: only open the menu when you step
-- onto it (no touch for a moment), so closing it doesn't make it pop right back up.
local lastPadTouch: { [Player]: { [number]: number } } = {}
local function onPadTouched(owner: Player, pad: BasePart, hit: BasePart)
	local char = hit.Parent
	local who = char and Players:GetPlayerFromCharacter(char)
	if who ~= owner then
		return
	end
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if hum and hum.SeatPart then
		return
	end
	local i = pad:GetAttribute("Pad")
	if type(i) == "number" then
		local mine = lastPadTouch[owner] or {}
		lastPadTouch[owner] = mine
		local prev = mine[i]
		mine[i] = os.clock()
		if prev == nil or os.clock() - prev > 2 then
			openBuildPad(owner, i)
		end
	end
end
StationService._padTouched = onPadTouched

local function build(player: Player, data: any, slot: number): StationInfo
	local st = data.station
	local main = Util.color(st.main, "#2E3A48")
	local accent = Util.color(st.accent, "#E8EEF5")
	local light = Util.color(st.light, "#3DE0FF")
	-- each module can wear its own paint (painted at its pad); otherwise the station's
	local function modColors(m: any): (Color3, Color3, Color3)
		local p = if type(m) == "table" and type(m.paint) == "table" then m.paint else {}
		return Util.color(p.main or st.main, "#2E3A48"), Util.color(p.accent or st.accent, "#E8EEF5"), Util.color(p.light or st.light, "#3DE0FF")
	end
	local cf = orbitCFrame(slot)

	local model = Instance.new("Model")
	model.Name = "Station_" .. player.Name
	model:SetAttribute("OwnerId", player.UserId)
	-- every part a module builds is tagged with its id, so painting one module (special paints,
	-- patterns) only touches that module (Ryan, Dec 15: the armory paint changed the whole base)
	local tagBefore: { [Instance]: boolean }? = nil
	local function tagStart()
		local seen = {}
		for _, d in model:GetDescendants() do
			seen[d] = true
		end
		tagBefore = seen
	end
	local function tagEnd(id: string)
		local seen = tagBefore
		tagBefore = nil
		if not seen then
			return
		end
		for _, d in model:GetDescendants() do
			if not seen[d] and d:IsA("BasePart") and not d:GetAttribute("BaseColors") then
				d:SetAttribute("ModuleId", id)
			end
		end
	end

	-- core deck (top surface at local y = 0)
	local deck = cylinder(model, cf * CFrame.new(0, -1, 0), 2, DECK_RADIUS * 2, main, Enum.Material.Metal)
	local hubParts: { BasePart } = {
		deck,
		cylinder(model, cf * CFrame.new(0, 0.02, 0), 0.1, DECK_RADIUS * 2 - 12, main:Lerp(Color3.new(1, 1, 1), 0.35), Enum.Material.DiamondPlate, { CanCollide = false }),
		cylinder(model, cf * CFrame.new(0, 0.05, 0), 0.1, 14, accent, Enum.Material.SmoothPlastic, { CanCollide = false }),
		cylinder(model, cf * CFrame.new(0, -0.8, 0), 0.6, DECK_RADIUS * 2 + 1, light, Enum.Material.Neon, { CanCollide = false }),
		-- underside
		cylinder(model, cf * CFrame.new(0, -5, 0), 6, 52, main, Enum.Material.Metal),
		cylinder(model, cf * CFrame.new(0, -10, 0), 5, 30, TRIM, Enum.Material.Metal),
		cylinder(model, cf * CFrame.new(0, -14, 0), 3, 12, light, Enum.Material.Neon),
	}

	-- central command spire: taller with more control rings each tier, styled by its line
	do
		local cm = StationConfig.module(st, "command") or { tier = 1, design = 1 }
		local ct = math.clamp(cm.tier or 1, 1, 5)
		local line = StationConfig.lineOf(cm).code
		local sig = LINE_COLOR[line] or light
		local spire = Instance.new("Model")
		spire.Name = "Shell_command"
		spire.Parent = model
		local hgt = 12 + (ct - 1) * 4
		local wallColor = main -- walls wear the Main paint on every design so paints and patterns cover them (Ryan, Dec 16)
		cylinder(spire, cf * CFrame.new(0, hgt / 2, 0), hgt, 8, wallColor, if line == "CC" then Enum.Material.Slate else Enum.Material.Metal)
		for i = 1, ct do
			local y = 4 + (i - 1) * (hgt - 4) / math.max(1, ct)
			cylinder(spire, cf * CFrame.new(0, y, 0), 0.5, 8.6, sig, Enum.Material.Neon, { CanCollide = false })
		end
		cylinder(spire, cf * CFrame.new(0, hgt + 0.5, 0), 2, 9.5 + ct * 0.4, Color3.fromRGB(120, 210, 255), Enum.Material.Glass, { Transparency = 0.3 })
		cylinder(spire, cf * CFrame.new(0, hgt + 2, 0), 1, 10 + ct * 0.4, accent, Enum.Material.SmoothPlastic)
		local topY = hgt + 2.5
		if line == "RA" then
			local nose = part(spire, cf * CFrame.new(0, topY + 3, 0), Vector3.one * 6, sig, Enum.Material.SmoothPlastic)
			;(nose :: Part).Shape = Enum.PartType.Ball
			for k = 0, 2 do
				part(spire, cf * CFrame.Angles(0, k * math.pi * 2 / 3, 0) * CFrame.new(0, 3, 4.5), Vector3.new(0.5, 6, 3), sig, Enum.Material.SmoothPlastic, { ClassName = "WedgePart" })
			end
		elseif line == "NN" then
			for k = 1, ct do
				cylinder(spire, cf * CFrame.new(0, topY + k * 2, 0), 0.3, 12 - k * 1.5, sig, Enum.Material.Neon, { CanCollide = false })
			end
		elseif line == "CC" then
			for k = 0, 3 do
				part(spire, cf * CFrame.Angles(0, k * math.pi / 2, 0) * CFrame.new(0, topY + 1.5, 2), Vector3.new(4, 3, 4), wallColor:Lerp(accent, 0.2), Enum.Material.Slate, { ClassName = "WedgePart" })
			end
			part(spire, cf * CFrame.new(0, topY + 4, 0) * CFrame.Angles(0, 0, math.rad(15)), Vector3.new(0.5, 5, 0.5), sig, Enum.Material.Neon, { CanCollide = false })
		elseif line == "SS" then
			part(spire, cf * CFrame.new(0, topY + 2 + ct * 0.6, 0), Vector3.new(0.7, 4 + ct * 1.2, 7), sig, Enum.Material.Metal, { ClassName = "WedgePart" })
		else
			part(spire, cf * CFrame.new(0, topY + 5, 0), Vector3.new(0.6, 10, 0.6), TRIM, Enum.Material.Metal)
			local tip = part(spire, cf * CFrame.new(0, topY + 10.5, 0), Vector3.one * 1.4, light, Enum.Material.Neon)
			;(tip :: Part).Shape = Enum.PartType.Ball
		end
		-- imported command tower, if there is one (kept narrow so the consoles stay clear)
		local names = { "Mod_Command_" .. line .. "_T" .. ct, "Mod_" .. line .. "_Command_T" .. ct, "Mod_Command_T" .. ct }
		for _, name in names do
			local hide = {}
			for _, p in spire:GetDescendants() do
				if p:IsA("BasePart") then
					table.insert(hide, p)
				end
			end
			local size = Vector3.new(12, hgt + 6, 12)
			local ok, art = pcall(WorldArt.skin, spire, name, cf * CFrame.new(0, size.Y / 2, 0) * CFrame.Angles(0, math.pi, 0), size, hide, light)
			if ok and art then
				break
			end
		end
	end

	-- hangar on its build pad (the Hangar is the first thing a new player builds)
	local plate: BasePart? = nil
	local hangarModule = StationConfig.module(st, "hangar")
	if hangarModule then
		tagStart()
		local main, accent, light = modColors(hangarModule)
		local hcf = padRot(cf, hangarModule.snap)
		local g = Game.GRID
		local plateW, plateL = g.x * Game.CELL, g.z * Game.CELL
		local padZ = -(PAD_DIST + plateL / 2 + 6)
		part(model, hcf * CFrame.new(0, -0.6, padZ), Vector3.new(plateW + 12, 1.2, plateL + 12), main, Enum.Material.Metal)
		local thePlate = part(model, hcf * CFrame.new(0, 0.1, padZ), Vector3.new(plateW, 0.2, plateL), TRIM, Enum.Material.DiamondPlate)
		thePlate.Name = "BuildPlate"
		thePlate.Transparency = 0.5 -- the pad's paint and pattern show through (Ryan, Dec 16)
		plate = thePlate
		-- hangar dressing: landing outline, hazard stripes, side walls and gantry arches
		local HAZARD = Color3.fromRGB(255, 194, 51)
		local edgeX = plateW / 2 + 5.5
		for _, sx in { -1, 1 } do
			-- glowing outline of the build/landing zone
			part(model, hcf * CFrame.new(sx * (plateW / 2 + 0.2), 0.25, padZ), Vector3.new(0.4, 0.1, plateL + 0.8), light, Enum.Material.Neon, { CanCollide = false })
			-- low side walls with a light strip
			part(model, hcf * CFrame.new(sx * edgeX, 2, padZ), Vector3.new(1.2, 4, plateL + 12), main, Enum.Material.Metal)
			part(model, hcf * CFrame.new(sx * edgeX, 4.15, padZ), Vector3.new(1.6, 0.3, plateL + 12), accent, Enum.Material.SmoothPlastic)
			part(model, hcf * CFrame.new(sx * (edgeX - 0.65), 2.2, padZ), Vector3.new(0.1, 0.25, plateL + 10), light, Enum.Material.Neon, { CanCollide = false })
		end
		for _, sz in { -1, 1 } do
			part(model, hcf * CFrame.new(0, 0.25, padZ + sz * (plateL / 2 + 0.2)), Vector3.new(plateW + 0.8, 0.1, 0.4), light, Enum.Material.Neon, { CanCollide = false })
		end
		-- yellow/black hazard stripes along the open launch edge
		local stripes = math.floor((plateW + 10) / 2)
		for i = 0, stripes - 1 do
			local x = -(plateW + 10) / 2 + 1 + i * 2
			part(model, hcf * CFrame.new(x, 0.02, padZ - plateL / 2 - 3.5), Vector3.new(2, 0.1, 4), if i % 2 == 0 then HAZARD else TRIM, Enum.Material.SmoothPlastic, { CanCollide = false })
		end
		-- center guide line
		for z = -plateL / 2 + 3, plateL / 2 - 3, 6 do
			part(model, hcf * CFrame.new(0, 0.24, padZ + z), Vector3.new(0.35, 0.05, 2.6), HAZARD, Enum.Material.Neon, { CanCollide = false, Transparency = 0.2 })
		end
		-- tall work-light posts beside the pad (nothing overhead: landing stays easy, Ryan Dec 12)
		for i, zf in { -0.3, 0.3 } do
			local z = padZ + zf * plateL
			for _, sx in { -1, 1 } do
				part(model, hcf * CFrame.new(sx * edgeX, 7, z), Vector3.new(2, 14, 2.4), TRIM, Enum.Material.Metal)
				part(model, hcf * CFrame.new(sx * edgeX, 7, z - 1.25), Vector3.new(0.3, 11, 0.1), light, Enum.Material.Neon, { CanCollide = false })
				part(model, hcf * CFrame.new(sx * edgeX, 0.5, z), Vector3.new(3.2, 1, 3.4), accent, Enum.Material.SmoothPlastic)
				local lamp = part(model, hcf * CFrame.new(sx * (edgeX - 0.6), 14.3, z), Vector3.new(2.4, 0.8, 2.7), light, Enum.Material.Neon, { CanCollide = false })
				local spot = Instance.new("SpotLight")
				spot.Face = Enum.NormalId.Bottom
				spot.Range = 26
				spot.Angle = 90
				spot.Brightness = 1.6
				spot.Color = light:Lerp(Color3.new(1, 1, 1), 0.6)
				spot.Parent = lamp
			end
			if i == 2 then
				-- HANGAR sign on a low stand beside the pad (out of the walkway)
				local signPart = part(model, hcf * CFrame.new(-(edgeX + 9), 3.2, padZ + plateL / 2 - 2), Vector3.new(12, 2.6, 0.4), TRIM, Enum.Material.Metal)
				local sgui = Instance.new("SurfaceGui")
				sgui.Face = Enum.NormalId.Front
				sgui.LightInfluence = 0
				sgui.Parent = signPart
				local sl = Instance.new("TextLabel")
				sl.Size = UDim2.fromScale(1, 1)
				sl.BackgroundTransparency = 1
				sl.Text = "HANGAR 01"
				sl.TextScaled = true
				sl.Font = Enum.Font.GothamBlack
				sl.TextColor3 = light
				sl.Parent = sgui
			end
		end
		-- hangar grows with its tier: more flood lights, then control towers, then a roof canopy
		do
			local hm = StationConfig.module(st, "hangar") or { tier = 1, design = 1 }
			local ht = math.clamp(hm.tier or 1, 1, 5)
			local sig = LINE_COLOR[StationConfig.lineOf(hm).code] or light
			for k = 1, ht * 2 do
				local z = padZ - plateL / 2 + k * plateL / (ht * 2 + 1)
				for _, sx in { -1, 1 } do
					part(model, hcf * CFrame.new(sx * (edgeX + 1.2), 3, z), Vector3.new(0.6, 6, 0.6), TRIM, Enum.Material.Metal)
					part(model, hcf * CFrame.new(sx * (edgeX + 1.2), 6.3, z), Vector3.new(1, 0.6, 1), sig, Enum.Material.Neon, { CanCollide = false })
				end
			end
			if ht >= 3 then
				for _, sx in { -1, 1 } do
					local tcf = hcf * CFrame.new(sx * (edgeX + 5), 0, padZ + plateL / 2 - 4)
					part(model, tcf * CFrame.new(0, 7, 0), Vector3.new(5, 14, 5), main, Enum.Material.Metal)
					part(model, tcf * CFrame.new(0, 13, 0), Vector3.new(5.4, 2.4, 5.4), Color3.fromRGB(120, 210, 255), Enum.Material.Glass, { Transparency = 0.3 })
					part(model, tcf * CFrame.new(0, 14.6, 0), Vector3.new(6, 0.8, 6), sig, Enum.Material.SmoothPlastic)
				end
			end
			if ht >= 5 then
				-- top tier: glowing landing rings on the pad (no roof, so landing stays easy)
				for k = -1, 1 do
					part(model, hcf * CFrame.new(0, 0.26, padZ + k * plateL * 0.3), Vector3.new(plateW - 2, 0.05, 1), sig, Enum.Material.Neon, { CanCollide = false })
				end
			end
		end

		-- corner landing lights
		for _, sx in { -1, 1 } do
			for _, sz in { -1, 1 } do
				local pc = hcf * CFrame.new(sx * edgeX, 0, padZ + sz * (plateL / 2 + 5.5))
				part(model, pc * CFrame.new(0, 5.4, 0), Vector3.new(1.8, 0.8, 1.8), light, Enum.Material.Neon)
			end
		end

		-- hand rails along the back edge, from the walkway out to the side walls (Ryan, Dec 13:
		-- you could walk off beside the Ship Builder)
		for _, sx in { -1, 1 } do
			local x0, x1 = WALK_W / 2, edgeX - 0.6
			local rcf = hcf * CFrame.new(sx * (x0 + x1) / 2, 0, -PAD_DIST - 0.3)
			part(model, rcf * CFrame.new(0, 1.5, 0), Vector3.new(x1 - x0, 3, 0.4), Color3.fromRGB(120, 210, 255), Enum.Material.Glass, { Transparency = 0.6 })
			part(model, rcf * CFrame.new(0, 3.1, 0), Vector3.new(x1 - x0, 0.3, 0.6), accent, Enum.Material.SmoothPlastic)
		end
		-- hangar consoles where the pad meets the deck
		local bc = console(model, hcf * CFrame.new(-plateW / 2 - 1, 0, -(PAD_DIST + 3)) * CFrame.Angles(0, math.rad(-30), 0), accent, light)
		prompt(bc, "OpenBuilder", "Ship Builder", "Hangar", player)
		hologram(bc, "SHIP BUILDER", Color3.fromRGB(61, 224, 255))
		local launchConsole = console(model, hcf * CFrame.new(plateW / 2 + 1, 0, -(PAD_DIST + 3)) * CFrame.Angles(0, math.rad(30), 0), accent, light)
		prompt(launchConsole, "Launch", "Launch Ship", "Hangar", player)
		hologram(launchConsole, "LAUNCH", Color3.fromRGB(76, 255, 122))
		-- repair bay: fixes the parked ship for coins, or metal when coins run short (Ryan)
		local repairConsole = console(model, hcf * CFrame.new(-(plateW / 2 + 1.5), 0, -(PAD_DIST + 26)) * CFrame.Angles(0, math.rad(-90), 0), accent, light)
		prompt(repairConsole, "RepairShip", "Repair Ship", "Repair Bay", player)
		hologram(repairConsole, "REPAIR", Color3.fromRGB(110, 255, 140))
		tagEnd("hangar")
	end

	-- centre pedestals spread round the spire, between the walkways (Ryan, Dec 14: they were
	-- clumped). `ring(a, r)` = a spot `r` studs out at angle `a` (same angles as the build
	-- pads; the spawn is at 180), facing the spire so you stand on the outside of it.
	local function ring(a: number, r: number): CFrame
		return cf * CFrame.Angles(0, -math.rad(a), 0) * CFrame.new(0, 0, -r)
	end
	-- station upgrades
	local coreTerminal = console(model, ring(150, 12), accent, light)
	prompt(coreTerminal, "OpenStation", "Upgrade Command Center", "Command Center", player)
	hologram(coreTerminal, "UPGRADES", Color3.fromRGB(255, 205, 80))
	-- one drone pedestal: both base drones rest on it, and it opens the Drone Bay
	local dockCf = ring(330, 12)
	local pedestal = cylinder(model, dockCf * CFrame.new(0, 0.75, 0), 1.5, 7, TRIM, Enum.Material.Metal)
	cylinder(model, dockCf * CFrame.new(0, 1.55, 0), 0.1, 6, accent, Enum.Material.SmoothPlastic, { CanCollide = false })
	for _, sx in { -1.6, 1.6 } do
		cylinder(model, dockCf * CFrame.new(sx, 1.62, 0), 0.06, 2.2, light, Enum.Material.Neon, { CanCollide = false })
	end
	prompt(pedestal, "UnloadShip", "Open", "Drone Bay", player)
	hologram(pedestal, "DRONES", Color3.fromRGB(255, 205, 80))
	local droneDock = dockCf * CFrame.new(0, 3.2, 0)
	-- Interstellar Market + Trader
	local marketTerminal = console(model, ring(30, 12), accent, light)
	marketTerminal:SetAttribute("MarketTerminal", true)
	prompt(marketTerminal, "OpenMarket", "Market & Trader", "Interstellar Market", player)
	hologram(marketTerminal, "MARKET", Color3.fromRGB(190, 120, 255))
	-- star map table: all 6 planets, locked ones dim (Ryan, Dec 14); kept facing the spire
	pcall(StarMap.build, model, ring(210, 13.5) * CFrame.Angles(0, math.pi, 0), player, tonumber(data.level) or 1)

	-- railings around the deck, open where the walkways to the build pads start
	local openAngles = table.clone(StationConfig.PADS)
	local segments = 28
	for i = 0, segments - 1 do
		local a = (i + 0.5) / segments * 360
		local open = false
		for _, oa in openAngles do
			local d = math.abs(((a - oa + 180) % 360) - 180)
			if d < 12 then
				open = true
			end
		end
		if not open then
			local rcf = cf * CFrame.Angles(0, -math.rad(a), 0) * CFrame.new(0, 0, -(DECK_RADIUS - 0.6))
			local len = 2 * math.pi * DECK_RADIUS / segments + 0.3
			table.insert(hubParts, part(model, rcf * CFrame.new(0, 1.5, 0), Vector3.new(len, 3, 0.4), Color3.fromRGB(120, 210, 255), Enum.Material.Glass, { Transparency = 0.6 }))
			table.insert(hubParts, part(model, rcf * CFrame.new(0, 3.1, 0), Vector3.new(len, 0.3, 0.6), accent, Enum.Material.SmoothPlastic))
		end
	end
	-- imported hub deck (Station_Hub_<LINE> follows the command module's line); the built-in
	-- deck stays as the invisible floor
	do
		local cm = StationConfig.module(st, "command") or { tier = 1, design = 1 }
		local hubArt = WorldArt.pick({ "Station_Hub_" .. StationConfig.lineOf(cm).code, "Station_Hub" })
		if hubArt then
			pcall(WorldArt.skin, model, hubArt, cf * CFrame.new(0, -6.125, 0), Vector3.new(77, 18.75, 77), hubParts, light, nil, main)
		end
	end

	-- side modules
	local storageTerminal: BasePart? = nil
	local workshopTerminal: BasePart? = nil
	local armoryTerminal: BasePart? = nil
	local farmPlots: { CFrame } = {}
	local turrets: { BasePart } = {}
	for _, m in st.modules do
		local mm, ma, ml = modColors(m)
		tagStart()
		if m.id == "storage" then
			storageTerminal = buildStorage(model, cf, m, mm, ma, ml, player)
		elseif m.id == "workshop" then
			workshopTerminal = buildWorkshop(model, cf, m, mm, ma, ml, player)
		elseif m.id == "armory" then
			armoryTerminal = buildArmory(model, cf, m, mm, ma, ml, player)
		elseif m.id == "farm" then
			farmPlots = buildFarm(model, cf, m, mm, ma, ml)
		elseif m.id == "defense" then
			turrets = buildDefense(model, cf, m, accent, light, main) -- turrets wear the main base colours (Ryan)
		end
		tagEnd(m.id)
	end

	-- walkways out to the build pads; an empty pad glows green (step on it to build there),
	-- a built module gets a small upgrade pad at the end of its walkway
	local padSpots: { BasePart } = {}
	local buildPads: { BasePart } = {}
	local GREEN = Color3.fromRGB(70, 255, 120)
	for i = 1, #StationConfig.PADS do
		local rot = padRot(cf, i)
		local m = StationConfig.onPad(st, i)
		local len = PAD_DIST - DECK_RADIUS + 4
		local walk: { BasePart } = {
			part(model, rot * CFrame.new(0, -0.6, -(DECK_RADIUS + len / 2 - 2)), Vector3.new(WALK_W, 1.2, len), main, Enum.Material.Metal),
			part(model, rot * CFrame.new(0, 0.02, -(DECK_RADIUS + len / 2 - 2)), Vector3.new(WALK_W - 3, 0.1, len - 0.2), main:Lerp(Color3.new(1, 1, 1), 0.25), Enum.Material.DiamondPlate, { CanCollide = false }),
		}
		for _, sx in { -1, 1 } do
			table.insert(walk, part(model, rot * CFrame.new(sx * (WALK_W / 2 - 0.9), 0.1, -(DECK_RADIUS + len / 2 - 2)), Vector3.new(0.3, 0.15, len), light, Enum.Material.Neon, { CanCollide = false }))
			-- guard rails so nobody walks off the edge (low enough to jetpack over)
			local railLen = len - 2
			local rz = -(DECK_RADIUS + len / 2 - 1)
			table.insert(walk, part(model, rot * CFrame.new(sx * (WALK_W / 2 - 0.25), 1.5, rz), Vector3.new(0.4, 3, railLen), Color3.fromRGB(120, 210, 255), Enum.Material.Glass, { Transparency = 0.6 }))
			table.insert(walk, part(model, rot * CFrame.new(sx * (WALK_W / 2 - 0.25), 3.1, rz), Vector3.new(0.6, 0.3, railLen), accent, Enum.Material.SmoothPlastic))
		end
		-- imported walkway (one piece with its rails), runs from the hub (back) out to the pad (front)
		-- It spans the gap in the hub rail (just inside the deck rim) to where the pad's
		-- rail opening starts, so the three rails meet without poking into each other.
		if WorldArt.pick({ "Station_Walkway" }) then
			local from, to = DECK_RADIUS - 1, PAD_DIST - 0.5
			if m then
				to = PAD_DIST + 1 -- built modules start at PAD_DIST
			end
			local artLen = to - from
			pcall(WorldArt.skin, model, "Station_Walkway", rot * CFrame.new(0, 1.025, -(from + artLen / 2)), Vector3.new(WALK_W, 4.45, artLen), walk, light, nil, main)
		end
		if m then
			-- upgrade pad: upgrade, style, move or paint this module
			local def = StationConfig.MODULES[m.id]
			local spot = cylinder(model, rot * CFrame.new(-4.5, 0.15, -(PAD_DIST - 3)), 0.3, 4, Color3.fromRGB(255, 205, 80), Enum.Material.Neon, { CanCollide = false })
			spot.Name = "UpgradePad"
			spot:SetAttribute("Module", m.id)
			-- one prompt per pad (paint is a button inside the upgrade window)
			-- half the usual reach so it doesn't get in the way of farming (Ryan, Dec 13)
			prompt(spot, "OpenStation", "Upgrade " .. def.name, def.name, player, nil, 6)
			table.insert(padSpots, spot)
		else
			-- empty build pad at the end of the walkway
			local pcf = rot * CFrame.new(0, 0, -(PAD_DIST + 6))
			local padParts: { BasePart } = {
				cylinder(model, pcf * CFrame.new(0, -0.6, 0), 1.2, 18, main, Enum.Material.Metal),
				cylinder(model, pcf * CFrame.new(0, 0.05, 0), 0.1, 18.6, light, Enum.Material.Neon, { CanCollide = false, Transparency = 0.4 }),
			}
			-- rail around the pad, open toward the walkway
			for k = 0, 15 do
				local a = (k + 0.5) / 16 * math.pi * 2
				if math.abs(math.cos(a) - 1) > 0.35 then -- a = 0 points back along the walkway
					local seg = 2 * math.pi * 9 / 16 + 0.2
					local rcf = pcf * CFrame.Angles(0, a, 0) * CFrame.new(0, 0, 8.8)
					table.insert(padParts, part(model, rcf * CFrame.new(0, 1.5, 0), Vector3.new(seg, 3, 0.4), Color3.fromRGB(120, 210, 255), Enum.Material.Glass, { Transparency = 0.6 }))
					table.insert(padParts, part(model, rcf * CFrame.new(0, 3.1, 0), Vector3.new(seg, 0.3, 0.6), accent, Enum.Material.SmoothPlastic))
				end
			end
			-- imported pad platform + rail ring (the green button in the middle stays as built)
			if WorldArt.pick({ "Station_BuildPad" }) then
				local acf = pcf * CFrame.new(0, 1.025, 0)
				local okArt, art = pcall(WorldArt.skin, model, "Station_BuildPad", acf, Vector3.new(19, 4.45, 19), padParts, light, nil, main)
				if okArt and art then
					-- the rail (glass) wraps the outer edge; the open side faces the walkway
					pcall(WorldArt.face, art, "glass", acf, Vector3.new(0, 0, -1))
				end
			end
			local pad = cylinder(model, pcf * CFrame.new(0, 0.2, 0), 0.4, 11, GREEN, Enum.Material.Neon)
			pad.Name = "BuildPad"
			pad:SetAttribute("Pad", i)
			pad:SetAttribute("OwnerId", player.UserId)
			local pp = prompt(pad, "OpenBuildPad", "Build Here", "Build Pad " .. i, player)
			pp:SetAttribute("Pad", i)
			pp.HoldDuration = 0
			local first = StationConfig.requiredFirst(st)
			local bb = Instance.new("BillboardGui")
			bb.Size = UDim2.fromOffset(200, 50)
			bb.StudsOffset = Vector3.new(0, 4, 0)
			bb.AlwaysOnTop = false
			bb.LightInfluence = 0
			bb.MaxDistance = 120
			bb.Parent = pad
			local t = Instance.new("TextLabel")
			t.Size = UDim2.fromScale(1, 1)
			t.BackgroundTransparency = 1
			t.Text = if first then "BUILD " .. string.upper(StationConfig.MODULES[first].name) else "BUILD"
			t.TextScaled = true
			t.Font = Enum.Font.GothamBlack
			t.TextColor3 = GREEN
			t.TextStrokeTransparency = 0.3
			t.Parent = bb
			table.insert(buildPads, pad)
		end
	end

	-- name sign
	local sign = part(model, cf * CFrame.new(0, 9, 4.2), Vector3.new(8, 2, 0.2), TRIM, Enum.Material.Metal, { CanCollide = false })
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Back
	gui.LightInfluence = 0
	gui.Parent = sign
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Text = player.DisplayName .. "'s Station"
	label.TextScaled = true
	label.Font = Enum.Font.GothamBold
	label.TextColor3 = light
	label.Parent = gui

	model.PrimaryPart = plate or deck
	-- special paints: gradients fade out from the centre, prints, rainbow lights cycle
	pcall(PaintFx.apply, model, { main = st.main, accent = st.accent, light = st.light }, "station")
	for _, m in st.modules do
		if type(m.paint) == "table" then
			pcall(PaintFx.apply, model, { main = m.paint.main, accent = m.paint.accent, light = m.paint.light }, "station", m.id)
		end
	end
	-- pattern overlays (modules painted on their own first, then the deck's)
	for _, m in st.modules do
		if type(m.paint) == "table" and m.paint.pattern then
			pcall(PaintFx.pattern, model, m.paint.main or st.main, m.paint.pattern, m.id)
		end
	end
	if st.pattern then
		pcall(PaintFx.pattern, model, st.main, st.pattern)
	end
	model.Parent = workspace:WaitForChild("Stations")
	for _, pad in buildPads do
		pcall(function()
			pad.Touched:Connect(function(hit: BasePart)
				onPadTouched(player, pad, hit)
			end)
		end)
	end

	return {
		model = model,
		slot = slot,
		plate = plate,
		spawn = cf * CFrame.new(0, 3, 14),
		storageTerminal = storageTerminal,
		padSpots = padSpots,
		cframe = cf,
		workshopTerminal = workshopTerminal,
		armoryTerminal = armoryTerminal,
		farmPlots = farmPlots,
		droneDock = droneDock,
		turrets = turrets,
		coreTerminal = coreTerminal,
		marketTerminal = marketTerminal,
	}
end

-- Called after a station is built or rebuilt (farm plots, turrets hook in here).
StationService.onRebuilt = nil :: ((Player) -> ())?

function StationService.spawn(player: Player, data: any)
	-- pick a ring you're allowed in (by level) that is the emptiest, then the free spot in it
	-- farthest from everyone else, so players start spread out (Ryan: 50-player servers)
	local level = tonumber(data and data.level) or 1
	local fill: { [number]: { used: number, total: number } } = {}
	for i, sp in SPOTS do
		local f = fill[sp.ring] or { used = 0, total = 0 }
		f.total += 1
		if slotOwner[i] then
			f.used += 1
		end
		fill[sp.ring] = f
	end
	local function pick(allowLocked: boolean): number
		local bestRing, bestFrac = 0, math.huge
		for ri, ring in Game.StationRings do
			local f = fill[ri]
			if f and f.used < f.total and (allowLocked or level >= ring.minLevel) then
				local frac = f.used / f.total
				if frac < bestFrac then
					bestRing, bestFrac = ri, frac
				end
			end
		end
		if bestRing == 0 then
			return 0
		end
		local best, bestDist = 0, -1
		for i, sp in SPOTS do
			if sp.ring == bestRing and not slotOwner[i] then
				local near = math.huge
				for j, owner in slotOwner do
					if owner and SPOTS[j] then
						near = math.min(near, (SPOTS[j].cf.Position - sp.cf.Position).Magnitude)
					end
				end
				if near > bestDist then
					best, bestDist = i, near
				end
			end
		end
		return best
	end
	local slot = pick(false)
	if slot == 0 then
		slot = pick(true) -- every ring you can use is full: take any free spot
	end
	if slot == 0 then
		warn("[Station] no free orbit slot for " .. player.Name)
		slot = #SPOTS
	end
	slotOwner[slot] = player
	stations[player] = build(player, data, slot)
	if StationService.onRebuilt then
		task.spawn(StationService.onRebuilt :: (Player) -> (), player)
	end
end

function StationService.rebuild(player: Player)
	local info = stations[player]
	local data = S.Data.get(player)
	if not info or not data then
		return
	end
	info.model:Destroy()
	stations[player] = build(player, data, info.slot)
	if StationService.onRebuilt then
		task.spawn(StationService.onRebuilt :: (Player) -> (), player)
	end
end

-- Cargo drone (Ryan, Dec 12): at the hangar, send everything in the parked ship's hold
-- (not its safe slots) to the vault. Needs Storage Bay Tier 2. Returns ok, message.
StationService.UNLOAD_TIER = 2
-- Repair the parked ship (Ryan, Dec 13): coins first (Game.Repair.coinsPerHp), then metal
-- from the vault or bag (1 metal per Game.Repair.hpPerMetal). Repairs as much as you can pay for.
function StationService.repairShip(player: Player): (boolean, string)
	local data = S.Data.get(player)
	local info = stations[player]
	if not data or not info then
		return false, "Still loading..."
	end
	local ship = S.Ship and S.Ship.get(player)
	if not ship or not ship.root or not info.plate or (ship.root.Position - info.plate.Position).Magnitude > 70 then
		return false, "Park your ship on your hangar pad first."
	end
	local hp = ship.model:GetAttribute("Health") :: number? or 0
	local maxHp = ship.model:GetAttribute("MaxHealth") :: number? or 0
	local missing = math.floor(maxHp - hp)
	if missing <= 0 then
		return false, "Your ship is already fully repaired."
	end
	local R = Game.Repair
	local fixed = 0
	-- coins
	local canPay = math.floor((data.coins or 0) / R.coinsPerHp)
	local byCoins = math.min(missing, canPay)
	local coins = math.ceil(byCoins * R.coinsPerHp)
	data.coins -= coins
	fixed += byCoins
	-- metal for the rest
	local metal = 0
	for _, hold in { data.vault, data.bay or data.vault, data.backpack } do
		local i = 1
		while fixed < missing and i <= #hold.items do
			local e = hold.items[i]
			if e.id == "metal_1" or e.id == "metal_2" or e.id == "metal_3" then
				local per = R.hpPerMetal * (tonumber(string.sub(e.id, -1)) or 1)
				local need = math.ceil((missing - fixed) / per)
				local use = math.min(need, e.n)
				e.n -= use
				metal += use
				fixed = math.min(missing, fixed + use * per)
				if e.n <= 0 then
					table.remove(hold.items, i)
					continue
				end
			end
			i += 1
		end
	end
	if fixed <= 0 then
		return false, "You need coins or Metal Parts to repair your ship."
	end
	ship.model:SetAttribute("Health", math.min(maxHp, hp + fixed))
	S.Data.push(player)
	local paid = {}
	if coins > 0 then
		table.insert(paid, coins .. " coins")
	end
	if metal > 0 then
		table.insert(paid, metal .. " Metal Parts")
	end
	local done = if fixed >= missing then "Ship fully repaired" else "Repaired " .. fixed .. " of " .. missing .. " damage"
	return true, done .. " for " .. table.concat(paid, " and ") .. "."
end

function StationService.unloadShip(player: Player): (boolean, string)
	local data = S.Data.get(player)
	local info = stations[player]
	if not data or not info then
		return false, "Still loading..."
	end
	if StationConfig.tier(data.station, "storage") < StationService.UNLOAD_TIER then
		return false, "Upgrade your Storage Bay to Tier " .. StationService.UNLOAD_TIER .. " to get a Cargo Drone."
	end
	local ship = S.Ship and S.Ship.get(player)
	if not ship or not ship.root or not info.plate or (ship.root.Position - info.plate.Position).Magnitude > 70 then
		return false, "Park your ship on your hangar pad first."
	end
	-- fill the safe vault first, then locked storage crates, then the other crates (Ryan)
	local targets: { { hold: any, rows: number, vault: boolean } } = { { hold = data.vault, rows = S.Data.vaultRows(data), vault = true } }
	for _, wantLock in { true, false } do
		for _, c in (data.crates or {}) :: { any } do
			if type(c) == "table" and type(c.hold) == "table" and (c.lock == true) == wantLock then
				table.insert(targets, { hold = c.hold, rows = if S.Crates and S.Crates.rows then S.Crates.rows(c) else 2, vault = false })
			end
		end
	end
	-- most valuable first, so the best loot gets the safest spots (Ryan)
	local function worth(e: any): number
		local def = Items.byId[e.id]
		if not def then
			return 0
		end
		return (def.value or 0) + (def.crystals or 0) * 200 + (def.tier or 0) * 10
	end
	local order = table.clone(data.cargo.items)
	table.sort(order, function(a, b)
		return worth(a) > worth(b)
	end)
	local moved, left, toCrates, notVault = 0, 0, 0, 0
	for _, e in order do
		local def = Items.byId[e.id]
		for _, t in targets do
			if e.n <= 0 then
				break
			end
			if not t.vault or (def and def.vaultable) then
				local got = CargoGrid.add(t.hold, t.rows, e.id, e.n, e.data)
				moved += got
				if not t.vault then
					toCrates += got
				end
				e.n -= got
			end
		end
		if e.n > 0 then
			left += e.n
			if not (def and def.vaultable) then
				notVault += e.n
			end
		end
	end
	for i = #data.cargo.items, 1, -1 do
		if data.cargo.items[i].n <= 0 then
			table.remove(data.cargo.items, i)
		end
	end
	if moved == 0 then
		return false, if left > 0 then "Your vault and crates are full!" else "Your ship hold is empty."
	end
	S.Data.push(player)
	-- a little drone zips from the ship to the storage bay
	local to = info.storageTerminal
	if to then
		pcall(function()
			local drone = Instance.new("Part")
			drone.Name = "CargoDrone"
			drone.Shape = Enum.PartType.Ball
			drone.Size = Vector3.new(2, 2, 2)
			drone.Material = Enum.Material.Neon
			drone.Color = Color3.fromRGB(255, 205, 80)
			drone.Anchored = true
			drone.CanCollide = false
			drone.CanQuery = false
			drone.CFrame = ship.root.CFrame + Vector3.new(0, 6, 0)
			drone.Parent = info.model
			game:GetService("TweenService"):Create(drone, TweenInfo.new(2.5, Enum.EasingStyle.Sine), { CFrame = (to :: BasePart).CFrame + Vector3.new(0, 6, 0) }):Play()
			game:GetService("Debris"):AddItem(drone, 3)
		end)
	end
	local where = if toCrates > 0 then " (" .. toCrates .. " went into your storage crates)" else ""
	if left > 0 then
		local why = " had no room"
		return true, "Cargo Drone moved " .. moved .. " items" .. where .. ". " .. left .. why .. ", so they stayed in the ship."
	end
	return true, "Cargo Drone moved " .. moved .. " items to your vault" .. where .. "!"
end

-- Is the player at a console where they can repaint (UPGRADES console or workshop terminal)?
function StationService.isAtPaintSpot(player: Player): boolean
	local info = stations[player]
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not info or not hrp then
		return false
	end
	local spots: { BasePart? } = { info.coreTerminal, info.workshopTerminal }
	for _, p in info.padSpots do
		table.insert(spots, p)
	end
	for _, t in spots do
		if t and (hrp.Position - (t :: BasePart).Position).Magnitude < 20 then
			return true
		end
	end
	return false
end

-- Is the player standing at their station's MARKET console?
function StationService.isAtMarket(player: Player, distance: number?): boolean
	local info = stations[player]
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not info or not hrp or not info.marketTerminal then
		return false
	end
	return (hrp.Position - (info.marketTerminal :: BasePart).Position).Magnitude < (distance or 20)
end

-- Is the player standing at their workshop terminal?
function StationService.isAtWorkshop(player: Player, distance: number?): boolean
	local info = stations[player]
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not info or not hrp or not info.workshopTerminal then
		return false
	end
	return (hrp.Position - (info.workshopTerminal :: BasePart).Position).Magnitude < (distance or 20)
end

-- Is the player standing at their armory terminal?
function StationService.isAtArmory(player: Player, distance: number?): boolean
	local info = stations[player]
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not info or not hrp or not info.armoryTerminal then
		return false
	end
	return (hrp.Position - (info.armoryTerminal :: BasePart).Position).Magnitude < (distance or 20)
end

-- Build or upgrade a module, move it to another snap point, or change its look.
local function stationAction(player: Player, action: any, id: any, extra: any): (boolean, string)
	local data = S.Data.get(player)
	if not data or type(id) ~= "string" or not StationConfig.MODULES[id] then
		return false, "Bad request"
	end
	local st = data.station
	local def = StationConfig.MODULES[id]
	if action == "build" then
		-- build a pad module on the empty build pad `extra`
		local pad = tonumber(extra)
		if not def.snap or not pad or not StationConfig.PADS[pad] then
			return false, "Bad request"
		end
		if StationConfig.onPad(st, pad) then
			return false, "Something is already built there."
		end
		if StationConfig.tier(st, id) > 0 then
			return false, def.name .. " is already built."
		end
		local first = StationConfig.requiredFirst(st)
		if first and first ~= id then
			return false, "Build your " .. StationConfig.MODULES[first].name .. " first."
		end
		local ok, cost, why = StationConfig.nextStep(st, id, data.level, true)
		if not ok then
			return false, why
		end
		if data.coins < cost then
			return false, "Not enough coins (" .. cost .. " needed)."
		end
		data.coins -= cost
		table.insert(st.modules, { id = id, tier = 1, design = 1, snap = pad })
		if id == "hangar" then
			data.safeSlots = math.max(data.safeSlots or 1, 1)
		end
		StationService.rebuild(player)
		return true, def.name .. " built!"
	elseif action == "upgrade" then
		local ok, cost, why = StationConfig.nextStep(st, id, data.level)
		if not ok then
			return false, why
		end
		if data.coins < cost then
			return false, "Not enough coins (" .. cost .. " needed)."
		end
		data.coins -= cost
		local m = StationConfig.module(st, id)
		if m then
			m.tier += 1
		else
			table.insert(st.modules, { id = id, tier = 1, design = 1, snap = if def.snap then StationConfig.freeSnap(st) or 0 else 0 })
		end
		if id == "hangar" then
			data.safeSlots = math.max(data.safeSlots or 1, StationConfig.tier(st, "hangar"))
			CargoGrid.setSafeSlots(data.cargo, data.safeSlots)
		end
		StationService.rebuild(player)
		local tier = StationConfig.tier(st, id)
		return true, if tier == 1 then def.name .. " built!" else def.name .. " upgraded to tier " .. tier .. "!"
	elseif action == "move" then
		local m = StationConfig.module(st, id)
		if not m or not def.snap then
			return false, "That can't be moved."
		end
		-- next free build pad (or the pad the player picked, swapping with whatever is there)
		local nextSnap = tonumber(extra)
		if not nextSnap or not StationConfig.PADS[nextSnap] then
			nextSnap = ((m.snap or 1) % #StationConfig.PADS) + 1
			for k = 1, #StationConfig.PADS do
				local cand = ((m.snap or 1) - 1 + k) % #StationConfig.PADS + 1
				if not StationConfig.onPad(st, cand) then
					nextSnap = cand
					break
				end
			end
		end
		local other = StationConfig.onPad(st, nextSnap :: number)
		if other and other ~= m then
			other.snap = m.snap
		end
		m.snap = nextSnap
		StationService.rebuild(player)
		return true, def.name .. " moved."
	elseif action == "style" then
		local m = StationConfig.module(st, id)
		if not m or def.designs <= 1 then
			return false, "Only one look for now."
		end
		m.design = (m.design % def.designs) + 1
		StationService.rebuild(player)
		return true, def.name .. " design: " .. StationConfig.lineOf(m).name .. "!"
	end
	return false, "Bad request"
end

-- For tests: run a station action with this player's data.
function StationService._action(services: any, player: Player, action: string, id: string, extra: any): (boolean, string)
	S = S or services
	return stationAction(player, action, id, extra)
end

function StationService.remove(player: Player)
	local info = stations[player]
	if info then
		info.model:Destroy()
		if slotOwner[info.slot] == player then
			slotOwner[info.slot] = nil
		end
		stations[player] = nil
	end
end

function StationService.get(player: Player): StationInfo?
	return stations[player]
end

function StationService.spawnCFrame(player: Player): CFrame?
	local info = stations[player]
	return info and info.spawn
end

-- Is the player's character close to their own station? (for selling, vault, learning)
function StationService.isNear(player: Player, distance: number?): boolean
	local info = stations[player]
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not info or not hrp then
		return false
	end
	return (hrp.Position - info.cframe.Position).Magnitude < (distance or 90)
end

-- Is the player standing at their own storage bay terminal? (vault, selling, stashing)
function StationService.isAtStorage(player: Player, distance: number?): boolean
	local info = stations[player]
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not info or not hrp or not info.storageTerminal then
		return false
	end
	return (hrp.Position - info.storageTerminal.Position).Magnitude < (distance or 20)
end

function StationService.init(services: any)
	StarMap.start(function(p: Player): number?
		local d = services.Data and services.Data.get(p)
		return d and tonumber(d.level) or nil
	end)
	S = services
	Remotes.func("StationAction").OnServerInvoke = function(player: Player, action: any, id: any, extra: any)
		local ok, msg = stationAction(player, action, id, extra)
		if ok then
			S.Data.push(player)
		end
		return ok, msg
	end

	local PAINT_SLOTS = { main = true, accent = true, light = true }
	Remotes.func("SetStationPaint").OnServerInvoke = function(player: Player, slot: any, hex: any, moduleId: any)
		local data = S.Data.get(player)
		-- pattern overlays on the base too (Ryan, Dec 14): hex = pattern key, or "none"
		if data and slot == "pattern" and type(hex) == "string" then
			if hex ~= "none" and not (Patterns.byKey[hex] and Patterns.owns(data.patterns, hex)) then
				return false, "You don't have that pattern yet"
			end
			if not StationService.isAtPaintSpot(player) then
				return false, "Go to the UPGRADES console or your workshop terminal to paint."
			end
			local pm = if type(moduleId) == "string" and moduleId ~= "command" then StationConfig.module(data.station, moduleId) else nil
			local value = if hex == "none" then nil else hex
			if pm then
				pm.paint = if type(pm.paint) == "table" then pm.paint else {}
				pm.paint.pattern = value
			else
				data.station.pattern = value
			end
			StationService.rebuild(player)
			S.Data.push(player)
			return true, if value then Patterns.byKey[value].name .. " pattern on!" else "Pattern removed."
		end
		if not data or type(slot) ~= "string" or not PAINT_SLOTS[slot] or type(hex) ~= "string" then
			return false, "Bad paint"
		end
		if not StationConfig.ownsPaint(data.paints, slot, hex) then
			return false, "You don't own that paint yet"
		end
		local fx = Paints.byId[hex]
		if fx and ((fx.kind == "rainbow") ~= (slot == "light")) then
			return false, if slot == "light" then "Only Rainbow works on station lights." else "Rainbow goes on your station lights."
		end
		if not StationService.isAtPaintSpot(player) then
			return false, "Go to the UPGRADES console or your workshop terminal to paint."
		end
		-- a module's pad paints just that module; the UPGRADES console paints the centre deck
		-- (and every module that hasn't been painted on its own)
		local m = if type(moduleId) == "string" and moduleId ~= "command" then StationConfig.module(data.station, moduleId) else nil
		if m then
			m.paint = if type(m.paint) == "table" then m.paint else {}
			m.paint[slot] = hex
		else
			data.station[slot] = hex
		end
		StationService.rebuild(player)
		S.Data.push(player)
		local def = m and StationConfig.MODULES[m.id]
		return true, if def then def.name .. " painted!" else "Centre deck painted!"
	end

	game:GetService("ProximityPromptService").PromptTriggered:Connect(function(pp: ProximityPrompt, player: Player)
		local action = pp:GetAttribute("Action")
		if not action then
			return
		end
		-- ignore console prompts while flying (E is also "up" in the ship, and pressing it near
		-- the hangar used to relaunch the ship mid-flight)
		local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
		if hum and hum.SeatPart then
			return
		end
		if pp:GetAttribute("OwnerId") ~= nil and pp:GetAttribute("OwnerId") ~= player.UserId then
			Remotes.event("Notify"):FireClient(player, "That's not your station.", "bad")
			return
		end
		if action == "OpenBuilder" then
			Remotes.event("OpenUI"):FireClient(player, "builder")
		elseif action == "OpenStorage" then
			Remotes.event("OpenUI"):FireClient(player, "storage")
		elseif action == "OpenWorkshop" then
			Remotes.event("OpenUI"):FireClient(player, "workshop")
		elseif action == "OpenArmory" then
			Remotes.event("OpenUI"):FireClient(player, "armory")
		elseif action == "OpenPaint" then
			Remotes.event("OpenUI"):FireClient(player, "paint")
		elseif action == "OpenMarket" then
			Remotes.event("OpenUI"):FireClient(player, "market")
		elseif action == "OpenStation" then
			-- each module is upgraded at its own pad; the UPGRADES console covers the rest
			local m = pp.Parent and pp.Parent:GetAttribute("Module")
			Remotes.event("OpenUI"):FireClient(player, "station", if type(m) == "string" then m else "command")
		elseif action == "OpenBuildPad" then
			local i = pp:GetAttribute("Pad")
			if type(i) == "number" then
				lastPadOpen[player] = nil
				openBuildPad(player, i)
			end
		elseif action == "OpenCrate" then
			Remotes.event("OpenUI"):FireClient(player, "crate")
		elseif action == "RepairShip" then
			local ok, msg = StationService.repairShip(player)
			Remotes.event("Notify"):FireClient(player, msg, if ok then "good" else "bad")
		elseif action == "UnloadShip" then
			-- the Drone Bay window: unload, upgrades, farm drone (Ryan, Dec 14)
			Remotes.event("OpenUI"):FireClient(player, "drones")
		elseif action == "Launch" then
			-- pick which saved ship to launch (Ryan, Dec 14)
			Remotes.event("OpenUI"):FireClient(player, "launch")
		end
	end)

	Players.PlayerRemoving:Connect(StationService.remove)
	Players.PlayerRemoving:Connect(function(p: Player)
		lastPadTouch[p] = nil
		lastPadOpen[p] = nil
	end)
end

return StationService
