-- Fallback vehicle.
--
-- Only loaded when the vanilla car is absent (see data.lua). The drift model works
-- perfectly well on the ordinary car, so adding a second vehicle beside it would be
-- clutter; this exists purely so that a mod set which has deleted the car still has
-- something to drift.
--
-- It is derived from whatever car-type prototype is available rather than shipping
-- graphics, and its recipe is copied from that donor so the ingredients are
-- guaranteed to exist in whatever mod set we have landed in.

local NAME = "fkd-drift-car"

local BODY_TINT = {r = 0.86, g = 0.24, b = 0.16, a = 1.0}
local ICON_TINT = {r = 1.0, g = 0.55, b = 0.48, a = 1.0}

--------------------------------------------------------------------------------
-- Pick a donor
--------------------------------------------------------------------------------

local function first_car()
  local names = {}
  for name in pairs(data.raw.car or {}) do names[#names + 1] = name end
  if #names == 0 then return nil end
  -- Sorted so the choice is stable rather than at the mercy of hash order.
  table.sort(names)
  return data.raw.car[names[1]]
end

--- The item that places `entity`, looked up across both item types a vehicle uses.
local function placing_item(entity)
  for _, item_type in ipairs({"item-with-entity-data", "item"}) do
    for _, item in pairs(data.raw[item_type] or {}) do
      if item.place_result == entity.name then return item, item_type end
    end
  end
  return nil
end

local donor = first_car()
if not donor then
  log("Factokyo Drift: no car prototype to derive a fallback vehicle from, skipping.")
  return
end

local donor_item, donor_item_type = placing_item(donor)
if not donor_item then
  log("Factokyo Drift: " .. donor.name .. " has no placing item, skipping the fallback vehicle.")
  return
end

--------------------------------------------------------------------------------
-- Entity
--------------------------------------------------------------------------------

local entity = table.deepcopy(donor)

entity.name = NAME
entity.minable = {mining_time = 0.4, result = NAME}
entity.localised_name = {"entity-name." .. NAME}
entity.localised_description = nil

-- No mounted weapon, so the handbrake never competes with a gun.
entity.guns = nil
entity.turret_animation = nil
entity.turret_rotation_speed = nil
entity.turret_return_timeout = nil

-- Lighter and more eager than the donor, and without the axis snapping, which the
-- drift model overrides every tick anyway. The weight is capped as well as scaled,
-- because the donor might be something like a tank at twenty tonnes.
entity.weight = math.min(math.max(50, (donor.weight or 700) * 0.6), 700)
entity.rotation_speed = math.max(donor.rotation_speed or 0, 0.015)
entity.rotation_snap_angle = 0
entity.terrain_friction_modifier = 0.55
-- Car-style steering regardless of the donor: tank driving is a different control
-- scheme and the drift model is not built for it.
entity.tank_driving = false

if entity.animation and entity.animation.layers then
  for _, layer in pairs(entity.animation.layers) do
    if layer.apply_runtime_tint then
      layer.apply_runtime_tint = false
      layer.tint = BODY_TINT
    end
  end
end

--------------------------------------------------------------------------------
-- Item
--------------------------------------------------------------------------------

local item = table.deepcopy(donor_item)

item.type = donor_item_type
item.name = NAME
item.place_result = NAME
item.localised_name = {"item-name." .. NAME}
item.localised_description = {"item-description." .. NAME}
item.order = (donor_item.order or "") .. "-b[drift-car]"

-- Retint whatever icon the donor used so the two read as different vehicles.
if item.icons then
  item.icons = table.deepcopy(item.icons)
  for _, layer in ipairs(item.icons) do layer.tint = ICON_TINT end
elseif item.icon then
  item.icons = {{icon = item.icon, icon_size = item.icon_size or 64, tint = ICON_TINT}}
  item.icon = nil
  item.icon_size = nil
end

data:extend{entity, item}

--------------------------------------------------------------------------------
-- Recipe
--------------------------------------------------------------------------------

local donor_recipe = data.raw.recipe and data.raw.recipe[donor_item.name]

local recipe
if donor_recipe then
  recipe = table.deepcopy(donor_recipe)
  recipe.name = NAME
  recipe.localised_name = {"item-name." .. NAME}
  recipe.results = {{type = "item", name = NAME, amount = 1}}
  recipe.main_product = nil
  recipe.icon = nil
  recipe.icons = nil
  recipe.enabled = false
else
  recipe =
  {
    type = "recipe",
    name = NAME,
    enabled = true,
    energy_required = 4,
    ingredients = {},
    results = {{type = "item", name = NAME, amount = 1}}
  }
end

data:extend{recipe}

--------------------------------------------------------------------------------
-- Unlock
--------------------------------------------------------------------------------

-- Ride along with whatever technology unlocked the donor, so the fallback appears at
-- the same point in the tree. Failing that, make it available from the start rather
-- than silently unobtainable.
local unlocked_by = nil
if donor_recipe then
  -- Sorted, so which technology we pick cannot depend on hash order.
  local technologies = {}
  for name in pairs(data.raw.technology or {}) do technologies[#technologies + 1] = name end
  table.sort(technologies)

  for _, name in ipairs(technologies) do
    local technology = data.raw.technology[name]
    for _, effect in pairs(technology.effects or {}) do
      if effect.type == "unlock-recipe" and effect.recipe == donor_recipe.name then
        unlocked_by = technology
        break
      end
    end
    if unlocked_by then break end
  end
end

if unlocked_by then
  table.insert(unlocked_by.effects, {type = "unlock-recipe", recipe = NAME})
else
  recipe.enabled = true
end
