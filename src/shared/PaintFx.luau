--!strict
-- Draws special paints (Config/Paints) on a built ship or station. Normal colors are already
-- on the parts; this finds the parts painted with a special paint's base color and restyles
-- them. Light on phones: gradients and prints are set once; only rainbow animates, on the
-- client (PaintFxClient), for models tagged "RainbowPaint".
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Paints = require(script.Parent:WaitForChild("Config"):WaitForChild("Paints"))
local Patterns = require(script.Parent:WaitForChild("Config"):WaitForChild("Patterns"))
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
-- `moduleId` (stations): only parts tagged with that ModuleId (a module painted on its own)
function PaintFx.apply(model: Model, colors: { [string]: string? }, mode: string, moduleId: string?): number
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
				if moduleId and d:GetAttribute("ModuleId") ~= moduleId then
					continue
				end
				if d:IsA("BasePart") and d.Transparency < 1 and close(d.Color, base) and ((d.Material == Enum.Material.Neon) == isLight) then
					local t = where(d)
					changed += 1
					if slot == "main" then
						d:SetAttribute("PaintMain", id) -- patterns go over special paints too (Ryan)
					end
					if fx.kind == "gradient" then
						if fx.c then
							-- 3-color fade: a -> b over the first half, b -> c over the second
							local c = Util.color(fx.c)
							d.Color = if t < 0.5 then a:Lerp(b, t * 2) else b:Lerp(c, (t - 0.5) * 2)
						else
							d.Color = a:Lerp(b, t)
						end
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
					elseif fx.kind == "nebula" then
						-- soft space-cloud swirls: three colors blended by smooth waves through
						-- the model, plus a few bright "star" specks
						local p = d.CFrame.Position
						local c = Util.color(fx.c or fx.b)
						local w1 = (math.sin(p.X * 0.11 + p.Z * 0.07) + math.sin(p.Y * 0.13 - p.Z * 0.05 + 1.7) + 2) / 4
						local w2 = (math.sin(p.Z * 0.09 - p.X * 0.06 + 3.1) + math.cos(p.Y * 0.1 + p.X * 0.04) + 2) / 4
						local col = a:Lerp(b, w1):Lerp(c, w2 * 0.8)
						local h = math.sin(math.floor(p.X) * 12.9898 + math.floor(p.Y) * 78.233 + math.floor(p.Z) * 37.719) * 43758.5453
						if (h - math.floor(h)) < 0.06 then
							col = col:Lerp(Color3.new(1, 1, 1), 0.7)
						end
						d.Color = col
					elseif fx.kind == "matte" then
						-- flat finish: no shine at all
						d.Color = a
						d.Material = Enum.Material.Plastic
						d.Reflectance = 0
						for _, sa in d:GetChildren() do
							if sa:IsA("SurfaceAppearance") then
								sa:Destroy()
							end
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

-- The image for a pattern overlay: a Decal or Texture named Pattern_<key> anywhere in
-- ReplicatedStorage.PaintTextures (or ItemIcons, where bulk imports land).
local patternImages: { [string]: string } = {}
local function patternImage(key: string): string?
	if patternImages[key] then
		return patternImages[key]
	end
	for _, folderName in { "PaintTextures", "ItemIcons" } do
		local folder = ReplicatedStorage:FindFirstChild(folderName)
		local found = folder and folder:FindFirstChild("Pattern_" .. key, true)
		if found and (found:IsA("Decal") or found:IsA("Texture")) and (found :: Decal).Texture ~= "" then
			patternImages[key] = (found :: Decal).Texture
			return patternImages[key]
		end
	end
	return nil
end

PaintFx.patternImage = patternImage

