-- Effect prototypes: tyre smoke and the screech.
--
-- Both reuse base-game assets, so the mod ships no graphics or audio of its own.
-- The animation block mirrors base's `smoke_animations.trivial_smoke` (see
-- base/prototypes/entity/smoke-animations.lua) because that helper is not
-- available to mods.

local smoke_animation =
{
  filename = "__base__/graphics/entity/smoke/smoke.png",
  priority = "high",
  width = 152,
  height = 120,
  line_length = 5,
  frame_count = 60,
  shift = {-0.53125, -0.4375},
  animation_speed = 0.25,
  flags = {"smoke"}
}

data:extend
{
  {
    type = "trivial-smoke",
    name = "fkd-tyre-smoke",
    -- Warm grey: dust and rubber rather than exhaust.
    color = {r = 0.62, g = 0.58, b = 0.54, a = 0.42},
    duration = 70,
    fade_in_duration = 4,
    fade_away_duration = 60,
    spread_duration = 70,
    start_scale = 0.12,
    end_scale = 0.62,
    cyclic = true,
    affected_by_wind = true,
    -- Sits under the vehicle rather than in front of it.
    render_layer = "lower-object-above-shadow",
    animation = smoke_animation
  },

  {
    type = "sound",
    name = "fkd-tyre-screech",
    filename = "__base__/sound/car-breaks.ogg",
    volume = 0.55,
    audible_distance_modifier = 0.9
  }
}
