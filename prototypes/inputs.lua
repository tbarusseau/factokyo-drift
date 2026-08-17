-- Custom keybinds.
--
-- Factorio's custom-input prototypes only ever fire on key *down* -- there is no
-- key-release event and no auto-repeat -- so a mod keybind cannot be a held
-- handbrake. The handbrake therefore reads one of the game's own controls, which are
-- exposed as per-tick state and so do give a true hold; see `handbrake_held` in
-- scripts/physics.lua. This keybind remains as the escape hatch for putting the
-- handbrake on a key that clashes with nothing, at the cost of being a tap that
-- opens a window (fkd-handbrake-window ticks) rather than a hold.

data:extend
{
  {
    type = "custom-input",
    name = "fkd-handbrake",
    -- Unbound by default. The handbrake normally rides on one of the game's own
    -- controls, which is what makes holding it detectable (see scripts/physics.lua);
    -- binding this to space as well would mean one press triggering both, and the
    -- tap window would then keep the handbrake on for a moment after release. Bind
    -- it in the game's control settings to use the "mod keybind (tap)" input, which
    -- is the way to put the handbrake on a key that clashes with nothing.
    key_sequence = "",
    consuming = "none",
    order = "a"
  },
  {
    type = "custom-input",
    name = "fkd-toggle-steering",
    key_sequence = "CONTROL + SHIFT + M",
    consuming = "none",
    order = "b"
  }
}
