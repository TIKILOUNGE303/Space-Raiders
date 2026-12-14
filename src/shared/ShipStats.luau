--!strict
-- Turns a ship design into simple stats. The math (thrust-to-weight, power budget)
-- stays hidden: the UI only shows bars, colors, stars and plain warnings.
local Config = script.Parent:WaitForChild("Config")
local Parts = require(Config:WaitForChild("Parts"))
local Game = require(Config:WaitForChild("Game"))

local ShipStats = {}

export type Stats = {
	mass: number,
	thrust: number,
	twr: number,
	powerSupply: number,
	powerDraw: number,
	powerEff: number, -- 1 = fully powered, lower = engines starved
	health: number,
	shield: number,
	damage: number,
	cargoSlots: number,
	cargoRows: number,
	maxSpeed: number,
	speedCap: number, -- top speed allowed by engine tier
	engineTier: number,
	accel: number,
	turnRate: number,
	handling: number, -- turn/agility multiplier (separate from top speed)
	handlingLevel: string, -- "heavy" | "steady" | "nimble"
	handlingFill: number,
	speedLevel: string, -- "none" | "slow" | "balanced" | "fast"
	speedFill: number, -- 0..1 bar fill
	powerLevel: string, -- "ok" | "tight" | "over" | "none"
	powerFill: number,
	stars: number, -- 1..5
	partCount: number,
	canFly: boolean,
	warnings: { string },
}

local F = Game.Flight

