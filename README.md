# Factokyo Drift

Arcade drift handling for Factorio vehicles, for Factorio **2.1**.

Hold the handbrake, or brake mid-corner, to break traction; hold the slide on
countersteer; leave rubber on the ground. Works on the **ordinary car** — it adds no
vehicle of its own — and includes an optional **absolute WASD steering** mode that
keeps the whole drift model.

## Controls

| Input | Vehicle steering (default) | Absolute steering |
|---|---|---|
| `W` / `S` | throttle / brake and reverse | drive north / south |
| `A` / `D` | steer left / right | drive west / east |
| combinations | — | the eight compass directions |
| `SPACE` (hold) | handbrake: brake and break traction | same |
| `CTRL+SHIFT+M` | toggle steering mode | same |

Steering mode also has a **shortcut-bar button**, next to Copy, Undo and Toggle
exoskeleton. It lights up while absolute steering is on. Both keybinds are rebindable
in Factorio's own controls settings, and `/fkd-info` prints the current tuning, the
state of the vehicle you are in and the active speed limiter.

### How to drift

1. Get above the minimum drift speed (25 km/h by default).
2. Hold `SPACE` (or brake while turning) to break traction.
3. Hold the turn. The slide settles at a stable angle — 42° by default — rather
   than spinning.
4. Hold the turn to keep the drift alive; countersteer to catch it; let go to
   straighten up.
5. Keep the throttle on through the slide and the car holds its speed.

The handbrake brakes as well as breaking traction, and it overrides the throttle
while it is engaged, so holding the accelerator does not cancel it. Its braking fades
as the slide develops: pulled in a straight line it is a brake and will bring you to a
stop, pulled mid-corner it mostly just breaks traction, because wheels already sliding
sideways have little grip left to scrub forward speed with.

Below the minimum drift speed it **only** brakes and will not break traction, so
low-speed manoeuvring never turns into a slide, and a held drift ends by itself as the
car slows past that threshold.

### The handbrake is a held key, and which key is up to you

Factorio never tells a mod that a *mod* keybind is still held: custom-input prototypes
fire on key down only, with no release event and no auto-repeat. But several of the
game's own controls are exposed as state a mod can read every tick, and those do give
a true hold. So the handbrake rides on one of them, chosen with the per-player
**Handbrake input** setting:

| Option | Default key | Notes |
|---|---|---|
| Hold "Shoot enemies" | `SPACE` | Intuitive, but also fires a vehicle's weapon |
| Hold "Shoot selected" | `C` | Same caveat |
| Hold "Mine" | — | Does nothing useful while driving: conflict-free |
| Hold "Pick up items" | `F` | Also conflict-free while driving |
| Hold the brake | `S` | Vehicle steering only; `S` means "south" in absolute |
| Mod keybind (tap) | unbound | Any key, clashes with nothing, but is a tap not a hold |

Each of those is an ordinary Factorio control, so you can rebind its key in the game's
own control settings. If space doing double duty as handbrake and gun bothers you,
switch to *Mine* or *Pick up items*, or bind the mod's own keybind and pick
*Mod keybind (tap)*.

Run **`/fkd-inputs`** while driving to show a live readout of all of them, hold each
key, and see which respond — quicker than guessing.

## What the mod actually does

Factorio's car physics have no sideways velocity. `LuaEntity::speed` is a single
scalar that always points along the vehicle's orientation, so a vanilla car
fundamentally cannot slide — no amount of prototype tuning gets you a drift.

So the mod keeps its own two-component velocity in the vehicle's frame — `v_long`
along the nose, `v_lat` out of the driver's door — and reconciles it with the engine
every tick:

- `v_long` is written back to `LuaEntity::speed`, so **the engine still performs the
  forward motion**. That keeps collisions, crash damage, engine sound and exhaust
  smoke intact, and in vehicle steering it also keeps vanilla acceleration, braking,
  reversing, friction and fuel consumption, because the mod simply reads back
  whatever the engine did to `speed` and adopts it.
- `v_lat` has no engine equivalent, so it is applied by teleporting the car
  sideways, after probing the destination for water, cliffs and buildings.
- `orientation` is written every tick. That is what lets the nose point somewhere
  other than the direction of travel, and that difference — the slip angle — is the
  drift.

Grip is one number: the fraction of `v_lat` the tyres kill per tick. High grip
realigns velocity to the nose immediately, which is a normal car; low grip lets it
persist, which is a slide. Breaking traction interpolates between the two.

Two details make it drive well rather than just slide:

- **Steering authority falls away as the slide deepens.** Past the configured drift
  angle, leaning harder on the wheel stops adding rotation, so a held turn settles
  at an equilibrium angle instead of spinning. Countersteer keeps full authority, so
  a slide can always be caught.
- **Absorbed sideways momentum is redirected forward rather than discarded**, in
  proportion to how much forward direction there is to redirect it into. A clean
  corner holds its speed; a slide scrubs speed off; a car travelling straight
  sideways just stops.

### Absolute (WASD) steering

Factorio reports vehicle input as a 3×3 grid — accelerate / nothing / brake, crossed
with left / straight / right. That is exactly the eight compass directions plus
neutral, so absolute steering needs no extra keybinds and no changes to how you
hold the keys. The vehicle steers itself towards the direction you ask for, with the
drift model fully intact: flick from one direction to another more than 90° away and
you break traction, exactly like a brake-drift.

One wrinkle worth knowing: the direction keys keep their vehicle meaning as far as
the *engine* is concerned, so asking for south means holding `S`, which the engine
reads as braking and applies against you. The mod measures exactly how much the
engine took away each tick and writes back a compensating bias, so southward travel
is as quick as northward. Holding `W` still routes through the engine, so that one
direction uses vanilla acceleration and burns fuel the vanilla way; the other seven
are thrust by the mod, which pays for them out of the vehicle's burner itself. Only
the directions the engine cannot supply are affected — you still need fuel.

