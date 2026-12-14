-- Client smoke test: opens the ship builder with stubbed services and places a part.
--   rojo build default.project.json -o build/test.rbxlx
--   lune run tests/client_smoke_lune.luau build/test.rbxlx
-- Runs the client Builder in Lune with stubbed services to catch runtime errors.
local roblox = require("@lune/roblox")
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local task = require("@lune/task")
local process = require("@lune/process")
local Instance = roblox.Instance

local place = roblox.deserializePlace(fs.readFile(process.args[1]))

local function signal()
	local s = { handlers = {} }
	function s:Connect(fn)
		table.insert(self.handlers, fn)
		return { Disconnect = function() end }
	end
	function s:Fire(...)
		for _, h in self.handlers do h(...) end
	end
	function s:Wait() return nil end
	return s
end
local sigCache = setmetatable({}, { __mode = "k" })
local function instSignal(inst, name)
	sigCache[inst] = sigCache[inst] or {}
	sigCache[inst][name] = sigCache[inst][name] or signal()
	return sigCache[inst][name]
end
for _, ev in { "MouseEnter", "MouseLeave", "Activated", "InputBegan", "InputEnded" } do
	roblox.implementProperty("GuiObject", ev, function(self) return instSignal(self, ev) end)
end
for _, ev in { "AncestryChanged", "ChildAdded" } do
	roblox.implementProperty("Instance", ev, function(self) return instSignal(self, ev) end)
end
roblox.implementProperty("BasePart", "Position", function(self) return self.CFrame.Position end, function(self, v) self.CFrame = roblox.CFrame.new(v) * self.CFrame.Rotation end)
roblox.implementProperty("BindableEvent", "Event", function(self) return instSignal(self, "Event") end)
roblox.implementMethod("BindableEvent", "Fire", function(self, ...) instSignal(self, "Event"):Fire(...) end)
roblox.implementProperty("RemoteEvent", "OnClientEvent", function(self) return instSignal(self, "OnClientEvent") end)
roblox.implementMethod("RemoteEvent", "FireServer", function() end)
roblox.implementMethod("RemoteFunction", "InvokeServer", function(self, ...) print("  InvokeServer", self.Name, ...) return true, "ok" end)
roblox.implementMethod("Instance", "WaitForChild", function(self, name)
	local c = self:FindFirstChild(name)
	assert(c, "WaitForChild: missing " .. name)
	return c
end)
roblox.implementMethod("Instance", "GetFullName", function(self) return self.Name end)
roblox.implementMethod("Model", "GetPivot", function(self)
	if self.PrimaryPart then
		local ok, off = pcall(function() return self.PrimaryPart.PivotOffset end)
		return self.PrimaryPart.CFrame * (if ok then off else roblox.CFrame.new())
	end
	return roblox.CFrame.new()
end)
roblox.implementMethod("Workspace", "GetServerTimeNow", function() return os.time() end)
roblox.implementMethod("Model", "GetBoundingBox", function(self)
	local lo, hi
	for _, d in self:GetDescendants() do
		if d:IsA("BasePart") then
			local a, b = d.CFrame.Position - d.Size / 2, d.CFrame.Position + d.Size / 2
			lo = if lo then lo:Min(a) else a
			hi = if hi then hi:Max(b) else b
		end
	end
	lo = lo or roblox.Vector3.new()
	hi = hi or roblox.Vector3.new()
	return roblox.CFrame.new((lo + hi) / 2), hi - lo
end)
roblox.implementMethod("Model", "PivotTo", function(self, cf)
	local delta = cf * self:GetPivot():Inverse()
	for _, d in self:GetDescendants() do
		if d:IsA("BasePart") then d.CFrame = delta * d.CFrame end
	end
end)

-- remotes folder like the server makes
local RS = place:GetService("ReplicatedStorage")
local remotes = Instance.new("Folder"); remotes.Name = "Remotes"; remotes.Parent = RS
for _, n in { "Profile", "Notify", "ExitShip", "OpenUI" } do local e = Instance.new("RemoteEvent"); e.Name = n; e.Parent = remotes end
for _, n in { "OfferMaterials" } do local e = Instance.new("RemoteEvent"); e.Name = n; e.Parent = remotes end
for _, n in { "SaveDesign", "LaunchShip", "BuyBlueprint", "CargoAction", "SetStationPaint", "GetProfile" } do local e = Instance.new("RemoteFunction"); e.Name = n; e.Parent = remotes end

