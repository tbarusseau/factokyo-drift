-- Manual fuel handling.
--
-- In absolute (WASD) steering only some of the eight directions map to Factorio's
-- own "accelerating" riding state, so for the rest the mod supplies thrust itself.
-- Whenever it does, it also pays for it out of the vehicle's burner, so a WASD
-- driver burns the same fuel a stick driver would.

local fuel = {}

--- Acceleration multiplier of an ItemIDAndQualityIDPair as read from a burner.
local function accel_multiplier(burning)
  if not burning then return 1.0 end

  local proto = burning.name
  if type(proto) == "string" then proto = prototypes.item[proto] end
  if not proto then return 1.0 end

  local multiplier = proto.fuel_acceleration_multiplier or 1.0
  local bonus = proto.fuel_acceleration_multiplier_quality_bonus
  local quality = burning.quality
  if bonus and bonus ~= 0 and quality then
    multiplier = multiplier + bonus * (quality.level or 0)
  end
  return multiplier
end

fuel.accel_multiplier = accel_multiplier

--- Light the first burnable stack in the burner's fuel inventory.
--- @return boolean success
local function light_next_item(burner)
  local inv = burner.inventory
  if not (inv and inv.valid) then return false end

  for i = 1, #inv do
    local stack = inv[i]
    if stack.valid_for_read and (stack.prototype.fuel_value or 0) > 0 then
      local name, quality = stack.name, stack.quality
      -- Setting a stack's count to 0 is rejected by the API; clear it instead.
      if stack.count > 1 then
        stack.count = stack.count - 1
      else
        stack.clear()
      end
      -- Writing currently_burning refills remaining_burning_fuel for us.
      burner.currently_burning = {name = name, quality = quality}
      return true
    end
  end
  return false
end

--- Draw `joules` from the vehicle.
--- @return boolean powered  false when the tank is dry
--- @return number multiplier acceleration multiplier of the fuel being burnt
function fuel.draw(car, joules)
  local burner = car.burner
  -- Void energy source (or something exotic): nothing to pay.
  if not burner then return true, 1.0 end

  if joules <= 0 then return true, accel_multiplier(burner.currently_burning) end

  if burner.currently_burning and burner.remaining_burning_fuel >= joules then
    local multiplier = accel_multiplier(burner.currently_burning)
    burner.remaining_burning_fuel = burner.remaining_burning_fuel - joules
    return true, multiplier
  end

  if light_next_item(burner) then
    local multiplier = accel_multiplier(burner.currently_burning)
    burner.remaining_burning_fuel = math.max(0, burner.remaining_burning_fuel - joules)
    return true, multiplier
  end

  -- Nothing to light: burn off whatever is still in the chamber, then run dry.
  if burner.currently_burning and burner.remaining_burning_fuel > 0 then
    local multiplier = accel_multiplier(burner.currently_burning)
    burner.remaining_burning_fuel = 0
    return true, multiplier
  end

  return false, 1.0
end

return fuel
