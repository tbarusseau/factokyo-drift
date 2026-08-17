-- Tyre marks, smoke and screech.

local vmath = require("scripts.vmath")
local config = require("scripts.config")

local effects = {}

-- Rear axle, in vehicle-local tiles: negative = behind the centre.
local WHEEL_BACK = -0.55
local WHEEL_SIDE = 0.42

-- One line segment per wheel every other tick is plenty, and halves the number
-- of live render objects.
local MARK_INTERVAL = 2
local SMOKE_INTERVAL = 5
local SCREECH_COOLDOWN = 48

local MARK_COLOR = {r = 0, g = 0, b = 0, a = 0.30}

local function wheel_position(car_pos, fx, fy, rx, ry, side)
  local lateral = WHEEL_SIDE * side
  return
  {
    x = car_pos.x + fx * WHEEL_BACK + rx * lateral,
    y = car_pos.y + fy * WHEEL_BACK + ry * lateral
  }
end

--- Drop the remembered tyre-mark anchors so the next mark starts a fresh streak
--- instead of drawing a long line across the gap.
function effects.reset_marks(st)
  st.mark_left = nil
  st.mark_right = nil
end

--- @param st table drift state
--- @param cfg table global config
--- @param ctx table per-tick derived values
function effects.update(st, cfg, ctx)
  local car = st.car
  local intensity = ctx.traction_loss
  local sliding = intensity > 0.25
      and math.abs(ctx.slip) > cfg.slip_sustain
      and ctx.total_speed > cfg.min_drift_speed

  if not sliding then
    effects.reset_marks(st)
    return
  end

  local tick = game.tick
  local pos = car.position
  local surface = car.surface

  ------------------------------------------------------------------------------
  -- Tyre marks
  ------------------------------------------------------------------------------
  if cfg.marks and tick % MARK_INTERVAL == 0 then
    local left = wheel_position(pos, ctx.fx, ctx.fy, ctx.rx, ctx.ry, -1)
    local right = wheel_position(pos, ctx.fx, ctx.fy, ctx.rx, ctx.ry, 1)

    local alpha = MARK_COLOR.a * math.min(1, math.abs(ctx.slip) / 0.12)
    local color = {r = 0, g = 0, b = 0, a = alpha}

    if st.mark_left then
      rendering.draw_line
      {
        color = color,
        width = 5,
        from = st.mark_left,
        to = left,
        surface = surface,
        draw_on_ground = true,
        time_to_live = cfg.mark_lifetime
      }
      rendering.draw_line
      {
        color = color,
        width = 5,
        from = st.mark_right,
        to = right,
        surface = surface,
        draw_on_ground = true,
        time_to_live = cfg.mark_lifetime
      }
    end

    st.mark_left = left
    st.mark_right = right
  end

  ------------------------------------------------------------------------------
  -- Smoke
  ------------------------------------------------------------------------------
  if cfg.smoke and tick % SMOKE_INTERVAL == 0 then
    local side = (tick % (SMOKE_INTERVAL * 2) == 0) and -1 or 1
    surface.create_trivial_smoke
    {
      name = "fkd-tyre-smoke",
      position = wheel_position(pos, ctx.fx, ctx.fy, ctx.rx, ctx.ry, side)
    }
  end

  ------------------------------------------------------------------------------
  -- Screech, rate limited so a long slide sounds continuous rather than looped
  ------------------------------------------------------------------------------
  if cfg.sound and tick - (st.last_screech or -1000) > SCREECH_COOLDOWN then
    st.last_screech = tick
    surface.play_sound
    {
      path = "fkd-tyre-screech",
      position = pos,
      volume_modifier = vmath.clamp(0.35 + ctx.total_speed * 1.2, 0.35, 1.0)
    }
  end
end

--- Called when a wall or a pond stops the slide dead.
function effects.impact(st)
  if not config.get().sound then return end

  local tick = game.tick
  if tick - (st.last_impact or -1000) < 20 then return end
  st.last_impact = tick

  st.car.surface.play_sound
  {
    path = "fkd-tyre-screech",
    position = st.car.position,
    volume_modifier = 0.4
  }
end

return effects
