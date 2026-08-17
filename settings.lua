data:extend
{
  --------------------------------------------------------------------------
  -- Map settings: which vehicles are affected
  --------------------------------------------------------------------------
  {
    type = "string-setting",
    name = "fkd-affected-vehicles",
    setting_type = "runtime-global",
    default_value = "car-only",
    allowed_values = {"car-only", "all-cars"},
    order = "ba"
  },

  --------------------------------------------------------------------------
  -- Map settings: handling model
  --------------------------------------------------------------------------
  {
    -- Speed limiter, in km/h. 0 removes it and hands top speed back to the
    -- vehicle prototype. Drifting is far more controllable a bit slower than
    -- vanilla, so this is capped below stock by default.
    type = "double-setting",
    name = "fkd-top-speed",
    setting_type = "runtime-global",
    default_value = 70.0,
    minimum_value = 0.0,
    maximum_value = 400.0,
    order = "c0"
  },
  {
    -- Fraction of sideways velocity the tyres kill per tick while gripping.
    type = "double-setting",
    name = "fkd-grip",
    setting_type = "runtime-global",
    default_value = 0.35,
    minimum_value = 0.02,
    maximum_value = 1.0,
    order = "ca"
  },
  {
    -- Same, while traction is broken. Lower = longer, lazier slides.
    type = "double-setting",
    name = "fkd-drift-grip",
    setting_type = "runtime-global",
    default_value = 0.04,
    minimum_value = 0.0,
    maximum_value = 0.5,
    order = "cb"
  },
  {
    type = "double-setting",
    name = "fkd-turn-rate",
    setting_type = "runtime-global",
    default_value = 1.0,
    minimum_value = 0.2,
    maximum_value = 3.0,
    order = "cc"
  },
  {
    type = "double-setting",
    name = "fkd-drift-turn-bonus",
    setting_type = "runtime-global",
    default_value = 1.6,
    minimum_value = 0.0,
    maximum_value = 4.0,
    order = "cd"
  },
  {
    type = "double-setting",
    name = "fkd-self-align",
    setting_type = "runtime-global",
    default_value = 1.0,
    minimum_value = 0.0,
    maximum_value = 3.0,
    order = "ce"
  },
  {
    type = "double-setting",
    name = "fkd-grip-recovery",
    setting_type = "runtime-global",
    default_value = 0.055,
    minimum_value = 0.005,
    maximum_value = 1.0,
    order = "cf"
  },
  {
    -- Largest sustainable drift angle, in degrees. Steering authority falls off
    -- as the slide approaches this, which is what stops a held turn from becoming
    -- a spin and gives the drift a stable equilibrium angle.
    type = "double-setting",
    name = "fkd-drift-angle",
    setting_type = "runtime-global",
    default_value = 42.0,
    minimum_value = 10.0,
    maximum_value = 90.0,
    order = "cf2"
  },
  {
    type = "double-setting",
    name = "fkd-drift-drag",
    setting_type = "runtime-global",
    default_value = 0.006,
    minimum_value = 0.0,
    maximum_value = 0.2,
    order = "cg"
  },
  {
    type = "double-setting",
    name = "fkd-max-slide",
    setting_type = "runtime-global",
    default_value = 0.5,
    minimum_value = 0.05,
    maximum_value = 2.0,
    order = "ch"
  },

  --------------------------------------------------------------------------
  -- Map settings: drift triggers
  --------------------------------------------------------------------------
  {
    -- Below this, the handbrake only brakes: it will not break traction. Stops
    -- low-speed manoeuvring from turning into a slide.
    type = "double-setting",
    name = "fkd-min-drift-speed",
    setting_type = "runtime-global",
    default_value = 25.0,
    minimum_value = 0.0,
    maximum_value = 200.0,
    order = "d0"
  },
  {
    type = "int-setting",
    name = "fkd-handbrake-window",
    setting_type = "runtime-global",
    default_value = 40,
    minimum_value = 5,
    maximum_value = 600,
    order = "da"
  },
  {
    -- Fraction of forward speed the handbrake scrubs off per tick. A handbrake
    -- that only broke traction without slowing you down did not feel like one.
    type = "double-setting",
    name = "fkd-handbrake-braking",
    setting_type = "runtime-global",
    default_value = 0.015,
    minimum_value = 0.0,
    maximum_value = 0.2,
    order = "da2"
  },
  {
    type = "bool-setting",
    name = "fkd-brake-drift",
    setting_type = "runtime-global",
    default_value = true,
    order = "db"
  },

  --------------------------------------------------------------------------
  -- Map settings: absolute (WASD) steering
  --------------------------------------------------------------------------
  {
    -- Acceleration used when the engine cannot supply it itself, in km/h per second.
    type = "double-setting",
    name = "fkd-wasd-accel",
    setting_type = "runtime-global",
    default_value = 70.0,
    minimum_value = 5.0,
    maximum_value = 400.0,
    order = "ea"
  },

  --------------------------------------------------------------------------
  -- Map settings: world interaction and effects
  --------------------------------------------------------------------------
  {
    type = "bool-setting",
    name = "fkd-slide-collision",
    setting_type = "runtime-global",
    default_value = true,
    order = "fa"
  },
  {
    type = "bool-setting",
    name = "fkd-marks",
    setting_type = "runtime-global",
    default_value = true,
    order = "fb"
  },
  {
    type = "int-setting",
    name = "fkd-mark-lifetime",
    setting_type = "runtime-global",
    default_value = 600,
    minimum_value = 60,
    maximum_value = 3600,
    order = "fc"
  },
  {
    type = "bool-setting",
    name = "fkd-smoke",
    setting_type = "runtime-global",
    default_value = true,
    order = "fd"
  },
  {
    type = "bool-setting",
    name = "fkd-sound",
    setting_type = "runtime-global",
    default_value = true,
    order = "fe"
  },

  --------------------------------------------------------------------------
  -- Per player
  --------------------------------------------------------------------------
  {
    -- Which game control acts as the handbrake. All but "tap" are read every tick,
    -- so they work as a genuine hold; "tap" uses the mod's own keybind, which
    -- Factorio can only report as a press.
    type = "string-setting",
    name = "fkd-handbrake-input",
    setting_type = "runtime-per-user",
    default_value = "shoot-enemies",
    allowed_values =
    {
      "shoot-enemies", "shoot-selected", "mine", "pick-items", "brake-key", "tap"
    },
    order = "g0"
  },
  {
    type = "string-setting",
    name = "fkd-steering-mode",
    setting_type = "runtime-per-user",
    default_value = "vehicle",
    allowed_values = {"vehicle", "absolute"},
    order = "ga"
  },
  {
    type = "bool-setting",
    name = "fkd-hud",
    setting_type = "runtime-per-user",
    default_value = true,
    order = "gb"
  }
}
