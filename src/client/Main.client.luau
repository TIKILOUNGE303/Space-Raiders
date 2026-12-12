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
local Builder = require(Controllers:WaitForChild("Builder"))
local Flight = require(Controllers:WaitForChild("Flight"))
local Jetpack = require(Controllers:WaitForChild("Jetpack"))
local Compass = require(Controllers:WaitForChild("Compass"))
local StationUI = require(Controllers:WaitForChild("StationUI"))
local WorkshopUI = require(Controllers:WaitForChild("WorkshopUI"))
local PartyUI = require(Controllers:WaitForChild("PartyUI"))
local GearClient = require(Controllers:WaitForChild("GearClient"))
local GearUI = require(Controllers:WaitForChild("GearUI"))
local MarketUI = require(Controllers:WaitForChild("MarketUI"))
local PromptFilter = require(Controllers:WaitForChild("PromptFilter"))

State.init()
Toast.init()
HUD.init()
CargoUI.init()
PaintUI.init()
Builder.init()
Flight.init()
Jetpack.init()
Compass.hidden = Builder.isOpen
Compass.init()
StationUI.init()
WorkshopUI.init()
MarketUI.init()
pcall(GearClient.init)
GearUI.init()
WorkshopUI.onGear = GearUI.open
PartyUI.init()
pcall(PromptFilter.init)

HUD.onCargo = function()
	if not Builder.isOpen() then
		CargoUI.toggle()
	end
end
HUD.onPaint = PaintUI.toggle
HUD.onStation = StationUI.toggle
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
-- only exists on this screen and falls away. Remove any copy with the same spawn id.
task.spawn(pcall, function()
	local ships = workspace:WaitForChild("Ships", 30)
	if not ships then
		return
	end
	ships.ChildAdded:Connect(function(m)
		task.wait(0.2)
		if not m.Parent or not m:IsA("Model") then
			return
		end
		for _, other in ships:GetChildren() do
			if other ~= m and other:GetAttribute("OwnerId") == m:GetAttribute("OwnerId") and other:GetAttribute("SpawnId") == m:GetAttribute("SpawnId") then
				warn("[Ship] removed a copied ship (Studio Ctrl+D duplicates the selected object)")
				m:Destroy()
				return
			end
		end
	end)
end)

Remotes.event("OpenUI").OnClientEvent:Connect(function(name: string)
	if name == "builder" then
		Builder.open()
	elseif name == "storage" then
		CargoUI.open(true)
	elseif name == "crate" or name == "loot" then
		CargoUI.open(false)
	elseif name == "workshop" then
		WorkshopUI.open()
	elseif name == "paint" then
		PaintUI.open()
	elseif name == "market" then
		MarketUI.open()
	elseif name == "station" then
		StationUI.open()
	end
end)

Toast.show("Welcome to Space Raiders! Press B near your hangar to build. Jump + hold Space to use your booster pack.", "info")
