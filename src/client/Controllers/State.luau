--!strict
-- Holds the latest copy of this player's saved data (sent by the server).
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Remotes = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Remotes"))

local State = {}
State.profile = nil :: any
local changed = Instance.new("BindableEvent")
State.changed = changed.Event

function State.init()
	Remotes.event("Profile").OnClientEvent:Connect(function(profile)
		State.profile = profile
		changed:Fire(profile)
	end)
	task.spawn(function()
		local p = Remotes.func("GetProfile"):InvokeServer()
		if p and not State.profile then
			State.profile = p
			changed:Fire(p)
		end
	end)
end

function State.data(): any
	return State.profile and State.profile.data
end

return State
