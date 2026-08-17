local config  = require("scripts.config")
local physics = require("scripts.physics")
local effects = require("scripts.effects")
local hud     = require("scripts.hud")

local HUD_INTERVAL = 6

--------------------------------------------------------------------------------
-- Storage
--------------------------------------------------------------------------------

local function ensure_storage()
  -- player_index -> live drift state
  storage.drivers = storage.drivers or {}
  -- prototype name -> fastest speed we have ever seen the engine reach, used to
  -- clamp absolute-mode thrust to whatever the vehicle can actually do
  storage.top_speed = storage.top_speed or {}
  -- player_index -> steering mode set by keybind or command, overriding the setting
  storage.modes = storage.modes or {}
  -- player_index -> showing the raw handbrake-input readout
  storage.debug_inputs = storage.debug_inputs or {}
end

--------------------------------------------------------------------------------
-- Helpers
--------------------------------------------------------------------------------

local function is_driver(car, player)
  local driver = car.get_driver()
  if not driver then return false end
  if driver.object_name == "LuaPlayer" then return driver.index == player.index end
  return driver == player.character
end

local SHORTCUT = "fkd-steering-mode"

local function steering_mode(player)
  return storage.modes[player.index] or config.player(player).steering_mode
end

--- Keep the shortcut-bar button lit whenever absolute steering is active.
local function sync_shortcut(player)
  player.set_shortcut_toggled(SHORTCUT, steering_mode(player) == "absolute")
end

--- Live state of every input the handbrake can be bound to. Factorio cannot tell a
--- mod whether its own keybind is held, so the handbrake borrows one of the game's
--- own controls; this shows which of them actually respond while driving.
local function input_debug(player)
  local shooting = player.shooting_state.state
  return string.format(
    "shoot-enemies:%s  shoot-selected:%s  mine:%s  pick-items:%s  brake-key:%s",
    shooting == defines.shooting.shooting_enemies and "HELD" or "-",
    shooting == defines.shooting.shooting_selected and "HELD" or "-",
    player.mining_state.mining and "HELD" or "-",
    player.picking_state and "HELD" or "-",
    player.riding_state.acceleration == defines.riding.acceleration.braking
      and "HELD" or "-")
end

local function stop_driving(player_index)
  if storage.drivers[player_index] then
    storage.drivers[player_index] = nil
  end
  local player = game.get_player(player_index)
  if player then hud.destroy(player) end
end

local function start_driving(player, car)
  if not config.affects(car) then return end
  if not is_driver(car, player) then return end

  local position = car.position

  storage.drivers[player.index] =
  {
    car             = car,
    player_index    = player.index,
    mode            = steering_mode(player),

    last_x          = position.x,
    last_y          = position.y,

    heading         = car.orientation,
    v_long          = car.speed or 0,
    v_lat           = 0,
    written_speed   = car.speed or 0,

    traction_loss   = 0,
    handbrake_ticks = 0,

    chain           = 0,
    chain_idle      = 0,
    score           = 0,
    best            = 0
  }
end

local function refresh_driving(player)
  stop_driving(player.index)
  local vehicle = player.vehicle
  if vehicle and vehicle.valid then
    start_driving(player, vehicle)
  end
end

local function rescan_all()
  for _, player in pairs(game.players) do
    hud.destroy(player)
    sync_shortcut(player)
    if player.vehicle and player.vehicle.valid then
      refresh_driving(player)
    else
      storage.drivers[player.index] = nil
    end
  end
end

--------------------------------------------------------------------------------
-- Lifecycle
--------------------------------------------------------------------------------

script.on_init(function()
  ensure_storage()
  for _, player in pairs(game.players) do sync_shortcut(player) end
end)

script.on_event(defines.events.on_player_created, function(event)
  local player = game.get_player(event.player_index)
  if player then sync_shortcut(player) end
end)

script.on_configuration_changed(function()
  ensure_storage()
  config.invalidate()
  rescan_all()
end)

script.on_event(defines.events.on_runtime_mod_setting_changed, function(event)
  config.invalidate()

  if event.setting == "fkd-steering-mode" and event.player_index then
    -- An explicit setting change beats a keybind toggle made earlier.
    storage.modes[event.player_index] = nil
  end

  if event.player_index then
    config.invalidate_player(event.player_index)
    local player = game.get_player(event.player_index)
    if player then
      local st = storage.drivers[event.player_index]
      if st then st.mode = steering_mode(player) end
      sync_shortcut(player)
    end
  end
end)

--------------------------------------------------------------------------------
-- Driving
--------------------------------------------------------------------------------

script.on_event(defines.events.on_player_driving_changed_state, function(event)
  local player = game.get_player(event.player_index)
  if player then refresh_driving(player) end
end)

