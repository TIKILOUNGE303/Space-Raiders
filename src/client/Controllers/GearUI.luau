--!strict
-- Gear Locker: your loadout (2 weapons + 1 gadget) and every weapon, gadget and the booster
-- pack. Equip anywhere; buy and upgrade at your Armory terminal.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = Shared:WaitForChild("Config")
local Gear = require(Config:WaitForChild("Gear"))
local StationConfig = require(Config:WaitForChild("Station"))
local Items = require(Config:WaitForChild("Items"))
local Util = require(Shared:WaitForChild("Util"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local Kit = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("Kit"))
local State = require(script.Parent:WaitForChild("State"))
local Toast = require(script.Parent:WaitForChild("Toast"))
local WorldArt = require(Shared:WaitForChild("WorldArt"))
local ItemIcons = require(Shared:WaitForChild("ItemIcons"))

local GearUI = {}
local T = Kit.Theme
local win: Frame
local slotsRow: Frame
local list: ScrollingFrame

local SLOT_NAMES = { "Weapon 1", "Weapon 2", "Gadget" }

local function act(action: string, a: any, b: any)
	local ok, msg = Remotes.func("GearAction"):InvokeServer(action, a, b)
	Toast.show(tostring(msg), if ok then "good" else "bad")
end

local function clear(f: Instance)
	for _, c in f:GetChildren() do
		if c:IsA("GuiObject") then
			c:Destroy()
		end
	end
end

-- A picture of the gear at a tier, like the Market's part pictures (Ryan, Dec 14): the
-- imported 3D model when there is one, else its icon, else a colored tile with its name.
local function gearPicture(def: Gear.GearDef, tier: number, parent: GuiObject)
	local glow = Util.color(Gear.TIER_GLOW[math.clamp(tier, 1, 6)])
	local tile = Kit.new("Frame", {
		Size = UDim2.new(0, 80, 0, 80),
		Position = UDim2.new(0, 6, 0, 6),
		BackgroundColor3 = glow:Lerp(Color3.new(0, 0, 0), 0.75),
		BorderSizePixel = 0,
		Parent = parent,
	}, { Kit.corner(8), Kit.stroke(glow, 2, 0) })
	local art = def.art and WorldArt.clone(def.art .. "_T" .. math.clamp(tier, 1, 6))
	if art then
		local ok = pcall(function()
			WorldArt.paint(art, { main = Color3.fromRGB(225, 230, 238), accent = glow, trim = Color3.fromRGB(38, 42, 50) })
			local vp = Instance.new("ViewportFrame")
			vp.Size = UDim2.new(1, -4, 1, -4)
			vp.Position = UDim2.new(0, 2, 0, 2)
			vp.BackgroundTransparency = 1
			vp.Ambient = Color3.fromRGB(170, 175, 190)
			vp.LightDirection = Vector3.new(-1, -2, -1)
			vp.Parent = tile
			art:PivotTo(CFrame.new())
			art.Parent = vp
			local cf, size = art:GetBoundingBox()
			local cam = Instance.new("Camera")
			cam.FieldOfView = 40
			cam.CFrame = CFrame.lookAt(cf.Position + Vector3.new(1, 0.6, -1).Unit * (math.max(size.X, size.Y, size.Z) * 1.6 + 0.5), cf.Position)
			cam.Parent = vp
			vp.CurrentCamera = cam
		end)
		if ok then
			return
		end
	end
	local icon = ItemIcons.get(def.id)
	if icon then
		Kit.new("ImageLabel", { Image = icon, BackgroundTransparency = 1, ScaleType = Enum.ScaleType.Fit, Size = UDim2.new(1, -8, 1, -8), Position = UDim2.new(0, 4, 0, 4), Parent = tile })
	else
		Kit.label(def.name, { Size = UDim2.new(1, -6, 1, -6), Position = UDim2.new(0, 3, 0, 3), TextWrapped = true, TextSize = 13, Font = T.bold, TextColor3 = glow, Parent = tile })
	end
end

local function statLine(id: string, tier: number): string
	local st = (Gear.STATS :: any)[id]
	local t = math.clamp(tier, 1, 6)
	if id == "blaster" then
		return st.damage[t] .. " damage per shot, reaches " .. st.range[t] .. " studs"
	elseif id == "scatter" then
		return st.pellets .. " x " .. st.damage[t] .. " damage, reaches " .. st.range[t] .. " studs"
	elseif id == "sword" then
		return st.damage[t] .. " damage per swing"
	elseif id == "shield" then
		return st.seconds[t] .. " s of no damage, every " .. st.cooldown[t] .. " s"
	elseif id == "scanner" then
		return "Scans " .. st.radius[t] .. " studs, every " .. st.cooldown[t] .. " s"
	elseif id == "jetpack" then
		return "Fuel " .. st.fuel[t] .. ", climb " .. st.lift[t] .. ", fly " .. st.air[t]
	elseif id == "boots" then
		return "Sprint " .. st.sprint[t] .. "x walking speed"
	end
	return ""
end

local function costText(coins: number, mat: string?, n: number?): string
	local s = coins .. " coins"
	if mat and mat ~= "" and n and n > 0 then
		local def = Items.byId[mat]
		s ..= " + " .. n .. " " .. (if def then def.name else mat)
	end
	return s
end

local function refresh()
	if not win or not win.Visible then
		return
	end
	local d = State.data()
	if not d then
		return
	end
	local g = Gear.migrate(d.gear, d.blasterTier)
	local armoryTier = StationConfig.tier(d.station, "armory")
	local cap = Gear.maxTierFor(armoryTier)
	clear(slotsRow)
	for i = 1, 3 do
		local id = g.loadout[i]
		local def = Gear.byId[id]
		local box = Kit.panel({ Size = UDim2.new(1 / 3, -6, 1, 0), LayoutOrder = i, BackgroundColor3 = T.panel2, Parent = slotsRow })
		Kit.corner(8).Parent = box
		Kit.label(SLOT_NAMES[i], { Position = UDim2.new(0, 8, 0, 4), Size = UDim2.new(1, -16, 0, 18), TextSize = 12, TextColor3 = T.dim, Parent = box })
		Kit.label(if def then def.name .. " T" .. Gear.tier(g, id) else "(empty)", {
			Position = UDim2.new(0, 8, 0, 22),
			Size = UDim2.new(1, -16, 0, 26),
			Font = T.bold,
			TextSize = 16,
			TextWrapped = true,
			TextColor3 = if def then Util.color(Gear.TIER_GLOW[math.clamp(Gear.tier(g, id), 1, 6)]) else T.dim,
			Parent = box,
		})
	end
	clear(list)
	for order, def in Gear.LIST do
		local tier = Gear.tier(g, def.id)
		local row = Kit.panel({ Size = UDim2.new(1, -8, 0, 92), LayoutOrder = order, BackgroundColor3 = T.panel2, Parent = list })
		Kit.corner(8).Parent = row
		local kindText = if def.kind == "weapon" then "Weapon" elseif def.kind == "gadget" then "Gadget" elseif def.id == "boots" then "Always worn" else "Booster pack (always worn)"
		gearPicture(def, math.max(1, tier), row)
		Kit.label(def.name .. (if tier > 0 then "  T" .. tier else "") .. "   " .. kindText, { Position = UDim2.new(0, 96, 0, 4), Size = UDim2.new(1, -336, 0, 24), Font = T.bold, TextSize = 15, TextWrapped = true, Parent = row })
		Kit.label(def.desc .. "  " .. statLine(def.id, math.max(1, tier)), { Position = UDim2.new(0, 96, 0, 28), Size = UDim2.new(1, -336, 0, 58), TextSize = 12, TextWrapped = true, TextColor3 = T.dim, TextYAlignment = Enum.TextYAlignment.Top, Parent = row })
		local bx = 0
		local function btn(text: string, color: Color3, fn: () -> ())
			Kit.button(text, { Position = UDim2.new(1, -118 - bx, 0, 6), Size = UDim2.new(0, 112, 0, 38), TextSize = 13, TextWrapped = true, BackgroundColor3 = color, Parent = row }, fn)
			bx += 118
		end
		if tier == 0 then
			btn("Buy", Color3.fromRGB(20, 80, 50), function()
				act("buy", def.id)
			end)
			Kit.label(costText(def.unlockCoins, def.unlockMaterial, def.unlockCount), { Position = UDim2.new(1, -236, 0, 48), Size = UDim2.new(0, 230, 0, 36), TextSize = 12, TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Right, Parent = row })
		else
			if tier < 6 then
				btn("Upgrade", Color3.fromRGB(80, 40, 120), function()
					act("upgrade", def.id)
				end)
				local nextText = if tier + 1 > cap
					then (if armoryTier < 1 then "Build an Armory to upgrade" else "Needs Armory T" .. tier .. " for T" .. (tier + 1))
					else "Next: " .. costText(Gear.UPGRADE_COINS[tier + 1], Gear.UPGRADE_MATERIAL[tier + 1], Gear.UPGRADE_COUNT[tier + 1])
				Kit.label(nextText, { Position = UDim2.new(1, -236, 0, 48), Size = UDim2.new(0, 230, 0, 36), TextSize = 12, TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Right, Parent = row })
			end
			if def.kind == "weapon" then
				for i = 2, 1, -1 do
					if g.loadout[i] ~= def.id then
						btn("Slot " .. i, Color3.fromRGB(20, 60, 90), function()
							act("equip", i, def.id)
						end)
					end
				end
			elseif def.kind == "gadget" and g.loadout[3] ~= def.id then
				btn("Equip", Color3.fromRGB(20, 60, 90), function()
					act("equip", 3, def.id)
				end)
			end
		end
	end
	Kit.label("Buy and upgrade at your Armory (build it on a free pad). Equip anywhere. Your loadout is in the tool bar at the bottom.", { Size = UDim2.new(1, -8, 0, 40), TextSize = 12, TextWrapped = true, TextColor3 = T.dim, LayoutOrder = 99, Parent = list })
end

function GearUI.open()
	win.Visible = true
	refresh()
end

function GearUI.toggle()
	if win.Visible then
		win.Visible = false
	else
		GearUI.open()
	end
end

function GearUI.init()
	local gui = Kit.screen("GearUI", 11)
	local content
	win, content = Kit.window(gui, "Gear Locker", UDim2.new(0, 760, 0, 520))
	slotsRow = Kit.new("Frame", { Size = UDim2.new(1, 0, 0, 56), BackgroundTransparency = 1, Parent = content }, { Kit.list(Enum.FillDirection.Horizontal, 8) }) :: any
	list = Kit.new("ScrollingFrame", {
		Position = UDim2.new(0, 0, 0, 64),
		Size = UDim2.new(1, 0, 1, -64),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 6,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(0, 0, 0, 0),
		Parent = content,
	}, { Kit.list(Enum.FillDirection.Vertical, 6) }) :: any
	State.changed:Connect(refresh)
end

return GearUI
