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
	local count = 0
	local hasCockpit, hasEngine = false, false
	local tierThrust = 0 -- sum of engine thrust x tier, for the speed cap

	for _, p in design.parts do
		local def = Parts.byId[p.id]
		if def then
			count += 1
			mass += def.mass
			thrust += def.thrust
			health += def.health
			shield += def.shield
			damage += def.damage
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

	-- speed cap from engine tier (blends between tiers, e.g. half T1 + half T3 engines ~ T2)
	local engineTier = if thrust > 0 then math.clamp(tierThrust / thrust, 1, 6) else 1
	local caps = F.speedCapByTier
	local lo = math.floor(engineTier)
	local hi = math.min(lo + 1, #caps)
	local speedCap = caps[lo] + (caps[hi] - caps[lo]) * (engineTier - lo)

	local maxSpeed = 0
	if twr >= F.minTWR then
		maxSpeed = math.min(F.maxSpeed, speedCap, F.baseSpeed + F.speedPerTWR * (twr - F.minTWR))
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
	if hasEngine and twr >= F.minTWR and F.baseSpeed + F.speedPerTWR * (twr - F.minTWR) > speedCap + 1 then
		table.insert(warnings, string.format("Top speed limited by T%d engines. Higher-tier engines fly faster.", math.floor(engineTier)))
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
	local turnMul = math.clamp(twr / 2, 0.6, 1.4)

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
		accel = math.max(20, maxSpeed * 0.9),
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
