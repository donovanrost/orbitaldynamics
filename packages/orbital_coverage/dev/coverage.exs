[resolution, count, days, mode | rest] = System.argv()
n = String.to_integer(count)
duration = String.to_integer(days) * 86400

design = %{
  "shells" => [
    %{
      "id" => "polar",
      "type" => "walker_delta",
      "altitude_km" => 550,
      "inclination_deg" => 53,
      "total" => n,
      "planes" => if(n == 500, do: 20, else: 10),
      "phasing" => 1,
      "raan_deg" => 0,
      "phase_deg" => 0
    }
  ]
}

opts = [
  epoch_s: 820_497_600,
  duration_s: duration,
  grid: %{"resolution_deg" => String.to_float(resolution)},
  sensor: %{"half_angle_deg" => 30},
  step_s: String.to_integer(List.first(rest, "10"))
]

{us, {r, profile}} =
  :timer.tc(fn ->
    Orbital.Coverage.profile!(design, opts, if(mode == "sampled", do: :sampled, else: :indexed))
  end)

IO.inspect(
  {us, r["inputs"]["grid"], r["sha256"], profile, r["aggregates"]["coverage_fraction"],
   r["aggregates"]["accesses"], r["aggregates"]["response_mean_s"]}, limit: :infinity)
