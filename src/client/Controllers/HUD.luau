--!strict
-- Always-on screen info: coins, crystals, level, cargo fill, menu buttons and hints.
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Items = require(Shared:WaitForChild("Config"):WaitForChild("Items"))
local Util = require(Shared:WaitForChild("Util"))
local ItemIcons = require(Shared:WaitForChild("ItemIcons"))
local Kit = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("Kit"))
local State = require(script.Parent:WaitForChild("State"))

local HUD = {}
local T = Kit.Theme

local hintLabel: TextLabel
local speedLabel: TextLabel
HUD.onCargo = nil :: (() -> ())?
HUD.onPaint = nil :: (() -> ())?
HUD.onBuilder = nil :: (() -> ())?
HUD.onHelp = nil :: (() -> ())?
HUD.setFlying = nil :: ((boolean) -> ())?
HUD.onStation = nil :: (() -> ())?
HUD.onParty = nil :: (() -> ())?
HUD.onGear = nil :: (() -> ())?
HUD.onMusic = nil :: ((boolean) -> ())?
HUD.toast = nil :: ((string, string) -> ())?

function HUD.setHint(text: string?)
	if hintLabel then
		hintLabel.Text = text or ""
		hintLabel.Visible = text ~= nil and text ~= ""
	end
end

function HUD.setSpeed(text: string?)
	if speedLabel then
		speedLabel.Text = text or ""
		speedLabel.Visible = text ~= nil and text ~= ""
	end
end