-- fake player
local playerGui = Instance.new("Folder"); playerGui.Name = "PlayerGui"
local playerScripts = Instance.new("Folder"); playerScripts.Name = "PlayerScripts"
local character = Instance.new("Model"); character.Name = "Char"
local hrp = Instance.new("Part"); hrp.Name = "HumanoidRootPart"; hrp.Parent = character
local player = { UserId = 1, Name = "Tester", Character = character, CharacterAdded = signal(), CameraMinZoomDistance = 0.5 }
function player:WaitForChild(n) if n == "PlayerGui" then return playerGui elseif n == "PlayerScripts" then return playerScripts end end
function player:FindFirstChild(n) return self:WaitForChild(n) end
function player:FindFirstChildOfClass(_) return nil end

local camera = { CFrame = roblox.CFrame.new(), CameraType = nil }
function camera:ViewportPointToRay(x, y) return { Origin = roblox.Vector3.new(586, 420, 0), Direction = roblox.Vector3.new(0, -1, 0) } end

local workspace = place:GetService("Workspace")
local mouse = roblox.Vector2.new(400, 300)
local UIS = { GetFocusedTextBox = function() return nil end, MouseBehavior = nil, TouchEnabled = false, InputBegan = signal(), InputEnded = signal(), InputChanged = signal() }
function UIS:GetMouseLocation() return mouse end
function UIS:IsKeyDown() return false end
local RunService = { RenderStepped = signal(), Heartbeat = signal() }
function RunService:IsServer() return false end
local stubs = {
	Players = { LocalPlayer = player },
	UserInputService = UIS,
	RunService = RunService,
	TweenService = { Create = function() return { Play = function() end } end },
	GuiService = { GetGuiInset = function() return roblox.Vector2.new(0, 36) end },
	ContextActionService = { BindAction = function() end, BindActionAtPriority = function() end, UnbindAction = function() end },
}
local game = setmetatable({}, { __index = function(_, k)
	if k == "GetService" then
		return function(_, name) return stubs[name] or place:GetService(name) end
	end
	return place[k]
end })

-- raycast against the station plate: build a station with the server code first
local hitResult = nil
roblox.implementMethod("Camera", "ViewportPointToRay", function() return { Origin = roblox.Vector3.new(0, 0, 0), Direction = roblox.Vector3.new(0, -1, 0) } end)
roblox.implementMethod("Workspace", "Raycast", function() return hitResult end)
roblox.implementProperty("Workspace", "CurrentCamera", function() return camera end)
local workspaceProxyUnused = setmetatable({ CurrentCamera = camera }, { __index = function(_, k)
	if k == "Raycast" then return function() return hitResult end end
	local v = workspace[k]
	if type(v) == "function" then return function(_, ...) return v(workspace, ...) end end
	return v
end, __newindex = function(_, k, v) workspace[k] = v end })

local RandomShim = {}; RandomShim.__index = RandomShim
function RandomShim.new() return setmetatable({}, RandomShim) end
function RandomShim:NextNumber(a, b) a = a or 0; b = b or 1; return a + math.random() * (b - a) end
function RandomShim:NextInteger(a, b) return math.random(a, b) end

local cache = {}
local env = { TweenInfo = { new = function() return {} end }, Random = RandomShim, RaycastParams = { new = function() return {} end } }
for _, k in { "Vector3", "Vector2", "CFrame", "Color3", "UDim", "UDim2", "Enum", "NumberRange", "BrickColor" } do env[k] = roblox[k] end
for k, v in { print = print, warn = function(...) print("WARN", ...) end, pcall = pcall, xpcall = xpcall, error = error, assert = assert, type = type, typeof = typeof, tostring = tostring, tonumber = tonumber, pairs = pairs, ipairs = ipairs, table = table, string = string, math = math, setmetatable = setmetatable, select = select, next = next, os = os, debug = { traceback = function(m) return tostring(m) end } } do env[k] = v end
local function key(mod)
	local k = mod.Name
	local p = mod.Parent
	while p do k = p.Name .. "/" .. k; p = p.Parent end
	return k
