alias Orbital.ManeuverDesign.StationVerification

[_, _, quiet, active] =
  for {kind, r, flux} <- [
        {"leo", 6778.1363, 125},
        {"leo", 6878.1363, 125},
        {"msis", 6778.1363, 75},
        {"msis", 6778.1363, 190}
      ] do
    result = StationVerification.drag(kind, r, flux, 14)
    IO.inspect({kind, r, flux, result})
    result
  end

true = active.density > quiet.density and active.cost > quiet.cost
