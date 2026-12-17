--!strict
-- All client <-> server messages in one place. The server creates them; clients wait for them.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local EVENTS = {
	"Profile", -- server -> client: your saved data changed (full snapshot)
	"Notify", -- server -> client: show a toast message
	"ExitShip", -- client -> server: leave the pilot seat
	"OpenUI", -- server -> client: open a window ("builder", "storage")
	"FireWeapons", -- client -> server: pilot fires (aim direction)
	"UseGear", -- client -> server: use the gear in your hand (gear id, aim point)
	"OfferMaterials", -- server -> client: short on materials to build; offer to buy them (quote)
}
local FUNCTIONS = {
	"SaveDesign", -- (slot, design) -> ok, message
	"LaunchShip", -- (slot, buyMissing?) -> ok, message
	"BuyBlueprint", -- (partId) -> ok, message
	"CargoAction", -- (action, ...) -> ok, message
	"SetStationPaint", -- (slot, hex) -> ok, message
	"GetProfile", -- () -> snapshot
	"StationAction", -- (action, moduleId) -> ok, message
	"CrateAction", -- (action, arg) -> ok, message
	"WorkshopAction", -- (action, ...) -> ok, message
	"MarketAction", -- (action, ...) -> ok, message
	"PartyAction", -- (action, ...) -> ok, message
	"GearAction", -- (action, ...) -> ok, message (buy, upgrade, equip)
	"DroneAction", -- (action) -> ok, message (unload, upgradeCargo, upgradeFarm, autoSell)
	"PlantSeed", -- (plot, seedId) -> ok, message (seed picker at an empty farm plot)
	"StudioKit", -- () -> ok, message (Studio only: test coins, crystals, materials)
	"TraderAction", -- ("info") -> info | ("buy", index) | ("sell", bagIndex|"all") -> ok, message (Interstellar Trader)
}

local Remotes = {}

local function getFolder(): Folder
	if RunService:IsServer() then
		local existing = ReplicatedStorage:FindFirstChild("Remotes")
		if existing and existing:IsA("Folder") then
			return existing
		end
		local f = Instance.new("Folder")
		f.Name = "Remotes"
		for _, name in EVENTS do
			local e = Instance.new("RemoteEvent")
			e.Name = name
			e.Parent = f
		end
		for _, name in FUNCTIONS do
			local rf = Instance.new("RemoteFunction")
			rf.Name = name
			rf.Parent = f
		end
		f.Parent = ReplicatedStorage
		return f
	end
	return ReplicatedStorage:WaitForChild("Remotes") :: Folder
end
local folder = getFolder()

function Remotes.event(name: string): RemoteEvent
	return folder:WaitForChild(name) :: RemoteEvent
end

function Remotes.func(name: string): RemoteFunction
	return folder:WaitForChild(name) :: RemoteFunction
end

return Remotes
