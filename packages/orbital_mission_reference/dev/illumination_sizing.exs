alias Orbital.MissionReference.IlluminationSizing, as: Sizing
alias Orbital.Reflector.Models.Illumination.Native

Native.load!(
  Path.expand(
    "../../orbital_reflector/native/illumination/target/release/liborbital_illumination",
    __DIR__
  )
)

[out] = System.argv()
File.mkdir_p!(out)

run = fn label, shells, opts ->
  designs = Enum.map(shells, &%{"id" => &1["id"], "design" => %{"shells" => [&1]}})
  {us, report} = :timer.tc(fn -> Sizing.run!(designs, opts) end)

  visits =
    for p <- report["points"],
        p["mirror_m"] == hd(report["inputs"]["mirrors_m"]),
        s <- p["sites"],
        c <- s["components"],
        do: c["samples"] * p["full_layout_n"]

  File.write!(Path.join(out, label <> ".json"), Orbital.Artifact.Encoding.canonical_json(report))
  IO.inspect({label, us / 1.0e6, length(shells), Enum.sum(visits), report["sha256"]})
end

layouts = [{561.0, 17, 219, 45 / 8}, {888.3, 21, 128, 5}, {1257.1, 23, 128, 5}]

sso =
  for {h, p, n, d} <- layouts,
      {q, m} <- [{p, n}, {p, div(n, 2)}, {p + 2, n}, {p + 2, div(n, 2)}],
      do: Sizing.terminator("dawn-#{h}-#{q}-#{m}", h, q, m, d, stagger: h != 561.0)

walkers =
  for {h, _, _, _} <- layouts,
      {kind, inc} <- [
        {"walker_delta", 53},
        {"walker_delta", 70},
        {"walker_star", 70},
        {"walker_star", 97.6}
      ],
      {p, s, f} <- [{16, 128, 1}, {32, 160, 7}] do
    %{
      "id" => "#{kind}-#{inc}-#{h}-#{p}",
      "type" => kind,
      "altitude_km" => h,
      "total" => p * s,
      "planes" => p,
      "phasing" => f,
      "inclination_deg" => inc,
      "raan_deg" => 0,
      "phase_deg" => 0
    }
  end

run.("acceptance", sso ++ walkers, [])

energy =
  for {h, p, _, d} <- layouts, do: Sizing.terminator("energy-#{h}", h, 100, 500, (p - 1) * d / 99)

run.("energy", energy, profiles: ["pv-100-1h"], mirrors_m: [220, 280, 340])
selected = [Enum.at(sso, 4), Enum.at(walkers, 8)]

for {mask, dt} <- [{45, 10}, {45, 1}, {30, 10}] do
  run.("step-#{mask}-#{dt}", selected,
    sites: [[0, 0], [50, 2.37]],
    dates: ["2026-03-20"],
    elevation_deg: mask,
    step_s: dt
  )
end

paper =
  for {h, p, n, d} <- tl(layouts) ++ [{2000, 125, 32, 45 / 38}],
      j <- 0..7,
      do: Sizing.terminator("paper-#{h}-#{j}", h, p, n, d, phase: j * 360 / (8 * n))

for mask <- [45, 90], target <- [10, 12.5] do
  chi = 0.1283 + 0.7559 * :math.exp(-0.3878 / :math.sin(mask * :math.pi() / 180))

  run.("paper-#{mask}-#{target}", paper,
    dates: ~w(2026-03-20 2026-06-21 2026-09-23 2026-12-21),
    sites: for(lat <- [-38, -20, 0, 20, 35, 50], do: [lat, 0]),
    profiles: ["lighting-10"],
    mirrors_m: [54],
    transmission: chi,
    efficacy: 98 * 10 / target
  )
end