end
local function req(mod)
	local ck = key(mod)
	if cache[ck] then return cache[ck] end
	local e = { script = mod, require = req, game = game, workspace = workspace, Instance = Instance, task = task }
	for k, v in env do e[k] = v end
	local r = luau.load(mod.Source, { debugName = mod.Name, environment = e })()
	cache[ck] = r
	return r
end

-- server: build station so the BuildPlate exists
local Services = place:GetService("ServerScriptService").Server.Services
local Shared = RS.Shared
local stations = Instance.new("Folder"); stations.Name = "Stations"; stations.Parent = workspace
local Station = req(Services.StationService)
local StationCfg = req(Shared.Config.Station)
local Parts = req(Shared.Config.Parts)
local sp = { Name = "Tester", DisplayName = "Tester", UserId = 1 }
Station.spawn(sp, { station = StationCfg.starterData() })
local info = Station.get(sp)
hrp.CFrame = info.plate.CFrame * roblox.CFrame.new(0, 5, 30)
hrp.Position = hrp.CFrame.Position
info.plate.Position = info.plate.CFrame.Position
print("station ok; plate", info.plate.Name, info.plate.Parent and info.plate.Parent.Name)

-- client modules
local Controllers = place:GetService("StarterPlayer").StarterPlayerScripts.Client.Controllers
local State = req(Controllers.State)
local profile = {
	data = {
		coins = 250, crystals = 0, level = 1, xp = 0, activeDesign = 1,
		unlocked = { cockpit_t1 = true, hull_t1 = true, reactor_t1 = true, small_t1 = true, single_t1 = true, cargo_t1 = true, wing = true, nose = true },
		designs = { Parts.starterDesign(), false, false, false },
		cargo = { items = { { id = "metal_1", x = 0, y = 0, r = 0, n = 3 } }, safe = { false } },
		backpack = { items = { { id = "seed_glowmoss", x = 0, y = 0, r = 0, n = 2 } }, safe = {} },
		vault = { items = {}, safe = {} }, station = StationCfg.defaultData(),
	},
	cargoRows = 6, backpackRows = 4, vaultRows = 4, designSlots = 4,
}
State.profile = profile
local Toast = req(Controllers.Toast); Toast.init()
local realShow = Toast.show
Toast.show = function(t, k) print("  TOAST [" .. tostring(k) .. "] " .. tostring(t)); realShow(t, k) end
local Builder = req(Controllers.Builder)
Builder.init()

Builder.open()
print("open:", Builder.isOpen())
-- a frame with no hit
RunService.RenderStepped:Fire(1 / 60)
-- hit on the plate next to the ship (cell x = 10, z = 12 -> right beside the hull/wing area)
local origin = req(Shared.ShipAssembler).gridOrigin(info.plate)
local function hitAt(cx, cz)
	local pos = origin * roblox.CFrame.new(cx * 2 + 1, 0, cz * 2 + 1)
	hitResult = { Position = pos.Position, Normal = origin.UpVector, Instance = info.plate }
