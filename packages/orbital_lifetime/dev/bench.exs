alias Orbital.Lifetime
alias Orbital.Astro.Environment.NRLMSISE00.Native
:ok = Native.load("../orbital_astro/native/msis/target/release/liborbital_msis")

input = fn p, q, area ->
  %{
    "epoch_s" => 852_033_600,
    "orbit" => %{
      "perigee_km" => p,
      "apogee_km" => q,
      "inclination_deg" => 51.6,
      "raan_deg" => 23,
      "argument_of_perigee_deg" => 40
    },
    "mass_kg" => 100,
    "area_m2" => area,
    "drag_coefficient" => 2.2
  }
end

median = fn f ->
  f.()
  Enum.sort(for _ <- 1..3, do: :timer.tc(f)) |> Enum.at(1)
end

for backend <- [:native, :elixir], {p, q} <- [{500, 500}, {250, 1723}] do
  args = Map.put(input.(p, q, 0.1), "horizon_years", if(backend == :native, do: 25, else: 2))
  {us, r} = median.(fn -> Lifetime.predict!(args, backend: backend) end)

  years =
    Enum.sum_by(r["cases"], fn {_, row} ->
      (row["lifetime_s"] || row["lower_bound_s"]) / 31_557_600
    end)

  calls = Enum.sum_by(r["cases"], fn {_, row} -> row["density_evaluations"] end)
  IO.inspect({backend, p, years, calls / years, us / 1000 / years})
end

{us, d} =
  median.(fn ->
    Lifetime.disposal!(Map.put(input.(650, 650, 1), "max_years", "25_year"), backend: :native)
  end)

IO.inspect({us / 1.0e6, d["remedies"]})
