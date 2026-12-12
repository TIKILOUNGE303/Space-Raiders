--!strict
-- Each player gets a station in a free orbit slot above the planet. The station is
-- rebuilt from saved data (modules, designs, paint) when they join.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")
local Game = require(Config:WaitForChild("Game"))
local StationConfig = require(Config:WaitForChild("Station"))
local Util = require(Shared:WaitForChild("Util"))
local Remotes = require(Shared:WaitForChild("Remotes"))

local StationService = {}

type StationInfo = { model: Model, slot: number, plate: BasePart, spawn: CFrame, storageTerminal: BasePart, cframe: CFrame }
local stations: { [Player]: StationInfo } = {}
local slotOwner: { [number]: Player } = {}
local S: any -- other services

local W = Game.World
local CYL_Y = CFrame.Angles(0, 0, math.rad(90))
local TRIM = Color3.fromRGB(28, 29, 32)
local DECK_RADIUS = 38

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

local function prompt(parent: BasePart, action: string, actionText: string, objectText: string, owner: Player, key: Enum.KeyCode?)
	local pp = Instance.new("ProximityPrompt")
	pp.ActionText = actionText
	pp.ObjectText = objectText
	pp.MaxActivationDistance = 12
	pp.RequiresLineOfSight = false
	pp.KeyboardKeyCode = key or Enum.KeyCode.E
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
	bb.Size = UDim2.new(0, 220, 0, 50)
	bb.StudsOffset = Vector3.new(0, 4.5, 0)
	bb.AlwaysOnTop = false
	bb.MaxDistance = 120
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

local function orbitCFrame(slot: number): CFrame
	local angle = (slot - 1) / W.orbitSlots * math.pi * 2
	local dir = Vector3.new(math.cos(angle), 0, math.sin(angle))
	local pos = dir * W.orbitRadius + Vector3.new(0, W.orbitHeight, 0)
	-- -Z (the hangar pad side) faces away from the planet
	return CFrame.lookAt(pos, pos + dir)
end

-- Builds the storage bay module (2 designs) at a snap angle.
local function buildStorage(model: Model, cf: CFrame, module: any, main: Color3, accent: Color3, light: Color3, owner: Player): BasePart
	local snapAngle = StationConfig.SNAPS[module.snap] or 90
	local rot = cf * CFrame.Angles(0, -math.rad(snapAngle), 0) -- rotate around the core
	local out = rot * CFrame.new(0, 0, -(DECK_RADIUS + 10)) -- module center, outside the deck
	-- floor
	part(model, out * CFrame.new(0, -1, 0), Vector3.new(24, 2, 22), main, Enum.Material.Metal)
	part(model, out * CFrame.new(0, -0.05, 0), Vector3.new(20, 0.2, 18), TRIM, Enum.Material.DiamondPlate)
	if module.design == 2 then
		-- dome
		local dome = part(model, out * CFrame.new(0, 0, -1), Vector3.one * 18, main, Enum.Material.Metal)
		;(dome :: Part).Shape = Enum.PartType.Ball
		cylinder(model, out * CFrame.new(0, 1.5, -1), 1.2, 19, accent, Enum.Material.SmoothPlastic)
		cylinder(model, out * CFrame.new(0, 9.2, -1), 0.6, 4, light, Enum.Material.Neon)
	else
		-- box building with accent stripes
		part(model, out * CFrame.new(0, 6, -1), Vector3.new(18, 12, 16), main, Enum.Material.Metal)
		part(model, out * CFrame.new(0, 12.3, -1), Vector3.new(19, 0.8, 17), accent, Enum.Material.SmoothPlastic)
		part(model, out * CFrame.new(0, 4, 7.05), Vector3.new(18.2, 0.4, 0.2), light, Enum.Material.Neon)
		for _, x in { -6, 0, 6 } do
			part(model, out * CFrame.new(x, 13, -1), Vector3.new(3, 1.2, 3), TRIM, Enum.Material.Metal)
		end
	end
	-- big door facing the core, with a glowing frame
	local doorCF = out * CFrame.new(0, 4, 7.2)
	part(model, doorCF, Vector3.new(8, 8, 0.4), TRIM, Enum.Material.DiamondPlate)
	part(model, doorCF * CFrame.new(0, 4.2, 0), Vector3.new(8.6, 0.4, 0.5), light, Enum.Material.Neon)
	part(model, doorCF * CFrame.new(-4.2, 0, 0), Vector3.new(0.4, 8.4, 0.5), light, Enum.Material.Neon)
	part(model, doorCF * CFrame.new(4.2, 0, 0), Vector3.new(0.4, 8.4, 0.5), light, Enum.Material.Neon)
	-- storage terminal on the deck in front of the door
	local termCF = rot * CFrame.new(5, 0, -(DECK_RADIUS - 6)) * CFrame.Angles(0, math.pi, 0)
	local terminal = console(model, termCF, accent, light)
	terminal:SetAttribute("StorageTerminal", true)
	prompt(terminal, "OpenStorage", "Open Storage", "Storage Bay", owner)
	hologram(terminal, "STORAGE", Color3.fromRGB(255, 194, 51))
	-- crates stacked outside (decor)
	for i, off in { Vector3.new(-7, 1.5, 4), Vector3.new(-7, 1.5, 0.5), Vector3.new(-7, 4.5, 2.2) } do
		part(model, out * CFrame.new(off) * CFrame.new(0, 0, 9), Vector3.new(3, 3, 3), if i == 3 then accent else main, Enum.Material.DiamondPlate)
	end
	return terminal
