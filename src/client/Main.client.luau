--!strict
-- Client entry point: starts the UI and controllers.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

-- Only one copy of the client scripts may run (two copies = doubled controls and UI).
do
	local lp = game:GetService("Players").LocalPlayer
	if lp:GetAttribute("SpaceRaidersClient") then
		warn("[Client] Two copies of the Space Raiders client scripts! This one (" .. script:GetFullName() .. ") is stopping. Delete the extra copy in StarterPlayerScripts.")
		return
	end
	lp:SetAttribute("SpaceRaidersClient", true)
end
local Remotes = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Remotes"))

local Controllers = script.Parent:WaitForChild("Controllers")
local State = require(Controllers:WaitForChild("State"))
local Toast = require(Controllers:WaitForChild("Toast"))
local HUD = require(Controllers:WaitForChild("HUD"))
local CargoUI = require(Controllers:WaitForChild("CargoUI"))
local PaintUI = require(Controllers:WaitForChild("PaintUI"))
local BuildPadUI = require(Controllers:WaitForChild("BuildPadUI"))
local SeedUI = require(Controllers:WaitForChild("SeedUI"))
local BuyMaterialsUI = require(Controllers:WaitForChild("BuyMaterialsUI"))
local Guide = require(Controllers:WaitForChild("Guide"))
local SpaceBackdrop = require(Controllers:WaitForChild("SpaceBackdrop"))
local Builder = require(Controllers:WaitForChild("Builder"))
local Flight = require(Controllers:WaitForChild("Flight"))
local Jetpack = require(Controllers:WaitForChild("Jetpack"))
local SoundClient = require(Controllers:WaitForChild("SoundClient"))
local PlanetAtmos = require(Controllers:WaitForChild("PlanetAtmos"))
local Compass = require(Controllers:WaitForChild("Compass"))
local StationUI = require(Controllers:WaitForChild("StationUI"))
local WorkshopUI = require(Controllers:WaitForChild("WorkshopUI"))
local PartyUI = require(Controllers:WaitForChild("PartyUI"))
local GearClient = require(Controllers:WaitForChild("GearClient"))
local GearUI = require(Controllers:WaitForChild("GearUI"))
local MarketUI = require(Controllers:WaitForChild("MarketUI"))
local TraderUI = require(Controllers:WaitForChild("TraderUI"))
local PromptFilter = require(Controllers:WaitForChild("PromptFilter"))
local PaintFxClient = require(Controllers:WaitForChild("PaintFxClient"))
local HealthBars = require(Controllers:WaitForChild("HealthBars"))
local Sprint = require(Controllers:WaitForChild("Sprint"))
local LaunchUI = require(Controllers:WaitForChild("LaunchUI"))
local DroneUI = require(Controllers:WaitForChild("DroneUI"))

State.init()
Toast.init()
HUD.init()
CargoUI.init()
PaintUI.init()
BuildPadUI.init()
SeedUI.init()
BuyMaterialsUI.init()
Guide.init()
pcall(SpaceBackdrop.init)
Builder.init()
Flight.init()
Jetpack.init()
Sprint.init()
LaunchUI.init()
DroneUI.init()
SoundClient.init()
PlanetAtmos.init()
HUD.onMusic = function(on: boolean)
	SoundClient.setMusic(on)
end
Compass.hidden = Builder.isOpen
Compass.init()
StationUI.init()
StationUI.onPaint = PaintUI.open
WorkshopUI.init()
MarketUI.init()
TraderUI.init()
pcall(GearClient.init)
GearUI.init()
PartyUI.init()
pcall(PromptFilter.init)
pcall(PaintFxClient.init)
pcall(HealthBars.init)

HUD.onCargo = function()
	if not Builder.isOpen() then
		CargoUI.toggle()
	end
end
HUD.onPaint = PaintUI.toggle
HUD.onHelp = Guide.show
-- (no Upgrade Base button: each module is upgraded at its own pad)
HUD.onParty = PartyUI.toggle
HUD.onGear = GearUI.toggle
HUD.toast = Toast.show
HUD.onBuilder = function()
	if Builder.isOpen() then
		Builder.close()
	elseif Builder.nearHangar() then
		Builder.open()
	else
		Toast.show("Go back to your station's hangar to use the builder.", "bad")
	end
end

-- Studio's Ctrl+D (Duplicate) copies whatever is selected, even while playing. A copied ship
-- (or a copied avatar, which shows a name tag) only exists on this screen and falls away.
-- Every second: keep the first ship seen for each owner + spawn id, remove later copies,
-- and remove any avatar copy that isn't a real player's character.
local Players = game:GetService("Players")
local seenShip: { [string]: Instance } = {}
local function sweepCopies()
	local ships = workspace:FindFirstChild("Ships")
	if ships then
		local keep: { [string]: boolean } = {}
		for _, m in ships:GetChildren() do
			if m:IsA("Model") and m:GetAttribute("OwnerId") ~= nil then
				local key = tostring(m:GetAttribute("OwnerId")) .. ":" .. tostring(m:GetAttribute("SpawnId"))
				local first: Instance? = seenShip[key]
				if not first or first.Parent ~= ships then
					seenShip[key] = m
					first = m
				end
				if first ~= m or keep[key] then
					warn("[Ship] removed a copied ship (Studio Ctrl+D duplicates the selected object)")
					m:Destroy()
				else
					keep[key] = true
				end
			end
		end
	end
	for _, model in workspace:GetChildren() do
		if model:IsA("Model") and model:FindFirstChildOfClass("Humanoid") then
			local owner = Players:FindFirstChild(model.Name)
			if owner and owner:IsA("Player") and owner.Character ~= nil and owner.Character ~= model then
				warn("[Ship] removed a copied avatar of " .. model.Name)
				model:Destroy()
			end
		end
	end
end
task.spawn(function()
	while true do
		task.wait(1)
		pcall(sweepCopies)
	end
end)

Remotes.event("OpenUI").OnClientEvent:Connect(function(name: string, arg: any)
	if name == "builder" then
		Builder.open()
	elseif name == "storage" then
		CargoUI.open(true)
	elseif name == "crate" or name == "loot" then
		CargoUI.open(false)
	elseif name == "workshop" then
		WorkshopUI.open()
	elseif name == "armory" then
		GearUI.open()
	elseif name == "paint" then
		PaintUI.open()
	elseif name == "seeds" then
		SeedUI.open(arg)
	elseif name == "buildpad" then
		if type(arg) == "number" then
			BuildPadUI.open(arg)
		end
	elseif name == "market" then
		MarketUI.open()
	elseif name == "trader" then
		TraderUI.open()
	elseif name == "launch" then
		LaunchUI.open()
	elseif name == "drones" then
		DroneUI.open()
	elseif name == "station" then
		StationUI.open(if type(arg) == "string" then arg else "command")
	end
end)

Toast.show(if game:GetService("UserInputService").TouchEnabled then "Welcome to Space Raiders! Hold the jump arrow to fly with your booster pack." else "Welcome to Space Raiders! Jump and hold Space to fly with your booster pack.", "info")
