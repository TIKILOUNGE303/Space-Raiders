--!strict
-- Pure helpers for the ship build grid (no Roblox APIs, so they run in tests too).
local GridMath = {}

-- Size of a part on the grid after yaw rotation r (0..3). Odd r swaps x and z.
function GridMath.rotatedSize(size: { number }, r: number): (number, number, number)
	if r % 2 == 1 then
		return size[3], size[2], size[1]
	end
	return size[1], size[2], size[3]
end

function GridMath.key(x: number, y: number, z: number): number
	return x + y * 64 + z * 4096
end

-- Calls fn(x, y, z) for every cell a placed part covers.
function GridMath.eachCell(size: { number }, p: { x: number, y: number, z: number, r: number }, fn: (number, number, number) -> ())
	local sx, sy, sz = GridMath.rotatedSize(size, p.r)
	for dx = 0, sx - 1 do
		for dy = 0, sy - 1 do
			for dz = 0, sz - 1 do
				fn(p.x + dx, p.y + dy, p.z + dz)
			end
		end
	end
end

function GridMath.inBounds(size: { number }, p: { x: number, y: number, z: number, r: number }, grid: { x: number, y: number, z: number }): boolean
	local sx, sy, sz = GridMath.rotatedSize(size, p.r)
	return p.x >= 0 and p.y >= 0 and p.z >= 0 and p.x + sx <= grid.x and p.y + sy <= grid.y and p.z + sz <= grid.z
end

-- Direction a part's back (+Z) faces after yaw rotation r. Engines exhaust this way.
GridMath.BACK = { [0] = { 0, 0, 1 }, [1] = { 1, 0, 0 }, [2] = { 0, 0, -1 }, [3] = { -1, 0, 0 } }

-- Cells directly behind an engine that must stay empty (the exhaust).
function GridMath.exhaustCells(size: { number }, p: { x: number, y: number, z: number, r: number }): { { number } }
	local own: { [number]: boolean } = {}
	GridMath.eachCell(size, p, function(x, y, z)
		own[GridMath.key(x, y, z)] = true
	end)
	local d = GridMath.BACK[p.r % 4]
	local out = {}
	GridMath.eachCell(size, p, function(x, y, z)
		local nx, ny, nz = x + d[1], y + d[2], z + d[3]
		if not own[GridMath.key(nx, ny, nz)] then
			table.insert(out, { nx, ny, nz })
		end
	end)
	return out
end

GridMath.NEIGHBORS = {
	{ 1, 0, 0 },
	{ -1, 0, 0 },
	{ 0, 1, 0 },
	{ 0, -1, 0 },
	{ 0, 0, 1 },
	{ 0, 0, -1 },
}

return GridMath
