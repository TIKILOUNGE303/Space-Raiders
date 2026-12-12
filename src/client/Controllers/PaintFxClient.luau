--!strict
-- Animates Rainbow paint (see shared PaintFx): ten times a second, only for ships and
-- stations near the camera.
local CollectionService = game:GetService("CollectionService")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local PaintFx = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("PaintFx"))

local PaintFxClient = {}

local cache: { [Model]: { parts: { BasePart }, at: number } } = {}

local function partsOf(model: Model, now: number): { BasePart }
	local c = cache[model]
	if c and now - c.at < 2 then
		return c.parts
	end
	local list = {}
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") and d:GetAttribute("FxRainbow") ~= nil then
			table.insert(list, d)
		end
	end
	cache[model] = { parts = list, at = now }
	return list
end

function PaintFxClient.step(now: number, camPos: Vector3?)
	for _, inst in CollectionService:GetTagged("RainbowPaint") do
		if inst:IsA("Model") and inst.Parent then
			local model = inst :: Model
			local near = true
			if camPos then
				local ok, pivot = pcall(function()
					return model:GetPivot().Position
				end)
				near = not ok or (pivot - camPos).Magnitude < 500
			end
			if near then
				local mode = (model:GetAttribute("RainbowMode") :: string?) or "ship"
				for _, p in partsOf(model, now) do
					p.Color = PaintFx.rainbowColor(now, (p:GetAttribute("FxRainbow") :: number?) or 0, mode)
				end
			end
		end
	end
	for model in cache do
		if not model.Parent then
			cache[model] = nil
		end
	end
end

function PaintFxClient.init()
	local acc = 0
	RunService.Heartbeat:Connect(function(dt: number)
		acc += dt
		if acc < 0.1 then
			return
		end
		acc = 0
		local cam = workspace.CurrentCamera
		PaintFxClient.step(os.clock(), if cam then cam.CFrame.Position else nil)
	end)
end

return PaintFxClient
