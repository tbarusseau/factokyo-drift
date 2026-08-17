require("prototypes.inputs")
require("prototypes.shortcuts")
require("prototypes.effects")

-- The drift model works on the ordinary car, so there is no reason to add a second
-- vehicle alongside it. The drift car exists only as a fallback, for the case where
-- some other mod has removed the vanilla car and there would otherwise be nothing
-- to drift.
if not (data.raw.car and data.raw.car.car) then
  require("prototypes.drift-car")
end
