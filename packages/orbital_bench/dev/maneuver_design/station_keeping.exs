# From orbital_maneuver_design: MIX_ENV=test mix run ../orbital_bench/dev/maneuver_design/station_keeping.exs geo 180 35
alias Orbital.ManeuverDesign.{StationCases, StationKeeping}

[kind, days, longitude | rest] = System.argv()

degree =
  case rest do
    [n] -> String.to_integer(n)
    [] -> 4
  end

{p, sys, policy} =
  StationCases.build(kind, String.to_integer(days), String.to_integer(longitude), degree: degree)

samples = String.to_integer(System.get_env("STATION_SUBDIVISIONS", "32"))

case StationKeeping.run(p, sys, "bol", policy, subdivisions: samples) do
  {:ok, r} ->
    IO.inspect(
      {Map.take(r.plan, ~w(termination failure elapsed_s delta_v_m_s_per_year_by_axis)),
       length(r.burns), r.metrics},
      limit: 30
    )

    if path = System.get_env("STATION_PLAN") do
      File.write!(path, JSON.encode!(r.plan))

      csv =
        Enum.zip(r.plan["burns"], r.burns)
        |> Enum.map_join("\n", fn {b, burn} ->
          Enum.join(
            [Orbital.Foundation.Epoch.to_seconds(burn.epoch) | b["delta_v_km_s"]] ++ [b["isp_s"]],
            ","
          )
        end)

      File.write!(path <> ".csv", csv <> "\n")
    end

  error ->
    IO.inspect(error, limit: 30)
end
