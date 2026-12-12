alias Orbital.ManeuverDesign.StationVerification
for slot <- [35, 75, 165], do: IO.inspect({slot, StationVerification.drift(slot)})

IO.inspect(StationVerification.eccentricity(),
  label: "eccentricity actual, pair estimate, projected annual context"
)

IO.inspect(StationVerification.inclination(), label: "inclination actual, estimate")
