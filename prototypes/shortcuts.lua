-- Shortcut-bar button for the steering mode, alongside Copy, Undo and
-- Toggle exoskeleton. Toggled on means absolute (WASD) steering.
--
-- The icon reuses the car icon rather than shipping artwork; base's own
-- shortcut-toolbar sprites have nothing that reads as "steering".

data:extend
{
  {
    type = "shortcut",
    name = "fkd-steering-mode",
    order = "e[factokyo-drift]-a[steering-mode]",
    action = "lua",
    toggleable = true,
    -- Puts the keybind in the button's tooltip and keeps the two in sync.
    associated_control_input = "fkd-toggle-steering",
    style = "blue",
    icons =
    {
      {
        icon = "__base__/graphics/icons/car.png",
        icon_size = 64,
        tint = {r = 1.0, g = 0.55, b = 0.48, a = 1.0}
      }
    },
    small_icons =
    {
      {
        icon = "__base__/graphics/icons/car.png",
        icon_size = 64,
        tint = {r = 1.0, g = 0.55, b = 0.48, a = 1.0}
      }
    }
  }
}
