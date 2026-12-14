--!strict
-- Draws special paints (Config/Paints) on a built ship or station. Normal colors are already
-- on the parts; this finds the parts painted with a special paint's base color and restyles
-- them. Light on phones: gradients and prints are set once; only rainbow animates, on the
-- client (PaintFxClient), for models tagged "RainbowPaint".
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Paints = require(script.Parent:WaitForChild("Config"):WaitForChild("Paints"))
local Util = require(script.Parent:WaitForChild("Util"))

local PaintFx = {}

local function close(a: Color3, b: Color3): boolean
	return math.abs(a.R - b.R) + math.abs(a.G - b.G) + math.abs(a.B - b.B) < 0.02
end

-- 0..1 position of a part: ships front to back (local Z of the model), stations from the
-- centre out.
local function placer(model: Model, mode: string): (BasePart) -> number
	local parts = {}
	local sum = Vector3.zero
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			table.insert(parts, d)
			sum += d.CFrame.Position
		end
	end
	local centre = sum / math.max(#parts, 1)
	local root = model.PrimaryPart
	local cf = if root then root.CFrame.Rotation + centre else CFrame.new(centre)
	local lo, hi, reach = math.huge, -math.huge, 1
	for _, p in parts do
		local d = cf:PointToObjectSpace(p.CFrame.Position)
		lo, hi = math.min(lo, d.Z), math.max(hi, d.Z)
		reach = math.max(reach, math.sqrt(d.X * d.X + d.Z * d.Z))
	end
	if mode == "station" then
		return function(p: BasePart): number
			local d = cf:PointToObjectSpace(p.CFrame.Position)
			return math.clamp(math.sqrt(d.X * d.X + d.Z * d.Z) / reach, 0, 1)
		end
	end
	return function(p: BasePart): number
		local d = cf:PointToObjectSpace(p.CFrame.Position)
		return math.clamp((d.Z - lo) / math.max(hi - lo, 1), 0, 1)
	end
end

local function texture(name: string): Texture?
	local folder = ReplicatedStorage:FindFirstChild("PaintTextures")
	local t = folder and folder:FindFirstChild("Paint_" .. name)
	return if t and t:IsA("Texture") then t else nil
end

-- Restyle `model`. colors = { main = id, accent = id, light = id? }. mode = "ship" or "station".
-- Returns how many parts changed.
function PaintFx.apply(model: Model, colors: { [string]: string? }, mode: string): number
	local changed = 0
	local pos: ((BasePart) -> number)? = nil
	local rainbow = false
	for slot, id in colors do
		local fx = if type(id) == "string" then Paints.byId[id] else nil
		if fx then
			local base = Util.color(id)
			local isLight = slot == "light"
			pos = pos or placer(model, mode)
			local where = pos :: (BasePart) -> number
			local a, b = Util.color(fx.a), Util.color(fx.b)
			local tex = if fx.kind == "print" then texture((string.gsub(fx.name, " Print", ""))) else nil
			for _, d in model:GetDescendants() do
				if d:IsA("BasePart") and d.Transparency < 1 and close(d.Color, base) and ((d.Material == Enum.Material.Neon) == isLight) then
					local t = where(d)
					changed += 1
					if fx.kind == "gradient" then
						d.Color = a:Lerp(b, t)
					elseif fx.kind == "print" then
						if tex then
							for _, face in { Enum.NormalId.Top, Enum.NormalId.Left, Enum.NormalId.Right } do
								local c = (tex :: Texture):Clone()
								c.Face = face
								c.Parent = d
							end
						else
							-- stripes: bands along the ship; spots: a scatter of dark parts
							local p = d.CFrame.Position
							local dark
							if fx.pattern == "stripes" then
								dark = math.floor(t * 9) % 2 == 1
							elseif fx.pattern == "grain" then
								-- thin wavy wood bands in three shades
								local band = math.floor(t * 26 + math.sin(p.Y * 0.7) * 1.5) % 3
								dark = band == 0
								if band == 1 then
									d.Color = a:Lerp(b, 0.4)
									continue
								end
							else
								local h = math.sin(math.floor(p.X) * 12.9898 + math.floor(p.Y) * 78.233 + math.floor(p.Z) * 37.719) * 43758.5453
								dark = (h - math.floor(h)) < (fx.spot or 0.35)
							end
							d.Color = if dark then b else a
						end
					elseif fx.kind == "metal" then
						-- shiny metal: a soft fade plus a reflective finish
						d.Color = a:Lerp(b, t * 0.35)
						d.Material = Enum.Material.Foil
						d.Reflectance = 0.35
					elseif fx.kind == "rainbow" then
						-- ships roll the colors along the hull; stations cycle the lights together
						d:SetAttribute("FxRainbow", if mode == "ship" then t else 0)
						rainbow = true
					end
				end
			end
		end
	end
	if rainbow then
		model:SetAttribute("RainbowMode", mode)
		model:AddTag("RainbowPaint")
	end
	return changed
end

-- Rainbow color for a part at time `now`.
function PaintFx.rainbowColor(now: number, phase: number, mode: string): Color3
	if mode == "ship" then
		return Color3.fromHSV((now * 0.08 + phase * 0.6) % 1, 0.8, 1)
	end
	return Color3.fromHSV((now * 0.12) % 1, 0.9, 1)
end

return PaintFx
