defmodule FleetCoverage do
  alias Orbital.MissionReference.ReferenceMission.Coverage

  # Compact drivers have no mission file alongside the result.
  def resolutions(mission) do
    Map.new(mission["requests"], fn q ->
      {q["target"]["id"], q["parameters"]["site_service"]["coverage"]}
    end)
  end

  def prepare(m, study, opts, workers) do
    unless m["duration_s"] == 86400 and !opts[:demand_seconds] and !opts[:site_target] and
             (opts[:requests_per_site] || 1) == 1,
           do:
             raise(
               ArgumentError,
               "coverage requires a fleet day and one request per site without a quota"
             )

    m =
      update_in(m, ["requests"], fn rs ->
        Enum.map(
          rs,
          &put_in(&1, ~w(parameters site_service target value), opts[:coverage_target])
        )
      end)

    mission =
      Coverage.resolve!(m, Keyword.get(opts, :shell_radius_km, 7100), fn q ->
        "site-" <> index = q["target"]["id"]

        rule =
          case opts[:coverage_interval] do
            nil ->
              if rem(String.to_integer(index), 2) == 0, do: "dusk:0:3600", else: "dawn:-3600:3600"

            text ->
              text
          end

        [event, offset, duration] = String.split(rule, ":")

        %{
          "rule" => %{
            "kind" => "solar",
            "event" => event,
            "offset_s" => String.to_integer(offset),
            "duration_s" => String.to_integer(duration)
          },
          "max_gap_s" => opts[:max_gap_s] || :null,
          "max_shortfall_s" => opts[:max_shortfall_s] || String.to_integer(duration),
          "handover_overlap_s" => Keyword.get(opts, :handover_overlap_s, 2)
        }
      end)

    mission =
      if opts[:max_shortfall_s] do
        mission
      else
        update_in(mission, ["requests"], fn rs ->
          Enum.map(rs, fn r ->
            update_in(r, ~w(parameters site_service coverage), fn c ->
              seconds = Enum.sum(for [a, b] <- c["intervals"], do: b - a)
              Map.put(c, "max_shortfall_s", seconds)
            end)
          end)
        end)
      end

    # A half-second mission trim would exclude the first grid point of
    # every request. Keep all transition, standby and acquisition constraints.
    study =
      study
      |> put_in(~w(opportunity_search entry_margin_s), 0)
      |> put_in(~w(opportunity_search exit_margin_s), 0)

    mission = put_in(mission, ~w(demand_distribution opportunity_margin_s), 0)
    study = Coverage.study(study, mission)

    {mission, study,
     Coverage.shared(mission, workers, Keyword.get(opts, :coverage_screen, false))}
  end
end
