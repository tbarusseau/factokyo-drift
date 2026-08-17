-- The drift model.
--
-- Factorio's own car physics have no notion of sideways velocity: a car's velocity
-- is a single scalar (LuaEntity::speed) that always points along its orientation,
-- so a vanilla car can never slide. This module keeps its own two-component
-- velocity in the vehicle's frame -- `v_long` along the nose, `v_lat` out of the
-- driver's door -- and reconciles it with the engine every tick:
--
--   * `v_long` is written back to LuaEntity::speed, so the engine performs the
--     forward motion. That keeps collisions, engine sound and smoke intact, and
--     in vehicle-steering mode it also keeps vanilla acceleration, braking,
--     reversing, friction and fuel use, because we simply read back whatever the
--     engine did to `speed` and adopt it.
--   * `v_lat` has no engine equivalent, so it is applied by teleporting the car
--     sideways, after probing the destination for water and obstacles.
--   * `orientation` is written every tick, which is what makes the nose point
--     somewhere other than the direction of travel. That difference -- the slip
--     angle -- is the drift.
--
-- Grip is a single number: the fraction of `v_lat` the tyres kill per tick. High
-- grip realigns velocity to the nose immediately (a normal car); low grip lets it
-- persist (a slide). Breaking traction just interpolates between the two.

local vmath   = require("scripts.vmath")
local config  = require("scripts.config")
local effects = require("scripts.effects")
local fuel    = require("scripts.fuel")

local physics = {}

local abs, min, max = math.abs, math.min, math.max
local sin, cos = math.sin, math.cos
local TAU = vmath.TAU
local clamp = vmath.clamp

-- Fractions of the vehicle's half-length at which a slide is probed, corners
-- included, so a diagonal slide towards a shoreline cannot sneak a corner in.
local PROBE_ALONG = {-1, -0.5, 0, 0.5, 1}

-- How often a stuck vehicle is checked for sitting on terrain it cannot leave.
local RESCUE_CHECK_INTERVAL = 20

-- Hard ceiling on rotation per tick (~21 degrees), purely a sanity net.
local MAX_OMEGA = 0.06

-- Trees and rocks get flattened rather than blocking, like a vanilla impact.
local CRUSHABLE = {tree = true, ["simple-entity"] = true}

-- Things a sliding car should pass straight through.
local PASS_THROUGH =
{
  ["character"] = true,
  ["item-entity"] = true,
  ["corpse"] = true,
  ["character-corpse"] = true,
  ["entity-ghost"] = true,
  ["tile-ghost"] = true,
  ["deconstructible-tile-proxy"] = true,
  ["item-request-proxy"] = true,
  ["resource"] = true,
  ["highlight-box"] = true
}

--------------------------------------------------------------------------------
-- Collision-mask helpers (cached per prototype; rebuilt on load, never saved)
--------------------------------------------------------------------------------

local mask_cache = {}
local hazard_cache = {}
local extent_cache = {}

--- Half-width (across the vehicle) and half-length (along it), in tiles.
local function half_extents(prototype)
  local cached = extent_cache[prototype.name]
  if not cached then
    local box = prototype.collision_box
    cached =
    {
      width = (box.right_bottom.x - box.left_top.x) * 0.5,
      length = (box.right_bottom.y - box.left_top.y) * 0.5
    }
    extent_cache[prototype.name] = cached
  end
  return cached
end

local function mask_layers(prototype)
  local cached = mask_cache[prototype.name]
  if not cached then
    cached = {}
    local mask = prototype.collision_mask
    if mask and mask.layers then
      for layer in pairs(mask.layers) do cached[layer] = true end
    end
    mask_cache[prototype.name] = cached
  end
  return cached
end

