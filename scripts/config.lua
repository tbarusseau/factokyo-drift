-- Setting access, cached between changes.
--
-- on_tick reads a dozen values per vehicle per tick; going through the settings
-- tables that often is wasteful, so everything is folded into a plain Lua table
-- once and rebuilt when a runtime setting changes.

local config = {}

-- 1 tile/tick == 60 tiles/s == 216 km/h in Factorio's own display units.
config.KMH_PER_TILE_TICK = 216

local global_cache = nil
local player_cache = {}

function config.invalidate()
  global_cache = nil
  player_cache = {}
end

function config.invalidate_player(player_index)
  player_cache[player_index] = nil
end

function config.get()
  if global_cache then return global_cache end

  local s = settings.global
  local grip = s["fkd-grip"].value

  local top_speed = s["fkd-top-speed"].value
  local speed_cap = (top_speed > 0)
    and (top_speed / config.KMH_PER_TILE_TICK)
    or math.huge

  global_cache =
  {
    affected          = s["fkd-affected-vehicles"].value,

    speed_cap         = speed_cap,

    grip_normal       = grip,
    -- Drifting must never be grippier than not drifting.
    grip_drift        = math.min(s["fkd-drift-grip"].value, grip),
    turn_rate         = 0.0135 * s["fkd-turn-rate"].value,
    drift_turn_bonus  = s["fkd-drift-turn-bonus"].value,
    -- Multiplier on a ~0.09 orientation/tick pull towards the direction of travel.
    self_align        = 0.09 * s["fkd-self-align"].value,
    grip_recovery     = s["fkd-grip-recovery"].value,
    drift_drag        = s["fkd-drift-drag"].value,
    max_slide         = s["fkd-max-slide"].value,
    -- degrees -> orientation units
    slip_limit        = math.max(0.02, s["fkd-drift-angle"].value / 360),

    handbrake_window  = s["fkd-handbrake-window"].value,
    min_drift_speed   = s["fkd-min-drift-speed"].value / config.KMH_PER_TILE_TICK,
    handbrake_drag    = s["fkd-handbrake-braking"].value,
    brake_drift       = s["fkd-brake-drift"].value,

    -- km/h per second -> tiles/tick^2
    wasd_accel        = s["fkd-wasd-accel"].value / config.KMH_PER_TILE_TICK / 60,

    slide_collision   = s["fkd-slide-collision"].value,
    marks             = s["fkd-marks"].value,
    mark_lifetime     = s["fkd-mark-lifetime"].value,
    smoke             = s["fkd-smoke"].value,
    sound             = s["fkd-sound"].value,

    ------------------------------------------------------------------------
    -- Not exposed as settings: model constants that only matter for feel.
    ------------------------------------------------------------------------

    -- Speed at which steering authority reaches full strength (tiles/tick).
    turn_full_speed   = 0.085,
    -- Slip angle (orientation units) above which a slide counts as a drift. Sits
    -- above the slip a hard corner produces on grip, and well below the drift
    -- equilibrium, so "holding a drift" is unambiguous.
    slip_sustain      = 0.05,
    -- Traction-loss decay per tick while the driver is holding the slide.
    sustain_decay     = 0.006,
    -- Speed lost per tick per unit of sideways velocity (tyre scrub).
    slip_drag         = 0.015,
    -- Self-centring that survives a full slide, as a fraction of the gripping
    -- value. Without it a drift has no equilibrium and simply spins.
    drift_align_floor = 0.2,
    -- Steering authority left once the slide is at the maximum drift angle.
    authority_floor   = 0.12,
    -- How hard the tyres bite back past the maximum drift angle. Without this a
    -- braked slide keeps losing forward speed until it is travelling sideways.
    slip_ceiling_gain = 3.0,
    -- Angle from the requested heading that triggers a flick in absolute mode.
    flick_angle       = 0.25,
    -- In absolute mode, turn around rather than reverse above this speed.
    reverse_speed     = 0.12,
    -- Proportional gain of the absolute-mode heading controller.
    steer_gain        = 10.0,
    -- Minimum steering authority in absolute mode, so a stopped car can turn round.
    pivot_authority   = 0.35,
    -- Assumed top speed until the engine shows us a faster one (tiles/tick).
    fallback_top_speed = 0.45
  }

  return global_cache
end

function config.player(player)
  local index = player.index
  local cached = player_cache[index]
  if cached then return cached end

  local s = settings.get_player_settings(player)
  cached =
  {
    steering_mode   = s["fkd-steering-mode"].value,
    handbrake_input = s["fkd-handbrake-input"].value,
    hud             = s["fkd-hud"].value
  }
  player_cache[index] = cached
  return cached
end

--- Should this entity be driven by the drift model?
function config.affects(entity)
  if not (entity and entity.valid) or entity.type ~= "car" then return false end

  if config.get().affected == "all-cars" then return true end
  -- The fallback vehicle only exists when the vanilla car does not, so accepting
  -- both by name covers either mod set.
  return entity.name == "car" or entity.name == "fkd-drift-car"
end

return config
