--!strict
-- Party window: invite players on this server, accept invites, leave or remove players.
-- Partners can't raid or shoot each other, turrets leave them alone, they can ride in
-- each other's ships and they show on the compass.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Remotes = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Remotes"))
local Kit = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("Kit"))
local Toast = require(script.Parent:WaitForChild("Toast"))

local PartyUI = {}
local T = Kit.Theme
local player = Players.LocalPlayer
local win: Frame
local playerList: ScrollingFrame
local partyList: ScrollingFrame

local function clear(f: Instance)
	for _, c in f:GetChildren() do
		if c:IsA("GuiObject") then
			c:Destroy()
		end
	end
end

local refresh: () -> ()

local function act(action: string, a: any)
	local ok, msg = Remotes.func("PartyAction"):InvokeServer(action, a)
	Toast.show(tostring(msg), if ok then "good" else "bad")
	refresh()
end

type Btn = { text: string, color: Color3, fn: () -> () }

local function row(parent: Instance, order: number, text: string, buttons: { Btn })
	local r = Kit.new("Frame", { Size = UDim2.new(1, -8, 0, 50), BackgroundTransparency = 1, LayoutOrder = order, Parent = parent })
	local w = #buttons * 112
	Kit.label(text, { Size = UDim2.new(1, -w - 6, 1, 0), TextSize = 15, TextWrapped = true, Parent = r })
	for i, b in buttons do
		Kit.button(b.text, { Position = UDim2.new(1, -i * 112, 0, 4), Size = UDim2.new(0, 106, 0, 42), BackgroundColor3 = b.color, Parent = r }, b.fn)
	end
end

function refresh()
	if not win or not win.Visible then
		return
	end
	local ok, okState, state = pcall(function()
		return Remotes.func("PartyAction"):InvokeServer("state")
	end)
	if not ok or not okState or type(state) ~= "table" then
		return
	end
	local inParty: { [number]: boolean } = {}
	local amLeader = false
	clear(partyList)
	local order = 0
	for _, inv in state.invites do
		order += 1
		row(partyList, order, inv.name .. " invited you!", {
			{ text = "Decline", color = Color3.fromRGB(70, 40, 40), fn = function()
				act("decline", inv.userId)
			end },
			{ text = "Accept", color = Color3.fromRGB(20, 90, 50), fn = function()
				act("accept", inv.userId)
			end },
		})
	end
	for _, m in state.members do
		inParty[m.userId] = true
		if m.userId == player.UserId and m.leader then
			amLeader = true
		end
	end
	for _, m in state.members do
		order += 1
		local label = m.name .. (if m.leader then "  (leader)" else "") .. (if m.userId == player.UserId then "  (you)" else "")
		local buttons: { Btn } = {}
		if m.userId == player.UserId then
			table.insert(buttons, { text = "Leave", color = Color3.fromRGB(70, 40, 40), fn = function()
				act("leave")
			end })
		elseif amLeader then
			table.insert(buttons, { text = "Remove", color = Color3.fromRGB(70, 40, 40), fn = function()
				act("kick", m.userId)
			end })
		end
		row(partyList, order, label, buttons)
	end
	if #state.members == 0 and #state.invites == 0 then
		Kit.label("You're not in a party. Invite players on the left (up to " .. state.max .. ").", { Size = UDim2.new(1, -8, 0, 50), TextSize = 13, TextWrapped = true, TextColor3 = T.dim, Parent = partyList })
	end
	clear(playerList)
	local n = 0
	for _, other in Players:GetPlayers() do
		if other ~= player and not inParty[other.UserId] then
			n += 1
			row(playerList, n, other.DisplayName, {
				{ text = "Invite", color = Color3.fromRGB(20, 60, 90), fn = function()
					act("invite", other.UserId)
				end },
			})
		end
	end
	if n == 0 then
		Kit.label("No one else to invite on this server yet.", { Size = UDim2.new(1, -8, 0, 40), TextSize = 13, TextWrapped = true, TextColor3 = T.dim, Parent = playerList })
	end
end

function PartyUI.open()
	win.Visible = true
	task.spawn(refresh)
end

function PartyUI.toggle()
	if win.Visible then
		win.Visible = false
	else
		PartyUI.open()
	end
end

local function scroller(pos: UDim2, size: UDim2, parent: Instance): ScrollingFrame
	return Kit.new("ScrollingFrame", {
		Position = pos,
		Size = size,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 6,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(0, 0, 0, 0),
		Parent = parent,
	}, { Kit.list(Enum.FillDirection.Vertical, 6) }) :: any
end

function PartyUI.init()
	local gui = Kit.screen("PartyUI", 10)
	local content
	win, content = Kit.window(gui, "Party", UDim2.new(0, 760, 0, 420))
	Kit.label("Players here", { Size = UDim2.new(0.5, -6, 0, 22), Font = T.bold, TextColor3 = T.edge, Parent = content })
	Kit.label("Your party", { Position = UDim2.new(0.5, 6, 0, 0), Size = UDim2.new(0.5, -6, 0, 22), Font = T.bold, TextColor3 = T.edge, Parent = content })
	playerList = scroller(UDim2.new(0, 0, 0, 26), UDim2.new(0.5, -6, 1, -26), content)
	partyList = scroller(UDim2.new(0.5, 6, 0, 26), UDim2.new(0.5, -6, 1, -26), content)
	local acc = 0
	RunService.Heartbeat:Connect(function(dt: number)
		acc += dt
		if acc >= 3 and win.Visible then
			acc = 0
			task.spawn(refresh)
		end
	end)
end

return PartyUI