function ShipStats.compute(design: any, cargoMass: number?): Stats
	local mass, thrust, supply, draw = 0, 0, 0, 0
	local health, shield, damage, extraCargo = 0, 0, 0, 0
	local gunList: { number } = {}
	local count = 0
	local shieldList: { number } = {}
	local hasCockpit, hasEngine = false, false
	local tierThrust = 0 -- sum of engine thrust x tier
	local tierThrust2 = 0 -- sum of engine thrust x tier x tier (better engines weigh more)

	for _, p in design.parts do
		local def = Parts.byId[p.id]
		if def then
			count += 1
			mass += def.mass
			thrust += def.thrust
			health += def.health
			if def.shield > 0 then
				table.insert(shieldList, def.shield)
			end
			if def.damage > 0 then
				table.insert(gunList, def.damage)
			end
			extraCargo += def.cargo
			if def.power > 0 then
				supply += def.power
			else
				draw += -def.power
			end
			if def.type == "cockpit" then
				hasCockpit = true
			elseif def.type == "engine" then
				hasEngine = true
				tierThrust += def.thrust * def.tier
				tierThrust2 += def.thrust * def.tier * def.tier
			end
		end
	end

	mass += cargoMass or 0
	local powerEff = 1
	if draw > 0 then
		powerEff = math.min(1, supply / draw)
	end
	local effThrust = thrust * powerEff
	local twr = if mass > 0 then effThrust / mass else 0
	-- Cargo can make a ship slow, but never grounds a ship that flies empty (Ryan's live test:
	-- a full hold said "too heavy" while the builder showed yellow). It drops to the slowest speed.
	local cargoHeavy = false
	local emptyMass = mass - (cargoMass or 0)
	if twr < F.minTWR and (cargoMass or 0) > 0 and emptyMass > 0 and effThrust / emptyMass >= F.minTWR then
		twr = F.minTWR
		cargoHeavy = true
	end

	-- Top speed slides smoothly (Ryan, Dec 12): no hard jumps at tier lines.
	--   engine level: a thrust-weighted mix of your engine tiers where better engines count
	--   extra (tier x thrust), so one T2 engine among T1s already lifts the ceiling;
	--   the ceiling blends between the tier caps (T1.5 sits between the T1 and T2 caps);
	--   thrust vs weight then sets how close to that ceiling you get (45% at TWR 1, full at 3.2).
	local engineTier = if tierThrust > 0 then math.clamp(tierThrust2 / tierThrust, 1, 6) else 1
	local caps = F.speedCapByTier
	local lo = math.floor(engineTier)
	local hi = math.min(lo + 1, #caps)
	local speedCap = caps[lo] + (caps[hi] - caps[lo]) * (engineTier - lo)

	local maxSpeed = 0
	if twr >= F.minTWR then
		local share = math.clamp(F.speedAtMinTWR + F.speedSharePerTWR * (twr - F.minTWR), F.speedAtMinTWR, 1)
		maxSpeed = math.min(F.maxSpeed, speedCap * share)
	end

	local speedLevel = "none"
	if twr >= F.fastTWR then
		speedLevel = "fast"
	elseif twr >= F.slowTWR then
		speedLevel = "balanced"
	elseif twr >= F.minTWR then
		speedLevel = "slow"
	end

	local powerLevel = "none"
	local powerFill = 0
	if supply > 0 or draw > 0 then
		local ratio = if supply > 0 then draw / supply else math.huge
		powerFill = math.clamp(ratio, 0, 1)
		if ratio > 1 then
			powerLevel = "over"
		elseif ratio > 0.85 then
			powerLevel = "tight"
		else
			powerLevel = "ok"
		end
	end

	local warnings = {}
	if not hasCockpit then
		table.insert(warnings, "Add a cockpit.")
	end
	if not hasEngine then
		table.insert(warnings, "Add an engine.")
	elseif speedLevel == "none" then
		table.insert(warnings, "Too heavy to fly! Add engines or remove parts.")
	elseif cargoHeavy then
		table.insert(warnings, "Your cargo is very heavy: the ship flies at its slowest. Unload at your storage.")
	elseif speedLevel == "slow" then
		table.insert(warnings, "Heavy ship: it will fly slowly.")
	end
	if hasEngine and twr >= F.minTWR + (1 - F.speedAtMinTWR) / F.speedSharePerTWR and engineTier < 6 then
		table.insert(warnings, "Top speed limited by your engines. Higher-tier engines fly faster.")
	end
	if draw > 0 and supply == 0 then
		table.insert(warnings, "No power! Add a reactor.")
	elseif powerLevel == "over" then
		table.insert(warnings, "Not enough power: engines run weak. Add a reactor.")
	end

	-- Stars: a friendly overall score from speed, toughness and power health.
	local speedScore = math.clamp((twr - 1) / 2.5, 0, 1)
	local toughScore = math.clamp(health / 2000, 0, 1)
	local powerScore = if powerLevel == "over" then 0 elseif powerLevel == "tight" then 0.6 else 1
	local stars = math.clamp(math.floor(1 + speedScore * 2.2 + toughScore * 1.2 + powerScore * 0.6 + 0.5), 1, 5)
	if speedLevel == "none" then
		stars = 1
	end

	local cargoSlots = Game.Progress.cargoWidth * Game.Progress.cargoBaseRows + extraCargo
	-- Handling is its own stat, apart from top speed (Ryan, Dec 13): small ships are nimble,
	-- big ones turn slowly; wings help; a ship barely able to lift is sluggish.
	local cells = 0
	local wings = 0
	for _, p in design.parts do
		local def = Parts.byId[p.id]
		if def then
			cells += def.size[1] * def.size[2] * def.size[3]
			if def.type == "structure" and string.find(def.kind, "wing") then
				wings += 1
			end
		end
	end
	local H = F.handling
	local sizeMul = math.clamp(H.smallMul - (cells - H.smallCells) / (H.bigCells - H.smallCells) * (H.smallMul - H.bigMul), H.bigMul, H.smallMul)
	local wingMul = 1 + math.min(wings * H.perWing, H.maxWing)
	local twrMul = math.clamp(0.75 + twr * 0.1, 0.8, 1.1)
	local handling = math.clamp(sizeMul * wingMul * twrMul, H.min, H.max)
	local turnMul = handling
	local handlingLevel = if handling < 0.9 then "heavy" elseif handling < 1.1 then "steady" else "nimble"
	local handlingFill = math.clamp((handling - H.min) / (H.max - H.min), 0, 1)

	-- shields stack with less each time (Ryan): strongest counts fully, then +50%, +25%... so
	-- 2 = 1.5x, 3 = 1.75x, capped at 2x with 6; more than 6 add nothing
	table.sort(shieldList, function(x, y)
		return x > y
	end)
	for i, v in shieldList do
		shield += v * (Game.ShieldStack[i] or 0)
	end
	shield = math.floor(shield)
	-- guns stack with less each time too (Game.GunStack)
	table.sort(gunList, function(x, y)
		return x > y
	end)
	for i, v in gunList do
		damage += v * (Game.GunStack[i] or 0)
	end
	damage = math.floor(damage + 0.5)
	return {
		mass = mass,
		thrust = thrust,
		twr = twr,
		powerSupply = supply,
		powerDraw = draw,
		powerEff = powerEff,
		health = health,
		shield = shield,
		damage = damage,
		cargoSlots = cargoSlots,
		cargoRows = math.ceil(cargoSlots / Game.Progress.cargoWidth),
		maxSpeed = maxSpeed,
		speedCap = speedCap,
		engineTier = engineTier,
		accel = math.max(20, maxSpeed * 0.9) * (0.7 + 0.3 * handling), -- nimble ships also speed up a bit quicker
		handling = handling,
		handlingLevel = handlingLevel,
		handlingFill = handlingFill,
		turnRate = F.baseTurn * turnMul,
		speedLevel = speedLevel,
		speedFill = math.clamp(maxSpeed / F.maxSpeed, 0, 1),
		powerLevel = powerLevel,
		powerFill = powerFill,
		stars = stars,
		partCount = count,
		canFly = hasCockpit and hasEngine and speedLevel ~= "none",
		warnings = warnings,
	}
end

return ShipStats