end

local function build(player: Player, data: any, slot: number): StationInfo
	local st = data.station
	local main = Util.color(st.main, "#2E3A48")
	local accent = Util.color(st.accent, "#E8EEF5")
	local light = Util.color(st.light, "#3DE0FF")
	local cf = orbitCFrame(slot)

	local model = Instance.new("Model")
	model.Name = "Station_" .. player.Name
	model:SetAttribute("OwnerId", player.UserId)

	-- core deck (top surface at local y = 0)
	cylinder(model, cf * CFrame.new(0, -1, 0), 2, DECK_RADIUS * 2, main, Enum.Material.Metal)
	cylinder(model, cf * CFrame.new(0, 0.02, 0), 0.1, DECK_RADIUS * 2 - 12, main:Lerp(Color3.new(1, 1, 1), 0.35), Enum.Material.DiamondPlate, { CanCollide = false })
	cylinder(model, cf * CFrame.new(0, 0.05, 0), 0.1, 14, accent, Enum.Material.SmoothPlastic, { CanCollide = false })
	cylinder(model, cf * CFrame.new(0, -0.8, 0), 0.6, DECK_RADIUS * 2 + 1, light, Enum.Material.Neon, { CanCollide = false })
	-- underside
	cylinder(model, cf * CFrame.new(0, -5, 0), 6, 52, main, Enum.Material.Metal)
	cylinder(model, cf * CFrame.new(0, -10, 0), 5, 30, TRIM, Enum.Material.Metal)
	cylinder(model, cf * CFrame.new(0, -14, 0), 3, 12, light, Enum.Material.Neon)

	-- central command spire
	cylinder(model, cf * CFrame.new(0, 6, 0), 12, 8, main, Enum.Material.Metal)
	cylinder(model, cf * CFrame.new(0, 12.5, 0), 2, 9.5, Color3.fromRGB(120, 210, 255), Enum.Material.Glass, { Transparency = 0.3 })
	cylinder(model, cf * CFrame.new(0, 14, 0), 1, 10, accent, Enum.Material.SmoothPlastic)
	part(model, cf * CFrame.new(0, 19, 0), Vector3.new(0.6, 10, 0.6), TRIM, Enum.Material.Metal)
	local tip = part(model, cf * CFrame.new(0, 24.5, 0), Vector3.one * 1.4, light, Enum.Material.Neon)
	;(tip :: Part).Shape = Enum.PartType.Ball

	-- hangar pad on the outward side (-Z)
	local g = Game.GRID
	local plateW, plateL = g.x * Game.CELL, g.z * Game.CELL
	local padZ = -(DECK_RADIUS + plateL / 2 + 2)
	part(model, cf * CFrame.new(0, -0.6, padZ), Vector3.new(plateW + 12, 1.2, plateL + 12), main, Enum.Material.Metal)
	local plate = part(model, cf * CFrame.new(0, 0.1, padZ), Vector3.new(plateW, 0.2, plateL), TRIM, Enum.Material.DiamondPlate)
	plate.Name = "BuildPlate"
	-- hangar dressing: landing outline, hazard stripes, side walls and gantry arches
	local HAZARD = Color3.fromRGB(255, 194, 51)
	local edgeX = plateW / 2 + 5.5
	for _, sx in { -1, 1 } do
		-- glowing outline of the build/landing zone
		part(model, cf * CFrame.new(sx * (plateW / 2 + 0.2), 0.25, padZ), Vector3.new(0.4, 0.1, plateL + 0.8), light, Enum.Material.Neon, { CanCollide = false })
		-- low side walls with a light strip
		part(model, cf * CFrame.new(sx * edgeX, 2, padZ), Vector3.new(1.2, 4, plateL + 12), main, Enum.Material.Metal)
		part(model, cf * CFrame.new(sx * edgeX, 4.15, padZ), Vector3.new(1.6, 0.3, plateL + 12), accent, Enum.Material.SmoothPlastic)
		part(model, cf * CFrame.new(sx * (edgeX - 0.65), 2.2, padZ), Vector3.new(0.1, 0.25, plateL + 10), light, Enum.Material.Neon, { CanCollide = false })
	end
	for _, sz in { -1, 1 } do
		part(model, cf * CFrame.new(0, 0.25, padZ + sz * (plateL / 2 + 0.2)), Vector3.new(plateW + 0.8, 0.1, 0.4), light, Enum.Material.Neon, { CanCollide = false })
	end
	-- yellow/black hazard stripes along the open launch edge
	local stripes = math.floor((plateW + 10) / 2)
	for i = 0, stripes - 1 do
		local x = -(plateW + 10) / 2 + 1 + i * 2
		part(model, cf * CFrame.new(x, 0.02, padZ - plateL / 2 - 3.5), Vector3.new(2, 0.1, 4), if i % 2 == 0 then HAZARD else TRIM, Enum.Material.SmoothPlastic, { CanCollide = false })
	end
	-- center guide line
	for z = -plateL / 2 + 3, plateL / 2 - 3, 6 do
		part(model, cf * CFrame.new(0, 0.24, padZ + z), Vector3.new(0.35, 0.05, 2.6), HAZARD, Enum.Material.Neon, { CanCollide = false, Transparency = 0.2 })
	end
	-- two gantry arches over the pad, with work lights underneath
	for i, zf in { -0.3, 0.3 } do
		local z = padZ + zf * plateL
		for _, sx in { -1, 1 } do
			part(model, cf * CFrame.new(sx * edgeX, 11, z), Vector3.new(2, 22, 2.4), TRIM, Enum.Material.Metal)
			part(model, cf * CFrame.new(sx * edgeX, 11, z - 1.25), Vector3.new(0.3, 18, 0.1), light, Enum.Material.Neon, { CanCollide = false })
			part(model, cf * CFrame.new(sx * edgeX, 0.5, z), Vector3.new(3.2, 1, 3.4), accent, Enum.Material.SmoothPlastic)
		end
		local beam = part(model, cf * CFrame.new(0, 22.5, z), Vector3.new(edgeX * 2 + 2, 2.4, 2.8), main, Enum.Material.Metal)
		part(model, cf * CFrame.new(0, 21.15, z), Vector3.new(plateW, 0.3, 0.8), light, Enum.Material.Neon, { CanCollide = false })
		local spot = Instance.new("SpotLight")
		spot.Face = Enum.NormalId.Bottom
		spot.Range = 30
		spot.Angle = 100
		spot.Brightness = 2
		spot.Color = light:Lerp(Color3.new(1, 1, 1), 0.6)
		spot.Parent = beam
		if i == 1 then
			-- crane trolley hanging from the outer arch
			part(model, cf * CFrame.new(6, 20.3, z), Vector3.new(4, 2, 3.2), HAZARD, Enum.Material.SmoothPlastic)
			part(model, cf * CFrame.new(6, 16, z), Vector3.new(0.2, 7, 0.2), TRIM, Enum.Material.Metal, { CanCollide = false })
			part(model, cf * CFrame.new(6, 12.3, z), Vector3.new(1.6, 0.6, 1.6), TRIM, Enum.Material.Metal, { CanCollide = false })
		else
			-- HANGAR sign on the inner arch, facing out over the pad
			local signPart = part(model, cf * CFrame.new(0, 25.3, z), Vector3.new(18, 3.2, 0.4), TRIM, Enum.Material.Metal)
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
	-- corner landing lights
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			local pc = cf * CFrame.new(sx * edgeX, 0, padZ + sz * (plateL / 2 + 5.5))
			part(model, pc * CFrame.new(0, 5.4, 0), Vector3.new(1.8, 0.8, 1.8), light, Enum.Material.Neon)
		end
	end

	-- hangar consoles where the pad meets the deck
	local builderConsole = console(model, cf * CFrame.new(-plateW / 2 - 1, 0, -(DECK_RADIUS - 3)) * CFrame.Angles(0, math.rad(-30), 0), accent, light)
	prompt(builderConsole, "OpenBuilder", "Ship Builder", "Hangar", player)
	hologram(builderConsole, "SHIP BUILDER", Color3.fromRGB(61, 224, 255))
	local launchConsole = console(model, cf * CFrame.new(plateW / 2 + 1, 0, -(DECK_RADIUS - 3)) * CFrame.Angles(0, math.rad(30), 0), accent, light)
	prompt(launchConsole, "Launch", "Launch Ship", "Hangar", player)
	hologram(launchConsole, "LAUNCH", Color3.fromRGB(76, 255, 122))

	-- railings around the deck, open toward the pad and module doors
	local openAngles = { 0 }
	for _, m in st.modules do
		if m.id ~= "hangar" then
			table.insert(openAngles, StationConfig.SNAPS[m.snap] or 90)
		end
	end
	local segments = 28
	for i = 0, segments - 1 do
		local a = (i + 0.5) / segments * 360
		local open = false
		for _, oa in openAngles do
			local d = math.abs(((a - oa + 180) % 360) - 180)
			if d < 24 then
				open = true
			end
		end
		if not open then
			local rcf = cf * CFrame.Angles(0, -math.rad(a), 0) * CFrame.new(0, 0, -(DECK_RADIUS - 0.6))
			local len = 2 * math.pi * DECK_RADIUS / segments + 0.3
			part(model, rcf * CFrame.new(0, 1.5, 0), Vector3.new(len, 3, 0.4), Color3.fromRGB(120, 210, 255), Enum.Material.Glass, { Transparency = 0.6 })
			part(model, rcf * CFrame.new(0, 3.1, 0), Vector3.new(len, 0.3, 0.6), accent, Enum.Material.SmoothPlastic)
		end
	end

	-- side modules
	local storageTerminal: BasePart? = nil
	for _, m in st.modules do
		if m.id == "storage" then
			storageTerminal = buildStorage(model, cf, m, main, accent, light, player)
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

	model.PrimaryPart = plate
	model.Parent = workspace:WaitForChild("Stations")

	return {
		model = model,
		slot = slot,
		plate = plate,
		spawn = cf * CFrame.new(0, 3, 14),
		storageTerminal = storageTerminal or builderConsole,
		cframe = cf,
	}
