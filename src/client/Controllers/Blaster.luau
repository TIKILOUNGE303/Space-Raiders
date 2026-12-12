--!strict
-- On-foot blaster: when the Blaster tool is in your hand, tap (phone/tablet) or click (PC)
-- to shoot where you point. The server checks the shot and gives a little aim assist.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Remotes = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Remotes"))

local Blaster = {}
local player = Players.LocalPlayer

local function aimPoint(): Vector3
	local mouse = player:GetMouse()
	local ok, hit = pcall(function()
		return mouse.Hit.Position
	end)
	if ok and typeof(hit) == "Vector3" then
		return hit
	end
	local cam = workspace.CurrentCamera
	return cam.CFrame.Position + cam.CFrame.LookVector * 100
end

local function hook(tool: Instance)
	if not tool:IsA("Tool") or tool.Name ~= "Blaster" or tool:GetAttribute("Hooked") then
		return
	end
	tool:SetAttribute("Hooked", true)
	tool.Activated:Connect(function()
		Remotes.event("FireBlaster"):FireServer(aimPoint())
	end)
end

local function watch(container: Instance)
	for _, c in container:GetChildren() do
		hook(c)
	end
	container.ChildAdded:Connect(hook)
end

function Blaster.init()
	player.CharacterAdded:Connect(watch)
	if player.Character then
		watch(player.Character)
	end
	local bp = player:FindFirstChildOfClass("Backpack")
	if bp then
		watch(bp)
	end
	player.ChildAdded:Connect(function(c)
		if c:IsA("Backpack") then
			watch(c)
		end
	end)
end

Blaster._aimPoint = aimPoint

return Blaster
