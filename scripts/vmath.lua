-- Small vector / orientation helpers.
--
-- Factorio orientations are a real in [0, 1): 0 = north, 0.25 = east, 0.5 = south,
-- 0.75 = west. The map's Y axis grows southwards, which is why `forward` negates
-- the cosine.

local vmath = {}

local TAU = 2 * math.pi
local sin, cos, sqrt, abs = math.sin, math.cos, math.sqrt, math.abs

-- Lua 5.2 (what Factorio embeds) still has math.atan2; guard anyway.
local atan2 = math.atan2 or math.atan

vmath.TAU = TAU
vmath.atan2 = atan2

--- Unit vector the entity is facing.
function vmath.forward(orientation)
  local a = orientation * TAU
  return sin(a), -cos(a)
end

--- Unit vector 90 degrees clockwise of `forward` (the vehicle's right-hand side).
function vmath.right(orientation)
  local a = orientation * TAU
  return cos(a), sin(a)
end

--- Shortest signed difference `a - b`, in (-0.5, 0.5].
function vmath.diff(a, b)
  local d = (a - b) % 1
  if d > 0.5 then d = d - 1 end
  return d
end

function vmath.clamp(v, lo, hi)
  if v < lo then return lo end
  if v > hi then return hi end
  return v
end

function vmath.sign(v)
  if v > 0 then return 1 elseif v < 0 then return -1 else return 0 end
end

function vmath.len(x, y)
  return sqrt(x * x + y * y)
end

vmath.abs = abs

return vmath
