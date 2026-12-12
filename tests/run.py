#!/usr/bin/env python3
"""Runs the pure shared modules (configs, ship stats, validation, cargo grid) outside
Roblox with the standalone `luau` CLI. Usage: python3 tests/run.py [path/to/luau]"""
import os, subprocess, sys, tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SHARED = os.path.join(ROOT, "src", "shared")
PURE = ["Config/Tiers", "Config/Game", "Config/Parts", "Config/Items", "Config/Station",
        "GridMath", "ShipStats", "ShipValidate", "CargoGrid", "ShipCost", "Market"]

out = ["local __mods, __cache = {}, {}",
       "local function __node(path)",
       "  local n = { __path = path }",
       "  return setmetatable(n, { __index = function(t, k)",
       "    if k == 'WaitForChild' or k == 'FindFirstChild' then return function(self, c) return __node(self.__path == '' and c or self.__path .. '/' .. c) end end",
       "    if k == 'Parent' then local p = string.match(t.__path, '^(.*)/[^/]*$') or ''; return __node(p) end",
       "    return __node(t.__path == '' and k or t.__path .. '/' .. k) end })",
       "end",
       "local function __require(node)",
       "  local p = node.__path",
       "  if __cache[p] == nil then assert(__mods[p], 'no module ' .. p); __cache[p] = __mods[p](__node(p)) end",
       "  return __cache[p]",
       "end"]
for m in PURE:
    src = open(os.path.join(SHARED, m + ".luau")).read().replace("--!strict", "")
    out.append(f"__mods['{m}'] = function(script)\nlocal require = __require\n{src}\nend")
out.append("local Shared = __node('')")
out.append("local require = __require")
out.append(open(os.path.join(ROOT, "tests", "spec.luau")).read())

luau = sys.argv[1] if len(sys.argv) > 1 else "luau"
with tempfile.NamedTemporaryFile("w", suffix=".luau", delete=False) as f:
    f.write("\n".join(out))
r = subprocess.run([luau, f.name])
sys.exit(r.returncode)
