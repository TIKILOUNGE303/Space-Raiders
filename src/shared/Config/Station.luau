--!strict
-- Station modules. Each module has 5 tiers and several designs (looks) grouped in themes.
-- The first playable builds the hangar and storage bay; the rest are defined for later.
local Station = {}

Station.MODULES = {
	hangar = { name = "Hangar", designs = 1, maxTier = 5, cost = { 0, 2000, 8000, 30000, 100000 } },
	storage = { name = "Storage Bay", designs = 2, maxTier = 5, cost = { 0, 1500, 6000, 25000, 90000 } },
	farm = { name = "Farm", designs = 1, maxTier = 5, cost = { 800, 3000, 12000, 40000, 120000 }, grid = { { 4, 4 }, { 6, 4 }, { 6, 6 }, { 8, 6 }, { 8, 8 } } },
	defense = { name = "Defense", designs = 1, maxTier = 5, cost = { 1000, 4000, 15000, 50000, 150000 } },
	workshop = { name = "Workshop", designs = 1, maxTier = 5, cost = { 600, 2500, 10000, 35000, 110000 } },
	command = { name = "Command Center", designs = 1, maxTier = 5, cost = { 0, 5000, 20000, 60000, 200000 } }, -- caps other modules
}

-- Snap points around the core deck where side modules can be placed (angle in degrees,
-- 0 = toward the hangar pad). The hangar always sits on the "front" point.
Station.SNAPS = { 90, 180, 270 }

-- Paint presets. Basic colors are free; rarer paints will come from loot later.
Station.PAINTS = {
	main = { "#2E3A48", "#4A4F57", "#1F2A44", "#5B3A2E", "#2F4A3A", "#E3E8EE" },
	accent = { "#E8EEF5", "#FF8A3D", "#FFC233", "#3DA8FF", "#FF4D6D", "#7CFF4F" },
	light = { "#3DE0FF", "#FF3BD5", "#7CFF4F", "#FFC233", "#FF3B3B", "#F2F4F8" },
}

function Station.defaultData()
	return {
		theme = "SM",
		main = "#2E3A48",
		accent = "#E8EEF5",
		light = "#3DE0FF",
		modules = {
			{ id = "hangar", tier = 1, design = 1, snap = 0 },
			{ id = "storage", tier = 1, design = 1, snap = 1 },
		},
	}
end

return Station