## Which vehicles

The ordinary car, and that is the point: the drift model works on it directly, so the
mod adds no vehicle of its own. The `Vehicles with drift handling` setting can widen
this to *all cars*, which picks up the tank and any modded car — neither of which was
tuned for it.

### The fallback vehicle

If some other mod has **deleted** the vanilla car, there would be nothing left to
drift, so in that case only, the mod adds a **drift car**. It is derived at load time
from whatever car-type prototype is available rather than shipping graphics: lighter
than its donor, capped at 700 kg, no mounted weapon, car-style steering, and a recipe
copied from the donor's so the ingredients are guaranteed to exist in whatever mod set
it lands in. It rides along with whatever technology unlocked the donor.

With the vanilla car present you will never see it.

## Settings worth knowing

All handling settings are map settings, changeable mid-game without a restart.

| Setting | Default | Effect |
|---|---|---|
| Top speed | 70 km/h | Speed limiter for drift-handled vehicles, below stock on purpose — drifting reads much better a little slower. 0 removes it. |
| Grip | 0.35 | Higher is more planted. Raise it if hard cornering feels too loose for hauling ore. |
| Grip while drifting | 0.04 | Lower means longer, lazier slides. |
| Maximum drift angle | 42° | The angle a slide settles at. This is the main "how sideways" knob. |
| Steering rate | 1.0 | Multiplier on how fast the vehicle changes heading. |
| Extra steering while drifting | 1.6 | How fast you reach the drift angle. |
| Grip recovery rate | 0.055 | Higher ends drifts sooner once you stop holding them. |
| Minimum drift speed | 25 km/h | Below this the handbrake only brakes; it will not break traction. |
| Handbrake tap window | 40 ticks | Only used by the *mod keybind (tap)* input. |
| Handbrake braking | 0.015 | How hard the handbrake slows you, as a fraction of speed per tick. |
| Slides collide with the world | on | Off lets you slide through everything. |

`Steering mode`, `Handbrake input` and the drift readout are per-player, so everyone
in a multiplayer game picks their own.

## Multiplayer

Designed for it, though it has only been exercised single-player and headlessly:

- All state lives in `storage`, keyed by player index, and is rebuilt on
  `on_configuration_changed`.
- Input comes from `LuaControl::riding_state`, which is synchronised. The mod never
  *writes* riding state — Factorio only syncs it on key changes, so a script write
  would clobber the driver's held keys until they next pressed something.
- No `math.random`, and nothing whose result depends on `pairs` iteration order:
  the collision-mask arrays are sorted, and the per-vehicle work is independent.
- Steering mode and the readout are per-player settings, so everyone picks their own.
- A player who logs out mid-drive leaves a stale `riding_state` behind; the mod
  requires `player.connected`, so their vehicle is released rather than driven on by
  input nobody is giving.

## Install

The mod is a plain folder, so it can be symlinked straight into Factorio's mods
directory:

```sh
ln -s /Users/tbarusseau/projects/misc/factokyo-drift \
  ~/Library/Application\ Support/factorio/mods/factokyo-drift_0.1.0
```

Remove it with `rm` on that symlink. It is worth testing in a fresh sandbox save
rather than an existing heavily-modded run.

## Known behaviour and limits

- **Sideways motion is a teleport.** The engine has no way to move a car off its own
  axis, so the sideways component is applied with `LuaEntity::teleport` after probing
  ahead for water, cliffs and buildings, and the destination footprint is re-checked
  afterwards and the move undone if any of it landed in water. If sideways motion
  ever looks like it stutters, this is where to look.
- **Stranded vehicles get lifted out.** If a vehicle ends up sitting on terrain it
  cannot cross, it can neither drive nor be climbed out of, which strands the driver
  for good. The mod detects that — centre on impassable terrain, not moving, and no
  room to put the driver down — and teleports the vehicle to the nearest solid
  ground. A vehicle merely nosed into a shoreline is left alone: it can still reverse
  off, so being teleported would be the more surprising outcome.
- **Reverse steering is not inverted**, matching vanilla rather than a real car, so
  the drift model is the only handling change the mod makes.
- **Absolute-mode top speed is learned.** Manual thrust is capped at the fastest the
  engine has been seen to go with that vehicle, so absolute steering can never
  out-run vehicle steering. Until the mod has watched it accelerate once, it uses a
  conservative guess, so the very first absolute-mode drive may feel slightly slow.
  `/fkd-info` prints what it has learned.
- The tank is drivable under `all cars` but its own control scheme was not designed
  for this and it has not been tuned.

## Development

Verified against Factorio 2.1.14. The physics were developed against a headless test
harness that drives `scripts/physics.lua` through scripted inputs for 1200 ticks and
logs heading, speed, slip angle and traction, which is how the drift equilibrium and
the absolute-mode brake compensation were tuned. Running it:

```sh
factorio --mod-directory <test mods> --create map.zip
factorio --mod-directory <test mods> --benchmark map.zip --benchmark-ticks 1210
```

Cost measured at roughly 0.3 ms per tick for one drifting vehicle, effects included.

The harness is also how the terrain bugs were found. A vehicle's collision mask is
`{car, is_object, player, train}` — it contains no `water_tile` at all. Water blocks
cars because the *water tile* declares `player`, so a tile blocks a vehicle when
their masks intersect. Checking tiles against a hand-picked list of watery layer
names matches nothing, which is how a slide could put a car into a lake in the first
place. Everything now goes through the vehicle's real mask, which gets shallow water,
lava and modded tiles right for free.