-- A small picture of a pattern over `base` for buttons: the real image when it's imported,
-- otherwise a rough grid drawing so the button is never blank (Ryan, Dec 14).
function PaintFx.patternPreview(parent: GuiObject, key: string, base: Color3)
	local p = Patterns.byKey[key]
	if not p then
		return
	end
	local dark = base:Lerp(Color3.new(0, 0, 0), 1 - Patterns.SHADE)
	local img = patternImage(key)
	if img then
		local il = Instance.new("ImageLabel")
		il.Image = img
		il.ImageColor3 = dark
		il.BackgroundTransparency = 1
		il.ScaleType = Enum.ScaleType.Tile
		il.TileSize = UDim2.new(0, 64, 0, 64)
		il.Size = UDim2.new(1, 0, 1, -16)
		il.Parent = parent
		return
	end
	local holder = Instance.new("Frame")
	holder.BackgroundTransparency = 1
	holder.ClipsDescendants = true
	holder.Size = UDim2.new(1, 0, 1, -16)
	holder.Parent = parent
	local cols, rows = 8, 5
	local seed = 0
	for i = 1, #key do
		seed += string.byte(key, i) * i
	end
	for cx = 0, cols - 1 do
		for cy = 0, rows - 1 do
			local on
			if key == "Stripes" or p.group == "animal" and (key == "Zebra" or key == "Tiger" or key == "Okapi") then
				on = cx % 2 == 0
			elseif key == "Checker" then
				on = (cx + cy) % 2 == 0
			else
				local h = math.sin((cx + 1) * 12.9898 + (cy + 1) * 78.233 + seed) * 43758.5453
				on = (h - math.floor(h)) < 0.45
			end
			if on then
				local f = Instance.new("Frame")
				f.BorderSizePixel = 0
				f.BackgroundColor3 = dark
				f.Size = UDim2.new(1 / cols, 0, 1 / rows, 0)
				f.Position = UDim2.new(cx / cols, 0, cy / rows, 0)
				f.Parent = holder
			end
		end
	end
end

local FACES = { Enum.NormalId.Top, Enum.NormalId.Bottom, Enum.NormalId.Left, Enum.NormalId.Right, Enum.NormalId.Front, Enum.NormalId.Back }

-- Pattern overlay (Ryan, Dec 14): shades a pattern over every part painted `mainHex`, so any
-- color works with any pattern (pink Zebra, green Tiger, blue Multicam...). Plain colors
-- only; special paints keep their own look. Returns how many parts changed.
function PaintFx.pattern(model: Model, mainHex: string?, key: string?, moduleId: string?, onShip: boolean?): number
	local p = if type(key) == "string" then Patterns.byKey[key] else nil
	if not p or type(mainHex) ~= "string" then
		return 0
	end
	local base = Util.color(mainHex)
	-- the Main color and the lighter/darker shades of it that some parts use (a station deck's
	-- top plate is Main mixed with white)
	local tones = { base, base:Lerp(Color3.new(1, 1, 1), 0.35), base:Lerp(Color3.new(1, 1, 1), 0.65), base:Lerp(Color3.new(0, 0, 0), 0.25) }
	local img = patternImage(p.key)
	local shade = if onShip and Patterns.SOFT[p.key] then Patterns.SHIP_SHADE_SOFT else Patterns.SHADE
	local tile = Patterns.TILE[p.group] or 10
	local changed = 0
	for _, d in model:GetDescendants() do
		if moduleId and d:GetAttribute("ModuleId") ~= moduleId then
			continue
		end
		local match = false
		if d:IsA("BasePart") and d.Transparency < 1 and d.Material ~= Enum.Material.Neon and not d:FindFirstChild("PatternOverlay") then
			if d:GetAttribute("PaintMain") == mainHex then
				match = true -- a special paint's part (fades, metals, nebulas...)
			end
			for _, tone in tones do
				if close(d.Color, tone) then
					match = true
				end
			end
		end
		if match then
			local part = d :: BasePart
			-- at most 50% darker, so the pattern stays close to the base color (Ryan); on very
			-- dark colors the pattern goes lighter instead, or it wouldn't show
			local c = part.Color
			local lum = c.R * 0.3 + c.G * 0.59 + c.B * 0.11
			local dark = if lum < 0.18 then c:Lerp(Color3.new(1, 1, 1), 0.3) else c:Lerp(Color3.new(0, 0, 0), 1 - shade)
			changed += 1
			if img then
				for _, face in FACES do
					local t = Instance.new("Texture")
					t.Name = "PatternOverlay"
					t.Texture = img
					t.Color3 = dark
					t.Face = face
					t.StudsPerTileU = tile
					t.StudsPerTileV = tile
					-- different parts start the pattern at different spots so it doesn't line up
					local q = part.CFrame.Position
					t.OffsetStudsU = (q.X + q.Z) % tile
					t.OffsetStudsV = (q.Y + q.Z) % tile
					t.Parent = part
				end
			else
				-- no image yet: a simple light/dark mix part by part
				local q = part.CFrame.Position
				local h = math.sin(math.floor(q.X) * 12.9898 + math.floor(q.Y) * 78.233 + math.floor(q.Z) * 37.719) * 43758.5453
				if (h - math.floor(h)) < 0.5 then
					part.Color = part.Color:Lerp(dark, 0.8)
				end
			end
		end
	end
	return changed
