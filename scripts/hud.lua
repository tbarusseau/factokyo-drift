-- A small readout while driving: speed, slip angle, drift chain and total.
-- Doubles as the tuning instrument -- slip angle in degrees is the number to watch
-- when adjusting grip.

local config = require("scripts.config")

local hud = {}

local ROOT = "fkd-hud"
local DRIFT_COLOR = {r = 1.0, g = 0.62, b = 0.18}
local IDLE_COLOR = {r = 0.85, g = 0.85, b = 0.85}

local function build(player)
  local existing = player.gui.left[ROOT]
  if existing and existing.valid then return existing end

  local frame = player.gui.left.add
  {
    type = "frame",
    name = ROOT,
    direction = "vertical",
    caption = {"factokyo-drift.hud-title"}
  }
  frame.add{type = "label", name = "mode"}
  frame.add{type = "label", name = "speed"}
  frame.add{type = "label", name = "slip"}
  frame.add{type = "label", name = "chain"}
  frame.add{type = "label", name = "inputs"}
  return frame
end

function hud.destroy(player)
  local frame = player.gui.left[ROOT]
  if frame and frame.valid then frame.destroy() end
end

--- @param ctx table per-tick values returned by physics.update
--- @param debug_line string? raw handbrake-input states, when /fkd-inputs is on
function hud.update(player, st, ctx, debug_line)
  local frame = build(player)

  local kmh = ctx.total_speed * config.KMH_PER_TILE_TICK
  local degrees = ctx.slip * 360

  frame.mode.caption = {"factokyo-drift.hud-mode", {"factokyo-drift.mode-" .. st.mode}}
  frame.speed.caption = {"factokyo-drift.hud-speed", string.format("%.0f", kmh)}
  frame.slip.caption = ctx.handbrake
    and {"factokyo-drift.hud-slip-handbrake", string.format("%.0f", degrees)}
    or {"factokyo-drift.hud-slip", string.format("%.0f", degrees)}

  frame.inputs.visible = debug_line ~= nil
  if debug_line then frame.inputs.caption = debug_line end

  if ctx.drifting then
    frame.slip.style.font_color = DRIFT_COLOR
    frame.chain.style.font_color = DRIFT_COLOR
    frame.chain.caption = {"factokyo-drift.hud-chain", string.format("%.0f", st.chain)}
  else
    frame.slip.style.font_color = IDLE_COLOR
    frame.chain.style.font_color = IDLE_COLOR
    frame.chain.caption = {"factokyo-drift.hud-total", string.format("%.0f", st.score)}
  end
end

return hud