script.on_event(defines.events.on_tick, function(event)
  local drivers = storage.drivers
  if next(drivers) == nil then return end

  local show_hud = event.tick % HUD_INTERVAL == 0

  for player_index, st in pairs(drivers) do
    local player = game.get_player(player_index)
    local car = st.car

    -- `connected` matters in multiplayer: a player who logs out mid-drive leaves a
    -- stale riding_state behind, and without this their car would keep being driven
    -- by input nobody is giving any more.
    local alive = player and player.valid and player.connected
      and car and car.valid
      and player.vehicle == car
      and is_driver(car, player)
      and config.affects(car)

    if not alive then
      drivers[player_index] = nil
      if player then hud.destroy(player) end
    else
      local ctx = physics.update(st, player)

      if config.player(player).hud then
        if show_hud then
          local debug_line = storage.debug_inputs[player_index] and input_debug(player)
          hud.update(player, st, ctx, debug_line or nil)
        end
      else
        hud.destroy(player)
      end
    end
  end
end)

--------------------------------------------------------------------------------
-- Keybinds
--------------------------------------------------------------------------------

script.on_event("fkd-handbrake", function(event)
  local st = storage.drivers[event.player_index]
  if not st then return end
  -- Each tap opens (or extends) a window of broken traction. Sustaining a slide
  -- beyond it is done with countersteer, because Factorio never tells a mod that
  -- a key is still held.
  st.handbrake_ticks = config.get().handbrake_window
  effects.reset_marks(st)
end)

local function set_mode(player, mode)
  storage.modes[player.index] = mode
  local st = storage.drivers[player.index]
  if st then st.mode = mode end
  sync_shortcut(player)
  player.print({"factokyo-drift.mode-switched", {"factokyo-drift.mode-" .. mode}})
end

local function toggle_mode(player)
  set_mode(player, steering_mode(player) == "vehicle" and "absolute" or "vehicle")
end

script.on_event("fkd-toggle-steering", function(event)
  local player = game.get_player(event.player_index)
  if player then toggle_mode(player) end
end)

script.on_event(defines.events.on_lua_shortcut, function(event)
  if event.prototype_name ~= SHORTCUT then return end
  local player = game.get_player(event.player_index)
  if player then toggle_mode(player) end
end)

--------------------------------------------------------------------------------
-- Commands
--------------------------------------------------------------------------------

-- Steering mode is switched with the shortcut-bar button or its keybind, so there
-- is no command for it. /fkd-info stays: it is a diagnostic, not a control.
commands.add_command("fkd-inputs", {"factokyo-drift.command-inputs-help"}, function(command)
  if not command.player_index then return end
  local player = game.get_player(command.player_index)
  if not player then return end

  local on = not storage.debug_inputs[command.player_index]
  storage.debug_inputs[command.player_index] = on or nil
  player.print({on and "factokyo-drift.inputs-on" or "factokyo-drift.inputs-off"})
end)

commands.add_command("fkd-info", {"factokyo-drift.command-info-help"}, function(command)
  -- Nil when run from the server console, where there is nobody to answer.
  if not command.player_index then return end
  local player = game.get_player(command.player_index)
  if not player then return end

  local cfg = config.get()
  local st = storage.drivers[player.index]

  player.print(string.format(
    "[Factokyo Drift] mode=%s  grip=%.3f  drift-grip=%.3f  turn=%.4f  drift-bonus=%.2f  align=%.3f  recovery=%.3f",
    steering_mode(player), cfg.grip_normal, cfg.grip_drift, cfg.turn_rate,
    cfg.drift_turn_bonus, cfg.self_align, cfg.grip_recovery))

  if st then
    player.print(string.format(
      "[Factokyo Drift] %s: v_long=%.4f  v_lat=%.4f  traction_loss=%.2f  handbrake=%d",
      st.car.name, st.v_long, st.v_lat, st.traction_loss, st.handbrake_ticks))
    -- Sideways motion is the one thing the engine cannot do for us, so surface
    -- whether the teleports are actually landing.
    player.print(string.format(
      "[Factokyo Drift] slides applied=%d  blocked=%d",
      st.slide_ok or 0, st.slide_blocked or 0))
  else
    player.print("[Factokyo Drift] not currently driving a drift-enabled vehicle")
  end

  -- Sorted so the output is stable rather than at the mercy of hash order.
  local names = {}
  for name in pairs(storage.top_speed) do names[#names + 1] = name end
  table.sort(names)
  for _, name in ipairs(names) do
    local speed = storage.top_speed[name]
    player.print(string.format(
      "[Factokyo Drift] observed top speed of %s: %.3f tiles/tick (%.0f km/h)",
      name, speed, speed * config.KMH_PER_TILE_TICK))
  end

  local limit = config.get().speed_cap
  player.print(limit == math.huge
    and "[Factokyo Drift] speed limiter: off"
    or string.format("[Factokyo Drift] speed limiter: %.0f km/h",
      limit * config.KMH_PER_TILE_TICK))
end)