end

-- Make a small swatch (button or tile) show every color of a special paint (Ryan, Dec 14):
-- fades show the fade, nebulas their three colors, prints their stripes or spots, metals a
-- shiny streak, rainbow the rainbow. Plain colors are left alone.
function PaintFx.swatch(g: GuiObject, id: string)
	local fx = Paints.byId[id]
	if not fx then
		return
	end
	local a, b = Util.color(fx.a), Util.color(fx.b)
	local c = if fx.c then Util.color(fx.c) else nil
	local seq: ColorSequence
	local rot = 0
	if fx.kind == "gradient" then
		seq = if c then ColorSequence.new({ ColorSequenceKeypoint.new(0, a), ColorSequenceKeypoint.new(0.5, b), ColorSequenceKeypoint.new(1, c) }) else ColorSequence.new(a, b)
	elseif fx.kind == "nebula" then
		local cc = c or b
		seq = ColorSequence.new({ ColorSequenceKeypoint.new(0, a), ColorSequenceKeypoint.new(0.35, b), ColorSequenceKeypoint.new(0.5, Color3.new(1, 1, 1):Lerp(b, 0.5)), ColorSequenceKeypoint.new(0.65, b), ColorSequenceKeypoint.new(1, cc) })
		rot = 35
	elseif fx.kind == "metal" then
		seq = ColorSequence.new({ ColorSequenceKeypoint.new(0, a), ColorSequenceKeypoint.new(0.42, b), ColorSequenceKeypoint.new(0.5, Color3.new(1, 1, 1)), ColorSequenceKeypoint.new(0.58, b), ColorSequenceKeypoint.new(1, a) })
		rot = 45
	elseif fx.kind == "print" then
		-- hard stripes of the two colors (spots read as fine bands at this size)
		local kps = {}
		local n = if fx.pattern == "spots" then 9 else 6
		for i = 0, n - 1 do
			local col = if i % 2 == 0 then a else b
			table.insert(kps, ColorSequenceKeypoint.new(i / n, col))
			table.insert(kps, ColorSequenceKeypoint.new(math.min(1, (i + 1) / n - 0.001), col))
		end
		kps[#kps] = ColorSequenceKeypoint.new(1, (kps[#kps] :: any).Value)
		seq = ColorSequence.new(kps)
		rot = if fx.pattern == "spots" then 60 else 20
	elseif fx.kind == "rainbow" then
		local kps = {}
		for i = 0, 6 do
			table.insert(kps, ColorSequenceKeypoint.new(i / 6, Color3.fromHSV(i / 6, 0.85, 1)))
		end
		seq = ColorSequence.new(kps)
	else
		return
	end
	local old = g:FindFirstChild("SwatchGradient")
	if old then
		old:Destroy()
	end
	g.BackgroundColor3 = Color3.new(1, 1, 1)
	local grad = Instance.new("UIGradient")
	grad.Name = "SwatchGradient"
	grad.Color = seq
	grad.Rotation = rot
	grad.Parent = g
end

-- Rainbow color for a part at time `now`.
function PaintFx.rainbowColor(now: number, phase: number, mode: string): Color3
	if mode == "ship" then
		return Color3.fromHSV((now * 0.08 + phase * 0.6) % 1, 0.8, 1)
	end
	return Color3.fromHSV((now * 0.12) % 1, 0.9, 1)
end

return PaintFx
