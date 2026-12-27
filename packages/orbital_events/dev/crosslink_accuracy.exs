Code.require_file("crosslink_support.exs", __DIR__)
alias Orbital.Events.Crosslink, as: C
alias CrosslinkExample, as: E
# Compare apparent angles and height to provider values at every intervening midpoint.
a = E.track(E.orbit(0, 0))
b = E.track(E.orbit(1.2, 0.2))
cols = [:a_sun_rad, :a_moon_rad, :clearance_km]
run = fn step -> C.scan(E.model(), a, b, E.sky(1, step), columns: cols) end
{coarse, fine} = {run.(600), run.(300)}

for k <- cols do
  deltas = for j <- 30..8639//60, do: abs(C.at(coarse, j)[k] - C.at(fine, j)[k])
  IO.inspect(Enum.max(deltas), label: Atom.to_string(k))
end
