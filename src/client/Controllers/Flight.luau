--!strict
-- Flies your ship while you sit in its cockpit. The server gives this client control of
-- the ship's physics and sets limits (MaxSpeed, TurnRate...) from the ship's parts.
--   W / S  forward / back      A / D  turn
--   Space / E  up              Q  down   (not Ctrl: in Studio Ctrl+D duplicates whatever is selected)
--   F  leave the pilot seat
--   Click (PC) or the big FIRE button (touch): fire your ship's weapons
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local ContextActionService = game:GetService("ContextActionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Remotes = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Remotes"))
local Kit = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("Kit"))
local HUD = require(script.Parent:WaitForChild("HUD"))
local Game = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"):WaitForChild("Game"))
local State = require(script.Parent:WaitForChild("State"))
local Toast = require(script.Parent:WaitForChild("Toast"))
local lastLockToast = 0

local Flight = {}
local player = Players.LocalPlayer

local ship: Model? = nil
local root: BasePart? = nil
local yaw = 0
local bank = 0
local pitch = 0
local velocity = Vector3.zero
local touchInput = { throttle = 0, turn = 0, lift = 0 }
local touchPad: Frame? = nil
local fireBtn: TextButton? = nil
local firing = false
local lastFire = 0
local FIRE_COOLDOWN = 0.35 -- matches Game.Weapons.cooldown (server enforces it)

local function key(k: Enum.KeyCode): number
	return if UserInputService:IsKeyDown(k) then 1 else 0
end

local function sinkJump()
	return Enum.ContextActionResult.Sink
end

local function stopPiloting()
	ship = nil
	root = nil
	ContextActionService:UnbindAction("SR_BlockJump")
	ContextActionService:UnbindAction("SR_ExitShip")
	player.CameraMinZoomDistance = 0.5
	HUD.setHint(nil)
	HUD.setSpeed(nil)
	if touchPad then
		touchPad.Visible = false
	end
	firing = false
	if fireBtn then
		fireBtn.Visible = false
	end
end

local function startPiloting(seat: Seat)
	local shipsFolder = workspace:FindFirstChild("Ships")
	local node: Instance? = seat
	while node and node.Parent ~= shipsFolder do
		node = node.Parent
	end
	local model = if node and node:IsA("Model") then node else nil
	if not model or model:GetAttribute("OwnerId") ~= player.UserId then
		return
	end
	ship = model
	root = model.PrimaryPart
	if not root then
		return
	end
	local _, y, _ = (root :: BasePart).CFrame:ToEulerAnglesYXZ()
	yaw = y
	velocity = Vector3.zero
	-- Space is "up" while flying, so stop it from jumping out of the seat
	ContextActionService:BindActionAtPriority("SR_BlockJump", sinkJump, false, Enum.ContextActionPriority.High.Value + 10, Enum.KeyCode.Space, Enum.KeyCode.ButtonA)
	ContextActionService:BindAction("SR_ExitShip", function(_, state)
		if state == Enum.UserInputState.Begin then
			Remotes.event("ExitShip"):FireServer()
		end
		return Enum.ContextActionResult.Sink
	end, false, Enum.KeyCode.F, Enum.KeyCode.ButtonB)
	player.CameraMinZoomDistance = 28
	local guns = (model:GetAttribute("Weapons") :: number?) or 0
	HUD.setHint("W/S thrust · A/D turn · Space/E up · Q down · F leave seat" .. (if guns > 0 then " · Click to fire" else ""))
	if touchPad then
		touchPad.Visible = true
	end
	if fireBtn then
		fireBtn.Visible = guns > 0
	end
end

