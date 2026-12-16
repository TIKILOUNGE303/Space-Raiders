--!strict
-- A small 3D picture of an imported model inside a UI tile (Ryan, Dec 14: preview pictures
-- everywhere, like the Market). Tries each name in order; if none is imported, shows a
-- coloured tile with a short label instead, so the row never has an empty hole.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local WorldArt = require(Shared:WaitForChild("WorldArt"))
local Kit = require(script.Parent:WaitForChild("Kit"))

local Picture = {}

export type Opts = {
	size: number,
	position: UDim2,
	glow: Color3,
	label: string,
	paint: { main: Color3, accent: Color3, trim: Color3 }?,
	yaw: number?,
}

function Picture.tile(names: { string }, parent: GuiObject, o: Opts): Frame
	local tile = Kit.new("Frame", {
		Size = UDim2.new(0, o.size, 0, o.size),
		Position = o.position,
		BackgroundColor3 = o.glow:Lerp(Color3.new(0, 0, 0), 0.75),
		BorderSizePixel = 0,
		Parent = parent,
	}, { Kit.corner(8), Kit.stroke(o.glow, 2, 0) }) :: Frame
	local art: Model? = nil
	for _, n in names do
		art = WorldArt.clone(n)
		if art then
			break
		end
	end
	if art then
		local model = art :: Model
		local ok = pcall(function()
			if o.paint then
				WorldArt.paint(model, o.paint)
			end
			local vp = Instance.new("ViewportFrame")
			vp.Size = UDim2.new(1, -4, 1, -4)
			vp.Position = UDim2.new(0, 2, 0, 2)
			vp.BackgroundTransparency = 1
			vp.Ambient = Color3.fromRGB(170, 175, 190)
			vp.LightDirection = Vector3.new(-1, -2, -1)
			vp.Parent = tile
			model:PivotTo(CFrame.Angles(0, o.yaw or 0, 0))
			model.Parent = vp
			local cf, size = model:GetBoundingBox()
			local cam = Instance.new("Camera")
			cam.FieldOfView = 40
			cam.CFrame = CFrame.lookAt(cf.Position + Vector3.new(1, 0.7, -1).Unit * (math.max(size.X, size.Y, size.Z) * 1.6 + 0.5), cf.Position)
			cam.Parent = vp
			vp.CurrentCamera = cam
		end)
		if ok then
			return tile
		end
		model:Destroy()
	end
	-- one word per line at a fixed size, so small tiles never split a word ("Comma/nd");
	-- NoFit: auto-scaled text wraps inside words here
	local cap = Kit.label((string.gsub(o.label, " ", "\n")), {
		Size = UDim2.new(1, -6, 1, -6),
		Position = UDim2.new(0, 3, 0, 3),
		TextWrapped = false,
		TextSize = 11,
		Font = Kit.Theme.bold,
		TextColor3 = o.glow,
		TextXAlignment = Enum.TextXAlignment.Center,
	})
	cap:SetAttribute("NoFit", true)
	cap.Parent = tile
	return tile
end

-- Imported building names for a station module, same order the station uses.
function Picture.moduleNames(kind: string, line: string, tier: number): { string }
	local typeName = string.upper(kind:sub(1, 1)) .. kind:sub(2)
	local t = math.max(1, tier)
	local names = { "Mod_" .. typeName .. "_" .. line .. "_T" .. t, "Mod_" .. line .. "_" .. typeName .. "_T" .. t }
	if line == "SP" then
		table.insert(names, "Mod_" .. typeName .. "_SM_T" .. t)
	end
	table.insert(names, "Mod_" .. typeName .. "_T" .. t)
	return names
end

return Picture
