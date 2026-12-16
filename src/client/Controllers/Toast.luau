--!strict
-- Little pop-up messages at the top of the screen.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Remotes = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Remotes"))
local Kit = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("Kit"))

local Toast = {}
local holder: Frame
local T = Kit.Theme

function Toast.show(text: string, kind: string?)
	if not holder or text == nil or text == "" then
		return
	end
	local color = if kind == "good" then T.good elseif kind == "bad" then T.bad elseif kind == "warn" then T.warn else T.edge
	local f = Kit.panel({
		Size = UDim2.new(0, 0, 0, 38),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundColor3 = T.bg,
		Parent = holder,
	})
	local stroke = f:FindFirstChildOfClass("UIStroke")
	if stroke then
		stroke.Color = color
		stroke.Transparency = 0.1
	end
	Kit.padding(10).Parent = f
	Kit.label(text, {
		Size = UDim2.new(0, 0, 1, 0),
		AutomaticSize = Enum.AutomaticSize.X,
		TextColor3 = color,
		Font = T.bold,
		TextSize = 16,
		Parent = f,
	})
	task.delay(3.5, function()
		TweenService:Create(f, TweenInfo.new(0.4), { BackgroundTransparency = 1 }):Play()
		for _, d in f:GetDescendants() do
			if d:IsA("TextLabel") then
				TweenService:Create(d, TweenInfo.new(0.4), { TextTransparency = 1 }):Play()
			elseif d:IsA("UIStroke") then
				TweenService:Create(d, TweenInfo.new(0.4), { Transparency = 1 }):Play()
			end
		end
		task.wait(0.45)
		f:Destroy()
	end)
end

function Toast.init()
	local gui = Kit.screen("Toasts", 50)
	gui.IgnoreGuiInset = true -- just under the compass, which now sits in the top bar (Ryan, Dec 16)
	holder = Kit.new("Frame", {
		Size = UDim2.new(1, 0, 0, 300),
		Position = UDim2.new(0, 0, 0, 36), -- high up, over the compass edge (Ryan: still too low at 80)
		BackgroundTransparency = 1,
		Parent = gui,
	}, { Kit.list(Enum.FillDirection.Vertical, 6, Enum.HorizontalAlignment.Center) })
	Remotes.event("Notify").OnClientEvent:Connect(function(text, kind)
		Toast.show(text, kind)
	end)
end

return Toast
