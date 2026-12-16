-- Tests for the pure game logic. Run: python3 tests/run.py
local Parts = require(Shared.Config.Parts)
local Items = require(Shared.Config.Items)
local ShipStats = require(Shared.ShipStats)
local ShipValidate = require(Shared.ShipValidate)
local CargoGrid = require(Shared.CargoGrid)

local passed, failed = 0, 0
local function test(name, fn)
	local ok, err = pcall(fn)
	if ok then
		passed += 1
	else
		failed += 1
		print("FAIL " .. name .. ": " .. tostring(err))
	end
end
local function eq(a, b, msg)
	if a ~= b then
		error((msg or "") .. " expected " .. tostring(b) .. ", got " .. tostring(a), 2)
	end
end

test("small safe vault (5 wide) and a bigger Storage Bay (8 wide)", function()
	local Game = require(Shared.Config.Game)
	local Station = require(Shared.Config.Station)
	local v = CargoGrid.new(0, Game.Progress.vaultWidth)
	assert(CargoGrid.width(v) == 5, "vault width")
	local b = CargoGrid.new(0, Game.Progress.bayWidth)
	assert(CargoGrid.width(b) == 8 and CargoGrid.fits(b, 5, "cogs_1", 7, 0, 0), "a cog fits in the bay's 8th column")
	assert(Game.Progress.vaultBaseSlots <= 20, "vault starts small (Ryan, Dec 14)")
	local bayMax = Station.EFFECTS.bayRows[5] * Game.Progress.bayWidth
	assert(bayMax >= 80 and bayMax <= 120, "bay is bigger but not huge (got " .. bayMax .. ")")
end)