function HUD.init()
	local gui = Kit.screen("HUD", 1)

	-- wallet (top-left)
	local wallet = Kit.panel({
		Size = UDim2.new(0, 230, 0, 92),
		Position = UDim2.new(0, 12, 0, 12),
		Parent = gui,
	})
	Kit.padding(10).Parent = wallet
	Kit.list(Enum.FillDirection.Vertical, 4).Parent = wallet
	local coins = Kit.label("Coins 0", { Font = T.bold, TextSize = 20, TextColor3 = T.gold, LayoutOrder = 1, Parent = wallet })
	-- crystals row with the purple gem icon (Ryan, Dec 13)
	local crystalRow = Kit.new("Frame", { Size = UDim2.new(1, 0, 0, 24), BackgroundTransparency = 1, LayoutOrder = 2, Parent = wallet })
	local gem = Kit.new("ImageLabel", { Size = UDim2.fromOffset(24, 24), BackgroundTransparency = 1, ScaleType = Enum.ScaleType.Fit, Parent = crystalRow })
	local crystals = Kit.label("Crystals 0", { Font = T.bold, TextSize = 18, TextColor3 = T.crystal, Position = UDim2.fromOffset(30, 0), Size = UDim2.new(1, -30, 1, 0), Parent = crystalRow })
	local function gemIcon()
		local img = ItemIcons.get("crystal_shard")
		gem.Image = img or ""
		gem.Visible = img ~= nil
		crystals.Position = if img then UDim2.fromOffset(30, 0) else UDim2.fromOffset(0, 0)
	end
	gemIcon()
	local level = Kit.label("Loading your save...", { TextSize = 14, TextColor3 = T.dim, LayoutOrder = 3, Parent = wallet })

	-- menu buttons (right side)
	local menu = Kit.new("Frame", {
		Size = UDim2.new(0, 170, 0, 286),
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -12, 0.5, 0),
		BackgroundTransparency = 1,
		Parent = gui,
	}, { Kit.list(Enum.FillDirection.Vertical, 8, Enum.HorizontalAlignment.Right) })
	-- Phone/iPad (Ryan, Dec 16): the menu sits up in the top right, smaller, so the thumb
	-- sticks don't cover it; while flying it keeps only Bag, Gear and Party.
	local touch = game:GetService("UserInputService").TouchEnabled
	local isFlying = false
	HUD.setFlying = function(flying: boolean)
		isFlying = flying
		if not touch then
			return
		end
		menu.AnchorPoint = Vector2.new(1, 0)
		menu.Position = UDim2.new(1, -10, 0, 66) -- below Roblox's player-list badge
		for _, b in menu:GetChildren() do
			if b:IsA("GuiButton") then
				local keep = b:GetAttribute("FlyKeep") == true
				b.Visible = keep or not flying
				b.Size = UDim2.new(0, 130, 0, 34)
			end
		end
	end
	task.defer(function()
		(HUD.setFlying :: any)(false) -- phones/iPads start with the menu up top
	end)
	-- While a big window (or the Ship Builder) is open, everything else steps aside so
	-- nothing shows on top of it or through it: this menu, Roblox's jump button, tool bar,
	-- player list and prompts (Ryan's phone check, Dec 16)
	local lastKey: string? = nil
	task.spawn(function()
		while true do
			local now = Kit.anyWindowOpen()
			local key = tostring(now) .. tostring(isFlying)
			if key ~= lastKey then
				lastKey = key
				menu.Visible = not now
				pcall(function()
					local SG = game:GetService("StarterGui")
					-- the tool bar also hides while flying: it ran into the speed readout on phones
					SG:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, not now and not isFlying)
					SG:SetCoreGuiEnabled(Enum.CoreGuiType.PlayerList, not now)
					game:GetService("ProximityPromptService").Enabled = not now
					if touch then
						game:GetService("GuiService").TouchControlsEnabled = not now and not isFlying
					end
				end)
			end
			-- speed + key-help rows sit above Roblox's tool bar (Blaster slots) when it shows;
			-- the tool bar is fixed in screen pixels, our screen is scaled, so convert
			pcall(function()
				local bp = game:GetService("StarterGui"):GetCoreGuiEnabled(Enum.CoreGuiType.Backpack)
				local sc = gui:FindFirstChildOfClass("UIScale")
				local k = if sc and sc.Scale > 0 then sc.Scale else 1
				local base = if bp then 82 / k else 16
				hintLabel.Position = UDim2.new(0.5, 0, 1, -base)
				speedLabel.Position = UDim2.new(0.5, 0, 1, -base - 26)
			end)
			task.wait(0.25)
		end
	end)
	local cargoBtn = Kit.button(if UserInputService.TouchEnabled then "Bag" else "Bag  [C]", { Size = UDim2.new(0, 170, 0, 44), LayoutOrder = 1, Parent = menu }, function()
		if HUD.onCargo then
			(HUD.onCargo :: () -> ())()
		end
	end)
	cargoBtn:SetAttribute("FlyKeep", true)
	-- no Ship Builder button or B key: it opens only from the hangar's builder console (Ryan, Dec 14)
	local gearBtn = Kit.button("Gear", { Size = UDim2.new(0, 170, 0, 40), LayoutOrder = 3, Parent = menu }, function()
		if HUD.onGear then
			(HUD.onGear :: () -> ())()
		end
	end)
	gearBtn:SetAttribute("FlyKeep", true)
	local musicOn = true
	local musicBtn: TextButton
	musicBtn = Kit.button("Music: On", { Size = UDim2.new(0, 170, 0, 40), LayoutOrder = 4, Parent = menu }, function()
		musicOn = not musicOn
		musicBtn.Text = if musicOn then "Music: On" else "Music: Off"
		if HUD.onMusic then
			(HUD.onMusic :: (boolean) -> ())(musicOn)
		end
	end)
	local partyBtn = Kit.button("Party", { Size = UDim2.new(0, 170, 0, 40), LayoutOrder = 5, Parent = menu }, function()
		if HUD.onParty then
			(HUD.onParty :: () -> ())()
		end
	end)
	partyBtn:SetAttribute("FlyKeep", true)
	Kit.button("Help", { Size = UDim2.new(0, 170, 0, 40), LayoutOrder = 6, BackgroundColor3 = Color3.fromRGB(20, 70, 40), Parent = menu }, function()
		if HUD.onHelp then
			(HUD.onHelp :: () -> ())()
		end
	end)
	-- Studio only: test kit (coins, crystals, materials) to try everything quickly
	if game:GetService("ReplicatedStorage"):GetAttribute("StudioKit") == true then
		Kit.button("Test Kit (Studio)", { Size = UDim2.new(0, 170, 0, 40), LayoutOrder = 7, BackgroundColor3 = Color3.fromRGB(90, 60, 20), Parent = menu }, function()
			local Remotes = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Remotes"))
			local ok, msg = Remotes.func("StudioKit"):InvokeServer()
			if HUD.toast then
				(HUD.toast :: (string, string) -> ())(tostring(msg), if ok then "good" else "bad")
			end
		end)
	end

	-- hint + speed (bottom center)
	hintLabel = Kit.label("", {
		Size = UDim2.new(1, 0, 0, 24),
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -16),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextColor3 = T.text,
		TextStrokeTransparency = 0.5,
		Font = T.bold,
		TextSize = 16,
		Visible = false,
		Parent = gui,
	})
	speedLabel = Kit.label("", {
		Size = UDim2.new(1, 0, 0, 30),
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -44),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextColor3 = T.edge,
		TextStrokeTransparency = 0.5,
		Font = T.bold,
		TextSize = 24,
		Visible = false,
		Parent = gui,
	})

	local function refresh()
		local p = State.profile
		if not p then
			return
		end
		local d = p.data
		coins.Text = "Coins  " .. Util.formatNumber(d.coins)
		crystals.Text = "Crystals  " .. Util.formatNumber(d.crystals)
		if gem.Image == "" then
			gemIcon()
		end
		level.Text = string.format("Level %d   (%d / %d xp)", d.level, d.xp, d.level * 100)
		local used = 0
		local bag = d.backpack or d.cargo
		for _, e in bag.items do
			local def = Items.byId[e.id]
			if def then
				used += def.w * def.h
			end
		end
		local total = (p.backpackRows or p.cargoRows or 4) * 5
		cargoBtn.Text = string.format(if UserInputService.TouchEnabled then "Bag %d/%d" else "Bag %d/%d  [C]", used, total)
		cargoBtn.TextColor3 = if used >= total then T.bad elseif used >= total * 0.75 then T.warn else T.text
		if p.loadError then
			level.Text = "Your save couldn't load (it is safe, not saving now): " .. tostring(p.loadError)
			level.TextWrapped = true
		elseif p.canSave == false then
			level.Text ..= if p.upgradeError then "  (not saving: " .. tostring(p.upgradeError) .. ")" else "  (not saving)"
			level.TextWrapped = p.upgradeError ~= nil
		end
	end
	State.changed:Connect(refresh)
	refresh()

	UserInputService.InputBegan:Connect(function(input, processed)
		if processed then
			return
		end
		if input.KeyCode == Enum.KeyCode.C and HUD.onCargo then
			(HUD.onCargo :: () -> ())()
		end
	end)
end

return HUD
