--!strict
-- Hides raid prompts ("Loot Hold", "Steal Research", ...) on your own things, so you only
-- see them on other players' stations and ships. (Prompts carry a RaidOwner attribute.)
local Players = game:GetService("Players")

local PromptFilter = {}

local function watch(pp: ProximityPrompt)
	local me = Players.LocalPlayer.UserId
	local function apply()
		if pp:GetAttribute("RaidOwner") == me and pp.Enabled then
			pp.Enabled = false
		end
	end
	apply()
	pcall(function()
		pp:GetPropertyChangedSignal("Enabled"):Connect(apply)
	end)
end

function PromptFilter.init()
	for _, d in workspace:GetDescendants() do
		if d:IsA("ProximityPrompt") then
			watch(d)
		end
	end
	workspace.DescendantAdded:Connect(function(d)
		if d:IsA("ProximityPrompt") then
			task.defer(watch, d)
		end
	end)
end

return PromptFilter
