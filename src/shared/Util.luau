--!strict
local Paints = require(script.Parent:WaitForChild("Config"):WaitForChild("Paints"))

local Util = {}

-- A paint's color. Special paints ("fx:tiger") give their plain base color here; PaintFx
-- draws the real style on top.
function Util.color(hex: string?, fallback: string?): Color3
	if hex and Paints.isSpecial(hex) then
		hex = Paints.baseHex(hex)
	end
	local ok, c = pcall(Color3.fromHex, hex or fallback or "#FFFFFF")
	if ok then
		return c
	end
	return Color3.fromHex(fallback or "#FFFFFF")
end

function Util.deepCopy<T>(t: T): T
	if type(t) ~= "table" then
		return t
	end
	local out = {}
	for k, v in t :: any do
		out[k] = Util.deepCopy(v)
	end
	return out :: any
end

function Util.formatNumber(n: number): string
	local s = tostring(math.floor(n))
	local formatted = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	if formatted:sub(1, 1) == "," then
		formatted = formatted:sub(2)
	end
	return formatted
end

return Util