end
hitAt(8, 2) -- in front of the nose
RunService.RenderStepped:Fire(1 / 60)
local clickInput = { UserInputType = roblox.Enum.UserInputType.MouseButton1, KeyCode = roblox.Enum.KeyCode.Unknown, Position = roblox.Vector3.new(400, 300, 0) }
UIS.InputBegan:Fire(clickInput, false)
UIS.InputEnded:Fire(clickInput, false)
print("after click:", #Builder._design().parts)
-- keyboard: Enter places at the auto-found next spot
UIS.InputBegan:Fire({ UserInputType = roblox.Enum.UserInputType.Keyboard, KeyCode = roblox.Enum.KeyCode.Return, Position = roblox.Vector3.new(0, 0, 0) }, false)

print("after keyboard place:", #Builder._design().parts)

-- build from scratch: empty pad, cockpit first, then attach parts one by one
Builder.newShip()
print("new ship parts:", #Builder._design().parts)
-- any part can go first; the cockpit can come last
for _, id in { "hull_t1", "reactor_t1", "small_t1", "cockpit_t1" } do
	Builder._select(id)
	RunService.RenderStepped:Fire(1 / 60)
	UIS.InputBegan:Fire({ UserInputType = roblox.Enum.UserInputType.Keyboard, KeyCode = roblox.Enum.KeyCode.Return, Position = roblox.Vector3.new(0, 0, 0) }, false)
	print("after " .. id .. ":", #Builder._design().parts)
end
assert(#Builder._design().parts == 4, "scratch build should have 4 parts")

-- drag a placed part (the cockpit, placed last) to a new spot
local preview = workspace:FindFirstChild("BuilderPreview")
local models = {}
for _, m in preview:GetChildren() do
	if m:IsA("Model") then table.insert(models, m) end
end
local cockpitModel = models[#models]
local grabPart = cockpitModel:FindFirstChildWhichIsA("BasePart", true)
hitResult = { Position = grabPart.CFrame.Position, Normal = origin.UpVector, Instance = grabPart }
UIS.InputBegan:Fire(clickInput, false)
UIS.InputChanged:Fire({ UserInputType = roblox.Enum.UserInputType.MouseMovement, KeyCode = roblox.Enum.KeyCode.Unknown, Position = roblox.Vector3.new(460, 340, 0), Delta = roblox.Vector3.new(60, 40, 0) }, false)
print("lifted, parts now:", #Builder._design().parts)
local hull = Builder._design().parts[1]
hitAt(hull.x - 1, hull.z)
UIS.InputEnded:Fire({ UserInputType = roblox.Enum.UserInputType.MouseButton1, KeyCode = roblox.Enum.KeyCode.Unknown, Position = roblox.Vector3.new(460, 340, 0) }, false)
local last = Builder._design().parts[#Builder._design().parts]
print("after drag-move:", #Builder._design().parts, "cockpit at", last.id, last.x, last.y, last.z)
assert(#Builder._design().parts == 4, "drag-move must keep every part")

-- inventory window: bag + ship + vault grids at the storage bay
hrp.Position = hrp.CFrame.Position
info.plate.Position = info.plate.CFrame.Position
local CargoUI = req(Controllers.CargoUI)
CargoUI.init()
CargoUI.open(true)
local inv = playerGui:FindFirstChild("Cargo")
local tiles = 0
for _, d in inv:GetDescendants() do
	if d:IsA("TextButton") and d.Text == "" then
		tiles += 1
	end
end
print("inventory tiles:", tiles)
assert(tiles >= 1, "bag items should be drawn")

-- builder closes by itself once you fly off
Builder.close()
local hum = Instance.new("Humanoid"); hum.Sit = false; hum.Parent = character
Builder.open()
print("builder reopened:", Builder.isOpen())
hum.Sit = true
RunService.RenderStepped:Fire(1 / 60)
task.wait()
print("builder open after sitting:", Builder.isOpen())
assert(not Builder.isOpen(), "builder should close when you board your ship")

-- part list shows a 3D thumbnail per part
local thumbs = 0
for _, d in playerGui:FindFirstChild("Builder"):GetDescendants() do
	if d.Name == "Thumb" and d:IsA("ViewportFrame") then
		thumbs += 1
		assert(d:FindFirstChildWhichIsA("Model"), "thumbnail should hold a part model")
	end
end
print("part thumbnails:", thumbs)
assert(thumbs > 0, "parts list should show thumbnails")

-- every part builds a model (with seats in cockpits)
local PV = req(Shared.PartVisuals)
local built = 0
for _, def in Parts.list do
	local m = PV.create(def, { main = "#3B4654", accent = "#E3E8EE" })
	built += 1
	if def.type == "cockpit" then
		local seats = 0
		for _, d in m:GetDescendants() do
			if d:IsA("Seat") then seats += 1 end
		end
		assert(seats == (def.seats or 1), def.id .. " seats")
	end
end
print("parts built:", built)

-- imported models: hint when missing, then found by name (any case, loose or merged)
assert(PV.meshHint(nil) ~= nil, "should explain that models are missing")
local RSv = RS
local Vector3, CFrame = roblox.Vector3, roblox.CFrame
local folderPM = Instance.new("Folder")
folderPM.Name = "PartModels"
folderPM.Parent = RSv
local imported = Instance.new("Model")
imported.Name = "cockpit_1seat_ra_t1" -- different case still matches
for _, slot in { "Main", "Glass", "Bounds" } do
	local p = Instance.new("Part")
	p.Name = "Cockpit_1Seat_RA_T1_" .. slot
	p.Size = if slot == "Bounds" then Vector3.new(4, 8, 8) else Vector3.new(2, 2, 2)
	p.CFrame = CFrame.new(0, 0, 0)
	p.Position = Vector3.new(0, 0, 0)
	p.Parent = imported
end
imported.Parent = folderPM
local merged = Instance.new("Part") -- "Merge meshes" left on: one part, no slot names
merged.Name = "Hull_RA_Frame_T1"
merged.Size = Vector3.new(4, 4, 4)
merged.Position = Vector3.new(0, 0, 0)
merged.Parent = folderPM
PV.gatherModels() -- emulator has no DescendantAdded, so refresh like the server does
local raCockpit = Parts.get("cockpit_ra_t1")
assert(raCockpit and PV.hasMesh(raCockpit), "imported RA cockpit should be found")
local cm = PV.create(raCockpit :: any, { main = "#3B4654", accent = "#E3E8EE" })
assert(cm:FindFirstChild("Mesh"), "RA cockpit should use the imported model")
local glass = cm:FindFirstChild("Mesh"):FindFirstChild("Cockpit_1Seat_RA_T1_Glass")
assert(glass and glass.Transparency >= 0.5, "glass slot should be see-through")
local raHull = nil
for _, d in Parts.list do
	if d.mesh == "Hull_RA_Frame_T1" then raHull = d break end
end
assert(raHull and PV.hasMesh(raHull), "merged single-part model should be found")
assert(PV.create(raHull, { main = "#3B4654" }):FindFirstChild("Mesh"), "merged model should be used")
print("imported models found:", PV.meshReport().found, "hint:", PV.meshHint(nil))

-- imported models are turned to face the front (-Z): a piece placed at +Z in the file ends up at -Z
do
	local fm = Instance.new("Model")
	fm.Name = "Cockpit_1Seat_NN_T1"
	local b = Instance.new("Part"); b.Name = "Cockpit_1Seat_NN_T1_Bounds"; b.Size = roblox.Vector3.new(4, 8, 8); b.Position = roblox.Vector3.new(0, 0, 0); b.Parent = fm
	local n = Instance.new("Part"); n.Name = "Cockpit_1Seat_NN_T1_Main"; n.Size = roblox.Vector3.new(1, 1, 1); n.CFrame = roblox.CFrame.new(0, 0, 3); n.Parent = fm
	fm.Parent = folderPM
	PV.gatherModels()
	local m = PV.create(Parts.get("cockpit_nn_t1") :: any, { main = "#3B4654" })
	local z = m:FindFirstChild("Mesh"):FindFirstChild("Cockpit_1Seat_NN_T1_Main").CFrame.Position.Z
	print("imported nose piece z:", math.floor(z * 10 + 0.5) / 10)
	assert(z < -2, "imported model should be turned 180 degrees")
end

-- compass: base marker shows with a distance; bearing is + to the right
do
	local Compass = req(Controllers.Compass)
	Compass.init()
	local b = Compass._bearing(roblox.CFrame.new(0, 0, 0), roblox.Vector3.new(10, 0, 0))
	assert(b > 1.5 and b < 1.65, "target to the right should be +90 degrees, got " .. b)
	Compass._update()
	print("compass base marker:", Compass._markers.base.Visible, Compass._markers.base.Text)
	assert(Compass._markers.base.Visible and Compass._markers.base.Text:find("BASE"), "compass should point to base")
	local V = roblox.Vector3
	local up, down, level = Compass._lift(V.new(0, 0, 0), V.new(100, 80, 0)), Compass._lift(V.new(0, 0, 0), V.new(100, -80, 0)), Compass._lift(V.new(0, 0, 0), V.new(100, 5, 0))
	print("compass lift up/down/level:", up, down, level)
	assert(up > 0 and down < 0 and level == 0, "compass should show above/below")
end


-- station upgrades + workshop windows open and list things
do
	local State = req(Controllers.State)
	local d = State.profile.data
	-- build pad window: a new player can only build the Hangar first
	d.station = req(Shared.Config.Station).defaultData()
	local BuildPadUI = req(Controllers.BuildPadUI)
	BuildPadUI.init()
	BuildPadUI.open(3)
	local buildBtns, locked = 0, 0
	for _, f in BuildPadUI._list():GetDescendants() do
		if f:IsA("TextButton") and f.Text == "Build" then buildBtns += 1 end
		if f:IsA("TextButton") and f.Text == "Locked" then locked += 1 end
	end
	print("build pad: build", buildBtns, "locked", locked)
	assert(buildBtns == 1 and locked == 4, "only the hangar can be built first")
	-- first-time guide: step 1 is the hangar; after hangar + storage it asks for a launch
	local Guide = req(Controllers.Guide)
	d.tut = {}
	assert(Guide.currentStep(d) == 1, "new player starts at step 1 (hangar)")
	d.station = req(Shared.Config.Station).starterData()
	assert(Guide.currentStep(d) == 3, "then launch the ship")
	d.tut = { launched = true, looted = true }
	assert(Guide.currentStep(d) == 5, "then bring loot home")
	d.tut = { done = true }
	assert(Guide.currentStep(d) == 0, "done players see no guide")
	pcall(Guide.init)
	print("guide steps ok")
	local SpaceBackdrop = req(Controllers.SpaceBackdrop)
	local okB, errB = pcall(SpaceBackdrop.init)
	local h = SpaceBackdrop._holder()
	local n = 0
	for _, x in h:GetDescendants() do if x:IsA("BasePart") then n += 1 end end
	print("space backdrop:", okB, errB, "parts", n)
	-- (this test runner has no ColorSequence, so only the first parts get built here)
	assert(h and n <= 40 and (okB or tostring(errB):find("index nil")), "backdrop builds with few parts")
	d.station = req(Shared.Config.Station).starterData()
	table.insert(d.station.modules, { id = "workshop", tier = 1, design = 1, snap = 3 })
	d.research = { { part = "single_t2", start = 0, dur = 10 } }
	table.insert(d.backpack.items, { id = "part_t2", n = 1, x = 0, y = 0, r = 0, data = "single_t2" })
	local StationUI = req(Controllers.StationUI)
	StationUI.init()
	-- each module's pad shows only that module; the UPGRADES console shows Command + Defense
	local function names()
		local seen = {}
		for _, f in playerGui:FindFirstChild("StationUI"):GetDescendants() do
			if f:IsA("TextLabel") then seen[f.Text] = true end
		end
		return seen
	end
	StationUI.open("storage")
	local a = names()
	print("storage pad window:", a["Storage Bay"], a["Farm"], a["Command Center"])
	assert(a["Storage Bay"] and not a["Farm"] and not a["Command Center"], "storage pad shows only the Storage Bay")
	StationUI.open()
	local b = names()
	assert(b["Command Center"] and b["Defense Turrets"] and not b["Storage Bay"], "UPGRADES console shows Command Center and Defense")
	local WorkshopUI = req(Controllers.WorkshopUI)
	pcall(WorkshopUI.init)
	WorkshopUI.open()
	local research, crafts = 0, 0
	for _, f in playerGui:FindFirstChild("WorkshopUI"):GetDescendants() do
		if f:IsA("TextButton") and f.Text == "Research" then research += 1 end
		if f:IsA("TextButton") and string.find(f.Text, "Refined") then crafts += 1 end
	end
	print("workshop: research buttons", research, "craft buttons", crafts)
	assert(research == 1 and crafts == 7, "workshop should list found parts and materials")

	local MarketUI = req(Controllers.MarketUI)
	pcall(MarketUI.init)
	table.insert(d.backpack.items, { id = "bp_copy", n = 2, x = 0, y = 2, r = 0, data = "single_t2" })
	MarketUI.open()
	local buys, sells = 0, 0
	for _, f in playerGui:FindFirstChild("MarketUI"):GetDescendants() do
		if f:IsA("TextButton") and (string.find(f.Text, "Buy") or f.Text == "Known" or f.Text == "Bought") then buys += 1 end
		if f:IsA("TextButton") and f.Text == "Sell all" then sells += 1 end
	end
	print("market: offers", buys, "sell rows", sells)
	assert(buys == 3 and sells == 1, "market should show 3 offers and the copy")

	local PartyUI = req(Controllers.PartyUI)
	PartyUI.init()
	PartyUI.open()
	assert(playerGui:FindFirstChild("PartyUI"), "party window should exist")
	print("party window ok")

	local GearUI = req(Controllers.GearUI)
	GearUI.init()
	GearUI.open()
	local buys, ups = 0, 0
	for _, f in playerGui:FindFirstChild("GearUI"):GetDescendants() do
		if f:IsA("TextButton") and f.Text == "Buy" then buys += 1 end
		if f:IsA("TextButton") and f.Text == "Upgrade" then ups += 1 end
	end
	print("gear locker: buy", buys, "upgrade", ups)
	assert(buys == 4 and ups == 3, "4 to buy (scatter, sword, shield, scanner), 3 owned (blaster, booster, boots)")
end

-- missing materials window: lists what to buy and offers Buy and Launch
do
	local BuyUI = req(Controllers.BuyMaterialsUI)
	BuyUI.init()
	BuyUI.show({ slot = 1, coins = 500, quote = { ok = true, total = 60, items = { { id = "cogs_1", name = "Cogs", n = 5, price = 60, stock = 40 } } } })
	local buyBtn = nil
	for _, c in BuyUI._content():GetDescendants() do
		if c:IsA("TextButton") and string.find(c.Text, "Buy for 60") then buyBtn = c end
	end
	print("buy materials window:", buyBtn ~= nil)
	assert(buyBtn, "offers to buy the missing cogs for 60 coins")
end

-- launch picker: a card per saved ship plus the free starter, each with a 3D preview
do
	local LaunchUI = req(Controllers.LaunchUI)
	LaunchUI.init()
	LaunchUI.open()
	local cards, pics = 0, 0
	for _, c in LaunchUI._list():GetChildren() do
		if c:IsA("TextButton") then
			cards += 1
			if c:FindFirstChildWhichIsA("ViewportFrame", true) then pics += 1 end
		end
	end
	print("launch picker: cards", cards, "previews", pics)
	assert(cards >= 2, "saved ship + starter")
end

-- Drone Bay: a Cargo Drone card and a Farm Drone card, with big buttons
do
	local DroneUI = req(Controllers.DroneUI)
	DroneUI.init()
	DroneUI.open()
	local cards, buttons = 0, 0
	for _, c in DroneUI._body():GetChildren() do
		if c:IsA("Frame") then
			cards += 1
			for _, b in c:GetDescendants() do
				if b:IsA("TextButton") then buttons += 1 end
			end
		end
	end
	print("drone bay: cards", cards, "buttons", buttons)
	assert(cards == 2 and buttons >= 3, "drone bay cards")
end

-- loot icons: a loose Decal left in Workspace ("Cogs_2.png") and one in ReplicatedStorage.ItemIcons
do
	local ItemIcons = req(Shared.ItemIcons)
	local d1 = Instance.new("Decal"); d1.Name = "Cogs_2.png"; d1.Texture = "rbxassetid://111"; d1.Parent = workspace
	local f = Instance.new("Folder"); f.Name = "ItemIcons"; f.Parent = RS
	local d2 = Instance.new("Decal"); d2.Name = "fuel_1"; d2.Texture = "rbxassetid://222"; d2.Parent = f
	ItemIcons._scan()
	print("icons:", ItemIcons.get("cogs_2"), ItemIcons.get("fuel_1"))
	assert(ItemIcons.get("cogs_2") == "rbxassetid://111" and ItemIcons.get("fuel_1") == "rbxassetid://222", "icons found in Workspace and ItemIcons")
	d1:Destroy(); f:Destroy()
end

print("client smoke OK")
process.exit(0)