end

function StationService.spawn(player: Player, data: any)
	local slot = 0
	for i = 1, W.orbitSlots do
		if not slotOwner[i] then
			slot = i
			break
		end
	end
	if slot == 0 then
		warn("[Station] no free orbit slot for " .. player.Name)
		slot = W.orbitSlots
	end
	slotOwner[slot] = player
	stations[player] = build(player, data, slot)
end

function StationService.rebuild(player: Player)
	local info = stations[player]
	local data = S.Data.get(player)
	if not info or not data then
		return
	end
	info.model:Destroy()
	stations[player] = build(player, data, info.slot)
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
	S = services

	local PAINT_SLOTS = { main = true, accent = true, light = true }
	Remotes.func("SetStationPaint").OnServerInvoke = function(player: Player, slot: any, hex: any)
		local data = S.Data.get(player)
		if not data or type(slot) ~= "string" or not PAINT_SLOTS[slot] or type(hex) ~= "string" then
			return false, "Bad paint"
		end
		if not table.find(StationConfig.PAINTS[slot], hex) and not table.find(data.paints or {}, hex) then
			return false, "You don't own that paint yet"
		end
		data.station[slot] = hex
		StationService.rebuild(player)
		S.Data.push(player)
		return true, "Station painted!"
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
		elseif action == "Launch" then
			local data = S.Data.get(player)
			if data then
				local ok, msg = S.Ship.launch(player, data.activeDesign)
				Remotes.event("Notify"):FireClient(player, msg, if ok then "good" else "bad")
			end
		end
	end)

	Players.PlayerRemoving:Connect(StationService.remove)
end

return StationService
