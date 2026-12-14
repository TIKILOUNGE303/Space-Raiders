--!strict
-- Hides raid prompts ("Loot Hold", "Steal Research", ...) on your own things, so you only
-- see them on other players' stations and ships. (Prompts carry a RaidOwner attribute.)
-- Also hides on-foot prompts (loot crates, OnFoot attribute) while you sit in your ship.
local Players = game:GetService("Players")

local PromptFilter = {}
local seated = false
local footPrompts: { [ProximityPrompt]: boolean } = {}

local function applyFoot(pp: ProximityPrompt)
	if pp:GetAttribute("SeatedOnly") then
		-- the opposite: only while you fly (Tractor Beam)
		if not seated and pp.Enabled then
			pp.Enabled = false
			pp:SetAttribute("FootHidden", true)
		elseif seated and pp:GetAttribute("FootHidden") then
			pp:SetAttribute("FootHidden", nil)
			pp.Enabled = true
		end
		return
	end
	if seated and pp.Enabled then
		pp.Enabled = false
		pp:SetAttribute("FootHidden", true)
	elseif not seated and pp:GetAttribute("FootHidden") then
		pp:SetAttribute("FootHidden", nil)
		pp.Enabled = true
	end
end

local function watch(pp: ProximityPrompt)
	local me = Players.LocalPlayer.UserId
	local function apply()
		if pp:GetAttribute("RaidOwner") == me and pp.Enabled then
			pp.Enabled = false
		end
	end
	apply()
	if pp:GetAttribute("OnFoot") or pp:GetAttribute("SeatedOnly") then
		footPrompts[pp] = true
		applyFoot(pp)
		pp.AncestryChanged:Connect(function()
			if not pp:IsDescendantOf(workspace) then
				footPrompts[pp] = nil
			end
		end)
	end
	pcall(function()
		pp:GetPropertyChangedSignal("Enabled"):Connect(apply)
	end)
end

local function setSeated(v: boolean)
	seated = v
	for pp in footPrompts do
		applyFoot(pp)
	end
end
PromptFilter._setSeated = setSeated

local function watchCharacter(char: Model)
	local hum = char:WaitForChild("Humanoid", 10) :: Humanoid?
	if not hum then
		return
	end
	setSeated(hum.SeatPart ~= nil)
	hum.Seated:Connect(function(active: boolean)
		setSeated(active)
	end)
end

function PromptFilter.init()
	local lp = Players.LocalPlayer
	if lp.Character then
		task.spawn(watchCharacter, lp.Character)
	end
	lp.CharacterAdded:Connect(function(c)
		task.spawn(watchCharacter, c)
	end)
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
