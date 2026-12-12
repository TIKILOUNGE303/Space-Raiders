--!strict
-- Client entry point: starts the UI and controllers.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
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

State.init()
Toast.init()
HUD.init()
CargoUI.init()
PaintUI.init()
Builder.init()
Flight.init()
Jetpack.init()

HUD.onCargo = function()
	if not Builder.isOpen() then
		CargoUI.toggle()
	end
end
HUD.onPaint = PaintUI.toggle
HUD.onBuilder = function()
	if Builder.isOpen() then
		Builder.close()
	elseif Builder.nearHangar() then
		Builder.open()
	else
		Toast.show("Go back to your station's hangar to use the builder.", "bad")
	end
end

Remotes.event("OpenUI").OnClientEvent:Connect(function(name: string)
	if name == "builder" then
		Builder.open()
	elseif name == "storage" then
		CargoUI.open(true)
	end
end)

Toast.show("Welcome to Space Raiders! Press B near your hangar to build. Jump + hold Space to use your booster pack.", "info")