--- The vehicle's own mask layers, as an array, for testing against tiles.
---
--- A tile blocks a vehicle when their collision masks intersect, and the layer that
--- does the work is not the one you would guess: a car's mask is
--- `{car, is_object, player, train}` with no `water_tile` in it at all. Water blocks
--- cars because the *water tile* declares `player`. Testing tiles against a
--- hand-picked list of "watery" layer names therefore matches nothing, which is
--- exactly how a slide could put a car into a lake it could not be driven or
--- climbed out of. Going through the vehicle's real mask also gets shallow water,
--- lava and modded tiles right for free.
local function tile_test_layers(prototype)
  local cached = hazard_cache[prototype.name]
  if not cached then
    cached = {}
    for layer in pairs(mask_layers(prototype)) do cached[#cached + 1] = layer end
    -- pairs order is arbitrary; sort so the array is identical on every client.
    table.sort(cached)
    hazard_cache[prototype.name] = cached
  end
  return cached
end

--- Is any part of the footprint standing on a tile this vehicle cannot cross?
local function tiles_block(car, layers, px, py)
  local tile = car.surface.get_tile(px, py)
  if not (tile and tile.valid) then return false end
  for i = 1, #layers do
    if tile.collides_with(layers[i]) then return true end
  end
  return false
end

local function masks_overlap(a, b)
  for layer in pairs(a) do
    if b[layer] then return true end
  end
  return false
end

--------------------------------------------------------------------------------
-- Terrain safety
--------------------------------------------------------------------------------

-- How far out the terrain samples reach, as a fraction of the vehicle's half-size.
--
-- Vetoing a slide samples the whole body, because letting any part of it into water
-- is what strands a vehicle in the first place. Deciding that a vehicle is *already*
-- stranded samples only the middle, because a car nosed into a shoreline overlaps
-- water without being stuck -- it can still reverse out, and teleporting it away
-- would be more surprising than leaving it be. A vehicle whose centre is in water,
-- on the other hand, has genuinely nowhere to go.
local FOOTPRINT_INSET = 0.85
local CENTRE_INSET = 0.4

physics.FOOTPRINT_INSET = FOOTPRINT_INSET
physics.CENTRE_INSET = CENTRE_INSET

--- Does the vehicle, placed at `at`, sit on terrain it cannot cross?
--- Samples a 3x3 grid over the body, scaled by `inset`.
local function on_hazard_terrain(car, at, fx, fy, rx, ry, inset)
  local layers = tile_test_layers(car.prototype)
  if #layers == 0 then return false end

  local extents = half_extents(car.prototype)
  local hw = extents.width * inset
  local hl = extents.length * inset

  for _, side in ipairs({-1, 0, 1}) do
    for _, along in ipairs({-1, 0, 1}) do
      local px = at.x + rx * (hw * side) + fx * (hl * along)
      local py = at.y + ry * (hw * side) + fy * (hl * along)
      if tiles_block(car, layers, px, py) then return true end
    end
  end
  return false
end

physics.on_hazard_terrain = on_hazard_terrain

--- Lift a vehicle that has ended up somewhere it cannot leave back onto solid
--- ground. Searches outwards so a wide lake still resolves.
--- @return boolean rescued
local function rescue(car)
  for _, radius in ipairs({8, 24, 64, 160}) do
    local safe = car.surface.find_non_colliding_position(car.name, car.position, radius, 0.5)
    if safe and car.teleport(safe) then return true end
  end
  return false
end

physics.rescue = rescue

--------------------------------------------------------------------------------
-- Sideways movement
--------------------------------------------------------------------------------

--- Move the car `dl` tiles along its right-hand axis.
--- @return boolean moved  false when something is in the way
local function slide(st, cfg, ctx, dl)
  local car = st.car
  local surface = car.surface
  local pos = car.position
  local extents = half_extents(car.prototype)

  if cfg.slide_collision then
    local sgn = dl >= 0 and 1 or -1
    local reach = extents.width + abs(dl)
    local layers = tile_test_layers(car.prototype)

    local minx, miny = math.huge, math.huge
    local maxx, maxy = -math.huge, -math.huge

    for i = 1, #PROBE_ALONG do
      local along = PROBE_ALONG[i] * extents.length
      local px = pos.x + ctx.rx * (sgn * reach) + ctx.fx * along
      local py = pos.y + ctx.ry * (sgn * reach) + ctx.fy * along

      if tiles_block(car, layers, px, py) then return false end

      if px < minx then minx = px end
      if py < miny then miny = py end
      if px > maxx then maxx = px end
      if py > maxy then maxy = py end
    end

    local own = mask_layers(car.prototype)
    local found = surface.find_entities_filtered
    {
      area = {{minx - 0.15, miny - 0.15}, {maxx + 0.15, maxy + 0.15}}
    }
    for i = 1, #found do
      local other = found[i]
      if other.valid and other ~= car and not PASS_THROUGH[other.type] then
        if masks_overlap(own, mask_layers(other.prototype)) then
          if CRUSHABLE[other.type] then
            other.destroy{raise_destroy = true}
          else
            return false
          end
        end
      end
    end
  end

  local target = {x = pos.x + ctx.rx * dl, y = pos.y + ctx.ry * dl}
  if not car.teleport(target) then return false end

  -- teleport performs no terrain test of its own, and the edge probe above only
  -- samples points. Verify the whole footprint after the fact and undo the move if
  -- any of it landed in water: being slid into a lake leaves a vehicle that can
  -- neither drive nor be climbed out of.
  if on_hazard_terrain(car, target, ctx.fx, ctx.fy, ctx.rx, ctx.ry, FOOTPRINT_INSET) then
    car.teleport(pos)
    return false
  end

  return true
end

--------------------------------------------------------------------------------
-- Input
--------------------------------------------------------------------------------

--- Is the handbrake being held down right now?
---
--- Factorio never tells a mod that a *mod* keybind is still held: custom-input
--- prototypes fire on key down only, with no release event and no auto-repeat. But
--- several of the game's own controls are exposed as state that can be read every
--- tick, and those do give a true hold. So the handbrake piggybacks on one of them,
--- chosen per player, rather than being a fixed-duration pulse.
---
--- Each of these is a normal Factorio control, so its key is rebindable in the
--- game's own control settings. `tap` is the escape hatch: it uses the mod's own
--- keybind, which can be any key at all and conflicts with nothing, at the cost of
--- being a tap that opens a window rather than a hold.
local function handbrake_held(player, mode, absolute)
  if mode == "shoot-enemies" then
    return player.shooting_state.state == defines.shooting.shooting_enemies
  elseif mode == "shoot-selected" then
    return player.shooting_state.state == defines.shooting.shooting_selected
  elseif mode == "mine" then
    return player.mining_state.mining
  elseif mode == "pick-items" then
    return player.picking_state
  elseif mode == "brake-key" then
    -- In absolute steering the same key means "drive south", so it cannot double as
    -- the handbrake there.
    return not absolute
      and player.riding_state.acceleration == defines.riding.acceleration.braking
  end
  -- "tap", or an unrecognised value: the window is handled by the caller.
  return false
end

physics.handbrake_held = handbrake_held

--- Absolute steering: Factorio reports vehicle input as a 3x3 grid (accelerate /
--- nothing / brake, crossed with left / straight / right), which is exactly the
--- eight compass directions plus neutral. So WASD works without needing a single
--- extra keybind, and without ever writing riding_state -- which must not be
--- touched, because Factorio only syncs it on key changes and a script write
--- would clobber the driver's held keys until they pressed something else.
local function absolute_target(accel_state, dir_state)
  local A, D = defines.riding.acceleration, defines.riding.direction

  if accel_state == A.accelerating then
    if dir_state == D.left then return 0.875 end
    if dir_state == D.right then return 0.125 end
    return 0
  elseif accel_state == A.braking or accel_state == A.reversing then
    if dir_state == D.left then return 0.625 end
    if dir_state == D.right then return 0.375 end
    return 0.5
  else
    if dir_state == D.left then return 0.75 end
    if dir_state == D.right then return 0.25 end
    return nil
  end
end

--------------------------------------------------------------------------------
-- Main update
--------------------------------------------------------------------------------

--- @param st table drift state for one driving player
--- @param player LuaPlayer the driver
--- @return table ctx per-tick derived values, for the HUD
function physics.update(st, player)
  local car = st.car
  local cfg = config.get()
  local pcfg = config.player(player)

  local rs = player.riding_state
  local accel_state, dir_state = rs.acceleration, rs.direction
  local absolute = st.mode == "absolute"

  -- The mod's own keybind works as a tap alongside whichever input is configured. It
  -- is unbound by default so that one press cannot trigger both.
  if (st.handbrake_ticks or 0) > 0 then
    st.handbrake_ticks = st.handbrake_ticks - 1
  end
  local handbrake = handbrake_held(player, pcfg.handbrake_input, absolute)
    or (st.handbrake_ticks or 0) > 0

  ------------------------------------------------------------------------------
  -- 0. Safety net
  ------------------------------------------------------------------------------
  -- A vehicle that has ended up on terrain it cannot cross can neither drive nor be
  -- climbed out of, which strands the driver for good.
  --
  -- Rescue needs both halves of the evidence: standing on impassable terrain *and*
  -- having failed to move. Terrain alone is not enough -- a vehicle driving along a
  -- shoreline has tiles under its footprint that it could never cross, and yanking
  -- it away from the coast mid-drive would be worse than the bug being fixed.
  -- Checked periodically, since it costs a handful of tile lookups.
  if game.tick % RESCUE_CHECK_INTERVAL == 0 then
    local here = car.position
    local moved_since = st.rescue_x
      and vmath.len(here.x - st.rescue_x, here.y - st.rescue_y)
      or math.huge
    st.rescue_x, st.rescue_y = here.x, here.y

    local stranded = 0
    if moved_since < 0.5 then
      local hfx, hfy = vmath.forward(st.heading)
      local hrx, hry = vmath.right(st.heading)
      if on_hazard_terrain(car, here, hfx, hfy, hrx, hry, CENTRE_INSET) then
        -- The unrecoverable part of being in a lake is not the water, it is that
        -- Factorio refuses to eject a driver when there is nowhere to put them. So
        -- test that directly: if the driver could still step out onto a bank, the
        -- vehicle is merely nosed into a shoreline and can reverse off it, and
        -- teleporting it would be more surprising than leaving it alone.
        local character = (player.character and player.character.name) or "character"
        if not car.surface.find_non_colliding_position(character, here, 2, 0.25) then
          stranded = (st.stranded or 0) + 1
        end
      end
    end
    st.stranded = stranded

    if stranded >= 3 and rescue(car) then
      st.stranded = 0
      st.v_long, st.v_lat = 0, 0
      st.written_speed, st.speed_bias, st.traction_loss = 0, 0, 0
      st.handbrake_ticks = 0
      handbrake = false
      car.speed = 0
      local landed = car.position
      st.last_x, st.last_y = landed.x, landed.y
      st.rescue_x, st.rescue_y = landed.x, landed.y
      st.blocked_ticks = 0
      effects.reset_marks(st)
      player.print({"factokyo-drift.rescued"})
    end
  end

  ------------------------------------------------------------------------------
  -- 1. Input
  ------------------------------------------------------------------------------
  local steer, want_thrust, thrust_dir, flick = 0, false, 1, false
  local entry_speed = vmath.len(st.v_long, st.v_lat)

  if absolute then
    local target = absolute_target(accel_state, dir_state)
    if target then
      want_thrust = true
      local off = vmath.diff(target, st.heading)

      -- Almost stopped and asked for somewhere behind us: reverse out instead of
      -- doing a three-point turn.
      if abs(off) > 0.35 and entry_speed < cfg.reverse_speed then
        thrust_dir = -1
        steer = clamp(vmath.diff(target + 0.5, st.heading) * cfg.steer_gain, -1, 1)
      else
        steer = clamp(off * cfg.steer_gain, -1, 1)
        -- Flicking hard away from where we are pointing breaks traction, the
        -- absolute-mode equivalent of a brake-drift.
        if abs(off) > cfg.flick_angle then flick = true end
      end
    end
  else
    local D = defines.riding.direction
    if dir_state == D.left then
      steer = -1
    elseif dir_state == D.right then
      steer = 1
    end
    want_thrust = accel_state == defines.riding.acceleration.accelerating
    -- Brake into a corner and the back steps out.
    flick = (accel_state == defines.riding.acceleration.braking) and steer ~= 0
  end

  ------------------------------------------------------------------------------
  -- 2. Longitudinal velocity
  ------------------------------------------------------------------------------
  local measured = car.speed or 0
  -- What the engine did to the value we handed it last tick.
  local engine_delta = measured - st.written_speed
  local heading_sign = st.v_long >= 0 and 1 or -1
  local engine_thrust = engine_delta * heading_sign > 1e-6

  -- Did the engine actually move us as far as we asked? It refuses to push a car
  -- into a wall, and without noticing that, a blocked vehicle would sit against an
  -- obstacle at full throttle and then fire off the moment it cleared. Requires a
  -- few consecutive ticks so a one-off discrepancy is not mistaken for a wall.
  local position = car.position
  local blocked_ahead = false
  if abs(st.v_long) > 0.02 and st.last_x then
    local travelled = vmath.len(position.x - st.last_x, position.y - st.last_y)
    if travelled < abs(st.v_long) * 0.4 then
      st.blocked_ticks = (st.blocked_ticks or 0) + 1
      if st.blocked_ticks >= 3 then
        blocked_ahead = true
        st.blocked_ticks = 0
      end
    else
      st.blocked_ticks = 0
    end
  else
    st.blocked_ticks = 0
  end

  if engine_thrust then
    local observed = abs(measured)
    local known = storage.top_speed[car.name]
    if not known or observed > known then storage.top_speed[car.name] = observed end
  end

  local v_long, v_lat = st.v_long, st.v_lat

  if not absolute then
    -- Vehicle steering: the engine owns the throttle, so adopt its result whole --
    -- vanilla acceleration, braking, reversing, friction and fuel use, for free.
    v_long = measured
    st.speed_bias = 0
  elseif not want_thrust then
    -- Coasting: hand the car back to engine friction.
    v_long = measured
    st.speed_bias = 0
  elseif engine_thrust then
    -- The engine is helping (a W-bearing direction), so take its acceleration and
    -- the fuel it burned along with it.
    v_long = measured
    st.speed_bias = (st.speed_bias or 0) * 0.5
  elseif engine_delta * heading_sign < 0 then
    -- Absolute steering is harder, because the direction keys keep their vehicle
    -- meaning for the engine: asking for south means holding S, which the engine
    -- reads as braking and applies against us. Cancel exactly that much by writing
    -- back a biased speed. The bias is measured rather than guessed, so it lands on
    -- the right value after a single tick and then stays there.
    st.speed_bias = clamp(-engine_delta, -0.05, 0.05)
  else
    st.speed_bias = (st.speed_bias or 0) * 0.5
  end

  -- A handbrake overrides the throttle. Without this, holding the accelerator
  -- through a handbrake turn meant the car never slowed down at all.
  if handbrake and engine_thrust then
    v_long = v_long - engine_delta
  end

  if blocked_ahead then
    v_long = v_long * 0.15
    v_lat = v_lat * 0.15
    st.impacts = (st.impacts or 0) + 1
  end

  ------------------------------------------------------------------------------
  -- 3. Traction
  ------------------------------------------------------------------------------
  local speed_now = vmath.len(v_long, v_lat)

  -- Below walking pace a slip angle is meaningless: a nearly stopped car with a
  -- whisker of sideways drift would otherwise report a full 90 degrees.
  local slip = 0
  if speed_now > 0.02 then
    slip = vmath.atan2(v_lat, abs(v_long) + 1e-6) / TAU
  end

  local loss = st.traction_loss
  local fast_enough = speed_now > cfg.min_drift_speed

  -- The handbrake only breaks traction once there is enough speed for a slide to
  -- mean anything. Below that it still brakes -- it just brakes, rather than
  -- turning every low-speed manoeuvre into a slide.
  if handbrake and fast_enough then
    loss = 1
  elseif cfg.brake_drift and flick and fast_enough then
    loss = 1
  else
    -- Holding countersteer into an existing slide keeps it alive; letting go
    -- lets grip come back. This is what replaces a held handbrake key, which
    -- Factorio cannot report.
    local holding = abs(steer) > 0.25 and abs(slip) > cfg.slip_sustain and fast_enough
    loss = loss - (holding and cfg.sustain_decay or cfg.grip_recovery)
  end

  loss = clamp(loss, 0, 1)
  st.traction_loss = loss

  local grip = cfg.grip_normal + (cfg.grip_drift - cfg.grip_normal) * loss

  ------------------------------------------------------------------------------
  -- 4. Yaw
  ------------------------------------------------------------------------------
  local speed_factor = min(1, speed_now / cfg.turn_full_speed)

  -- Absolute steering needs to be able to reorient from a standstill, otherwise
  -- asking for a direction behind you leaves the car creeping. Vehicle steering
  -- keeps the vanilla behaviour of only turning while rolling.
  local steer_factor = speed_factor
  if absolute and steer_factor < cfg.pivot_authority then
    steer_factor = cfg.pivot_authority
  end

  local rate = cfg.turn_rate * steer_factor * (1 + cfg.drift_turn_bonus * loss)

  -- Steering authority falls away as the slide deepens: at a big slip angle the
  -- front tyres are scrubbing too, so leaning on the wheel stops adding rotation.
  -- This is what gives a drift a stable equilibrium angle instead of becoming a
  -- spin, and it only applies to input that would deepen the slide -- countersteer
  -- keeps full authority, so a slide can always be caught.
  --
  -- Turning right yields a negative slip (velocity ends up left of the nose), so
  -- opposite signs mean the driver is asking for more slide.
  local authority = 1
  if steer * slip < 0 then
    local ratio = abs(slip) / cfg.slip_limit
    authority = clamp(1 - ratio * ratio, cfg.authority_floor, 1)
  end

  -- Steering is left uninverted in reverse, matching vanilla rather than a real
  -- car, so the drift model is the only handling change the mod makes.
  local omega = steer * rate * authority

  -- Self-aligning torque: the tyres pull the nose round towards the direction of
  -- travel. Mostly scaled away by traction loss, but never entirely, because it is
  -- the restoring force the drift equilibrium balances against. Only applied going
  -- forwards -- in reverse the same term is destabilising, and a vehicle that
  -- spins itself out while backing up is no fun.
  if v_long >= 0 then
    local align = cfg.self_align * (1 - loss * (1 - cfg.drift_align_floor))
    omega = omega + slip * align * speed_factor
  end
  omega = clamp(omega, -MAX_OMEGA, MAX_OMEGA)

  -- Rotating the vehicle frame leaves momentum where it was, which is precisely
  -- what puts velocity out of line with the nose.
  local theta = omega * TAU
  local c, s = cos(theta), sin(theta)
  v_long, v_lat = v_long * c + v_lat * s, -v_long * s + v_lat * c
  st.heading = (st.heading + omega) % 1

  ------------------------------------------------------------------------------
  -- 5. Grip
  ------------------------------------------------------------------------------
  local mag_before = vmath.len(v_long, v_lat)
  v_lat = v_lat * (1 - grip)
  local mag_after = vmath.len(v_long, v_lat)

  if mag_before > 1e-6 and mag_after > 1e-6 then
    -- Redirect the momentum the tyres absorbed instead of discarding it, so a clean
    -- corner holds its speed. What actually costs speed is scrub (below).
    --
    -- Only as much of it as there is a forward direction to redirect into, though:
    -- a car travelling straight sideways has nothing to convert its momentum to, so
    -- there the sideways speed simply dies instead of being propped back up.
    local keep = 1 - cfg.slip_drag * abs(v_lat)
    local scale = clamp(mag_before * keep / mag_after, 0.75, 1.25)
    local alignment = abs(v_long) / mag_after
    scale = 1 + (scale - 1) * alignment
    v_long = v_long * scale
    v_lat = v_lat * scale
  end

  -- The drift angle setting is a real ceiling, not just a steering limit. A slide
  -- can also get more sideways because forward speed is dying -- braking hard mid
  -- slide does exactly that -- and past the limit the tyres are far enough out of
  -- line to bite again. Without this, a braked slide settles into a permanent
  -- sideways crawl that nothing recovers from.
  local slip_after = 0
  if vmath.len(v_long, v_lat) > 0.02 then
    slip_after = vmath.atan2(v_lat, abs(v_long) + 1e-6) / TAU
  end
  local excess = abs(slip_after) - cfg.slip_limit
  if excess > 0 then
    v_lat = v_lat * (1 - min(0.5, excess * cfg.slip_ceiling_gain))
  end

  -- Locked wheels scrub off forward speed, and the handbrake itself brakes.
  --
  -- Its braking fades as the slide develops, which lets one key do both jobs
  -- honestly: pulled in a straight line it is a brake and stops you, pulled
  -- mid-corner it mostly breaks traction, because wheels already sliding sideways
  -- have far less grip left to scrub forward speed with. Without this, initiating a
  -- drift cost most of your speed.
  local longitudinal_drag = cfg.drift_drag * loss
  if handbrake then
    local straightness = clamp(1 - abs(slip_after) / cfg.slip_limit, 0.25, 1)
    longitudinal_drag = longitudinal_drag + cfg.handbrake_drag * straightness
  end
  v_long = v_long * (1 - min(0.5, longitudinal_drag))

  v_lat = clamp(v_lat, -cfg.max_slide, cfg.max_slide)

  ------------------------------------------------------------------------------
  -- 6. Manual thrust (absolute steering only)
  ------------------------------------------------------------------------------
  if absolute and want_thrust and not engine_thrust and not handbrake then
    local powered, multiplier = fuel.draw(car, car.prototype.consumption or 2500)
    if powered then
      v_long = v_long + cfg.wasd_accel * multiplier * thrust_dir
    end
  end

  -- Speed limiter. Applied in both steering modes so they match, and it also caps
  -- absolute-mode manual thrust at whatever the engine has actually managed with
  -- this vehicle, so absolute steering can never out-run vehicle steering.
  local top = cfg.speed_cap
  if absolute then
    top = min(top, storage.top_speed[car.name] or cfg.fallback_top_speed)
  end
  v_long = clamp(v_long, -top * 0.6, top)

  ------------------------------------------------------------------------------
  -- 7. Hand back to the engine
  ------------------------------------------------------------------------------
  st.v_long, st.v_lat = v_long, v_lat

  -- The engine performs the forward motion, so hand it the speed we want to travel
  -- at plus whatever bias is needed to survive its own contribution. The car then
  -- actually moves at v_long, which is also what its sound and smoke react to.
  local written = v_long + (st.speed_bias or 0)
  st.written_speed = written

  car.orientation = st.heading
  car.speed = written

  local fx, fy = vmath.forward(st.heading)
  local rx, ry = vmath.right(st.heading)
  local exit_speed = vmath.len(v_long, v_lat)
  local exit_slip = 0
  if exit_speed > 1e-5 then
    exit_slip = vmath.atan2(v_lat, abs(v_long) + 1e-6) / TAU
  end

  local ctx =
  {
    fx = fx, fy = fy, rx = rx, ry = ry,
    slip = exit_slip,
    total_speed = exit_speed,
    traction_loss = loss,
    grip = grip,
    handbrake = handbrake
  }

  if abs(v_lat) > 1e-4 then
    if slide(st, cfg, ctx, v_lat) then
      st.slide_ok = (st.slide_ok or 0) + 1
    else
      st.slide_blocked = (st.slide_blocked or 0) + 1
      st.v_lat = 0
      ctx.slip = 0
      effects.impact(st)
    end
  end

  -- Remember where we ended up, so next tick can tell how far the engine moved us.
  local final = car.position
  st.last_x, st.last_y = final.x, final.y

  ------------------------------------------------------------------------------
  -- 8. Effects and score
  ------------------------------------------------------------------------------
  effects.update(st, cfg, ctx)

  local drifting = loss > 0.25
      and abs(ctx.slip) > cfg.slip_sustain
      and exit_speed > cfg.min_drift_speed

  if drifting then
    st.chain = st.chain
      + abs(ctx.slip) * 360 * exit_speed * config.KMH_PER_TILE_TICK / 3000
    st.chain_idle = 0
  else
    st.chain_idle = st.chain_idle + 1
    if st.chain_idle > 45 and st.chain > 0 then
      st.score = st.score + st.chain
      if st.chain > st.best then st.best = st.chain end
      st.chain = 0
    end
  end
  ctx.drifting = drifting

  return ctx
end

return physics