local lastSeatCheck = 0
local function step(dt: number)
	-- sat in the pilot seat but not flying? (Save & Launch seats you while the new ship is
	-- still arriving, so the Seated event could come before the ship was ready: Ryan, Dec 16
	-- had to jump out and back in.) Check again a few times a second.
	if (not ship or not root or not root.Parent) and os.clock() - lastSeatCheck > 0.25 then
		lastSeatCheck = os.clock()
		local hum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
		local seat = hum and hum.SeatPart
		if seat and seat.Name == "PilotSeat" and seat:IsA("Seat") then
			startPiloting(seat)
		end
	end
	if not ship or not root or not root.Parent then
		return
	end
	local r = root :: BasePart
	local s = ship :: Model
	local lv = r:FindFirstChild("FlightVelocity") :: LinearVelocity?
	local ao = r:FindFirstChild("FlightGyro") :: AlignOrientation?
	if not lv or not ao or not lv.Enabled then
		return
	end
	if firing and os.clock() - lastFire >= FIRE_COOLDOWN then
		lastFire = os.clock()
		local aim: Vector3? = nil
		if not UserInputService.TouchEnabled then
			-- the spot under the mouse (Ryan, Dec 13: shots didn't go where he clicked)
			local m = UserInputService:GetMouseLocation()
			local ray = workspace.CurrentCamera:ViewportPointToRay(m.X, m.Y)
			local params = RaycastParams.new()
			params.FilterType = Enum.RaycastFilterType.Exclude
			params.FilterDescendantsInstances = { s, Players.LocalPlayer.Character :: Instance }
			local hit = workspace:Raycast(ray.Origin, ray.Direction * 800, params)
			aim = if hit then hit.Position else ray.Origin + ray.Direction * 500
		end
		Remotes.event("FireWeapons"):FireServer(aim)
	end
	local maxSpeed = (s:GetAttribute("MaxSpeed") :: number?) or 0
	local accel = (s:GetAttribute("Accel") :: number?) or 40
	local turnRate = (s:GetAttribute("TurnRate") :: number?) or 1.5
	local vSpeed = (s:GetAttribute("VerticalSpeed") :: number?) or 20

	local throttle = key(Enum.KeyCode.W) - key(Enum.KeyCode.S) + touchInput.throttle
	local turn = key(Enum.KeyCode.A) - key(Enum.KeyCode.D) + touchInput.turn
	local lift = math.clamp(key(Enum.KeyCode.Space) + key(Enum.KeyCode.E) - key(Enum.KeyCode.Q) + touchInput.lift, -1, 1)
	throttle = math.clamp(throttle, -1, 1)
	turn = math.clamp(turn, -1, 1)
	if throttle < 0 then
		throttle *= 0.5 -- reverse is slower
	end

	yaw += turn * turnRate * dt
	local heading = CFrame.Angles(0, yaw, 0)
	local target = heading.LookVector * throttle * maxSpeed + Vector3.yAxis * lift * vSpeed
	local delta = target - velocity
	local maxStep = accel * dt
	if delta.Magnitude > maxStep then
		delta = delta.Unit * maxStep
	end
	velocity += delta
	-- level-locked planets push you back (Ryan, Dec 13)
	local d = State.data()
	local locked = Game.lockedPlanetAt(r.Position, (d and d.level) or 1)
	if locked then
		local out = (r.Position - Game.planetPos(locked)).Unit
		local inward = velocity:Dot(out)
		if inward < 0 then
			velocity -= out * inward
		end
		velocity += out * 30 * dt * 4
		if os.clock() - lastLockToast > 4 then
			lastLockToast = os.clock()
			Toast.show("Reach level " .. locked.level .. " to visit " .. locked.name .. "!", "bad")
		end
	end
	lv.VectorVelocity = velocity

	local speedFrac = if maxSpeed > 0 then math.clamp(velocity.Magnitude / maxSpeed, 0, 1) else 0
	bank += ((turn * 0.45 * (0.3 + speedFrac)) - bank) * math.min(1, dt * 4)
	pitch += ((lift * 0.15) - pitch) * math.min(1, dt * 4)
	ao.CFrame = heading * CFrame.Angles(pitch, 0, bank)

	local hp = (ship :: Model):GetAttribute("Health") :: number?
	local maxHp = (ship :: Model):GetAttribute("MaxHealth") :: number?
	local hull = if hp and maxHp and maxHp > 0 then string.format("   ·   Hull %d%%", math.ceil(hp / maxHp * 100)) else ""
	HUD.setSpeed(string.format("%d studs/s", math.floor(velocity.Magnitude)) .. hull)
end

local function buildTouchPad()
	if not UserInputService.TouchEnabled then
		return
	end
	local gui = Kit.screen("FlightTouch", 5)
	local pad = Kit.new("Frame", {
		Size = UDim2.new(0, 260, 0, 180),
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -20, 1, -90),
		BackgroundTransparency = 1,
		Visible = false,
		Parent = gui,
	})
	touchPad = pad
	local function hold(text: string, pos: UDim2, field: string, value: number)
		local b = Kit.button(text, { Size = UDim2.new(0, 70, 0, 52), Position = pos, TextSize = 22, Parent = pad })
		b.InputBegan:Connect(function(input)
			if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
				(touchInput :: any)[field] = value
			end
		end)
		b.InputEnded:Connect(function()
			(touchInput :: any)[field] = 0
		end)
	end
	hold("▲", UDim2.new(0, 95, 0, 0), "throttle", 1)
	hold("▼", UDim2.new(0, 95, 0, 120), "throttle", -1)
	hold("◀", UDim2.new(0, 10, 0, 60), "turn", 1)
	hold("▶", UDim2.new(0, 180, 0, 60), "turn", -1)
	hold("Up", UDim2.new(0, -80, 0, 0), "lift", 1)
	hold("Dn", UDim2.new(0, -80, 0, 60), "lift", -1)
	Kit.button("Exit", { Size = UDim2.new(0, 70, 0, 44), Position = UDim2.new(0, -80, 0, 124), Parent = pad }, function()
		Remotes.event("ExitShip"):FireServer()
	end)
	-- big FIRE button on the left thumb side (hold to keep firing; aim assist helps)
	local fb = Kit.button("FIRE", {
		Size = UDim2.new(0, 120, 0, 120),
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 30, 1, -150),
		TextSize = 28,
		BackgroundColor3 = Color3.fromRGB(140, 30, 45),
		Visible = false,
		Parent = gui,
	})
	fb.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
			firing = true
		end
	end)
	fb.InputEnded:Connect(function()
		firing = false
	end)
	fireBtn = fb
end

local function hookCharacter(character: Model)
	local humanoid = character:WaitForChild("Humanoid") :: Humanoid
	humanoid.Seated:Connect(function(active, seatPart)
		if active and seatPart and seatPart.Name == "PilotSeat" and seatPart:IsA("Seat") then
			startPiloting(seatPart)
		else
			stopPiloting()
			if active and seatPart and seatPart.Name == "PassengerSeat" then
				local Toast = require(script.Parent:WaitForChild("Toast")) :: any
				Toast.show("Riding along! Jump to hop out.", "info")
			end
		end
	end)
	humanoid.Died:Connect(stopPiloting)
end

function Flight.init()
	buildTouchPad()

	if player.Character then
		task.spawn(hookCharacter, player.Character)
	end
	player.CharacterAdded:Connect(hookCharacter)
	RunService.RenderStepped:Connect(step)
	-- PC: hold the left mouse button to fire while piloting
	UserInputService.InputBegan:Connect(function(input, processed)
		if not processed and ship and input.UserInputType == Enum.UserInputType.MouseButton1 then
			firing = true
		end
	end)
	UserInputService.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 and not UserInputService.TouchEnabled then
			firing = false
		end
	end)
end

return Flight