test("a huge old vault repacks fast (Ryan's save stalled loading, Dec 14)", function()
	local ids = {}
	for id, def in Items.byId do
		if def.w and def.h and def.stack then
			table.insert(ids, id)
		end
	end
	table.sort(ids)
	local v = CargoGrid.new(0, 10)
	local i = 0
	while CargoGrid.usedCells(v) < 600 and i < 2000 do
		i += 1
		CargoGrid.add(v, 80, ids[(i * 7) % #ids + 1], 1)
	end
	local t = os.clock()
	local old = v.items
	local nv = CargoGrid.new(0, 5)
	local bay = CargoGrid.new(0, 8)
	for _, e in old do
		local n = e.n - CargoGrid.add(nv, 4, e.id, e.n, e.data)
		if n > 0 then
			n -= CargoGrid.add(bay, 10, e.id, n, e.data)
		end
		if n > 0 then
			n -= CargoGrid.add(nv, 404, e.id, n, e.data)
		end
		assert(n == 0, "nothing lost: " .. e.id)
	end
	local secs = os.clock() - t
	assert(secs < 3, "repack took " .. secs .. " s for " .. #old .. " items")
end)

test("part catalog", function()
	assert(#Parts.list >= 60, "expected many parts")
	local t1, t6 = Parts.byId.single_t1, Parts.byId.single_t6
	assert(t6.thrust > t1.thrust, "T6 stronger")
	assert(t6.mass < t1.mass, "T6 lighter")
	assert(t6.health > t1.health, "T6 tougher")
	eq(t1.mesh, "Engine_SM_T1")
	assert(t6.cost.crystals > 0, "T6 costs crystals")
	-- newer v4 models (one naming pattern for all lines) are tried first
	eq(Parts.byId.cockpit_t1.meshNew, "Cockpit_SP_1Seat_T1")
	eq(Parts.byId.single_ra_t3.meshNew, "Engine_RA_Single_T3")
	eq(Parts.byId.hull_m_ss_t2.meshNew, "Hull_SS_1x1x2_T2")
	eq(Parts.byId.reactor_big_nn_t4.meshNew, "Reactor_NN_3x3x3_T4")
	eq(Parts.byId.wing_r_cc.meshNew, "Wing_CC_4x1x4_R")
end)

test("a full hold slows a ship but never grounds one that flies empty", function()
	local d = Parts.starterDesign()
	local heavy = ShipStats.compute(d, 100000)
	assert(heavy.canFly, "still flies")
	eq(heavy.speedLevel, "slow", "slowest with a huge load")
	assert(string.find(heavy.warnings[1] or "", "cargo"), heavy.warnings[1])
end)

test("starter design is valid and flies balanced", function()
	local d = Parts.starterDesign()
	local starterUnlocks = {}
	for _, p in Parts.list do
		if p.starter then
			starterUnlocks[p.id] = true
		end
	end
	local ok, problems = ShipValidate.check(d, starterUnlocks)
	assert(ok, table.concat(problems, "; "))
	local s = ShipStats.compute(d, 0)
	eq(s.speedLevel, "balanced", "starter speed")
	assert(s.powerLevel ~= "over", "starter power")
	assert(s.canFly)
	eq(s.cargoSlots, 30, "starter ship hold is 30")
	eq(s.cargoRows, 6)
	-- a full load of metal makes it slow
	local heavy = ShipStats.compute(d, 9)
	eq(heavy.speedLevel, "slow", "loaded")
end)

test("disconnected part is rejected", function()
	local d = Parts.starterDesign()
	table.insert(d.parts, { id = "hull_t1", x = 3, y = 8, z = 28, r = 0 })
	local ok = ShipValidate.check(d)
	assert(not ok)
end)

test("overlap and bounds", function()
	local d = Parts.starterDesign()
	local ok1 = ShipValidate.canPlace(d, { id = "hull_t1", x = 11, y = 0, z = 14, r = 0 })
	assert(not ok1, "overlap")
	local ok2 = ShipValidate.canPlace(d, { id = "dual_t1", x = 22, y = 0, z = 14, r = 0 })
	assert(not ok2, "out of bounds")
	local ok3, why = ShipValidate.canPlace(d, { id = "hull_t1", x = 11, y = 0, z = 6, r = 0 })
	assert(ok3, why)
end)

test("weapons not on engines", function()
	local d = Parts.starterDesign()
	-- (take the starter gun off so the spot is free)
	for i = #d.parts, 1, -1 do
		if d.parts[i].id == "laser_t1" then
			table.remove(d.parts, i)
		end
	end
	-- on top of the main engine only
	local ok = ShipValidate.canPlace(d, { id = "laser_t1", x = 11, y = 2, z = 22, r = 0 })
	assert(not ok)
	-- on top of the hull is fine
	local ok2, why = ShipValidate.canPlace(d, { id = "laser_t1", x = 11, y = 2, z = 14, r = 0 })
	assert(ok2, why)
end)

test("shields and guns mount on hull sides and armor", function()
	local d = Parts.starterDesign()
	-- (take the starter gun off so the spot is free)
	for i = #d.parts, 1, -1 do
		if d.parts[i].id == "laser_t1" then
			table.remove(d.parts, i)
		end
	end
	local ok, why = ShipValidate.canPlace(d, { id = "laser_t1", x = 13, y = 1, z = 14, r = 0 })
	assert(ok, why)
	table.insert(d.parts, { id = "armor_t1", x = 11, y = 2, z = 14, r = 0 })
	local ok2, why2 = ShipValidate.canPlace(d, { id = "laser_t1", x = 11, y = 3, z = 14, r = 0 })
	assert(ok2, why2)
	local ok3, why3 = ShipValidate.canPlace(d, { id = "shield_s_t1", x = 10, y = 2, z = 14, r = 0 })
	assert(ok3, why3)
	assert(ShipValidate.check(d))
end)

test("part sizes, left/right wings and crew cockpits", function()
	assert(Parts.byId.cargo_s_t1 and Parts.byId.cargo_s_t1.size[1] == 2 and Parts.byId.cargo_s_t1.size[3] == 2, "2x2x2 cargo crate")
	assert(Parts.byId.wing_r and Parts.byId.wing_r.mirror, "right wing is mirrored")
	assert(Parts.byId.wing and not Parts.byId.wing.mirror, "left wing")
	eq(Parts.byId.cockpit_crew_t1.seats, 4, "crew cockpit seats")
	-- any part can be the first one placed
	assert(ShipValidate.canPlace({ parts = {} }, { id = "cargo_big_t1", x = 8, y = 0, z = 9, r = 0 }))
	-- one cockpit only, whatever its size
	local d = Parts.starterDesign()
	assert(not ShipValidate.canPlace(d, { id = "cockpit_crew_t1", x = 3, y = 0, z = 4, r = 0 }))
end)

test("speed is capped by engine tier", function()
	local starter = ShipStats.compute(Parts.starterDesign(), 0)
	print(string.format("  starter: %.0f studs/s (twr %.2f)", starter.maxSpeed, starter.twr))
	assert(starter.maxSpeed <= 55, "starter must feel slow")
	-- an engine-stuffed ship at each tier: cockpit, big reactors, lots of engines
	local results = {}
	for t = 1, 6 do
		local d = { parts = { { id = "cockpit_t" .. t, x = 0, y = 0, z = 0, r = 0 } } }
		for i = 1, 4 do
			table.insert(d.parts, { id = "reactor_big_t" .. t, x = 0, y = 0, z = 0, r = 0 })
		end
		for i = 1, 8 do
			table.insert(d.parts, { id = "quad_t" .. t, x = 0, y = 0, z = 0, r = 0 })
		end
		local st = ShipStats.compute(d, 0)
		results[t] = st.maxSpeed
		print(string.format("  maxed-out T%d: %.0f studs/s", t, st.maxSpeed))
	end
	assert(results[1] <= 55 and results[6] > results[5] and results[5] > results[1], "tiers must matter")
end)

test("no power = too weak to fly", function()
	local d = { parts = { { id = "cockpit_t1", x = 0, y = 0, z = 0, r = 0 }, { id = "single_t1", x = 0, y = 0, z = 4, r = 0 } } }
	local s = ShipStats.compute(d, 0)
	assert(not s.canFly)
end)

test("rotation swaps footprint", function()
	local d = { parts = { { id = "cockpit_t1", x = 0, y = 0, z = 0, r = 0 } } }
	assert(ShipValidate.canPlace(d, { id = "single_t1", x = 2, y = 0, z = 0, r = 1 }))
	assert(not ShipValidate.canPlace(d, { id = "single_t1", x = 16, y = 0, z = 0, r = 1 }), "rotated out of bounds")
end)

test("engine exhaust must stay clear", function()
	local d = Parts.starterDesign()
	-- right behind the main engine (z = 22)
	local ok = ShipValidate.canPlace(d, { id = "hull_t1", x = 8, y = 0, z = 22, r = 0 })
	assert(not ok, "behind engine")
	-- an engine whose exhaust points into the hull
	local ok2 = ShipValidate.canPlace(d, { id = "small_t1", x = 8, y = 0, z = 2, r = 0 })
	assert(not ok2, "engine facing into nose")
	local d2 = Parts.starterDesign()
	table.insert(d2.parts, { id = "hull_t1", x = 8, y = 0, z = 22, r = 0 })
	assert(not ShipValidate.check(d2))
end)

test("cargo grid shapes and stacking", function()
	local hold = CargoGrid.new(1)
	eq(CargoGrid.add(hold, 4, "cogs_1", 45), 45)
	eq(#hold.items, 3, "cogs stack to 20")
	eq(CargoGrid.add(hold, 4, "glass_1", 1), 1)
	-- fill the rest with metal (2x1)
	local added = CargoGrid.add(hold, 4, "metal_1", 100)
	assert(added > 0 and added < 100)
	eq(CargoGrid.findSpot(hold, 4, "glass_1"), nil, "full hold")
	-- safe slot accepts 1x1 only
	local okSafe = CargoGrid.toSafe(hold, 1, 1)
	assert(okSafe)
	local okBig = CargoGrid.toSafe(hold, 1, 1)
	assert(not okBig)
	assert(CargoGrid.mass(hold) > 0)
end)

test("drag and drop move + merge", function()
	local hold = CargoGrid.new(1)
	CargoGrid.add(hold, 4, "metal_1", 1)
	assert(CargoGrid.move(hold, 4, 1, 3, 3, 0), "move to corner")
	eq(hold.items[1].x, 3)
	assert(not CargoGrid.move(hold, 4, 1, 4, 3, 0), "out of bounds")
	assert(CargoGrid.move(hold, 4, 1, 4, 2, 1), "rotated fits")
	CargoGrid.add(hold, 4, "cogs_1", 3)
	CargoGrid.add(hold, 4, "cogs_1", 20) -- tops up to 20 then a new stack of 3
	local second = #hold.items
	local first = hold.items[2]
	first.n = 2
	assert(CargoGrid.move(hold, 4, second, first.x, first.y, 0), "merge")
	eq(first.n, 5)
end)

test("transfer between grids", function()
	local bag = CargoGrid.new(0)
	local ship = CargoGrid.new(1)
	CargoGrid.add(bag, 4, "glass_1", 2)
	assert(CargoGrid.transfer(bag, 1, ship, 6, { x = 3, y = 4, r = 0 }), "exact spot")
	eq(#bag.items, 0)
	eq(ship.items[1].x, 3)
	CargoGrid.add(bag, 4, "cogs_1", 4)
	assert(CargoGrid.transfer(bag, 1, ship, 6, nil), "auto spot")
	eq(#bag.items, 0)
	local full = CargoGrid.new(0)
	CargoGrid.add(full, 1, "metal_1", 99)
	CargoGrid.add(bag, 4, "glass_1", 1)
	assert(not CargoGrid.transfer(bag, 1, full, 1, nil), "no room")
	eq(#bag.items, 1, "stays in bag")
end)

test("repack into smaller hold reports overflow", function()
	local hold = CargoGrid.new(1)
	CargoGrid.add(hold, 6, "glass_1", 40)
	local overflow = CargoGrid.repack(hold, 4)
	assert(#overflow > 0)
end)

test("items config", function()
	eq(#Items.MATERIAL_KEYS, 7)
	assert(Items.byId.metal_3.value > Items.byId.metal_1.value)
	for _, lt in Items.LOOT_TABLES do
		for _, l in lt.list do
			assert(l.id == "blueprint" or l.id == "part" or Items.byId[l.id], l.id)
		end
	end
	eq(Items.byId.bp_copy.name, "Blueprint")
	eq(Items.byId.bp_chip.name, "Data Chip")
	assert(Items.byId.bp_chip.value >= 500 and Items.byId.bp_chip.category ~= "blueprint")
end)

test("every cockpit has a 2x2 front nose socket", function()
	local n = 0
	for _, d in Parts.list do
		if d.type == "cockpit" then
			n += 1
			assert(d.frontSocket and d.frontSocket[1] == 2 and d.frontSocket[2] == 2, d.id .. " has no front socket")
		else
			assert(d.frontSocket == nil, d.id .. " should not have a front socket")
		end
	end
	assert(n == 90, "cockpits: " .. n)
end)

test("ship build cost: starter free, new parts cost tiered materials, only extras paid", function()
	local ShipCost = require(Shared.ShipCost)
	local starter = Parts.starterDesign()
	assert(ShipCost.isFree(ShipCost.designCost(starter)), "starter ship must be free")
	local d = Parts.starterDesign()
	table.insert(d.parts, { id = "single_t3", x = 4, y = 0, z = 20, r = 0 })
	local c = ShipCost.designCost(d)
	assert(c.fuel_2 and c.fuel_2 > 0 and c.hoses_2 and c.cogs_2, "T3 engine costs refined materials: " .. ShipCost.describe(c))
	assert(ShipCost.isFree(ShipCost.designCost(d, d.parts)), "rebuilding the same ship you have out is free")
	local hold = { items = { { id = "fuel_2", n = 10, x = 0, y = 0, r = 0 }, { id = "hoses_2", n = 10, x = 0, y = 0, r = 0 } }, safe = {} }
	local miss = ShipCost.missing(c, { hold })
	assert(miss.cogs_2 and not miss.fuel_2, "should only miss cogs")
	table.insert(hold.items, { id = "cogs_2", n = 10, x = 0, y = 0, r = 0 })
	assert(ShipCost.isFree(ShipCost.missing(c, { hold })), "can afford now")
	ShipCost.pay(c, { hold })
	local left = ShipCost.count({ hold })
	assert(left.fuel_2 == 10 - c.fuel_2, "paid fuel")
	print("  T3 engine costs: " .. ShipCost.describe(c))
end)

test("station modules: build pads, build order, command cap, level gate", function()
	local Station = require(Shared.Config.Station)
	local st = Station.defaultData()
	assert(Station.tier(st, "hangar") == 0, "new players start without a hangar")
	eq(Station.requiredFirst(st), "hangar")
	local choices = Station.padChoices(st, 1)
	local okIds = {}
	for _, c in choices do
		if c.ok then table.insert(okIds, c.id) end
	end
	assert(#okIds == 1 and okIds[1] == "hangar", "only the hangar can be built first")
	local ok0, _, why0 = Station.nextStep(st, "hangar", 1)
	assert(not ok0 and why0:find("pad"), "pad modules are built from a build pad")
	table.insert(st.modules, { id = "hangar", tier = 1, design = 1, snap = 4 })
	eq(Station.requiredFirst(st), "storage")
	table.insert(st.modules, { id = "storage", tier = 1, design = 1, snap = 1 })
	eq(Station.requiredFirst(st), nil)
	local ok, cost = Station.nextStep(st, "workshop", 1, true)
	assert(ok and cost == 600, "workshop buildable for 600")
	table.insert(st.modules, { id = "workshop", tier = 1, design = 1, snap = Station.freeSnap(st) })
	eq(Station.onPad(st, 2).id, "workshop")
	local ok2, _, why2 = Station.nextStep(st, "workshop", 1)
	assert(not ok2 and why2:find("Command"), "workshop tier 2 needs command tier 2")
	local ok3, _, why3 = Station.nextStep(st, "command", 1)
	assert(not ok3 and why3:find("level"), "command tier 2 needs a level")
	assert(Station.nextStep(st, "command", 10), "command tier 2 ok at level 10")
	local ok4, _, why4 = Station.nextStep(st, "defense", 1)
	assert(ok4, "defense needs no pad: " .. tostring(why4))
	-- older saves: hangar onto pad 1, side modules onto pads near their old spots
	local old = { modules = { { id = "hangar", tier = 1, design = 1, snap = 0 }, { id = "storage", tier = 1, design = 1, snap = 1 }, { id = "farm", tier = 1, design = 1, snap = 2 } } }
	Station.migrate(old)
	assert(Station.tier(old, "command") == 1, "old saves get a command center")
	eq(Station.module(old, "hangar").snap, 1)
	eq(Station.module(old, "storage").snap, 2)
	eq(Station.module(old, "farm").snap, 4)
end)

test("market: 3 different offers, same within a 2h window, change after", function()
	local Market = require(Shared.Market)
	local a = Market.offers(1000000)
	local b = Market.offers(1000000 + 60)
	assert(#a == 3 and a[1] ~= a[2] and a[2] ~= a[3], "3 different offers")
	assert(a[1] == b[1] and a[3] == b[3], "same offers in the same window")
	local changed = false
	for k = 1, 5 do
		local c = Market.offers(1000000 + Market.PERIOD * k)
		if c[1] ~= a[1] or c[2] ~= a[2] then changed = true end
	end
	assert(changed, "offers reroll")
	assert(Market.price(a[1]) > 0, "priced in crystals")
	print("  market now: " .. table.concat(a, ", "))
end)

print(string.format("%d passed, %d failed", passed, failed))
if failed > 0 then
	error("tests failed")
end
